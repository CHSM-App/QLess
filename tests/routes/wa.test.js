// WhatsApp Cloud API (src/wa): client retry, sends + wa_messages log, webhook,
// prescription link page, button route, reminder job, OTP channel.
const crypto = require('crypto');
const request = require('supertest');
const axios = require('axios');
const { mockDb } = require('../helpers/db');
const { authHeader, ROLE } = require('../helpers/auth');
const app = require('../../src/server');
const client = require('../../src/wa/client');
const { sendOtp } = require('../../src/wa/send');
const { runReminders } = require('../../src/wa/reminderJob');

jest.mock('axios');

const SECRET = 'app-secret';
const metaOk = (id = 'wamid.1') => ({ ok: true, status: 200, json: async () => ({ messages: [{ id }] }) });
const metaErr = (code, status = 400) => ({ ok: false, status, json: async () => ({ error: { code, message: `err ${code}` } }) });
const tick = () => new Promise((r) => setImmediate(r));
const sent = () => JSON.parse(global.fetch.mock.calls[0][1].body);
const queuedRows = () => mockDb.callsTo('INSERT INTO dbo.wa_messages').filter((c) => c.inputs.purpose !== undefined && c.target.includes("'OUT'"));

beforeEach(() => {
  mockDb.reset();
  axios.post.mockReset();
  global.fetch = jest.fn().mockResolvedValue(metaOk());
  client.RETRY_DELAYS_MS.splice(0, 3, 0, 0, 0);
  Object.assign(process.env, {
    WA_ENABLED: 'true', WA_TOKEN: 'tok', WA_PHONE_NUMBER_ID: '555', WA_APP_SECRET: SECRET, WA_VERIFY_TOKEN: 'verify-me',
  });
});
afterAll(() => { process.env.WA_ENABLED = ''; process.env.WA_TOKEN = ''; });

// Answer by query text: STOP'd contact, queued insert ids, and whatever `extra` adds.
const db = (extra = () => undefined, { optedOut = false } = {}) => {
  mockDb.respond = (call) => {
    const out = extra(call);
    if (out !== undefined) return out;
    if (call.target.includes('FROM dbo.wa_contacts')) return optedOut ? [{ x: 1 }] : [];
    if (call.target.includes('OUTPUT INSERTED.id')) return [{ id: 7 }];
    return [];
  };
};

test('waNumber: digits only, 10 digits get 91', () => {
  expect(client.waNumber('+91 98765 43210')).toBe('919876543210');
  expect(client.waNumber('09876543210')).toBe('919876543210');
  expect(client.waNumber('9876543210')).toBe('919876543210');
});

describe('client retry', () => {
  test('130429 is retried, then succeeds (3 calls)', async () => {
    global.fetch.mockResolvedValueOnce(metaErr(130429)).mockResolvedValueOnce(metaErr(1, 503)).mockResolvedValueOnce(metaOk());
    await expect(client.callMeta({ to: '1' })).resolves.toEqual({ messages: [{ id: 'wamid.1' }] });
    expect(global.fetch).toHaveBeenCalledTimes(3);
  });
  test('a permanent error is not retried and carries Meta\'s code', async () => {
    global.fetch.mockResolvedValue(metaErr(131026));
    await expect(client.callMeta({ to: '1' })).rejects.toMatchObject({ code: 131026, message: 'err 131026' });
    expect(global.fetch).toHaveBeenCalledTimes(1);
  });
  test('gives up after 3 retries', async () => {
    global.fetch.mockRejectedValue(new Error('ECONNRESET'));
    await expect(client.callMeta({ to: '1' })).rejects.toMatchObject({ temporary: true });
    expect(global.fetch).toHaveBeenCalledTimes(4);
  });
});

