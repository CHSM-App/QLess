// /doctor/insert — Optional payment record for a visit (amount, mode, status).
// Nothing is charged here: the doctor / receptionist notes what the patient paid.

const crypto = require('crypto');
const express = require('express');
const db = require('../../../db');
const ai = require('../../../ai');
const credits = require('../../../aiCredits');
const log = require('../../../middleware/logger');
const ownStaff = require('../../../middleware/ownStaff');

const MODES = ['cash', 'upi', 'card', 'other'];
const STATUSES = ['paid', 'pending'];

const router = express.Router();
ownStaff.params(router); // :appointment_id in the URL must be this doctor's

// Create or replace the payment of an appointment (the body appointment_id is
// already ownership-checked by the router-level ownStaff).
router.post('/appointmentPayment', async (req, res) => {
  const { appointment_id, amount, mode, status } = req.body;
  const amt = Number(amount);

  if (!Number(appointment_id)) return res.status(400).json({ success: false, message: 'appointment_id is required' });
  if (amount === '' || amount === null || amount === undefined || !Number.isFinite(amt) || amt < 0) {
    return res.status(400).json({ success: false, message: 'amount must be 0 or more' });
  }
  if (!MODES.includes(mode)) return res.status(400).json({ success: false, message: 'mode must be cash, upi, card or other' });
  if (!STATUSES.includes(status)) return res.status(400).json({ success: false, message: 'status must be paid or pending' });

  try {
    const a = await db.request()
      .input('appointment_id', Number(appointment_id))
      .query('SELECT patient_id, doctor_id FROM appointments WHERE appointment_id = @appointment_id');
    const appt = a.recordset[0];
    if (!appt) return res.status(404).json({ success: false, message: 'Appointment not found' });

    await db.request()
      .input('appointment_id', Number(appointment_id))
      .input('patient_id', appt.patient_id)
      .input('doctor_id', appt.doctor_id)
      .input('amount', amt)
      .input('mode', mode)
      .input('status', status)
      .query(`MERGE dbo.appointment_payments AS t
              USING (SELECT @appointment_id AS appointment_id) AS s ON t.appointment_id = s.appointment_id
              WHEN MATCHED THEN UPDATE SET amount = @amount, mode = @mode, status = @status,
                   paid_at = CASE WHEN @status = 'paid' THEN ISNULL(t.paid_at, GETDATE()) ELSE NULL END
              WHEN NOT MATCHED THEN INSERT (appointment_id, patient_id, doctor_id, amount, mode, status, paid_at)
                   VALUES (@appointment_id, @patient_id, @doctor_id, @amount, @mode, @status,
                           CASE WHEN @status = 'paid' THEN GETDATE() ELSE NULL END);`);
    return res.json({ success: true, message: 'Payment saved' });
  } catch (err) {
    log.error('appointmentPayment save failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save payment' });
  }
});

