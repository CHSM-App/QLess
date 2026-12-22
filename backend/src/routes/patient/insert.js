var express = require('express');
var router = express.Router();
require('../../middleware/ownPatient')(router); // a patient token may only touch its own records
var db = require('../../db');
const sql = require("mssql");
const multer = require("multer");
const log = require('../../middleware/logger');
const { saveFamilyMember } = require('../../familyMembers');
const path = require("path");
const fs = require("fs-extra");
const doctorLeaveSql = require('../../queries/doctorLeave');
const appointmentsSql = require('../../queries/appointments');
const { notifyTokensInBackground } = require('../doctor/insert/shared');

function emitQueueUpdate(req, event, doctor_id, extra = {}) {
  const io = req.app.get('io');
  if (io && doctor_id) io.to('clinic_' + doctor_id).emit('queue_update', { event, doctor_id, ...extra });
}


router.post('/insertFamilyMember', async (req, res) => {
  try {
    const {
      member_id,
      family_id,
      name,
      Gender_id,
      relation_id,
      DOB,
      mobile_no
    } = req.body;

    const clean = (v) => (v === "" ? null : v);

    if (!family_id) {
      return res.status(400).json({ success: false, message: "family_id is required" });
    }
    if (String(name || '').length > 100) {
      return res.status(400).json({ success: false, message: "Name can be at most 100 characters." });
    }

    const operation = member_id && member_id > 0 ? "Update" : "Insert";

    const result = await saveFamilyMember(operation, {
      member_id: member_id || null,
      family_id,
      name: clean(name),
      Gender_id: Gender_id || null,
      relation_id: relation_id || null,
      DOB: DOB || null,
      mobile_no: clean(mobile_no),
    });

    // ✅ Handle SQL error
    if (result.recordset?.[0]?.ErrorMessage) {
      return res.status(500).json({
        success: false,
        error: result.recordset[0].ErrorMessage
      });
    }
    if (operation === "Update" && result.recordset?.[0]?.updated === 0) {
      return res.status(404).json({ success: false, message: "Family member not found" });
    }

    return res.status(200).json({
      success: true,
      member_id: result.recordset?.[0]?.member_id,
      message:
        operation === "Update"
          ? "Family member updated successfully"
          : "Family member added successfully"
    });

  } catch (error) {
    log.error('Error in /addFamilyMember: ' + error.message);

    res.status(500).json({
      success: false,
      message: error.message
    });
  }
});



// Fire-and-forget; family members (user_type 2) notify the head's device.
async function notifyLateBooker(doctor_id, patient_id, user_type) {
  try {
    const r = await db.request()
      .input('patient_id', patient_id)
      .input('user_type', user_type)
      .input('doctor_id', doctor_id)
      .query(`
        SELECT TOP 1 CASE WHEN @user_type = 2 THEN p2.token ELSE p.token END AS token,
               (SELECT TOP 1 name FROM doctors WHERE doctor_id = @doctor_id) AS doctor_name
        FROM (SELECT 1 AS x) d
        LEFT JOIN patients p ON p.patient_id = @patient_id
        LEFT JOIN family_members fm ON @user_type = 2 AND fm.member_id = @patient_id
        LEFT JOIN patients p2 ON p2.patient_id = fm.family_id`);
    const { token, doctor_name } = r.recordset?.[0] || {};
    if (!token || !String(token).trim()) return;
    await notifyTokensInBackground([token], 'Queue already started',
      `Dr. ${doctor_name || 'your doctor'} has already started the queue. Please reach the clinic soon.`,
      doctor_id, 'bookLate');
  } catch (e) { log.error('[bookLate] ' + e.message); }
}

