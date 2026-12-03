-- Rollback 018: date_indexes
DROP INDEX IX_doctor_queue_date ON dbo.doctor_queue
GO
DROP INDEX IX_appointments_date_status ON dbo.appointments
GO
