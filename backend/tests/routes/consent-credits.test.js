process.env.ANTHROPIC_API_KEY = 'test-key';
const request = require('supertest');
const { mockDb } = require('../helpers/db');
const { authHeader, ROLE } = require('../helpers/auth');

jest.mock('../../src/ai', () => {
  const actual = jest.requireActual('../../src/ai');
  return { ...actual, draftConsent: jest.fn() };
});
const ai = require('../../src/ai');
const app = require('../../src/server');

const doctor = () => authHeader({ role_id: ROLE.DOCTOR, uid: 7 });
const balance = (granted, used, enabled = true) => ({ target }) => (target.includes('d.ai_tokens AS granted') ? [{ granted, used, enabled }] : []);

beforeEach(() => {
  mockDb.reset();
  ai.draftConsent.mockReset();
  ai.draftConsent.mockResolvedValue({ points: ['point'], title: 'T', titleEn: 'T', usage: { input_tokens: 100, output_tokens: 200 } });
  delete process.env.AI_REPORTS_ENABLED;
});

describe('POST /consent/draft uses AI credits', () => {
  const draft = () => request(app).post('/consent/draft').set(doctor()).send({ specialization: 'Dentist', lang: 'en' });

  test('credits left → answer + weighted tokens billed to that doctor', async () => {
    mockDb.respond = balance(5, 1);
    const res = await draft();
    expect(res.status).toBe(200);
    expect(mockDb.callsTo('INSERT INTO dbo.ai_usage')[0].inputs).toMatchObject({ d: 7, f: 'consent_draft', i: 100, o: 200, b: 1100 });
  });

  test('finished → 402, Claude not called, nothing spent', async () => {
    mockDb.respond = balance(5, 5);
    const res = await draft();
    expect(res.status).toBe(402);
    expect(res.body.code).toBe('AI_CREDITS_FINISHED');
    expect(ai.draftConsent).not.toHaveBeenCalled();
    expect(mockDb.callsTo('INSERT INTO dbo.ai_usage')).toHaveLength(0);
  });

  test('switched off → 403 AI_DISABLED even with credits left', async () => {
    mockDb.respond = balance(50, 0, false);
    const res = await draft();
    expect(res.status).toBe(403);
    expect(res.body.code).toBe('AI_DISABLED');
    expect(ai.draftConsent).not.toHaveBeenCalled();
  });

  test('no total set (NULL) → not limited', async () => {
    mockDb.respond = balance(null, 999);
    expect((await draft()).status).toBe(200);
  });
});
