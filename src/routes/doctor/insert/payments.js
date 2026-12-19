// /doctor/insert — Optional payment record for a visit (amount, mode, status).
// Nothing is charged here: the doctor / receptionist notes what the patient paid.

const express = require('express');
const db = require('../../../db');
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
                     p.amount, p.status AS payment_status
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

module.exports = router;
