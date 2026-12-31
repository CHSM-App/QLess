// GET /doctor/patientAccount?to=YYYY-MM-DD — every visit of this doctor up to `to`
// (newest first) with its fee and the patient's name. A completed visit with no fee
// recorded still comes back (amount 0, status null) so that patient is listed too. The app groups it per patient
// and splits opening (before the period) from the period itself.
const express = require('express');
const sql = require('mssql');
const db = require('../../db');
const log = require('../../middleware/logger');
const ownStaff = require('../../middleware/ownStaff');

const router = express.Router();
ownStaff(router);

const DAY = /^\d{4}-\d{2}-\d{2}$/;

router.get('/', async (req, res) => {
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const to = typeof req.query.to === 'string' && DAY.test(req.query.to) ? req.query.to : null;
    const r = await db.request()
      .input('doctor_id', sql.Int, doctorId)
      .input('to', sql.VarChar(10), to)
      .input('clinic_id', sql.NVarChar(50), req.query.clinic_id ? String(req.query.clinic_id) : null)
      .query(`SELECT TOP 5000 p.payment_id, a.patient_id, a.appointment_id, ISNULL(a.user_type, 1) AS user_type,
                     CASE WHEN a.user_type = 2 THEN fm.name ELSE pt.name END AS patient_name, pt.mobile_no AS mobile,
                     CONVERT(char(10), a.appointment_date, 23) AS date,
                     CONVERT(varchar(5), a.start_time, 108) AS time, a.queue_number, a.booking_type, a.status AS visit_status, a.symptoms,
                     CONVERT(char(16), p.paid_at, 120) AS paid_at,
                     ISNULL(p.amount, 0) AS amount, p.mode, p.status
              FROM dbo.appointments a
              LEFT JOIN dbo.appointment_payments p ON p.appointment_id = a.appointment_id
              LEFT JOIN dbo.Patients pt ON ISNULL(a.user_type, 1) <> 2 AND pt.patient_id = a.patient_id
              LEFT JOIN dbo.family_members fm ON a.user_type = 2 AND fm.member_id = a.patient_id
              WHERE a.doctor_id = @doctor_id
                AND (p.payment_id IS NOT NULL OR a.status = 'completed')
                -- shortcut: old visits with no clinic on them show under every clinic
                AND (@clinic_id IS NULL OR a.clinic_id = @clinic_id OR a.clinic_id IS NULL)
                AND (@to IS NULL OR a.appointment_date <= TRY_CONVERT(date, @to))
              ORDER BY a.appointment_date DESC, a.appointment_id DESC, p.payment_id DESC`);
    return res.json({ success: true, payments: r.recordset });
  } catch (err) {
    log.error('patientAccount load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load patient accounts' });
  }
});

// GET /doctor/patientAccount/medicines?patient_id=&user_type=&clinic_id= — the medicines
// this doctor gave one patient, per visit (appointment), newest first.
router.get('/medicines', async (req, res) => {
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const patientId = parseInt(req.query.patient_id, 10);
    if (!Number.isInteger(patientId)) return res.status(400).json({ success: false, message: 'patient_id is required' });
    const r = await db.request()
      .input('doctor_id', sql.Int, doctorId)
      .input('patient_id', sql.Int, patientId)
      .input('user_type', sql.Int, req.query.user_type === '2' ? 2 : 1)
      .input('clinic_id', sql.NVarChar(50), req.query.clinic_id ? String(req.query.clinic_id) : null)
      .query(`SELECT TOP 2000 pr.appointment_id, pr.prescription_id, CONVERT(char(10), pr.prescription_date, 23) AS date,
                     pr.diagnosis, pr.advice, pr.clinical_notes, CONVERT(char(10), pr.follow_up_date, 23) AS follow_up,
                     mm.medicine_name, pm.qty_given, pm.frequency, pm.duration
              FROM dbo.patient_records pr
              JOIN dbo.PrescriptionMedicine pm ON pm.prescription_id = pr.prescription_id
              JOIN dbo.Medicine_Master mm ON mm.medicine_id = pm.medicine_id
              WHERE pr.doctor_id = @doctor_id AND pr.patient_id = @patient_id
                AND ISNULL(pr.user_type, 1) = @user_type
                AND (@clinic_id IS NULL OR pr.clinic_id = @clinic_id OR pr.clinic_id IS NULL)
              ORDER BY pr.prescription_date DESC, pr.prescription_id DESC, pm.presc_med_id`);
    return res.json({ success: true, medicines: r.recordset });
  } catch (err) {
    log.error('patientAccount medicines failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load medicines' });
  }
});

module.exports = router;
