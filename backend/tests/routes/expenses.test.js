const request = require('supertest');
const { mockDb } = require('../helpers/db');
const { authHeader, ROLE } = require('../helpers/auth');
const app = require('../../src/server');

beforeEach(() => mockDb.reset());

const doctor = authHeader({ role_id: ROLE.DOCTOR });
const body = { clinic_id: 'CL001', expense_date: '2026-12-05', category: 'Rent', amount: 15000 };
const post = (b, headers = doctor) => request(app).post('/doctor/insert/expense').set(headers).send(b);
const written = () => [{ expense_id: 5 }];

describe('clinic expenses', () => {
  test('rejects bad input', async () => {
    for (const bad of [{ clinic_id: '' }, { amount: 0 }, { amount: 'x' }, { category: ' ' }, { category: 'x'.repeat(31) }, { expense_date: '2026-02-30' }]) {
      expect((await post({ ...body, ...bad })).status).toBe(400);
    }
    expect(mockDb.calls).toHaveLength(0);
  });
  test('saves under the doctor in the token', async () => {
    mockDb.respond = written;
    expect((await post({ ...body, doctor_id: undefined })).status).toBe(200);
    expect(mockDb.calls[0].inputs.doctor_id).toBe(1);
  });
  test('refuses another doctor\'s clinic', async () => {
    mockDb.owns = false;
    expect((await post(body)).status).toBe(403);
  });
  test('receptionist and patient are refused', async () => {
    for (const role_id of [ROLE.RECEPTIONIST, ROLE.PATIENT]) {
      expect((await post(body, authHeader({ role_id }))).status).toBe(403);
    }
  });
  test('month returns the expenses', async () => {
    mockDb.respond = () => [{ expense_id: 1, amount: 100 }];
    const res = await request(app).get('/doctor/insert/expenses?clinic_id=CL001&month=2026-12').set(doctor);
    expect(res.body).toMatchObject({ success: true, expenses: [{ expense_id: 1, amount: 100 }] });
  });
  test('a date range includes its last day', async () => {
    const res = await request(app).get('/doctor/insert/expenses?clinic_id=CL001&from=2026-12-05&to=2026-12-31').set(doctor);
    expect(res.status).toBe(200);
    expect(mockDb.calls).toHaveLength(1); // no "due" lookup for a range
    expect(mockDb.calls[0].inputs).toMatchObject({ start: '2026-12-05', end: '2027-01-01' });
  });
  test('rejects a backwards range', async () => {
    const res = await request(app).get('/doctor/insert/expenses?clinic_id=CL001&from=2026-12-09&to=2026-12-01').set(doctor);
    expect(res.status).toBe(400);
  });
  test('takes a typed category and matches defaults ignoring case', async () => {
    mockDb.respond = written;
    await post({ ...body, category: 'Tea' });
    await post({ ...body, category: 'rent' });
    expect(mockDb.calls.map((c) => c.inputs.category)).toEqual(['Tea', 'Rent']);
  });
  test('rejects an unknown payment mode', async () => {
    expect((await post({ ...body, payment_mode: 'gold' })).status).toBe(400);
  });
  test('recording a repeat twice is refused', async () => {
    expect((await post({ ...body, repeat_from: 3 })).status).toBe(409);
  });
  test('a bill photo needs a file', async () => {
    expect((await request(app).post('/doctor/insert/expense/5/bill').set(doctor)).status).toBe(400);
  });
  test('bill photos are only for the owning doctor', async () => {
    for (const url of ['/xbill/uploads/2/a.jpg', '/uploads/expense_bills/1/a.jpg']) {
      expect((await request(app).get(url).set(doctor)).status).toBe(404);
    }
  });
  test('a bill can be saved as partly paid or pending, with a vendor', async () => {
    mockDb.respond = written;
    const vendor = { title: 'Electricity bill', vendor_name: 'Sai Electricals', vendor_phone: '9876543210' };
    expect((await post({ ...body, ...vendor, payment_status: 'pending' })).status).toBe(200);
    expect(mockDb.calls[0].inputs).toMatchObject({ status: 'pending', paid_now: 0, title: 'Electricity bill', vendor_name: 'Sai Electricals' });
    // a vendor typed on an expense also joins the Vendors directory (second query)
    expect(mockDb.calls[1].inputs).toMatchObject({ name: 'Sai Electricals', phone: '9876543210' });
    expect((await post({ ...body, payment_status: 'partial', amount_paid: 5000 })).status).toBe(200);
    expect(mockDb.calls[2].inputs).toMatchObject({ status: 'partial', paid_now: 5000 });
    await post(body);
    expect(mockDb.calls[3].inputs).toMatchObject({ status: 'paid', paid_now: 15000 });
  });
  test('rejects a bad status, part payment or vendor phone', async () => {
    for (const bad of [{ payment_status: 'later' }, { payment_status: 'partial' }, { payment_status: 'partial', amount_paid: 15000 },
      { vendor_phone: '12345' }]) {
      expect((await post({ ...body, ...bad })).status).toBe(400);
    }
    expect(mockDb.calls).toHaveLength(0);
  });
  test('adds and removes a payment', async () => {
    const pay = (b) => request(app).post('/doctor/insert/expense/5/payments').set(doctor).send(b);
    for (const bad of [{ amount: 0 }, { amount: 'x' }, { payment_mode: 'gold' }, { paid_date: 'today' }]) {
      expect((await pay({ amount: 100, payment_mode: 'cash', paid_date: '2026-12-05', ...bad })).status).toBe(400);
    }
    expect(mockDb.calls).toHaveLength(0);
    const ok = { amount: 100, payment_mode: 'upi', paid_date: '2026-12-05' };
    mockDb.respond = () => [{ result: 'ok' }];
    expect((await pay(ok)).status).toBe(200);
    mockDb.respond = () => [{ result: 'over' }];
    expect((await pay(ok)).status).toBe(400);
    mockDb.respond = () => [{ result: 'missing' }];
    expect((await pay(ok)).status).toBe(404);
    expect((await request(app).delete('/doctor/insert/expense/5/payments/2').set(doctor)).status).toBe(404);
    mockDb.respond = () => [{ result: 'ok' }];
    expect((await request(app).delete('/doctor/insert/expense/5/payments/2').set(doctor)).status).toBe(200);
  });
  test('suggestions need a clinic', async () => {
    expect((await request(app).get('/doctor/insert/expense-suggestions').set(doctor)).status).toBe(400);
  });
  test('editing or deleting a row that is not yours is 404', async () => {
    expect((await post({ ...body, expense_id: 9 })).status).toBe(404);
    expect((await request(app).delete('/doctor/insert/expense/9').set(doctor)).status).toBe(404);
  });
});

