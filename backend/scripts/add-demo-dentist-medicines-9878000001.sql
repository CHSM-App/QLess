-- Medicines on the two past dentist visits of the demo account 9878000001 ("Patient 1") with Dr. 1 (9876000001),
-- added by add-demo-dentist-9876000001.sql: visit 1 (scaling) Crocin, visit 2 (root canal access) Dolo 600.
-- Amoxicillin (Mox) is left out on purpose: this patient's case sheet says allergic to Penicillin.
-- Both are bought outside (the clinic has no stock list). Stops if either visit already has medicines.
-- Undo: DELETE the PrescriptionMedicine rows of those two prescriptions (or run remove-demo-dentist-9876000001.sql).

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @patient INT = (SELECT patient_id FROM Patients WHERE mobile_no = '9878000001');
DECLARE @v TABLE (n INT IDENTITY(1,1) PRIMARY KEY, prescription_id INT);
INSERT INTO @v (prescription_id)
SELECT prescription_id FROM patient_records WHERE patient_id = @patient AND doctor_id = 1 ORDER BY prescription_date;

IF (SELECT COUNT(*) FROM @v) <> 2
BEGIN RAISERROR('Expected the two demo dentist visits of 9878000001 (run add-demo-dentist-9876000001.sql first)', 16, 1); ROLLBACK TRAN; RETURN; END
IF EXISTS (SELECT 1 FROM PrescriptionMedicine WHERE prescription_id IN (SELECT prescription_id FROM @v))
BEGIN RAISERROR('These visits already have medicines', 16, 1); ROLLBACK TRAN; RETURN; END

INSERT INTO PrescriptionMedicine (prescription_id, medicine_id, medicine_type_id, frequency, duration, timing, tablet_dosage, source, administered_at_clinic)
SELECT v.prescription_id, m.medicine_id, m.medicine_type_id, '1-0-1', '3 days', 'After Food', '1-0-1', 'outside', 0
FROM @v v
JOIN Medicine_Master m ON (v.n = 1 AND m.brand_name = N'Crocin') OR (v.n = 2 AND m.medicine_name = N'dolo 600');

IF (SELECT COUNT(*) FROM PrescriptionMedicine WHERE prescription_id IN (SELECT prescription_id FROM @v)) <> 2
BEGIN RAISERROR('Crocin / Dolo 600 not found in the medicine list', 16, 1); ROLLBACK TRAN; RETURN; END

COMMIT TRAN;

SELECT CONVERT(char(10), r.prescription_date, 23) AS visit, ISNULL(m.brand_name, m.medicine_name) AS medicine, pm.frequency, pm.duration, pm.timing
FROM PrescriptionMedicine pm JOIN patient_records r ON r.prescription_id = pm.prescription_id
JOIN Medicine_Master m ON m.medicine_id = pm.medicine_id
WHERE r.patient_id = @patient AND r.doctor_id = 1 ORDER BY r.prescription_date;