// A dentist's money received for ONE procedure of a visit that is already completed (the "+ Payment" on the
// finished prescription). Three things change together or not at all: the procedure's paid in the open plan, the
// "paid / today" figures on that visit's saved Treatment plan line, and the visit's payment (amount is added).
// Visits later than this one keep the text they were saved with.
const PLAN_ROW = /^(\d{2}|All) (.+) \((Planned|Ongoing|Done)\) (-?\d+(?:\.\d+)?)(?: paid (\d+(?:\.\d+)?))?(?: today (\d+(?:\.\d+)?))?( worked)?$/;
router.post('/planPayment', async (req, res) => {
  const { appointment_id, tooth, procedure, amount, mode } = req.body;
  const amt = Number(amount);
  if (!Number(appointment_id)) return res.status(400).json({ success: false, message: 'appointment_id is required' });
  if (typeof tooth !== 'string' || typeof procedure !== 'string' || !tooth || !procedure) {
    return res.status(400).json({ success: false, message: 'tooth and procedure are required' });
  }
  if (amount === '' || amount === null || amount === undefined || !Number.isFinite(amt) || amt <= 0) {
    return res.status(400).json({ success: false, message: 'amount must be more than 0' });
  }
  if (!MODES.includes(mode)) return res.status(400).json({ success: false, message: 'mode must be cash, upi, card or other' });

  try {
    const r = await db.request()
      .input('appointment_id', Number(appointment_id))
      .query(`SELECT TOP 1 r.prescription_id, r.clinical_notes, a.patient_id, a.doctor_id, ISNULL(a.user_type, 1) AS user_type
              FROM dbo.appointments a JOIN dbo.patient_records r ON r.appointment_id = a.appointment_id
              WHERE a.appointment_id = @appointment_id ORDER BY r.prescription_id DESC`);
    const rec = r.recordset[0];
    if (!rec) return res.status(404).json({ success: false, message: 'This visit has no prescription yet' });

    const lines = String(rec.clinical_notes || '').split('\n');
    const at = lines.findIndex((l) => l.startsWith('Treatment plan:'));
    if (at < 0) return res.status(404).json({ success: false, message: 'This visit has no treatment plan' });
    const rows = lines[at].slice('Treatment plan:'.length).split(';').map((x) => PLAN_ROW.exec(x.trim()));
    if (rows.some((m) => !m)) return res.status(409).json({ success: false, message: 'This visit\'s plan is in an older form: add the payment in the visit instead' });
    const row = rows.find((m) => m[1] === tooth && m[2] === procedure);
    if (!row) return res.status(404).json({ success: false, message: 'That procedure is not in this visit\'s plan' });

    const net = Number(row[4]), paid = Number(row[5] || 0), today = Number(row[6] || 0);
    if (paid + amt > net) return res.status(400).json({ success: false, message: `Paid cannot be more than ${net} for this procedure` });
    row[5] = String(paid + amt);
    row[6] = String(today + amt);
    lines[at] = 'Treatment plan: ' + rows.map((m) => `${m[1]} ${m[2]} (${m[3]}) ${m[4]}${m[5] === undefined ? '' : ` paid ${m[5]}`}${m[6] === undefined ? '' : ` today ${m[6]}`}${m[7] ? ' worked' : ''}`).join('; ');

    await db.request()
      .input('prescription_id', rec.prescription_id)
      .input('notes', lines.join('\n'))
      .input('appointment_id', Number(appointment_id))
      .input('patient_id', rec.patient_id)
      .input('doctor_id', rec.doctor_id)
      .input('user_type', rec.user_type)
      .input('tooth', tooth)
      .input('procedure', procedure)
      .input('amount', amt)
      .input('mode', mode)
      .query(`SET XACT_ABORT ON; BEGIN TRAN;
              UPDATE dbo.patient_records SET clinical_notes = @notes WHERE prescription_id = @prescription_id;
              -- the procedure in the patient's plan (the open one first, else the latest closed one)
              UPDATE dbo.treatment_plan_items SET paid = paid + @amount, updated_at = GETDATE()
              WHERE item_id = (SELECT TOP 1 item_id FROM dbo.treatment_plan_items
                               WHERE doctor_id = @doctor_id AND patient_id = @patient_id AND user_type = @user_type
                                 AND tooth = @tooth AND procedure_name = @procedure
                               ORDER BY closed ASC, item_id DESC);
              MERGE dbo.appointment_payments AS t
              USING (SELECT @appointment_id AS appointment_id) AS s ON t.appointment_id = s.appointment_id
              WHEN MATCHED THEN UPDATE SET amount = CASE WHEN t.status = 'paid' THEN t.amount ELSE 0 END + @amount,
                   mode = @mode, status = 'paid', paid_at = ISNULL(t.paid_at, GETDATE())
              WHEN NOT MATCHED THEN INSERT (appointment_id, patient_id, doctor_id, amount, mode, status, paid_at)
                   VALUES (@appointment_id, @patient_id, @doctor_id, @amount, @mode, 'paid', GETDATE());
              COMMIT;`);
    return res.json({ success: true, message: 'Payment saved' });
  } catch (err) {
    log.error('planPayment failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save payment' });
  }
});

// null when no payment was recorded for the visit.
router.get('/appointmentPayment/:appointment_id', async (req, res) => {
  try {
    const r = await db.request()
      .input('appointment_id', Number(req.params.appointment_id))
      .query('SELECT amount, mode, status, paid_at FROM dbo.appointment_payments WHERE appointment_id = @appointment_id');
    return res.json({ success: true, payment: r.recordset[0] || null });
  } catch (err) {
    log.error('appointmentPayment load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load payment' });
  }
});

