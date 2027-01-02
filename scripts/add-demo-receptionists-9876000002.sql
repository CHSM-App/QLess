-- Demo receptionists for the doctor with mobile 9876000002 (doctor_id 2, clinic CL002),
-- with a monthly salary and one advance, so Ledger → Staff salary & advance has people to show.
-- Needs migration 036 (receptionist.monthly_salary, staff_salary_advances). Stops if it is missing.
-- Logins: 9877000002 and 9877000003 + demo OTP 123456 (inside the receptionist demo range, no SMS).
-- Safe to re-run: stops if either mobile already exists.
-- Undo: scripts/remove-demo-receptionists-9876000002.sql

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @doctor INT = 2, @clinic NVARCHAR(50) = 'CL002';

IF COL_LENGTH('dbo.receptionist', 'monthly_salary') IS NULL
BEGIN RAISERROR('Run migration 036_staff_payroll first', 16, 1); ROLLBACK TRAN; RETURN; END
IF NOT EXISTS (SELECT 1 FROM doctor_login WHERE doctor_id = @doctor AND clinic_id = @clinic AND mobile = '9876000002')
BEGIN RAISERROR('Doctor 2 / CL002 / 9876000002 not found', 16, 1); ROLLBACK TRAN; RETURN; END
IF EXISTS (SELECT 1 FROM receptionist WHERE mobile_no IN ('9877000002', '9877000003'))
BEGIN RAISERROR('9877000002 or 9877000003 already exists in receptionist', 16, 1); ROLLBACK TRAN; RETURN; END

INSERT INTO receptionist (name, mobile_no, active_status, clinic_id, created_at, role_id, doctor_id, monthly_salary)
VALUES (N'Sneha Kamat',  '9877000002', 1, @clinic, GETDATE(), 3, @doctor, 15000),
       (N'Rohan Naik',   '9877000003', 1, @clinic, GETDATE(), 3, @doctor, 12000);

-- one advance for Sneha, given 10 days ago, booked as an expense like the app does
DECLARE @sneha INT = (SELECT recep_id FROM receptionist WHERE mobile_no = '9877000002');
DECLARE @on DATE = DATEADD(DAY, -10, CAST(GETDATE() AS date)), @adv INT;
INSERT INTO staff_salary_advances (doctor_id, clinic_id, recep_id, advance_date, amount, reason)
VALUES (@doctor, @clinic, @sneha, @on, 3000, N'Festival advance');
SET @adv = SCOPE_IDENTITY();
INSERT INTO clinic_expenses (doctor_id, clinic_id, expense_date, category, amount, note, payment_mode, salary_advance_id)
VALUES (@doctor, @clinic, @on, N'Staff salary', 3000, N'Salary advance · Sneha Kamat', 'cash', @adv);

COMMIT TRAN;

SELECT recep_id, name, mobile_no, clinic_id, doctor_id, monthly_salary FROM receptionist
WHERE mobile_no IN ('9877000002', '9877000003');
