// /doctor/insert — dentist case sheet: medical + dental history, copied forward to every visit.

const express = require('express');
const db = require('../../../db');
const log = require('../../../middleware/logger');
const ownStaff = require('../../../middleware/ownStaff');

const router = express.Router();
const userType = (v) => (Number(v) === 2 ? 2 : 1);
const MAX_JSON = 20000;

router.get('/dentalCase/:patient_id', async (req, res) => {
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const r = await db.request()
      .input('d', doctorId).input('p', Number(req.params.patient_id)).input('t', userType(req.query.user_type))
      .query('SELECT medical, dental, updated_at FROM dbo.dental_case_sheet WHERE doctor_id=@d AND patient_id=@p AND user_type=@t');
    const row = r.recordset[0];
    return res.json({
      success: true,
      medical: row && row.medical ? JSON.parse(row.medical) : null,
      dental: row && row.dental ? JSON.parse(row.dental) : null,
      updated_at: row ? row.updated_at : null,
    });
  } catch (err) {
    log.error('dentalCase load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load case sheet' });
  }
});

router.put('/dentalCase/:patient_id', async (req, res) => {
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const { medical, dental } = req.body || {};
    const isObj = (v) => v === null || v === undefined || (typeof v === 'object' && !Array.isArray(v));
    if (!isObj(medical) || !isObj(dental)) {
      return res.status(400).json({ success: false, message: 'medical and dental must be objects' });
    }
    const m = medical ? JSON.stringify(medical) : null;
    const d = dental ? JSON.stringify(dental) : null;
    if ((m || '').length > MAX_JSON || (d || '').length > MAX_JSON) {
      return res.status(400).json({ success: false, message: 'Case sheet is too large' });
    }
    await db.request()
      .input('d', doctorId).input('p', Number(req.params.patient_id)).input('t', userType(req.body.user_type))
      .input('m', m).input('n', d)
      .query(`MERGE dbo.dental_case_sheet AS s
              USING (SELECT @d AS doctor_id, @p AS patient_id, @t AS user_type) AS x
                 ON s.doctor_id = x.doctor_id AND s.patient_id = x.patient_id AND s.user_type = x.user_type
              WHEN MATCHED THEN UPDATE SET medical = @m, dental = @n, updated_at = SYSUTCDATETIME()
              WHEN NOT MATCHED THEN INSERT (doctor_id, patient_id, user_type, medical, dental) VALUES (@d, @p, @t, @m, @n);`);
    return res.json({ success: true });
  } catch (err) {
    log.error('dentalCase save failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save case sheet' });
  }
});

// Tooth findings: the app sends the whole list; it replaces the saved one in a single batch.
const TOOTH = /^(1[1-8]|2[1-8]|3[1-8]|4[1-8]|ALL)$/;

router.get('/dentalFindings/:patient_id', async (req, res) => {
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const r = await db.request()
      .input('d', doctorId).input('p', Number(req.params.patient_id)).input('t', userType(req.query.user_type))
      .query('SELECT tooth, condition, surfaces, note FROM dbo.dental_findings WHERE doctor_id=@d AND patient_id=@p AND user_type=@t ORDER BY tooth');
    return res.json({ success: true, findings: r.recordset });
  } catch (err) {
    log.error('dentalFindings load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load findings' });
  }
});

router.put('/dentalFindings/:patient_id', async (req, res) => {
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const list = req.body && req.body.findings;
    if (!Array.isArray(list) || list.length > 40) {
      return res.status(400).json({ success: false, message: 'findings must be a list of at most 40' });
    }
    const rows = [];
    for (const f of list) {
      const tooth = String(f && f.tooth);
      const condition = String((f && f.condition) || '').trim();
      if (!TOOTH.test(tooth) || !condition) return res.status(400).json({ success: false, message: 'Each finding needs a valid tooth and a condition' });
      rows.push({ tooth, condition: condition.slice(0, 200), surfaces: String((f && f.surfaces) || '').slice(0, 20), note: String((f && f.note) || '').slice(0, 500) });
    }
    if (new Set(rows.map((r) => r.tooth)).size !== rows.length) {
      return res.status(400).json({ success: false, message: 'One finding per tooth' });
    }
    await db.request()
      .input('d', doctorId).input('p', Number(req.params.patient_id)).input('t', userType(req.body.user_type))
      .input('j', JSON.stringify(rows))
      .query(`SET XACT_ABORT ON; BEGIN TRAN;
              DELETE dbo.dental_findings WHERE doctor_id=@d AND patient_id=@p AND user_type=@t;
              INSERT dbo.dental_findings (doctor_id, patient_id, user_type, tooth, condition, surfaces, note)
                SELECT @d, @p, @t, tooth, condition, NULLIF(surfaces,''), NULLIF(note,'')
                FROM OPENJSON(@j) WITH (tooth NVARCHAR(3), condition NVARCHAR(200), surfaces NVARCHAR(20), note NVARCHAR(500));
              COMMIT;`);
    return res.json({ success: true });
  } catch (err) {
    log.error('dentalFindings save failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save findings' });
  }
});

