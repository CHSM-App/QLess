// GET /doctor/appointmentLedger?clinic_id=&from=YYYY-MM-DD&to=YYYY-MM-DD — every
// appointment of this doctor at one clinic in the period, oldest first, with the
// patient's name and the medicines prescribed. The app counts them per status and per day.
const express = require('express');
const sql = require('mssql');
const db = require('../../db');
const log = require('../../middleware/logger');
const ownStaff = require('../../middleware/ownStaff');

const router = express.Router();
ownStaff(router);

const DAY = /^\d{4}-\d{2}-\d{2}$/;

router.get('/', async (req, res) => {
  const { clinic_id, from, to } = req.query;
  if (!clinic_id || !DAY.test(String(from)) || !DAY.test(String(to)) || from > to) {
    return res.status(400).json({ success: false, message: 'clinic_id, from and to (YYYY-MM-DD, from first) are required' });
  }
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const r = await db.request()
      .input('doctor_id', sql.Int, doctorId)
      .input('clinic_id', sql.NVarChar(50), String(clinic_id))
      .input('from', sql.VarChar(10), from)
      .input('to', sql.VarChar(10), to)
      .query(`SELECT TOP 5000 a.appointment_id, a.patient_id, ISNULL(a.user_type, 1) AS user_type, a.symptoms,
                     CONVERT(char(16), ap.paid_at, 120) AS paid_at, CONVERT(char(10), a.appointment_date, 23) AS date,
                     CONVERT(varchar(5), a.start_time, 108) AS time, CONVERT(varchar(5), a.end_time, 108) AS end_time, a.queue_number, a.booking_type, a.status,
                     CASE WHEN a.user_type = 2 THEN fm.name ELSE pt.name END AS patient_name,
                     ap.amount, ap.status AS payment_status, ap.mode AS payment_mode,
                     (SELECT STRING_AGG(CAST(mm.medicine_name + ISNULL(' ' + pm.frequency, '') AS nvarchar(max)), ', ')
                      FROM dbo.patient_records pr
                      JOIN dbo.PrescriptionMedicine pm ON pm.prescription_id = pr.prescription_id
                      JOIN dbo.Medicine_Master mm ON mm.medicine_id = pm.medicine_id
                      WHERE pr.appointment_id = a.appointment_id) AS medicines
              FROM dbo.appointments a
              LEFT JOIN dbo.Patients pt ON ISNULL(a.user_type, 1) <> 2 AND pt.patient_id = a.patient_id
              LEFT JOIN dbo.family_members fm ON a.user_type = 2 AND fm.member_id = a.patient_id
              LEFT JOIN dbo.appointment_payments ap ON ap.appointment_id = a.appointment_id
              WHERE a.doctor_id = @doctor_id
                -- shortcut: old appointments with no clinic show under every clinic
                AND (a.clinic_id = @clinic_id OR a.clinic_id IS NULL)
                AND a.appointment_date >= TRY_CONVERT(date, @from) AND a.appointment_date <= TRY_CONVERT(date, @to)
              ORDER BY a.appointment_date, a.start_time, a.queue_number, a.appointment_id`);
    return res.json({ success: true, appointments: r.recordset });
  } catch (err) {
    log.error('appointmentLedger load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load appointments' });
  }
});

module.exports = router;
