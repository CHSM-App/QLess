-- Demo prescriptions for doctor 9876000002 (doctor_id 2, clinic CL002): one prescription with two medicines
-- on every third completed visit, so the patient account and appointment ledger have something to show.
-- Run after the visits exist. Stops if doctor 2 already has prescriptions.
SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @doctor INT = 2, @clinic NVARCHAR(50) = 'CL002';
IF EXISTS (SELECT 1 FROM patient_records WHERE doctor_id = @doctor)
BEGIN RAISERROR('Doctor 2 already has prescriptions', 16, 1); ROLLBACK TRAN; RETURN; END

INSERT INTO patient_records (patient_id, doctor_id, prescription_date, symptoms, diagnosis, advice, appointment_id, clinic_id, user_type)
SELECT a.patient_id, @doctor, CAST(a.appointment_date AS datetime) + CAST(ISNULL(a.start_time, '10:00') AS datetime),
       CHOOSE(a.appointment_id % 4 + 1, N'Fever and body ache', N'Toothache', N'Cold and cough', N'Gum bleeding'),
       CHOOSE(a.appointment_id % 4 + 1, N'Viral fever', N'Dental caries', N'Allergic rhinitis', N'Gingivitis'),
       CHOOSE(a.appointment_id % 4 + 1, N'Rest, plenty of fluids', N'Avoid very hot or cold food', N'Avoid dust, steam inhalation', N'Brush twice a day, salt-water gargle'),
       a.appointment_id, @clinic, 1
FROM appointments a
WHERE a.doctor_id = @doctor AND a.status = 'completed' AND a.appointment_id % 3 = 0;

INSERT INTO PrescriptionMedicine (prescription_id, medicine_id, medicine_type_id, frequency, duration, timing, tablet_dosage, qty_given)
SELECT r.prescription_id, mm.medicine_id, mm.medicine_type_id, N'1-0-1', '5', N'After food', '1', 10
FROM patient_records r
CROSS APPLY (VALUES (CHOOSE(r.appointment_id % 4 + 1, 1, 2, 3, 5)), (CHOOSE((r.appointment_id + 1) % 4 + 1, 1, 2, 3, 5))) v(mid)
JOIN Medicine_Master mm ON mm.medicine_id = v.mid
WHERE r.doctor_id = @doctor;

COMMIT TRAN;
SELECT (SELECT COUNT(*) FROM patient_records WHERE doctor_id = @doctor) AS prescriptions,
       (SELECT COUNT(*) FROM PrescriptionMedicine pm JOIN patient_records r ON r.prescription_id = pm.prescription_id WHERE r.doctor_id = @doctor) AS medicines;