// Treatment plan: the running case's procedures. PUT replaces the open rows; "completed" then closes the case.
const STATUS = ['Planned', 'Ongoing', 'Done'];
const num = (v) => (v === undefined || v === null || v === '' ? 0 : Number(v));

router.get('/treatmentPlan/:patient_id', async (req, res) => {
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const r = await db.request()
      .input('d', doctorId).input('p', Number(req.params.patient_id)).input('t', userType(req.query.user_type))
      .query(`SELECT tooth, surfaces, procedure_name AS [procedure], visits_total, visits_done, fee, discount, paid, status, notes
              FROM dbo.treatment_plan_items WHERE doctor_id=@d AND patient_id=@p AND user_type=@t AND closed=0 ORDER BY sort_order, item_id`);
    return res.json({ success: true, items: r.recordset });
  } catch (err) {
    log.error('treatmentPlan load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load treatment plan' });
  }
});

router.put('/treatmentPlan/:patient_id', async (req, res) => {
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const list = req.body && req.body.items;
    if (!Array.isArray(list) || list.length > 60) {
      return res.status(400).json({ success: false, message: 'items must be a list of at most 60' });
    }
    const rows = [];
    for (const [i, it] of list.entries()) {
      const tooth = String((it && it.tooth) || '');
      const name = String((it && it.procedure) || '').trim();
      const fee = num(it && it.fee), discount = num(it && it.discount), paid = num(it && it.paid);
      const total = Math.trunc(num(it && it.visits_total) || 1), done = Math.trunc(num(it && it.visits_done));
      const status = it && it.status;
      const bad = !/^(1[1-8]|2[1-8]|3[1-8]|4[1-8]|All)$/.test(tooth) || !name || !STATUS.includes(status)
        || !(fee >= 0 && fee <= 10000000) || !(discount >= 0 && discount <= fee) || !(paid >= 0 && paid <= fee - discount)
        || !(total >= 1 && total <= 20) || !(done >= 0 && done <= total);
      if (bad) return res.status(400).json({ success: false, message: 'Procedure ' + (i + 1) + ' is not valid' });
      rows.push({ tooth, surfaces: String(it.surfaces || '').slice(0, 20), procedure_name: name.slice(0, 100), visits_total: total, visits_done: done, fee, discount, paid, status, notes: String(it.notes || '').slice(0, 300), sort_order: i });
    }
    await db.request()
      .input('d', doctorId).input('p', Number(req.params.patient_id)).input('t', userType(req.body.user_type))
      .input('c', req.body.completed === true ? 1 : 0).input('j', JSON.stringify(rows))
      .query(`SET XACT_ABORT ON; BEGIN TRAN;
              DELETE dbo.treatment_plan_items WHERE doctor_id=@d AND patient_id=@p AND user_type=@t AND closed=0;
              INSERT dbo.treatment_plan_items (doctor_id, patient_id, user_type, sort_order, tooth, surfaces, procedure_name, visits_total, visits_done, fee, discount, paid, status, notes, closed)
                SELECT @d, @p, @t, sort_order, tooth, NULLIF(surfaces,''), procedure_name, visits_total, visits_done, fee, discount, paid, status, NULLIF(notes,''), @c
                FROM OPENJSON(@j) WITH (sort_order INT, tooth NVARCHAR(3), surfaces NVARCHAR(20), procedure_name NVARCHAR(100),
                                        visits_total INT, visits_done INT, fee DECIMAL(10,2), discount DECIMAL(10,2), paid DECIMAL(10,2), status NVARCHAR(10), notes NVARCHAR(300));
              COMMIT;`);
    return res.json({ success: true });
  } catch (err) {
    log.error('treatmentPlan save failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save treatment plan' });
  }
});

module.exports = router;
