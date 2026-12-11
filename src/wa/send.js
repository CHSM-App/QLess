// Template sends. Every send is logged in wa_messages first ('queued'), then
// 'accepted' + wamid or 'failed' + Meta's error. sendOtp throws on failure
// (the caller falls back or answers an error); prescription and reminder
// never throw and skip numbers that replied STOP.
// Never log codes, link codes or message bodies.
const { TEMPLATES, enabled } = require('./config');
const { callMeta, waNumber, WaError } = require('./client');
const repo = require('./repo');
const log = require('../middleware/logger');

// Meta rejects empty params and params with newlines/tabs or long space runs.
const param = (v) => String(v ?? '').replace(/\s+/g, ' ').trim() || '-';

function bodyParams(tpl, values) {
  return values.map((v, i) => (tpl.paramNames
    ? { type: 'text', parameter_name: tpl.paramNames[i], text: param(v) }
    : { type: 'text', text: param(v) }));
}

// logValues: what wa_messages.body keeps (never the OTP or the link code).
async function send({ purpose, to, tpl, values, buttonText, refs = {}, logValues }) {
  const number = waNumber(to);
  const components = [{ type: 'body', parameters: bodyParams(tpl, values) }];
  if (buttonText) {
    components.push({ type: 'button', sub_type: 'url', index: '0', parameters: [{ type: 'text', text: buttonText }] });
  }
  const id = await repo.insertQueued({
    ...refs,
    waNumber: number,
    purpose,
    templateName: tpl.name,
    body: logValues ? JSON.stringify(logValues.map(param)) : null,
  });
  if (id === null) {
    log.info(`[WA] ${purpose} already logged for appointment ${refs.appointmentId}, not sent again`);
    return { status: 'duplicate' };
  }
  try {
    const data = await callMeta({
      to: number,
      type: 'template',
      template: { name: tpl.name, language: { code: tpl.language }, components },
    });
    await repo.markAccepted(id, data.messages?.[0]?.id ?? null);
    log.info(`[WA] ${purpose} accepted (wa_messages ${id})`);
    return { status: 'accepted', id };
  } catch (err) {
    await repo.markFailed(id, err.code, err.message).catch((e) => log.error(`[WA] markFailed ${id}: ${e.message}`));
    log.error(`[WA] ${purpose} failed (wa_messages ${id}): ${err.code ?? '-'} ${err.message}`);
    throw err;
  }
}

/** OTP: no opt-in needed (the user just asked for it). Throws on failure.
 *  usedFor fills "This is your OTP code for {{2}}". */
async function sendOtp(to, code, usedFor = 'QLess login') {
  if (!enabled()) throw new WaError('WhatsApp Cloud API is disabled (WA_ENABLED)');
  return send({ purpose: 'otp', to, tpl: TEMPLATES.otp, values: [code, usedFor], buttonText: code });
}

// STOP gate + catch-all for the messages that must never break a flow.
async function sendUnlessOptedOut(purpose, to, args) {
  try {
    if (!enabled()) { log.info(`[WA] ${purpose} skipped: WA_ENABLED is off`); return { status: 'skipped', reason: 'disabled' }; }
    if (await repo.isOptedOut(waNumber(to))) {
      log.info(`[WA] ${purpose} skipped: patient replied STOP (appointment ${args.refs.appointmentId})`);
      return { status: 'skipped', reason: 'opted_out' };
    }
    return await send({ purpose, to, logValues: args.values, ...args });
  } catch (err) {
    return { status: 'failed', error: err.message };
  }
}

/** data: { prescriptionId, appointmentId, clinicId, patientName, doctorName, clinicName, dateText, linkCode } */
function sendPrescription(to, d) {
  // the template already says "Dr."
  const shown = [d.patientName, String(d.doctorName ?? '').replace(/^\s*dr\.?\s*/i, ''), d.clinicName, d.dateText];
  const link = `${String(process.env.PUBLIC_BASE_URL || '').replace(/\/+$/, '')}/p/${d.linkCode}`;
  return sendUnlessOptedOut('prescription', to, {
    tpl: TEMPLATES.prescription,
    values: [...shown, link],
    logValues: shown,
    refs: { prescriptionId: d.prescriptionId, appointmentId: d.appointmentId, clinicId: d.clinicId },
  });
}

/** data: { appointmentId, clinicId, patientName, clinicName, dateText, timeText } */
function sendReminder(to, d) {
  return sendUnlessOptedOut('reminder', to, {
    tpl: TEMPLATES.reminder,
    values: [d.patientName, d.clinicName, d.dateText, d.timeText],
    refs: { appointmentId: d.appointmentId, clinicId: d.clinicId },
  });
}

module.exports = { sendOtp, sendPrescription, sendReminder };
