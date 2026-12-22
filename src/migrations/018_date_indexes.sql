-- =============================================================================
-- Migration 018: date_indexes
-- =============================================================================
-- Day-wide sweeps filter by date alone (reminder crons, WhatsApp dueReminders,
-- stale-session sweep); every existing appointments index starts with
-- doctor_id or queue_id, so each run scanned the table.
-- =============================================================================

CREATE NONCLUSTERED INDEX IX_appointments_date_status
    ON dbo.appointments (appointment_date, status)
    INCLUDE (doctor_id, patient_id, slot_id, clinic_id, start_time)
GO

CREATE NONCLUSTERED INDEX IX_doctor_queue_date
    ON dbo.doctor_queue (queue_date)
    INCLUDE (queue_status, doctor_id)
GO
