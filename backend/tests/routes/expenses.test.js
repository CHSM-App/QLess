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
  test('editing or deleting a row that is not yours is 404', async () => {
    expect((await post({ ...body, expense_id: 9 })).status).toBe(404);
    expect((await request(app).delete('/doctor/insert/expense/9').set(doctor)).status).toBe(404);
  });
});