router.post('/appointment/book', async (req, res) => {
  const { doctor_id, patient_id, appointment_date, start_time, user_type, slot_id, symptoms, clinic_id } = req.body;

  try {
    // Hard-guard: reject booking if the doctor is on leave that date
    // (defense in depth — patient UI also greys these dates out).
    const blockRes = await db.request()
      .input('operation', 'IS_BLOCKED')
      .input('doctor_id', doctor_id)
      .input('from_date', appointment_date)
      .input('clinic_id', clinic_id || null) // leave is per clinic
      .run(doctorLeaveSql);

    if (blockRes.recordset?.[0]?.blocked === 1) {
      return res.json({
        success: false,
        message: 'Doctor is on leave on this date. Please pick another date.',
      });
    }

    // Hard-guard: reject booking if the doctor has manually closed today's
    // queue (queueStop → doctor_queue.queue_status = 3). The patient's booking
    // screen only checks the scheduled time window, so closing early (e.g. a
    // 9-12 session stopped at 11:30) wouldn't otherwise block new bookings.
    const queueRes = await db.request()
      .input('doctor_id', doctor_id)
      .input('appointment_date', appointment_date)
      .input('slot_id', slot_id)
      .query(`
        SELECT TOP 1 queue_status, booking_closed FROM doctor_queue
        WHERE doctor_id = @doctor_id AND queue_date = @appointment_date
          AND (@slot_id IS NULL OR slot_id = @slot_id)
        ORDER BY queue_id DESC
      `);

    const queueRow = queueRes.recordset?.[0];
    if (queueRow?.queue_status === 3) {
      return res.json({
        success: false,
        message: 'Doctor has closed the queue for today. Please try again later or pick another date.',
      });
    }
    if (queueRow?.booking_closed === true) {
      return res.json({
        success: false,
        message: 'Doctor has stopped accepting new bookings for today. Please try again later or pick another date.',
      });
    }

    const result = await db.request()
      .input('operation', 'BOOK')
      .input('user_type', user_type)
      .input('doctor_id', doctor_id)
      .input('patient_id', patient_id)
      .input('appointment_date', appointment_date)
      .input('start_time', start_time)
      .input('slot_id', slot_id)
      .input('symptoms', symptoms)
      .input('clinic_id', clinic_id || null)
      .run(appointmentsSql);

    const booked = result.recordset[0].success === 1;
    if (booked) emitQueueUpdate(req, 'booked', doctor_id);
    res.json({ success: booked, message: result.recordset[0].message });

    // Queue already running: "Doctor Arrived" went out at start, so tell this late booker.
    if (booked && queueRow?.queue_status === 1) notifyLateBooker(doctor_id, patient_id, user_type);

  } catch (error) {
    log.error('appointment/book error: ' + error.message);
    res.json({ success: false, message: 'Booking failed' });
  }
});

// Both cancel routes: success only when the SQL cancelled it (a second
// cancel, or one on a completed visit, answers success 0), then refresh the
// doctor's queue screen.
async function cancelAppointment(req, res, appointment_id) {
  try {
    const dr = await db.request()
      .input('appointment_id', appointment_id)
      .query('SELECT TOP 1 doctor_id FROM appointments WHERE appointment_id = @appointment_id');
    const doctor_id = dr.recordset?.[0]?.doctor_id ?? null;

    const result = await db.request()
      .input('operation', 'CANCEL_APPOINTMENT')
      .input('appointment_id', appointment_id)
      .run(appointmentsSql);

    const row = result.recordset?.[0] || {};
    const success = row.success === 1;
    if (success) emitQueueUpdate(req, 'patient_cancelled', doctor_id);
    return res.json({
      success,
      message: row.message || (success ? 'Appointment cancelled successfully' : 'Cancel failed'),
    });
  } catch (error) {
    log.error('cancel appointment error: ' + error.message);
    return res.status(500).json({ success: false, message: 'Error while cancelling appointment' });
  }
}

router.post('/appointment/cancel', (req, res) => cancelAppointment(req, res, req.body.appointment_id));

router.post('/appointment/queueStatus', async (req, res) => {
  const { doctor_id, appointment_date } = req.body;

  try {
    const result = await db.request()
      .input('operation', 'QUEUE_STATUS')
      .input('doctor_id', doctor_id)
      .input('appointment_date', appointment_date)
      .run(appointmentsSql);

    res.json({
      success: true,
      message: 'Queue status fetched',
      data: result.recordset
    });

  } catch (error) {
    log.error('appointment/queueStatus error: ' + error.message);
    res.json({ success: false, message: 'Error fetching queue' });
  }
});




router.post('/favoriteDoctor/add', async (req, res) => {
  const { patient_id, doctor_id, clinic_id } = req.body;

  if (!patient_id || !doctor_id) {
    return res.status(400).json({ success: false, message: 'patient_id and doctor_id are required' });
  }

  try {
    // Check-then-insert. The clinic compare is NULL-safe: "= NULL" never
    // matched, so a second add without clinic_id hit the UQ_fav key → 500.
    const result = await db.request()
      .input('patient_id', sql.Int, patient_id)
      .input('doctor_id', sql.Int, doctor_id)
      .input('clinic_id', sql.NVarChar(50), clinic_id || null)
      .query(`
        IF NOT EXISTS (
          SELECT 1 FROM favorite_doctors
          WHERE patient_id = @patient_id AND doctor_id = @doctor_id
            AND (clinic_id = @clinic_id OR (clinic_id IS NULL AND @clinic_id IS NULL))
        )
        BEGIN
          INSERT INTO favorite_doctors (patient_id, doctor_id, clinic_id, is_favorite, created_at)
          VALUES (@patient_id, @doctor_id, @clinic_id, 1, GETDATE());
          SELECT 1 AS success, SCOPE_IDENTITY() AS favorite_id, 'Added successfully' AS message;
        END
        ELSE
          SELECT 0 AS success, 'Already added to favorites' AS message;
      `);

    const row = result.recordset?.[0] || {};
    // Already a favorite is still a success for the app, but says so.
    if (row.success === 0) {
      return res.status(200).json({ success: true, already: true, message: 'Doctor is already in your favorites' });
    }
    res.status(200).json({
      success: true,
      message: 'Doctor added to favorites',
      favorite_id: row.favorite_id
    });

  } catch (error) {
    log.error('Error in /favoriteDoctor/add: ' + error.message);
    res.status(500).json({ success: false, message: error.message });
  }
});




