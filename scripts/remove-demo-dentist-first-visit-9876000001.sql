-- Undo scripts/add-demo-dentist-first-visit-9876000001.sql: removes Rohan Patil (5550000303) and Sneha
-- Kulkarni's first visit with her case data. Sneha herself and today's 5:30 PM booking stay.

SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @doctor INT = 1;
DECLARE @sneha INT = (SELECT patient_id FROM Patients WHERE mobile_no = '5550000302');
DECLARE @rohan INT = (SELECT patient_id FROM Patients WHERE mobile_no = '5550000303');

DELETE FROM treatment_plan_items WHERE patient_id = @sneha AND doctor_id = @doctor;
DELETE FROM dental_findings      WHERE patient_id = @sneha AND doctor_id = @doctor;
DELETE FROM dental_case_sheet    WHERE patient_id = @sneha AND doctor_id = @doctor;
DELETE FROM appointment_payments WHERE patient_id = @sneha AND doctor_id = @doctor;
DELETE pm FROM PrescriptionMedicine pm JOIN patient_records r ON r.prescription_id = pm.prescription_id WHERE r.patient_id = @sneha AND r.doctor_id = @doctor;
DELETE FROM patient_records WHERE patient_id = @sneha AND doctor_id = @doctor;
DELETE FROM appointments WHERE patient_id = @sneha AND doctor_id = @doctor AND status = 'completed';

DELETE FROM appointments WHERE patient_id = @rohan;
DELETE FROM Patients WHERE patient_id = @rohan;

COMMIT TRAN;
