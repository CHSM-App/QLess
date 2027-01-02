const request = require('supertest');
const { mockDb } = require('../helpers/db');
const { authHeader, ROLE } = require('../helpers/auth');
const app = require('../../src/server');

beforeEach(() => mockDb.reset());

const png = Buffer.from('89504e470d0a1a0a0000000d49484452', 'hex');

describe('patient photos', () => {
  test('upload without a valid label → 400', async () => {
    const res = await request(app)
      .post('/doctor/insert/patientPhoto')
      .set(authHeader({ role_id: ROLE.DOCTOR }))
      .field('appointment_id', '1')
      .field('label', 'nope')
      .attach('photos', png, { filename: 'a.png', contentType: 'image/png' });
    expect(res.status).toBe(400);
  });

  test('upload with no file → 400', async () => {
    const res = await request(app)
      .post('/doctor/insert/patientPhoto')
      .set(authHeader({ role_id: ROLE.DOCTOR }))
      .field('appointment_id', '1')
      .field('label', 'before');
    expect(res.status).toBe(400);
  });

  test('delete without photo_id → 400', async () => {
    const res = await request(app)
      .post('/doctor/insert/patientPhoto/delete')
      .set(authHeader({ role_id: ROLE.DOCTOR }))
      .send({});
    expect(res.status).toBe(400);
  });

  test('a patient token cannot use the routes → 403', async () => {
    const res = await request(app)
      .post('/doctor/insert/patientPhoto/delete')
      .set(authHeader({ role_id: ROLE.PATIENT }))
      .send({ photo_id: 1 });
    expect(res.status).toBe(403);
  });
});
