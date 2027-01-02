-- Undo the new part of scripts/add-demo-dentist-9876000001.sql: removes Sneha Kulkarni (5550000302) and
-- clears the demo account 9878000001's data with Dr. 1 again (appointments, visits, payments, case sheet,
-- findings, treatment plan). Its visits with other doctors stay. What the add script cleared earlier is gone.

SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @doctor INT = 1;
DECLARE @p TABLE (patient_id INT PRIMARY KEY);
INSERT INTO @p SELECT patient_id FROM Patients WHERE mobile_no IN ('9878000001', '5550000302');

DELETE FROM medical_reports WHERE patient_id IN (SELECT patient_id FROM @p) AND (doctor_id = @doctor
    OR prescription_id IN (SELECT prescription_id FROM patient_records WHERE doctor_id = @doctor));
DELETE s FROM Clinic_Stock_Movement s
    JOIN PrescriptionMedicine pm ON pm.presc_med_id = s.presc_med_id
    JOIN patient_records r ON r.prescription_id = pm.prescription_id
    WHERE r.patient_id IN (SELECT patient_id FROM @p) AND r.doctor_id = @doctor;
DELETE pm FROM PrescriptionMedicine pm JOIN patient_records r ON r.prescription_id = pm.prescription_id
    WHERE r.patient_id IN (SELECT patient_id FROM @p) AND r.doctor_id = @doctor;
DELETE FROM patient_records WHERE patient_id IN (SELECT patient_id FROM @p) AND doctor_id = @doctor;
DELETE FROM appointment_payments WHERE patient_id IN (SELECT patient_id FROM @p) AND doctor_id = @doctor;
DELETE FROM patient_photos WHERE patient_id IN (SELECT patient_id FROM @p) AND doctor_id = @doctor;
DELETE FROM reviews WHERE appointment_id IN (SELECT appointment_id FROM appointments WHERE patient_id IN (SELECT patient_id FROM @p) AND doctor_id = @doctor);
DELETE FROM appointments WHERE patient_id IN (SELECT patient_id FROM @p) AND doctor_id = @doctor;
IF OBJECT_ID('dbo.treatment_plan_items') IS NOT NULL DELETE FROM treatment_plan_items WHERE patient_id IN (SELECT patient_id FROM @p) AND doctor_id = @doctor;
IF OBJECT_ID('dbo.dental_findings')      IS NOT NULL DELETE FROM dental_findings      WHERE patient_id IN (SELECT patient_id FROM @p) AND doctor_id = @doctor;
IF OBJECT_ID('dbo.dental_case_sheet')    IS NOT NULL DELETE FROM dental_case_sheet    WHERE patient_id IN (SELECT patient_id FROM @p) AND doctor_id = @doctor;
DELETE FROM Patients WHERE mobile_no = '5550000302';

COMMIT TRAN;