// ADD review
router.post('/review/add', async (req, res) => {
  const { appointment_id, doctor_id, patient_id, rating, comment, reviewed_by_user_id, clinic_id } = req.body;

  if (!appointment_id || !doctor_id || !patient_id || !rating || !reviewed_by_user_id) {
    return res.status(400).json({
      success: false,
      message: 'appointment_id, doctor_id, patient_id, rating, reviewed_by_user_id required'
    });
  }

  if (String(comment || '').length > 500) {
    return res.status(400).json({ success: false, message: 'Comment can be at most 500 characters.' });
  }

  try {
    // Only a completed appointment of this doctor+patient, one review per
    // appointment. DECIMAL(2,1) keeps half stars (3.5). The review and the
    // appointment's is_reviewed flag are written together or not at all.
    const result = await db.request()
      .input('appointment_id', sql.Int, appointment_id)
      .input('doctor_id', sql.Int, doctor_id)
      .input('patient_id', sql.Int, patient_id)
      .input('rating', sql.Decimal(2, 1), rating)
      .input('comment', sql.NVarChar(500), String(comment || ''))
      .input('reviewed_by_user_id', sql.Int, reviewed_by_user_id)
      .input('clinic_id', sql.NVarChar(50), clinic_id || null)
      .query(`
        SET XACT_ABORT ON;
        IF NOT EXISTS (
          SELECT 1 FROM appointments
          WHERE appointment_id = @appointment_id AND doctor_id = @doctor_id
            AND patient_id = @patient_id AND status = 'completed'
        )
          SELECT 0 AS success, 'Appointment not completed or invalid' AS message;
        ELSE IF EXISTS (SELECT 1 FROM reviews WHERE appointment_id = @appointment_id)
          SELECT 0 AS success, 'Review already submitted' AS message;
        ELSE
        BEGIN
          BEGIN TRANSACTION;
          INSERT INTO reviews (appointment_id, doctor_id, patient_id, rating, comment, created_at, reviewed_by_user_id, clinic_id)
          VALUES (@appointment_id, @doctor_id, @patient_id, @rating, @comment, GETDATE(), @reviewed_by_user_id, @clinic_id);
          DECLARE @review_id NUMERIC(38, 0) = SCOPE_IDENTITY();
          UPDATE appointments SET is_reviewed = 1 WHERE appointment_id = @appointment_id;
          COMMIT TRANSACTION;
          SELECT 1 AS success, @review_id AS review_id, 'Review added' AS message;
        END
      `);

    res.status(200).json({
      success: result.recordset?.[0]?.success ?? true,
      message: result.recordset?.[0]?.message || 'Review added',
      review_id: result.recordset?.[0]?.review_id
    });

  } catch (error) {
    log.error('Error in /review/add: ' + error.message);
    res.status(500).json({ success: false, message: error.message });
  }
});



router.post('/rescheduleAppointment', async (req, res) => {
  const {
    appointment_id,
    doctor_id,
    appointment_date,
    start_time,
    slot_id,
    symptoms
  } = req.body;

  try {
    const result = await db.request()
      .input('operation', 'RESCHEDULE_APPOINTMENT')
      .input('appointment_id', appointment_id)
      .input('doctor_id', doctor_id)
      .input('appointment_date', appointment_date)
      .input('start_time', start_time)
      .input('slot_id', slot_id)
      .input('symptoms', symptoms)

      .run(appointmentsSql);

    // The app trusts this flag: "Slot already booked" must not read as success.
    const row = result.recordset?.[0] || {};
    const success = row.success === 1;
    if (success) emitQueueUpdate(req, 'rescheduled', doctor_id);
    res.status(200).json({
      success,
      message: row.message || (success ? 'Appointment rescheduled successfully' : 'Reschedule failed')
    });

  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Error while rescheduling appointment',
      error: error.message
    });
  }
});

router.post('/cancelAppointment/:appointment_id', (req, res) => cancelAppointment(req, res, req.params.appointment_id));


