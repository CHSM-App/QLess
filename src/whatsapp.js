// WhatsApp template messages to patients (prescription, follow-up) through
// SMSala, the same provider and token as the login OTP (routes/auth/otp.js).
// Meta only delivers pre-approved templates, so each kind has its own template
// id in .env; the params fill that template's {{1}}, {{2}}, … in order.
//
//   WHATSAPP_TEMPLATE_URL           SMSala's template-message endpoint
//   WHATSAPP_RX_TEMPLATE_ID         prescription template
//   WHATSAPP_FOLLOWUP_TEMPLATE_ID   follow-up template
const axios = require('axios');
const log = require('./middleware/logger');

/** 10-digit Indian mobile from whatever was stored ("+91 98…", "098…"), or null. */
function indianMobile(raw) {
  const digits = String(raw ?? '').replace(/\D/g, '').replace(/^0+/, '');
  const ten = digits.length === 12 && digits.startsWith('91') ? digits.slice(2) : digits;
  return /^[6-9]\d{9}$/.test(ten) ? ten : null;
}

/** Throws when the provider is not set up or refuses; resolves when sent. */
async function sendWhatsAppTemplate(mobile10, templateId, params) {
  const url = process.env.WHATSAPP_TEMPLATE_URL;
  if (!url || !templateId || !process.env.WHATSAPP_API_TOKEN) {
    throw new Error('WhatsApp messaging is not configured');
  }
  // ponytail: field names follow the SendOtp call; match them to SMSala's
  // template-message docs once the templates are approved.
  const { data } = await axios.post(url, {
    PhoneNumber: `91${mobile10}`,
    ApiToken: process.env.WHATSAPP_API_TOKEN,
    TemplateId: Number(templateId),
    Parameters: params.map((p) => String(p ?? '-').replace(/\s+/g, ' ').trim() || '-'),
  });
  if (!data || data.IsSuccess !== true) {
    log.error('whatsapp: provider refused: ' + JSON.stringify(data).slice(0, 500));
    throw new Error('WhatsApp provider refused the message');
  }
}

/**
 * Login / account-deletion OTP. Meta Cloud API first when WA_ENABLED=true
 * (src/wa), SMSala as the fallback while WHATSAPP_API_TOKEN is set. Throws
 * when no channel is configured or every channel failed.
 */
async function deliverOtp(mobile10, code, usedFor) {
  if (require('./wa/config').enabled()) {
    try {
      await require('./wa/send').sendOtp(mobile10, code, usedFor);
      return;
    } catch (err) {
      if (!process.env.WHATSAPP_API_TOKEN) throw err;
      log.warn('[WA] OTP via Cloud API failed, falling back to SMSala');
    }
  }
  if (!process.env.WHATSAPP_API_TOKEN) throw new Error('WhatsApp API token not configured');
  const { data } = await axios.post('https://api2.smsala.com/whatsapp/SendOtp', {
    PhoneNumber: `91${mobile10}`,
    OtpCode: code,
    ApiToken: process.env.WHATSAPP_API_TOKEN,
    TemplateId: 463,
  }, { timeout: 15000 }); // fail fast: the app gives up after 30s and the OTP rate limit is 3 per 15 min
  if (!data || data.IsSuccess !== true) {
    log.error('send-otp: WhatsApp provider refused: ' + JSON.stringify(data).slice(0, 500));
    throw new Error('Failed to send OTP via WhatsApp');
  }
}

module.exports = { sendWhatsAppTemplate, indianMobile, deliverOtp };