describe('expense vendors and category tags', () => {
  const vendor = (b) => request(app).post('/doctor/insert/expense-vendor').set(doctor).send(b);
  test('a vendor needs a name and valid mobile numbers', async () => {
    for (const bad of [{ name: ' ' }, { phone: '12345' }, { alt_phone: '5555555555' }]) {
      expect((await vendor({ clinic_id: 'CL001', name: 'Sai', ...bad })).status).toBe(400);
    }
    expect(mockDb.calls).toHaveLength(0);
  });
  test('saves a vendor under the doctor in the token', async () => {
    mockDb.respond = () => [{ vendor_id: 3 }];
    const res = await vendor({ clinic_id: 'CL001', name: 'Sai Electricals', phone: '9876543210' });
    expect(res.body).toMatchObject({ success: true, vendor_id: 3 });
    expect(mockDb.calls[0].inputs).toMatchObject({ doctor_id: 1, name: 'Sai Electricals' });
  });
  test('only Interest or Income tax can tag a category, null removes it', async () => {
    const tag = (t) => request(app).put('/doctor/insert/expense-category-tag').set(doctor)
      .send({ clinic_id: 'CL001', category: 'Loan EMI', tag: t });
    expect((await tag('rent')).status).toBe(400);
    mockDb.respond = () => [{ ok: 1 }];
    expect((await tag('interest')).status).toBe(200);
    expect((await tag(null)).status).toBe(200);
  });
  test('receptionist cannot edit vendors', async () => {
    const res = await request(app).post('/doctor/insert/expense-vendor')
      .set(authHeader({ role_id: ROLE.RECEPTIONIST })).send({ clinic_id: 'CL001', name: 'Sai' });
    expect(res.status).toBe(403);
  });
});

describe('recurring expenses', () => {
  const tpl = { clinic_id: 'CL001', title: 'Clinic rent', category: 'rent', frequency: 'monthly', next_due_date: '2026-12-05', amount: 15000 };
  const save = (b) => request(app).post('/doctor/insert/expense-template').set(doctor).send({ ...tpl, ...b });
  test('rejects a bad template', async () => {
    for (const bad of [{ title: ' ' }, { frequency: 'weekly' }, { next_due_date: '2026-02-30' }, { amount: -5 }, { category: 'Staff salary' }]) {
      expect((await save(bad)).status).toBe(400);
    }
    expect(mockDb.calls).toHaveLength(0);
  });
  test('the usual amount can be left empty', async () => {
    mockDb.respond = () => [{ template_id: 2 }];
    expect((await save({ amount: '' })).status).toBe(200);
    expect(mockDb.calls[0].inputs).toMatchObject({ amount: null, category: 'Rent', doctor_id: 1 });
  });
  test('logging needs an amount and a real date', async () => {
    const log = (b) => request(app).post('/doctor/insert/expense-template/2/log').set(doctor).send(b);
    expect((await log({ expense_date: '2026-12-05', amount: 0 })).status).toBe(400);
    expect((await log({ expense_date: 'x', amount: 100 })).status).toBe(400);
    mockDb.respond = () => [{ expense_id: 9 }];
    expect((await log({ expense_date: '2026-12-05', amount: 15000 })).body).toMatchObject({ success: true, expense_id: 9 });
  });
  test('a paused or unknown template cannot be logged', async () => {
    mockDb.respond = () => [];
    const res = await request(app).post('/doctor/insert/expense-template/2/log').set(doctor)
      .send({ expense_date: '2026-12-05', amount: 100 });
    expect(res.status).toBe(404);
  });
});