// PATIENT MARKS THEMSELVES ARRIVED AT CLINIC AFTER BEING SKIPPED —
// doctor's queue screen highlights this patient so they get recalled first.
router.post('/appointment/markArrived', async (req, res) => {
  const { appointment_id, patient_id } = req.body;

  if (!appointment_id || !patient_id) {
    return res.status(400).json({
      success: false,
      message: 'appointment_id and patient_id are required'
    });
  }

  try {
    const result = await db.request()
      .input('appointment_id', appointment_id)
      .input('patient_id', patient_id)
      .query(`
        UPDATE appointments
        SET is_arrived = 1, arrived_at = GETDATE()
        OUTPUT INSERTED.doctor_id
        WHERE appointment_id = @appointment_id
          AND patient_id = @patient_id
          AND LOWER(status) = 'skipped'
      `);

    const doctorId = result.recordset?.[0]?.doctor_id;
    if (!doctorId) {
      return res.status(400).json({
        success: false,
        message: 'Appointment not found or not currently skipped'
      });
    }

    emitQueueUpdate(req, 'patient_arrived', doctorId, { appointment_id });

    res.status(200).json({
      success: true,
      message: 'Doctor has been notified that you are at the clinic'
    });

  } catch (error) {
    log.error('markArrived error: ' + error.message);
    res.status(500).json({
      success: false,
      message: 'Failed to notify the clinic',
      error: error.message
    });
  }
});

router.post('/queueEstimate', async (req, res) => {
  const {
    appointment_id,
    doctor_id,
    clinic_id
  } = req.body;

  try {
    const result = await db.request()
      .input('operation', 'QUEUE_ESTIMATE_SMART')
      .input('appointment_id', appointment_id)
      .input('doctor_id', doctor_id)
      .input('clinic_id', clinic_id || null)
      .run(appointmentsSql);

    res.status(200).json(result.recordset[0]);

  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Error while fetching queue estimate',
      error: error.message
    });
  }
});

router.post('/queuePreviewEstimate', async (req, res) => {
  const {
    doctor_id,
    slot_id,
    clinic_id
  } = req.body;

  try {
    const result = await db.request()
      .input('operation', 'QUEUE_PREVIEW_ESTIMATE')
      .input('doctor_id', doctor_id)
      .input('slot_id', slot_id)
      .input('clinic_id', clinic_id || null)
      .run(appointmentsSql);

    const preview = result.recordset[0] || {};

    // Reflect today's manual "stop new bookings" toggle so the patient sees it
    // live on the booking screen, not just as a rejection after tapping Book.
    try {
      const bcRes = await db.request()
        .input('doctor_id', doctor_id)
        .input('slot_id', slot_id)
        .query(`
          SELECT TOP 1 queue_status, booking_closed FROM doctor_queue
          WHERE doctor_id = @doctor_id AND queue_date = CAST(GETDATE() AS DATE)
            AND (@slot_id IS NULL OR slot_id = @slot_id)
          ORDER BY queue_id DESC
        `);
      const row = bcRes.recordset?.[0];
      preview.booking_closed = row ? (row.booking_closed === true || row.queue_status === 3) : false;
    } catch (e) {
      preview.booking_closed = false;
    }

    res.status(200).json(preview);

  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Error while fetching queue preview estimate',
      error: error.message
    });
  }
});


router.get('/getPatientAppointments/:family_id', async (req, res) => {
  const { family_id } = req.params;

  try {
    const request = db.request();

    request.input('operation', 'patient_Appointments');
    request.input('family_id', family_id);

    const result = await request.run(appointmentsSql);

    // IST day (toISOString is UTC: yesterday until 05:30 IST)
    const today = new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Kolkata' });

    const enrichedAppointments = [];

    for (const item of result.recordset) {
      let queueData = {
        my_queue_number: null,
        patients_ahead: null,
        estimated_arrival_time: null,
        queue_started: null,
        is_my_turn: null
      };

      const appointmentDate = new Date(item.appointment_date).toISOString().split('T')[0];

      if (appointmentDate === today) {
        try {
          const queueResult = await db.request()
            .input('operation', 'QUEUE_ESTIMATE_SMART')
            .input('appointment_id', item.appointment_id)
            .input('doctor_id', item.doctor_id)
            .run(appointmentsSql);

          if (queueResult.recordset.length > 0) {
            const q = queueResult.recordset[0];

            queueData = {
              my_queue_number: q.my_queue_number,
              patients_ahead: q.patients_ahead,
              estimated_arrival_time: q.estimated_arrival_time,
              queue_started: q.queue_started,
              is_my_turn: q.is_my_turn,
              total_queue: q.total_queue,
              current_serving: q.current_serving,
            };
          }
        } catch (err) {
          // ignore queue error per item
        }
      }

      enrichedAppointments.push({
        ...item,
        ...queueData
      });
    }

    res.status(200).json(
      enrichedAppointments
    );

  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Failed to fetch Appointment List',
      error: error.message
    });
  }
});


module.exports = router; 