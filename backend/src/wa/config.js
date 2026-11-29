// WhatsApp Cloud API (Meta) settings. Env is read on every call so a changed
// .env (or a test) takes effect without re-requiring modules.
//
// TEMPLATES is the one place for template names, language codes and parameter
// format. Check it against `node scripts/wa-templates.js` (STEP 0) whenever a
// template is edited in WhatsApp Manager.

// Checked against Meta on 2026-11-29 (all APPROVED).
const TEMPLATES = {
  // POSITIONAL body: {{1}} code, {{2}} what it is for. Copy-code URL button takes the code.
  otp: { name: 'qless_otp', language: 'en_US' },
  // NAMED body; the link (PUBLIC_BASE_URL/p/<code>) is the {{link}} text param.
  // qless_prescription has no URL button, so it cannot carry the link.
  prescription: {
    name: 'qless_prescription_link',
    language: 'en',
    paramNames: ['name', 'drname', 'clinicname', 'date', 'link'],
  },
  // From Meta's library: patient name, clinic name, date, time. Static URL
  // button, so no button component is sent. paramNames null = POSITIONAL.
  reminder: {
    name: 'qless_appointment_reminder',
    language: 'en_US',
    paramNames: null,
  },
};

const env = () => ({
  apiVersion: process.env.WA_API_VERSION || 'v21.0',
  wabaId: process.env.WA_WABA_ID,
  phoneNumberId: process.env.WA_PHONE_NUMBER_ID,
  token: process.env.WA_TOKEN,
  appSecret: process.env.WA_APP_SECRET,
  verifyToken: process.env.WA_VERIFY_TOKEN,
});

const enabled = () => process.env.WA_ENABLED === 'true';

module.exports = { TEMPLATES, env, enabled };
