// AI token allowance per doctor (migration 029).
// doctor_login.ai_tokens is the total admin top-ups granted (NULL = not limited);
// ai_usage has one row per successful request with the tokens it was billed.
// shortcut: balance is checked before the call and billed after it, so the last
// request (or simultaneous ones) can overshoot; the next top-up absorbs it.
const db = require('./db');
const log = require('./middleware/logger');

const EMPTY = 'Your AI tokens are finished. Please contact support to top up.';
const OFF = 'AI is turned off for your account. Please contact support.';

// 1 billed token = the price of 1 Haiku 5.5 input token, so output counts 5x and
// report summaries (Haiku 4.5) 10x. Update if a feature's model or price changes.
const billed = (feature, usage) =>
  ((usage?.input_tokens || 0) + 5 * (usage?.output_tokens || 0)) * (feature === 'report_summary' ? 10 : 1);

/** { enabled, granted, used, left } for a doctor; granted/left null = not limited. */
async function balance(doctorId) {
  const r = await db.request().input('d', doctorId).query(`
    SELECT d.ai_tokens AS granted, d.ai_enabled AS enabled,
           (SELECT SUM(billed_tokens) FROM dbo.ai_usage WHERE doctor_id = d.doctor_id) AS used
    FROM dbo.doctor_login d WHERE d.doctor_id = @d`);
  const row = r.recordset[0] || {};
  const granted = row.granted == null ? null : Number(row.granted);
  const used = Number(row.used) || 0;
  return { enabled: row.enabled == null ? true : !!row.enabled, granted, used, left: granted == null ? null : granted - used };
}

/**
 * null if this doctor may make one more AI request, else { status, code, error }
 * to send back. No doctor = nothing to charge.
 */
async function denial(doctorId) {
  if (!doctorId) return null;
  const b = await balance(doctorId);
  if (!b.enabled) return { status: 403, code: 'AI_DISABLED', error: OFF };
  if (b.left != null && b.left <= 0) return { status: 402, code: 'AI_CREDITS_FINISHED', error: EMPTY };
  return null;
}

/** Bill the tokens of one request. Never throws: a failed write must not lose the AI answer. */
async function spend(doctorId, feature, usage) {
  if (!doctorId) return;
  try {
    await db.request().input('d', doctorId).input('f', feature)
      .input('i', usage?.input_tokens ?? null).input('o', usage?.output_tokens ?? null)
      .input('b', billed(feature, usage))
      .query('INSERT INTO dbo.ai_usage (doctor_id, feature, input_tokens, output_tokens, billed_tokens) VALUES (@d, @f, @i, @o, @b)');
  } catch (err) {
    log.error('ai_usage write failed: ' + err.message);
  }
}

module.exports = { balance, denial, spend };
