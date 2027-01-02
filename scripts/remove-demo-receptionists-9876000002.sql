-- Undo add-demo-receptionists-9876000002.sql (the two demo receptionists of CL002 and their payroll rows).
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @r TABLE (id INT);
INSERT INTO @r SELECT recep_id FROM receptionist WHERE mobile_no IN ('9877000002', '9877000003') AND doctor_id = 2;
DELETE FROM clinic_expenses WHERE salary_advance_id IN (SELECT advance_id FROM staff_salary_advances WHERE recep_id IN (SELECT id FROM @r))
   OR salary_entry_id IN (SELECT entry_id FROM staff_salary_entries WHERE recep_id IN (SELECT id FROM @r));
DELETE FROM staff_salary_advances WHERE recep_id IN (SELECT id FROM @r);
DELETE FROM staff_salary_entries WHERE recep_id IN (SELECT id FROM @r);
DELETE FROM receptionist WHERE recep_id IN (SELECT id FROM @r);
COMMIT TRAN;
