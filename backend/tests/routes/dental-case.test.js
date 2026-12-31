const request = require('supertest');
const { mockDb } = require('../helpers/db');
const { authHeader, ROLE } = require('../helpers/auth');
const app = require('../../src/server');

const doctor1 = () => authHeader({ role_id: ROLE.DOCTOR, uid: 1 });
beforeEach(() => { mockDb.reset(); mockDb.respond = () => [{ ok: 1 }]; });

describe('dentalCase', () => {
  test('rejects non-object history', async () => {
    const res = await request(app).put('/doctor/insert/dentalCase/5').set(doctor1()).send({ medical: [1] });
    expect(res.status).toBe(400);
  });
  test('rejects oversized history', async () => {
    const res = await request(app).put('/doctor/insert/dentalCase/5').set(doctor1()).send({ medical: { notes: 'x'.repeat(21000) } });
    expect(res.status).toBe(400);
  });
  test('saves a valid case sheet', async () => {
    const res = await request(app).put('/doctor/insert/dentalCase/5').set(doctor1()).send({ medical: { allergies: ['Penicillin'] }, dental: {} });
    expect(res.status).toBe(200);
    expect(res.body.success).toBe(true);
  });
});

describe('dentalFindings', () => {
  const put = (findings) => request(app).put('/doctor/insert/dentalFindings/5').set(doctor1()).send({ findings });
  test('rejects a bad tooth number', async () => { expect((await put([{ tooth: '99', condition: 'Caries' }])).status).toBe(400); });
  test('rejects a missing condition', async () => { expect((await put([{ tooth: '26', condition: '' }])).status).toBe(400); });
  test('rejects two findings on one tooth', async () => {
    expect((await put([{ tooth: '26', condition: 'Caries' }, { tooth: '26', condition: 'Mobility' }])).status).toBe(400);
  });
  test('saves findings and whole-mouth row', async () => {
    const res = await put([{ tooth: '26', condition: 'Deep caries', surfaces: 'O,D', note: 'cold' }, { tooth: 'ALL', condition: 'Calculus, Stains' }]);
    expect(res.status).toBe(200);
  });
});

describe('treatmentPlan', () => {
  const item = (o = {}) => ({ tooth: '26', procedure: 'Root canal', fee: 4000, discount: 0, visits_total: 3, visits_done: 1, status: 'Ongoing', ...o });
  const put = (items, completed) => request(app).put('/doctor/insert/treatmentPlan/5').set(doctor1()).send({ items, completed });
  test.each([
    ['bad tooth', { tooth: '99' }],
    ['no procedure', { procedure: ' ' }],
    ['bad status', { status: 'Maybe' }],
    ['discount above fee', { fee: 100, discount: 200 }],
    ['negative fee', { fee: -1 }],
    ['visits done above total', { visits_done: 4 }],
    ['paid above the net fee', { fee: 1000, discount: 200, paid: 900 }],
    ['negative paid', { paid: -5 }],
  ])('rejects %s', async (_n, o) => { expect((await put([item(o)])).status).toBe(400); });
  test('saves a plan with whole-mouth row and closes a completed case', async () => {
    expect((await put([item(), item({ tooth: 'All', procedure: 'Scaling & polishing', fee: 1000, discount: 200, paid: 800, visits_total: 1, visits_done: 1, status: 'Done' })], true)).status).toBe(200);
    expect(mockDb.calls.some((c) => /treatment_plan_items/.test(c.sql || c.text || JSON.stringify(c)))).toBe(true);
  });
});

describe('planPayment', () => {
  const notes = 'Findings: 26 Caries\nTreatment plan: 26 Root canal treatment (Ongoing) 4000 paid 100 today 100; All Scaling & polishing (Done) 800 paid 800\nWork details: RCT';
  const rec = { prescription_id: 9, clinical_notes: notes, patient_id: 4, doctor_id: 1, user_type: 1 };
  const post = (b) => request(app).post('/doctor/insert/planPayment').set(doctor1()).send({ appointment_id: 7, tooth: '26', procedure: 'Root canal treatment', amount: 300, mode: 'cash', ...b });
  const lastWrite = () => mockDb.calls.filter((c) => /UPDATE dbo\.patient_records/.test(c.target || '')).pop();
  beforeEach(() => { mockDb.respond = ({ target }) => (/FROM dbo\.appointments a JOIN dbo\.patient_records/.test(target) ? [rec] : []); });

  test.each([
    ['no amount', { amount: 0 }], ['negative amount', { amount: -5 }], ['bad mode', { mode: 'cheque' }],
    ['no procedure', { procedure: '' }], ['no appointment', { appointment_id: 0 }],
  ])('rejects %s', async (_n, b) => { expect((await post(b)).status).toBe(400); });

  test('404 when that procedure is not in the visit', async () => { expect((await post({ procedure: 'Crown' })).status).toBe(404); });
  test('400 when paid would go above the fee', async () => { expect((await post({ amount: 3901 })).status).toBe(400); });
  test('adds the amount to that procedure: visit text, plan and payment in one write', async () => {
    const res = await post({});
    expect(res.status).toBe(200);
    const w = lastWrite();
    expect(w.inputs.notes).toContain('26 Root canal treatment (Ongoing) 4000 paid 400 today 400');
    expect(w.inputs.notes).not.toContain('undefined');
    expect(w.inputs.notes).toContain('All Scaling & polishing (Done) 800 paid 800'); // the other row is untouched
    expect(w.inputs.amount).toBe(300);
    expect(w.target).toMatch(/treatment_plan_items/);
    expect(w.target).toMatch(/appointment_payments/);
  });
});
