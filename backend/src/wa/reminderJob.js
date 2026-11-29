// The evening before: one WhatsApp reminder per booked appointment tomorrow.
// Runs every 10 minutes from 18:00 to 22:50 IST, not once at 18:00, so a
// server restart over 18:00 or a booking for tomorrow made later that evening
// is still covered. "Never twice" is enforced by the filtered unique index
// UX_wa_messages_reminder (migration 017), even across processes.
const cron = require('node-cron');
const { enabled } = require('./config');
const { sendReminder } = require('./send');
const { waNumber } = require('./client');
const repo = require('./repo');
const log = require('../middleware/logger');

let running = false;

async function runReminders() {
  if (!enabled() || running) return;
  running = true;
  const counts = { accepted: 0, skipped: 0, failed: 0, duplicate: 0, no_mobile: 0 };
  try {
    const rows = await repo.dueReminders();
    for (const row of rows) {
      const mobile = waNumber(row.mobile);
      if (!/^91[6-9]\d{9}$/.test(mobile)) { counts.no_mobile++; continue; }
      const { status } = await sendReminder(mobile, {
        appointmentId: row.appointment_id,
        clinicId: row.clinic_id,
        patientName: row.patient_name,
        clinicName: row.clinic_name,
        dateText: row.date_text,
        timeText: row.time_text,
      });
      counts[status] = (counts[status] || 0) + 1;
    }
    if (rows.length) log.info('[WA] reminders: ' + JSON.stringify(counts));
  } catch (err) {
    log.error('[WA] reminder job failed: ' + err.message);
  } finally {
    running = false;
  }
}

// TESTING: once at 23:37 IST. Restore '*/10 18-22 * * *' after the test.
cron.schedule('40 23 * * *', runReminders, { timezone: 'Asia/Kolkata' });

module.exports = { runReminders };
