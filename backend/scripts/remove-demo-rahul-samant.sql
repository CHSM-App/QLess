-- Undo scripts/add-demo-rahul-samant.sql: removes the 34 demo patients
-- (5550000101..5550000134) with their bookings, queue rows, prescriptions,
-- notifications and stock movements, the opening stock entries, and gives
-- the doctor back 9930669551 and Taniya back 9404931342.
-- The weekly schedule is kept (it is the doctor's real schedule now).
-- Revoked login sessions stay revoked: both just log in again.

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @patients TABLE (patient_id INT PRIMARY KEY);
INSERT INTO @patients SELECT patient_id FROM Patients WHERE mobile_no BETWEEN '5550000101' AND '5550000134';

DECLARE @queues TABLE (queue_id INT PRIMARY KEY);
INSERT INTO @queues SELECT DISTINCT queue_id FROM appointments
WHERE queue_id IS NOT NULL AND patient_id IN (SELECT patient_id FROM @patients) AND user_type = 1;

DELETE s FROM Clinic_Stock_Movement s
WHERE s.clinic_id = 'CL002'
  AND (s.note = N'Opening stock (demo Rahul Samant)'
       OR s.presc_med_id IN (SELECT pm.presc_med_id FROM PrescriptionMedicine pm
                             JOIN patient_records r ON r.prescription_id = pm.prescription_id
                             WHERE r.user_type = 1 AND r.patient_id IN (SELECT patient_id FROM @patients)));
DELETE FROM reviews WHERE patient_id IN (SELECT patient_id FROM @patients);
DELETE pm FROM PrescriptionMedicine pm JOIN patient_records r ON r.prescription_id = pm.prescription_id
WHERE r.user_type = 1 AND r.patient_id IN (SELECT patient_id FROM @patients);
DELETE FROM patient_records WHERE user_type = 1 AND patient_id IN (SELECT patient_id FROM @patients);
DELETE FROM notifications WHERE patient_id IN (SELECT patient_id FROM @patients);
DELETE FROM appointments WHERE user_type = 1 AND patient_id IN (SELECT patient_id FROM @patients);
-- queue rows only the demo bookings used
DELETE dq FROM doctor_queue dq
WHERE dq.queue_id IN (SELECT queue_id FROM @queues)
  AND NOT EXISTS (SELECT 1 FROM appointments a WHERE a.queue_id = dq.queue_id);
DELETE FROM Patients WHERE patient_id IN (SELECT patient_id FROM @patients);

UPDATE doctor_login SET mobile = '9930669551' WHERE doctor_id = 2 AND mobile IN ('9404931342', '9552933351');
UPDATE receptionist SET mobile_no = '9404931342' WHERE recep_id = 2 AND mobile_no = 'old-9404931342';

COMMIT TRAN;