describe('sendOtp', () => {
  test('code in body + button, logged without the code, wamid saved', async () => {
    db();
    await sendOtp('9876543210', '482913');
    const msg = sent();
    expect(msg).toMatchObject({ to: '919876543210', type: 'template', template: { name: 'qless_otp', language: { code: 'en_US' } } });
    expect(msg.template.components).toEqual([
      { type: 'body', parameters: [{ type: 'text', text: '482913' }, { type: 'text', text: 'QLess login' }] },
      { type: 'button', sub_type: 'url', index: '0', parameters: [{ type: 'text', text: '482913' }] },
    ]);
    expect(JSON.stringify(mockDb.calls.map((c) => c.inputs))).not.toContain('482913');
    expect(mockDb.callsTo("status = 'accepted'")[0].inputs.wamid).toBe('wamid.1');
  });
  test('failure → row failed with Meta\'s code, error thrown', async () => {
    db();
    global.fetch.mockResolvedValue(metaErr(131026));
    await expect(sendOtp('9876543210', '111111')).rejects.toMatchObject({ code: 131026 });
    expect(mockDb.callsTo("status = 'failed'")[0].inputs).toMatchObject({ error_code: 131026 });
  });
});

describe('POST /login/send-otp', () => {
  test('goes through Meta, not SMSala; the database gets only the hash', async () => {
    db(({ target, inputs }) => (target === 'sp_otp' && inputs.operation === 'send_otp' ? [{ status: 1 }] : undefined));
    const res = await request(app).post('/login/send-otp').send({ mobile_no: '9811111111' });
    expect(res.status).toBe(200);
    expect(axios.post).not.toHaveBeenCalled();
    const code = sent().template.components[0].parameters[0].text;
    expect(code).toMatch(/^\d{6}$/);
    expect(mockDb.callsTo('sp_otp', 'send_otp')[0].inputs.otp_hash).not.toContain(code);
  });
  test('Meta fails → SMSala fallback when its token is set', async () => {
    process.env.WHATSAPP_API_TOKEN = 'smsala';
    try {
      db(({ target }) => (target === 'sp_otp' ? [{ status: 1 }] : undefined));
      global.fetch.mockResolvedValue(metaErr(131026));
      axios.post.mockResolvedValue({ data: { IsSuccess: true } });
      expect((await request(app).post('/login/send-otp').send({ mobile_no: '9822222222' })).status).toBe(200);
      expect(axios.post).toHaveBeenCalledTimes(1);
    } finally { process.env.WHATSAPP_API_TOKEN = ''; }
  });
  test('Meta fails, no fallback → 400', async () => {
    db();
    global.fetch.mockResolvedValue(metaErr(131026));
    expect((await request(app).post('/login/send-otp').send({ mobile_no: '9833333333' })).status).toBe(400);
  });
});

describe('webhook', () => {
  const sign = (raw) => 'sha256=' + crypto.createHmac('sha256', SECRET).update(raw).digest('hex');
  const post = (payload, sig) => {
    const raw = JSON.stringify(payload);
    return request(app).post('/webhooks/whatsapp').set('Content-Type', 'application/json')
      .set('X-Hub-Signature-256', sig ?? sign(raw)).send(raw);
  };
  const change = (value) => ({ entry: [{ changes: [{ field: 'messages', value }] }] });

  test('GET verify: right token → challenge, wrong → 403', async () => {
    const ok = await request(app).get('/webhooks/whatsapp')
      .query({ 'hub.mode': 'subscribe', 'hub.verify_token': 'verify-me', 'hub.challenge': '12345' });
    expect(ok.status).toBe(200);
    expect(ok.text).toBe('12345');
    expect((await request(app).get('/webhooks/whatsapp')
      .query({ 'hub.mode': 'subscribe', 'hub.verify_token': 'nope', 'hub.challenge': '1' })).status).toBe(403);
  });

  test('bad signature → 401, nothing processed', async () => {
    expect((await post(change({ statuses: [{ id: 'w', status: 'sent' }] }), 'sha256=00')).status).toBe(401);
    expect(mockDb.calls).toHaveLength(0);
  });

  test('status update carries error and pricing', async () => {
    const res = await post(change({ statuses: [{
      id: 'wamid.9', status: 'failed', timestamp: '1764400000',
      errors: [{ code: 131049, message: 'ecosystem' }], pricing: { billable: false, category: 'utility' },
    }] }));
    expect(res.status).toBe(200);
    await tick();
    expect(mockDb.callsTo('UPDATE dbo.wa_messages SET')[0].inputs).toMatchObject({
      wamid: 'wamid.9', status: 'failed', error_code: 131049, error_text: 'ecosystem', billable: false, pricing_category: 'utility',
    });
  });

  test('inbound STOP → stored and opted out; redelivery is skipped', async () => {
    const payload = change({ contacts: [{ profile: { name: 'Ravi' } }], messages: [{ id: 'wamid.in', from: '919876543210', type: 'text', text: { body: ' Stop ' } }] });
    await post(payload);
    await tick();
    expect(mockDb.callsTo("'IN'")[0].inputs).toMatchObject({ wamid: 'wamid.in', body: ' Stop ', wa_number: '919876543210' });
    expect(mockDb.callsTo('MERGE dbo.wa_contacts')[0].inputs).toMatchObject({ opt_out: true, profile_name: 'Ravi' });

    mockDb.reset();
    mockDb.respond = ({ target }) => { if (target.includes("'IN'")) throw Object.assign(new Error('dup'), { number: 2627 }); return []; };
    await post(payload);
    await tick();
    expect(mockDb.callsTo('MERGE dbo.wa_contacts')).toHaveLength(0);
  });

  test('non-text inbound body is [type]', async () => {
    await post(change({ messages: [{ id: 'wamid.img', from: '919876543210', type: 'image' }] }));
    await tick();
    expect(mockDb.callsTo("'IN'")[0].inputs.body).toBe('[image]');
  });
});

