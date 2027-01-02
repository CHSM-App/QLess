process.env.ANTHROPIC_API_KEY = 'test-key';
const crypto = require('crypto');
const request = require('supertest');
const { mockDb } = require('../helpers/db');
const { authHeader, ROLE } = require('../helpers/auth');

jest.mock('../../src/ai', () => ({ ...jest.requireActual('../../src/ai'), summarizeVisits: jest.fn() }));
// ownership (ownStaff) has its own tests; here it lets the request through as doctor 7
jest.mock('../../src/middleware/ownStaff', () => Object.assign(() => {}, jest.requireActual('../../src/middleware/ownStaff'),
  { params: () => {}, check: (req, res, next) => next(), staffDoctorId: async () => 7 }));
const ai = require('../../src/ai');
const app = require('../../src/server');

const call = () => request(app).post('/doctor/insert/patientSummary/4').set(authHeader({ role_id: ROLE.DOCTOR, uid: 7 }));
const db = (rows, saved = [], used = 1) => ({ target }) => {
  if (target.includes('d.ai_tokens AS granted')) return [{ granted: 5, used, enabled: true }];
  if (target.includes('FROM dbo.ai_visit_line')) return saved;
  return target.includes('FROM dbo.patient_records') ? rows : [];
};
const savedLine = (sent, line, alerts = [], pending = '') => ({
  id: sent.id, source_hash: crypto.createHash('sha256').update(JSON.stringify(sent)).digest('hex'),
  line, alerts: JSON.stringify(alerts), pending,
});
const old = { id: 1, date: '2026-02-10' };
const now = { id: 2, date: '2026-05-18' };

beforeEach(() => {
  mockDb.reset();
  ai.summarizeVisits.mockReset().mockImplementation(async (visits) => ({
    lines: visits.map((v) => ({ id: v.id, line: 'Cap fitted', alerts: ['diabetes'], pending: 'Check-up' })),
    usage: { input_tokens: 100, output_tokens: 200 },
  }));
});

test('only the unread visit goes to Claude, without the money line; lines are dated, newest first', async () => {
  mockDb.respond = db([{ ...now, clinical_notes: 'Tooth no: 36\nTotal amount: 500', advice: null }, old],
    [savedLine(old, 'RCT started', ['Diabetes'], 'Cap')]);
  const res = await call();
  expect(res.body).toEqual({
    success: true, visits: 2, left: 4, // mock: 5 granted, 1 used
    summary: '⚠ Diabetes\n- 18 May 26: Cap fitted\n- 10 Feb 26: RCT started\nPending: Check-up',
  });
  expect(ai.summarizeVisits).toHaveBeenCalledWith([{ id: 2, clinical_notes: 'Tooth no: 36' }]); // no date
  expect(mockDb.callsTo('INSERT INTO dbo.ai_usage')[0].inputs).toMatchObject({ d: 7, f: 'visit_summary', b: 1100 });
  expect(mockDb.callsTo('MERGE dbo.ai_visit_line')).toHaveLength(1);
});

test('saved lines are shown without Claude or tokens, even when tokens are finished', async () => {
  mockDb.respond = db([old], [savedLine(old, 'RCT started')], 5);
  const res = await call();
  expect(res.body).toEqual({ success: true, visits: 1, left: 0, summary: '- 10 Feb 26: RCT started' });
  expect(ai.summarizeVisits).not.toHaveBeenCalled();
  expect(mockDb.callsTo('INSERT INTO dbo.ai_usage')).toHaveLength(0);
});

test('long fields go to Claude cut to 300 chars', async () => {
  mockDb.respond = db([{ ...old, clinical_notes: 'x'.repeat(500) }]);
  await call();
  expect(ai.summarizeVisits.mock.calls[0][0][0].clinical_notes).toHaveLength(300);
});

test('an edited visit is read again', async () => {
  mockDb.respond = db([{ ...old, diagnosis: 'Caries' }], [savedLine(old, 'RCT started')]);
  await call();
  expect(ai.summarizeVisits).toHaveBeenCalledTimes(1);
});

test('no visits → 404, tokens finished with an unread visit → 402; Claude is not called', async () => {
  mockDb.respond = db([]);
  expect((await call()).status).toBe(404);
  mockDb.respond = db([old], [], 5);
  expect((await call()).status).toBe(402);
  expect(ai.summarizeVisits).not.toHaveBeenCalled();
});
