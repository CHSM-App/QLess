const request = require('supertest');
const { mockDb } = require('../helpers/db');
const { authHeader, ROLE } = require('../helpers/auth');
const app = require('../../src/server');

beforeEach(() => mockDb.reset());

const post = (body) =>
  request(app).post('/doctor/insert/appointmentPayment').set(authHeader({ role_id: ROLE.DOCTOR })).send(body);

describe('appointment payment', () => {
  test('needs an appointment_id', async () => {
    expect((await post({ amount: 100, mode: 'cash', status: 'paid' })).status).toBe(400);
  });
  test('rejects a bad mode', async () => {
    expect((await post({ appointment_id: 1, amount: 100, mode: 'bitcoin', status: 'paid' })).status).toBe(400);
  });
  test('rejects a bad status', async () => {
    expect((await post({ appointment_id: 1, amount: 100, mode: 'cash', status: 'maybe' })).status).toBe(400);
  });
  test('rejects a negative or missing amount', async () => {
    expect((await post({ appointment_id: 1, amount: -5, mode: 'cash', status: 'paid' })).status).toBe(400);
    expect((await post({ appointment_id: 1, mode: 'cash', status: 'paid' })).status).toBe(400);
  });
  test('a patient token cannot save a payment', async () => {
    const res = await request(app).post('/doctor/insert/appointmentPayment')
      .set(authHeader({ role_id: ROLE.PATIENT })).send({ appointment_id: 1, amount: 1, mode: 'cash', status: 'paid' });
    expect(res.status).toBe(403);
  });
});