describe('GET /p/:code', () => {
  const CODE = 'abcdefghijklmnopqrstuv';
  test('unknown / malformed / expired → 410 page', async () => {
    const res = await request(app).get(`/p/${CODE}`);
    expect(res.status).toBe(410);
    expect(res.text).toContain('This link has expired. Please contact your clinic.');
    expect((await request(app).get('/p/short')).status).toBe(410);
  });
  test('valid → prescription page, values escaped, open counted', async () => {
    mockDb.respond = ({ target }) => {
      if (target.includes('wa_prescription_links')) return [{ prescription_id: 42 }];
      if (target.includes('prescription_vw')) return [{ patient_name: '<b>Ravi</b>', doctor_name: 'Rao', medicine_name: 'Crocin', frequency: '1-0-1' }];
      return [];
    };
    const res = await request(app).get(`/p/${CODE}`);
    expect(res.status).toBe(200);
    expect(res.text).toContain('&lt;b&gt;Ravi&lt;/b&gt;');
    expect(res.text).toContain('Crocin');
    expect(res.headers['cache-control']).toBe('no-store');
    expect(mockDb.callsTo('opened_count = opened_count + 1')[0].inputs.code).toBe(CODE);
  });
});

describe('POST /doctor/insert/sendWhatsApp kind=prescription', () => {
  const rx = [{ patient_name: 'Ravi', doctor_name: 'Dr. Rao', clinic_name: 'City', mobile: '9876543210', prescription_id: 42,
    prescription_date: new Date('2026-11-29T10:00:00Z'), clinic_id: 'C1', medicine_name: 'Crocin', diagnosis: 'secret' }];
  const send = () => request(app).post('/doctor/insert/sendWhatsApp')
    .set(authHeader({ role_id: ROLE.DOCTOR, uid: 1 })).send({ appointment_id: 50, kind: 'prescription' });

  test('replied STOP → 400, no link, nothing sent', async () => {
    db(({ target }) => (target.includes('prescription_vw') ? rx : undefined), { optedOut: true });
    const res = await send();
    expect(res.status).toBe(400);
    expect(mockDb.callsTo('wa_prescription_links')).toHaveLength(0);
    expect(global.fetch).not.toHaveBeenCalled();
  });

  test('sends → link in the text, no medicines, Dr. stripped, link code not logged', async () => {
    db(({ target }) => (target.includes('prescription_vw') ? rx : undefined));
    const res = await send();
    expect(res.status).toBe(200);
    await tick(); await tick();
    const link = mockDb.callsTo('INSERT INTO dbo.wa_prescription_links')[0].inputs;
    expect(link).toMatchObject({ prescription_id: 42, wa_number: '919876543210' });
    expect(link.code).toMatch(/^[A-Za-z0-9_-]{22,}$/);
    const { template } = sent();
    expect(template).toMatchObject({ name: 'qless_prescription_link', language: { code: 'en' } });
    expect(template.components).toEqual([{ type: 'body', parameters: [
      { type: 'text', parameter_name: 'name', text: 'Ravi' },
      { type: 'text', parameter_name: 'drname', text: 'Rao' },
      { type: 'text', parameter_name: 'clinicname', text: 'City' },
      { type: 'text', parameter_name: 'date', text: '29 Nov 2026' },
      { type: 'text', parameter_name: 'link', text: `http://localhost:3000/p/${link.code}` },
    ] }]);
    expect(JSON.stringify(template)).not.toMatch(/Crocin|secret/);
    expect(queuedRows()[0].inputs.body).not.toContain(link.code);
    expect(axios.post).not.toHaveBeenCalled();
  });
});