// A patient's past visits with THIS doctor (newest first), each with its payment:
// feeds the dentist's "Visit history" table. The ownStaff param check above already
// requires the patient to have an appointment with this doctor.
router.get('/patientVisits/:patient_id', async (req, res) => {
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const r = await db.request()
      .input('patient_id', Number(req.params.patient_id))
      .input('doctor_id', doctorId)
      .input('user_type', Number(req.query.user_type) === 2 ? 2 : 1)
      .query(`SELECT r.prescription_id, r.appointment_id, r.prescription_date, r.clinical_notes, r.follow_up_date,
                     CONVERT(char(5), r.follow_up_time, 108) AS follow_up_time,
                     p.amount, p.status AS payment_status, r.symptoms, r.diagnosis,
                     (SELECT STRING_AGG(CAST(m.medicine_name AS NVARCHAR(MAX)), ', ')
                        FROM dbo.PrescriptionMedicine pm
                        JOIN dbo.Medicine_Master m ON m.medicine_id = pm.medicine_id
                       WHERE pm.prescription_id = r.prescription_id) AS medicines,
                     (SELECT STRING_AGG(CAST(CONCAT(m.medicine_id, '|', m.medicine_type_id, '|', m.medicine_name, '|', ISNULL(pm.frequency, ''), '|', ISNULL(pm.duration, ''), '|', ISNULL(pm.timing, '')) AS NVARCHAR(MAX)), ';')
                        FROM dbo.PrescriptionMedicine pm
                        JOIN dbo.Medicine_Master m ON m.medicine_id = pm.medicine_id
                       WHERE pm.prescription_id = r.prescription_id) AS med_lines
              FROM dbo.patient_records r
              LEFT JOIN dbo.appointment_payments p ON p.appointment_id = r.appointment_id
              WHERE r.patient_id = @patient_id AND r.doctor_id = @doctor_id
                AND ISNULL(r.user_type, 1) = @user_type
              ORDER BY r.prescription_date DESC, r.prescription_id DESC`);
    return res.json({ success: true, visits: r.recordset });
  } catch (err) {
    log.error('patientVisits load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load visits' });
  }
});

// AI summary of the patient's visits with THIS doctor (all, up to 100). No name or mobile
// is sent to the model. Costs AI tokens like the other AI features.
/** Alerts of all visits, one line per visit (newest first), and what the newest visit left pending. */
function summaryText(rows) {
  const alerts = new Map();
  for (const r of rows) for (const a of r.alerts) if (a.trim()) alerts.set(a.trim().toLowerCase(), a.trim());
  const day = (d) => new Date(d).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: '2-digit', timeZone: 'UTC' });
  return [
    alerts.size ? `⚠ ${[...alerts.values()].join(', ')}` : '',
    ...rows.map((r) => `- ${day(r.date)}: ${r.line}`),
    rows[0].pending ? `Pending: ${rows[0].pending}` : '',
  ].filter(Boolean).join('\n');
}

