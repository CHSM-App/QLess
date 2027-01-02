const fs = require('fs-extra');
const os = require('os');
const path = require('path');
process.env.UPLOADS_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'consent-'));
const request = require('supertest');
const { mockDb } = require('../helpers/db');
const { authHeader, ROLE } = require('../helpers/auth');
const app = require('../../src/server');

const doctor = () => authHeader({ role_id: ROLE.DOCTOR, uid: 7 });
const PDF = Buffer.from('%PDF-1.4\n1 0 obj << /Type /Page >> endobj\n%%EOF');

beforeEach(() => mockDb.reset());
afterAll(() => fs.remove(process.env.UPLOADS_DIR));

test('form saved, then signed copy: status follows, files come back', async () => {
  const up = (kind) => request(app).post(`/consent/record/11?kind=${kind}`).set(doctor()).attach('files', PDF, { filename: 'c.pdf', contentType: 'application/pdf' });
  const status = async () => (await request(app).get('/consent/record/11').set(doctor())).body;

  expect((await up('form')).status).toBe(200);
  expect(await status()).toEqual({ form: true, signed: false });
  expect((await up('signed')).status).toBe(200);
  expect(await status()).toEqual({ form: true, signed: true });
  expect((await request(app).get('/consent/record/11/signed').set(doctor())).status).toBe(200);
  expect((await request(app).delete('/consent/record/11/signed').set(doctor())).status).toBe(200);
  expect(await status()).toEqual({ form: true, signed: false });
});

test('a caller who fails the staff check is refused', async () => {
  mockDb.owns = false; // the switch the DB mock answers ownership checks with
  expect((await request(app).get('/consent/record/12').set(doctor())).status).toBe(403);
});

test('appointment 0 is rejected (it would skip the ownership check)', async () => {
  expect((await request(app).get('/consent/record/0').set(doctor())).status).toBe(400);
});
