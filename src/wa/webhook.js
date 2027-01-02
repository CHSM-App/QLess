// GET/POST /webhooks/whatsapp. Mounted BEFORE express.json: the signature is
// over the raw bytes, so the body must reach us unparsed.
const express = require('express');
const crypto = require('crypto');
const { env } = require('./config');
const { waNumber } = require('./client');
const repo = require('./repo');
const log = require('../middleware/logger');

const router = express.Router();
router.use(express.raw({ type: 'application/json', limit: '1mb' }));

router.get('/', (req, res) => {
  const { verifyToken } = env();
  if (verifyToken && req.query['hub.mode'] === 'subscribe' && req.query['hub.verify_token'] === verifyToken) {
    return res.type('text/plain').send(String(req.query['hub.challenge'] ?? ''));
  }
  res.sendStatus(403);
});

function validSignature(raw, header) {
  const { appSecret } = env();
  if (!appSecret || !Buffer.isBuffer(raw) || typeof header !== 'string') return false;
  const expected = Buffer.from('sha256=' + crypto.createHmac('sha256', appSecret).update(raw).digest('hex'));
  const given = Buffer.from(header);
  return given.length === expected.length && crypto.timingSafeEqual(given, expected);
}

router.post('/', (req, res) => {
  if (!validSignature(req.body, req.get('X-Hub-Signature-256'))) return res.sendStatus(401);
  res.sendStatus(200);
  let payload;
  try { payload = JSON.parse(req.body.toString('utf8')); } catch { return log.warn('[WA] webhook: body is not JSON'); }
  processPayload(payload).catch((err) => log.error('[WA] webhook processing failed: ' + err.message));
});

const OPT_OUT = /^\s*(stop|unsubscribe)\s*$/i;

async function processPayload(payload) {
  for (const entry of payload.entry || []) {
    for (const change of entry.changes || []) {
      if (change.field !== 'messages') continue;
      const value = change.value || {};

      for (const s of value.statuses || []) {
        await repo.applyStatus({
          wamid: s.id,
          status: s.status,
          at: s.timestamp ? new Date(Number(s.timestamp) * 1000) : new Date(),
          errorCode: s.errors?.[0]?.code,
          errorText: s.errors?.[0]?.message || s.errors?.[0]?.title,
          billable: s.pricing?.billable,
          pricingCategory: s.pricing?.category,
        }).catch((err) => log.error(`[WA] status ${s.status} update failed: ${err.message}`));
      }

      const profileName = value.contacts?.[0]?.profile?.name;
      for (const m of value.messages || []) {
        try {
          const number = waNumber(m.from);
          const text = m.type === 'text' ? m.text?.body : null;
          const isNew = await repo.insertInbound({ wamid: m.id, waNumber: number, type: m.type, body: text ?? `[${m.type}]` });
          if (!isNew) continue;
          const optOut = !!text && OPT_OUT.test(text);
          await repo.touchInbound(number, profileName, optOut);
          if (optOut) log.info('[WA] contact opted out by STOP/UNSUBSCRIBE');
        } catch (err) {
          log.error('[WA] inbound message failed: ' + err.message);
        }
      }
    }
  }
}

module.exports = router;
module.exports.processPayload = processPayload;