router.post('/patientSummary/:patient_id', async (req, res) => {
  if (!ai.enabled()) return res.status(503).json({ success: false, message: 'AI is not available right now.' });
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const scope = () => db.request()
      .input('patient_id', Number(req.params.patient_id))
      .input('doctor_id', doctorId)
      .input('user_type', Number(req.query.user_type) === 2 ? 2 : 1);
    const mine = `r.patient_id = @patient_id AND r.doctor_id = @doctor_id AND ISNULL(r.user_type, 1) = @user_type`;

    const r = await scope().query(`SELECT TOP 100 r.prescription_id AS id, CONVERT(char(10), r.prescription_date, 23) AS date,
                     r.symptoms, r.diagnosis, r.clinical_notes, r.investigation, r.advice,
                     CONVERT(char(10), r.follow_up_date, 23) AS follow_up,
                     (SELECT STRING_AGG(CAST(m.medicine_name AS NVARCHAR(MAX)), ', ')
                        FROM dbo.PrescriptionMedicine pm
                        JOIN dbo.Medicine_Master m ON m.medicine_id = pm.medicine_id
                       WHERE pm.prescription_id = r.prescription_id) AS medicines
              FROM dbo.patient_records r
              WHERE ${mine}
              ORDER BY r.prescription_date DESC, r.prescription_id DESC`);
    if (!r.recordset.length) return res.status(404).json({ success: false, message: 'No past visits to summarise.' });

    // Lab reports attached to a visit ride along with it (their AI summary, abnormal results only).
    // A new or removed report changes the visit's hash, so only that visit is re-read.
    const rep = await scope().query(`SELECT r.prescription_id AS id, r.summary FROM dbo.medical_reports r
                                     WHERE ${mine} AND r.prescription_id IS NOT NULL ORDER BY r.report_id`)
      .catch((e) => { log.error('patientSummary reports read failed: ' + e.message); return { recordset: [] }; });
    const reportText = new Map();
    for (const x of rep.recordset) {
      let s; try { s = JSON.parse(x.summary || '{}'); } catch { continue; }
      if (!s.report_type || s.report_type === 'Not a medical report') continue;
      const abn = (s.key_findings || []).filter((f) => f.flag && f.flag !== 'normal')
        .map((f) => `${f.test} ${f.value}${f.unit ? ' ' + f.unit : ''} (${f.flag})`).join(', ');
      const t = `${s.report_type}: ${s.overview || ''}${abn ? ' Abnormal: ' + abn : ''}`.trim();
      reportText.set(x.id, [reportText.get(x.id), t].filter(Boolean).join(' | '));
    }
    r.recordset.forEach((v) => { if (reportText.has(v.id)) v.reports = reportText.get(v.id); });

    // Money lines stay out; empty fields are dropped and long ones capped.
    const visits = r.recordset.map(({ id, ...v }) => {
      const sent = { id, ...Object.fromEntries(Object.entries(v)
        .map(([k, x]) => [k, String(x ?? '').replace(/^Total amount:.*$/gm, '').trim().slice(0, 600)])
        .filter(([, x]) => x)) };
      return { sent, hash: crypto.createHash('sha256').update(JSON.stringify(sent)).digest('hex') };
    });

    // A visit that was read before (and not edited since) costs no tokens again.
    const saved = await scope()
      .query(`SELECT l.prescription_id AS id, l.source_hash, l.line, l.alerts, l.pending
              FROM dbo.ai_visit_line l JOIN dbo.patient_records r ON r.prescription_id = l.prescription_id
              WHERE ${mine}`)
      .catch((e) => { log.error('ai_visit_line read failed: ' + e.message); return { recordset: [] }; });
    const lines = new Map(saved.recordset.map((l) => [l.id, l]));
    const unread = visits.filter((v) => lines.get(v.sent.id)?.source_hash !== v.hash);

    // Finished tokens still allow reading saved lines; AI switched off allows nothing.
    const no = await credits.denial(doctorId);
    if (no && !(no.code === 'AI_CREDITS_FINISHED' && !unread.length)) {
      return res.status(no.status).json({ success: false, code: no.code, message: no.error });
    }

    if (unread.length) {
      // The model gets less than the hash covers (no date: summaryText adds it; fields cut to 300),
      // so saved lines stay valid. Long notes were most of the input tokens.
      const out = await ai.summarizeVisits(unread.map(({ sent: { date, ...v } }) => Object.fromEntries(
        Object.entries(v).map(([k, x]) => [k, typeof x === 'string' ? x.slice(0, 300) : x]))));
      await credits.spend(doctorId, 'visit_summary', out.usage);
      for (const v of unread) {
        const o = out.lines.find((x) => x.id === v.sent.id);
        const row = { id: v.sent.id, line: o.line.trim().slice(0, 500), alerts: JSON.stringify(o.alerts).slice(0, 1000), pending: o.pending.trim().slice(0, 500) };
        lines.set(row.id, row);
        await db.request().input('id', row.id).input('h', v.hash).input('line', row.line).input('alerts', row.alerts).input('pending', row.pending)
          .query(`MERGE dbo.ai_visit_line WITH (HOLDLOCK) AS t
                  USING (SELECT @id AS id) AS s ON t.prescription_id = s.id
                  WHEN MATCHED THEN UPDATE SET source_hash = @h, line = @line, alerts = @alerts, pending = @pending, updated_at = GETDATE()
                  WHEN NOT MATCHED THEN INSERT (prescription_id, source_hash, line, alerts, pending) VALUES (@id, @h, @line, @alerts, @pending);`)
          .catch((e) => log.error('ai_visit_line write failed: ' + e.message));
      }
    }

    const summary = summaryText(visits.map((v) => {
      const l = lines.get(v.sent.id);
      let alerts = [];
      try { alerts = JSON.parse(l.alerts); } catch { /* cut off: no alerts for this visit */ }
      return { date: v.sent.date, line: l.line, alerts, pending: l.pending };
    }));
    // Shown in the app; null = no limit. A failed read must not lose the summary.
    const left = await credits.balance(doctorId).then((b) => (b.left == null ? null : Math.max(0, b.left)), () => null);
    return res.json({ success: true, summary, visits: visits.length, left });
  } catch (err) {
    log.error('patientSummary failed: ' + err.message);
    return res.status(err.status || 500).json({ success: false, message: err.status ? err.message : 'Could not make the summary.' });
  }
});

module.exports = router;
