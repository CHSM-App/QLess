-- Undo scripts/add-demo-arjun-sharma.sql: removes the 30 demo patients
-- (5550000201..5550000230) with their bookings, prescriptions, notifications
-- and stock movements, the opening stock entries, and queue rows only demo
-- bookings used. Today's queue keeps the doctor's own tokens (total recounted).
-- The medicine links stay (harmless; unlink them in the app if wanted).

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @patients TABLE (patient_id INT PRIMARY KEY);
INSERT INTO @patients SELECT patient_id FROM Patients WHERE mobile_no BETWEEN '5550000201' AND '5550000230';

DECLARE @queues TABLE (queue_id INT PRIMARY KEY);
INSERT INTO @queues SELECT DISTINCT queue_id FROM appointments
WHERE queue_id IS NOT NULL AND patient_id IN (SELECT patient_id FROM @patients) AND user_type = 1;

DELETE s FROM Clinic_Stock_Movement s
WHERE s.clinic_id = 'CL003'
  AND (s.note = N'Opening stock (demo Arjun Sharma)'
       OR s.presc_med_id IN (SELECT pm.presc_med_id FROM PrescriptionMedicine pm
                             JOIN patient_records r ON r.prescription_id = pm.prescription_id
                             WHERE r.user_type = 1 AND r.patient_id IN (SELECT patient_id FROM @patients)));
DELETE FROM reviews WHERE patient_id IN (SELECT patient_id FROM @patients);
DELETE pm FROM PrescriptionMedicine pm JOIN patient_records r ON r.prescription_id = pm.prescription_id
WHERE r.user_type = 1 AND r.patient_id IN (SELECT patient_id FROM @patients);
DELETE FROM patient_records WHERE user_type = 1 AND patient_id IN (SELECT patient_id FROM @patients);
DELETE FROM notifications WHERE patient_id IN (SELECT patient_id FROM @patients);
DELETE FROM appointments WHERE user_type = 1 AND patient_id IN (SELECT patient_id FROM @patients);

DELETE dq FROM doctor_queue dq
WHERE dq.queue_id IN (SELECT queue_id FROM @queues)
  AND NOT EXISTS (SELECT 1 FROM appointments a WHERE a.queue_id = dq.queue_id);
UPDATE dq SET total_queue = (SELECT COUNT(*) FROM appointments a WHERE a.queue_id = dq.queue_id)
FROM doctor_queue dq WHERE dq.queue_id IN (SELECT queue_id FROM @queues);

DELETE FROM Patients WHERE patient_id IN (SELECT patient_id FROM @patients);

COMMIT TRAN;
