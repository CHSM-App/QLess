// GET /p/:code — the prescription link from the WhatsApp button (public,
// rate-limited, 7-day expiry). /internal/whatsapp — admin stats and logs.
const express = require('express');
const rateLimit = require('express-rate-limit');
const repo = require('./repo');
const log = require('../middleware/logger');

const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
// DATE/DATETIME columns hold IST wall-clock and arrive as that instant in UTC.
const fmtDate = (d) => (d ? new Date(d).toLocaleDateString('en-IN', { day: '2-digit', month: 'short', year: 'numeric', timeZone: 'UTC' }) : '');

const page = (title, body) => `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex">
<title>${esc(title)}</title>
<style>
body{font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;color:#111;margin:0;padding:16px;background:#fff}
main{max-width:760px;margin:0 auto}h1{font-size:20px;margin:0}h2{font-size:15px;margin:20px 0 6px}
.muted{color:#555;font-size:13px}table{width:100%;border-collapse:collapse;font-size:14px}
th,td{border:1px solid #bbb;padding:6px;text-align:left;vertical-align:top}th{background:#eee}
hr{border:0;border-top:1px solid #333;margin:12px 0}button{margin-top:20px;padding:10px 16px;font-size:15px}
@media print{button{display:none}body{padding:0}}
</style></head><body><main>${body}</main></body></html>`;

const EXPIRED = page('Link expired', '<p>This link has expired. Please contact your clinic.</p>');

function rxPage(rows) {
  const rx = rows[0];
  const meds = rows.filter((r) => r.medicine_name).map((r, i) => `<tr><td>${i + 1}</td>
    <td>${esc(r.medicine_name)}${r.Medi_Type_Name ? ` <span class="muted">(${esc(r.Medi_Type_Name)})</span>` : ''}</td>
    <td>${esc(r.frequency)}</td><td>${esc(r.timing)}</td><td>${esc(r.duration)}</td></tr>`).join('');
  const section = (title, text) => (text ? `<h2>${title}</h2><div>${esc(text).replace(/\n/g, '<br>')}</div>` : '');
  const followUp = rx.follow_up_date ? `${fmtDate(rx.follow_up_date)}${rx.follow_up_time ? ` at ${esc(rx.follow_up_time)}` : ''}` : '';
  return page(`Prescription – ${rx.patient_name || ''}`, `
    <h1>Dr. ${esc(rx.doctor_name)}</h1>
    <div class="muted">${esc([rx.qualification, rx.specialization].filter(Boolean).join(' · '))}</div>
    <div class="muted">${esc([rx.clinic_name, rx.clinic_address, rx.clinic_contact].filter(Boolean).join(' · '))}</div>
    <hr>
    <div><b>Patient:</b> ${esc(rx.patient_name)} &nbsp; <b>Date:</b> ${esc(fmtDate(rx.prescription_date))}</div>
    ${section('Symptoms', rx.symptoms)}${section('Diagnosis', rx.diagnosis)}
    ${meds ? `<h2>Medicines</h2><table><tr><th>#</th><th>Medicine</th><th>Dose</th><th>When</th><th>Duration</th></tr>${meds}</table>` : ''}
    ${section('Investigations', rx.investigation)}${section('Advice', rx.advice)}
    ${followUp ? `<h2>Follow-up</h2><div>${followUp}</div>` : ''}
    <button id="print" type="button">Save as PDF / Print</button>
    <script src="/static/rx-print.js"></script>`);
}

const linkRouter = express.Router();
linkRouter.use(rateLimit({
  windowMs: 15 * 60 * 1000, max: 30, standardHeaders: 'draft-7', legacyHeaders: false,
  handler: (req, res) => res.status(429).type('text/plain').send('Too many requests. Please try again later.'),
}));
linkRouter.get('/:code', async (req, res) => {
  res.set({ 'Cache-Control': 'no-store', 'X-Robots-Tag': 'noindex' });
  try {
    const code = req.params.code;
    const prescriptionId = /^[A-Za-z0-9_-]{22,64}$/.test(code) ? await repo.openLink(code) : null;
    const rows = prescriptionId ? await repo.prescriptionRows(prescriptionId) : [];
    if (!rows.length) return res.status(410).send(EXPIRED);
    res.send(rxPage(rows));
  } catch (err) {
    log.error('[WA] /p link failed: ' + err.message);
    res.status(500).send(page('Error', '<p>Something went wrong. Please try again later.</p>'));
  }
});

// ── /internal/whatsapp (admin token; see server.js)
const DAY = /^\d{4}-\d{2}-\d{2}$/;
const isoDay = (d) => d.toISOString().slice(0, 10);
function range(q) {
  const to = DAY.test(q.to) ? q.to : isoDay(new Date());
  const from = DAY.test(q.from) ? q.from : isoDay(new Date(Date.now() - 30 * 86400000));
  return { from, to };
}

const internalRouter = express.Router();
internalRouter.get('/stats', async (req, res) => {
  try {
    const { from, to } = range(req.query);
    const { purposes, errors, links } = await repo.stats(from, to);
    const byPurpose = {};
    for (const p of purposes) {
      const done = p.delivered + p.failed;
      byPurpose[p.purpose] = { ...p, purpose: undefined, delivery_rate: done ? +(p.delivered / done).toFixed(4) : null };
    }
    res.json({ from, to, by_purpose: byPurpose, top_errors: errors, prescription_links: links });
  } catch (err) {
    log.error('[WA] stats failed: ' + err.message);
    res.status(500).json({ error: 'Server error' });
  }
});
internalRouter.get('/messages', async (req, res) => {
  try {
    const appointmentId = parseInt(req.query.appointmentId, 10);
    if (appointmentId > 0) return res.json(await repo.messages({ appointmentId }));
    res.json(await repo.messages(range(req.query)));
  } catch (err) {
    log.error('[WA] messages failed: ' + err.message);
    res.status(500).json({ error: 'Server error' });
  }
});

module.exports = { linkRouter, internalRouter };
