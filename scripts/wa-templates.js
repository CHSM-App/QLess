// STEP 0 / readiness check for WhatsApp Cloud API: prints each template as
// Meta stores it (status, language, parameter_format, components) so
// src/wa/config.js can be checked against it, plus the sending number's status
// and whether this app receives the WABA's webhooks.
//   node scripts/wa-templates.js
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { TEMPLATES } = require('../src/wa/config');

(async () => {
  const { WA_API_VERSION, WA_WABA_ID, WA_TOKEN, WA_PHONE_NUMBER_ID } = process.env;
  if (!WA_API_VERSION || !WA_WABA_ID || !WA_TOKEN) {
    console.error('Set WA_API_VERSION, WA_WABA_ID and WA_TOKEN in backend/.env first.');
    process.exit(1);
  }
  const get = async (title, path) => {
    const res = await fetch(`https://graph.facebook.com/${WA_API_VERSION}/${path}`, { headers: { Authorization: `Bearer ${WA_TOKEN}` } });
    console.log(`\n=== ${title} (HTTP ${res.status}) ===`);
    console.log(JSON.stringify(await res.json(), null, 2));
  };
  for (const { name } of Object.values(TEMPLATES)) {
    await get(`template ${name}`, `${WA_WABA_ID}/message_templates`
      + `?fields=name,language,status,category,parameter_format,components&name=${encodeURIComponent(name)}`);
  }
  await get('sending number', `${WA_PHONE_NUMBER_ID}?fields=display_phone_number,verified_name,status,`
    + 'code_verification_status,name_status,quality_rating,messaging_limit_tier,platform_type,account_mode');
  await get('apps subscribed to webhooks', `${WA_WABA_ID}/subscribed_apps`);
})().catch((err) => { console.error(err.message); process.exit(1); });
