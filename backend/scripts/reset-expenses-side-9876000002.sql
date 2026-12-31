-- Clears the money side of the demo doctor 9876000002 (doctor_id 2, clinics CL002 and CL007) so a
-- fresh demo can be added: expenses (+ their payments), recurring templates, vendor directory,
-- category tags, salary entries + advances (the receptionists themselves stay), the medicine vendor
-- ledger and the clinic stock. Appointments, patients, prescriptions, the login and the clinics stay.
-- Then run: add-demo-expenses-9876000002.sql, add-demo-stock-ledger-9876000002.sql,
-- add-demo-batches-vendors-9876000002.sql

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

IF NOT EXISTS (SELECT 1 FROM doctor_login WHERE doctor_id = 2 AND mobile = '9876000002')
BEGIN RAISERROR('Doctor 2 / 9876000002 not found', 16, 1); ROLLBACK TRAN; RETURN; END

DELETE FROM clinic_expenses WHERE doctor_id = 2;            -- expense_payments go with them (cascade)
DELETE FROM staff_salary_advances WHERE doctor_id = 2;
DELETE FROM staff_salary_entries WHERE doctor_id = 2;
DELETE FROM expense_templates WHERE doctor_id = 2;
DELETE FROM expense_vendors WHERE doctor_id = 2;
DELETE FROM expense_category_tags WHERE doctor_id = 2;
DELETE FROM vendor_entries WHERE doctor_id = 2;
DELETE FROM Clinic_Stock_Alert WHERE clinic_id IN ('CL002', 'CL007');
DELETE FROM Clinic_Stock_Movement WHERE clinic_id IN ('CL002', 'CL007');
DELETE FROM Clinic_Medicine WHERE clinic_id IN ('CL002', 'CL007');

COMMIT TRAN;