describe('reminder job', () => {
  const due = [{ appointment_id: 9, clinic_id: 'C1', clinic_name: 'City', patient_name: 'Ravi', mobile: '+91 98765 43210', date_text: '30 Nov 2026', time_text: '10:30 AM' }];

  test('one positional reminder per due appointment, no button', async () => {
    db(({ target }) => (target.includes('FROM dbo.appointments x') ? due : undefined));
    await runReminders();
    const { to, template } = sent();
    expect(to).toBe('919876543210');
    expect(template.name).toBe('qless_appointment_reminder');
    expect(template.components).toEqual([{ type: 'body', parameters: ['Ravi', 'City', '30 Nov 2026', '10:30 AM'].map((text) => ({ type: 'text', text })) }]);
    expect(queuedRows()[0].inputs).toMatchObject({ appointment_id: 9, purpose: 'reminder' });
  });

  test('evening before: runs 19:00–22:50 IST for tomorrow\'s appointments', async () => {
    expect(require('node-cron').schedule).toHaveBeenCalledWith('*/10 19-22 * * *', runReminders, { timezone: 'Asia/Kolkata' });
    db();
    await runReminders();
    expect(mockDb.callsTo('FROM dbo.appointments x')[0].target).toContain('x.appointment_date = CAST(DATEADD(DAY, 1, GETDATE()) AS DATE)');
  });

  test('already has a reminder row (unique index) → not sent again', async () => {
    db(({ target }) => {
      if (target.includes('FROM dbo.appointments x')) return due;
      if (target.includes('OUTPUT INSERTED.id')) throw Object.assign(new Error('dup'), { number: 2601 });
      return undefined;
    });
    await runReminders();
    expect(global.fetch).not.toHaveBeenCalled();
  });

  test('replied STOP → skipped; WA off → no query at all', async () => {
    db(({ target }) => (target.includes('FROM dbo.appointments x') ? due : undefined), { optedOut: true });
    await runReminders();
    expect(global.fetch).not.toHaveBeenCalled();
    process.env.WA_ENABLED = 'false';
    mockDb.reset();
    await runReminders();
    expect(mockDb.calls).toHaveLength(0);
  });
});

describe('/internal/whatsapp', () => {
  test('admin only', async () => {
    expect((await request(app).get('/internal/whatsapp/stats')).status).toBe(401);
    expect((await request(app).get('/internal/whatsapp/stats').set(authHeader({ role_id: ROLE.DOCTOR }))).status).toBe(403);
  });
  test('stats: delivery rate = delivered / (delivered + failed)', async () => {
    mockDb.respond = () => ({ recordsets: [
      [{ purpose: 'reminder', total: 10, sent: 9, delivered: 8, read: 5, failed: 2 }],
      [{ error_code: 131049, error_text: 'x', count: 2 }],
      [{ created: 3, opened: 2, opens: 4 }],
    ], recordset: [] });
    const res = await request(app).get('/internal/whatsapp/stats?from=2026-11-01&to=2026-11-29').set(authHeader({ role_id: ROLE.ADMIN, uid: 'admin' }));
    expect(res.status).toBe(200);
    expect(res.body.by_purpose.reminder).toMatchObject({ sent: 9, delivered: 8, read: 5, failed: 2, delivery_rate: 0.8 });
    expect(res.body.top_errors[0].error_code).toBe(131049);
    expect(res.body.prescription_links).toEqual({ created: 3, opened: 2, opens: 4 });
  });
});
