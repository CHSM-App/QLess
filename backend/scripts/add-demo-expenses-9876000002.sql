-- Demo expenses, salaries and recurring bills for doctor 9876000002 (doctor_id 2, clinic CL002).
-- Dates are relative to the day it runs. Run reset-expenses-side-9876000002.sql first.
-- Needs migrations 049-053. Salary is ONE expense for the net (migration 053) with its payments.

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @doctor INT = 2, @clinic NVARCHAR(50) = 'CL002', @today DATE = CAST(GETDATE() AS date);

IF NOT EXISTS (SELECT 1 FROM doctor_login WHERE doctor_id = @doctor AND clinic_id = @clinic AND mobile = '9876000002')
BEGIN RAISERROR('Doctor 2 / CL002 / 9876000002 not found', 16, 1); ROLLBACK TRAN; RETURN; END
IF EXISTS (SELECT 1 FROM clinic_expenses WHERE doctor_id = @doctor AND clinic_id = @clinic)
BEGIN RAISERROR('CL002 already has expenses: run reset-expenses-side-9876000002.sql first', 16, 1); ROLLBACK TRAN; RETURN; END
IF OBJECT_ID('dbo.expense_templates') IS NULL OR NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UQ_expense_salary_entry')
BEGIN RAISERROR('Run migrations 050-053 first', 16, 1); ROLLBACK TRAN; RETURN; END

-- vendor directory
INSERT INTO expense_vendors (doctor_id, clinic_id, name, contact, phone, email, specialty) VALUES
 (@doctor, @clinic, N'Shree Properties',     N'Mr. Kulkarni', '9822001101', NULL,                  N'Landlord'),
 (@doctor, @clinic, N'MSEDCL',               NULL,            NULL,         NULL,                  N'Electricity supply'),
 (@doctor, @clinic, N'Airtel Broadband',     N'Support desk', '9822001103', NULL,                  N'Internet'),
 (@doctor, @clinic, N'Dental Depot',         N'Anil Shah',    '9822001104', N'anil@dentaldepot.in', N'Dental material'),
 (@doctor, @clinic, N'Precision Dental Lab', N'Dr. Mehta',    '9822001105', NULL,                  N'Crowns and aligners'),
 (@doctor, @clinic, N'CoolAir Services',     N'Raju',         '9822001106', NULL,                  N'AC service'),
 (@doctor, @clinic, N'HDFC Bank',            NULL,            NULL,         NULL,                  N'Loan');

-- expenses: title, category, vendor, amount, status, mode, days ago, paid so far
DECLARE @x TABLE (title NVARCHAR(120), category NVARCHAR(30), vendor NVARCHAR(100), amount DECIMAL(10,2),
                  status NVARCHAR(7), mode NVARCHAR(10), ago INT, paid DECIMAL(10,2));
INSERT INTO @x VALUES
 (N'Building rent',            N'Rent',                     N'Shree Properties',     25000, 'paid',    'upi',   24, 25000),
 (N'Electricity bill',         N'Electricity',              N'MSEDCL',                6840, 'paid',    'upi',   18,  6840),
 (N'Internet / Wi-Fi bill',    N'Water / Internet / Phone', N'Airtel Broadband',      1180, 'paid',    'cash',  14,  1180),
 (N'Dental material',          N'Dental material',          N'Dental Depot',         18500, 'partial', 'upi',    9, 10000),
 (N'Lab charges - crowns',     N'Lab charges',              N'Precision Dental Lab',  9200, 'pending', 'cash',   6,     0),
 (N'AC servicing',             N'Repair / Maintenance',     N'CoolAir Services',      2400, 'paid',    'cash',   3,  2400),
 (N'Printing & stationery',    N'Other',                    NULL,                      650, 'paid',    'cash',   2,   650),
 (N'Loan EMI',                 N'Loan EMI',                 N'HDFC Bank',            14500, 'paid',    'upi',   20, 14500),
 (N'Advance income tax',       N'Advance income tax',       NULL,                    12000, 'paid',    'upi',   12, 12000),
 (N'Building rent (last month)', N'Rent',                   N'Shree Properties',     25000, 'paid',    'upi',   55, 25000),
 (N'Electricity bill (last month)', N'Electricity',         N'MSEDCL',                6310, 'paid',    'upi',   48,  6310),
 (N'Dental material (last month)',  N'Dental material',     N'Dental Depot',         12800, 'paid',    'upi',   40, 12800);

INSERT INTO clinic_expenses (doctor_id, clinic_id, expense_date, category, amount, payment_mode, title,
                             vendor_name, payment_status)
SELECT @doctor, @clinic, DATEADD(DAY, -ago, @today), category, amount, mode, title, vendor, status FROM @x;

INSERT INTO expense_payments (expense_id, amount, payment_mode, paid_date)
SELECT e.expense_id, x.paid, x.mode, e.expense_date
FROM @x x JOIN clinic_expenses e ON e.doctor_id = @doctor AND e.clinic_id = @clinic AND e.title = x.title
WHERE x.paid > 0;

-- Interest / Income tax tags (Expenses > Categories) so Profit & loss shows them on their own rows
INSERT INTO expense_category_tags (doctor_id, clinic_id, category, tag) VALUES
 (@doctor, @clinic, N'Loan EMI', 'interest'), (@doctor, @clinic, N'Advance income tax', 'tax');

-- recurring bills
INSERT INTO expense_templates (doctor_id, clinic_id, title, category, vendor_name, amount, frequency, next_due_date) VALUES
 (@doctor, @clinic, N'Building rent',         N'Rent',                     N'Shree Properties', 25000, 'monthly',   DATEADD(DAY, 3, @today)),
 (@doctor, @clinic, N'Internet / Wi-Fi bill', N'Water / Internet / Phone', N'Airtel Broadband',   1180, 'monthly',   DATEADD(DAY, 9, @today)),
 (@doctor, @clinic, N'Loan EMI',              N'Loan EMI',                 N'HDFC Bank',         14500, 'monthly',   DATEADD(DAY, 20, @today));

-- staff salary: last month and this month for the two demo receptionists
DECLARE @thisMonth DATE = DATEFROMPARTS(YEAR(@today), MONTH(@today), 1), @lastMonth DATE;
SET @lastMonth = DATEADD(MONTH, -1, @thisMonth);
DECLARE @sneha INT = (SELECT recep_id FROM receptionist WHERE mobile_no = '9877000002' AND doctor_id = @doctor);
DECLARE @rohan INT = (SELECT recep_id FROM receptionist WHERE mobile_no = '9877000003' AND doctor_id = @doctor);
IF @sneha IS NULL OR @rohan IS NULL
BEGIN RAISERROR('Demo receptionists 9877000002 / 9877000003 not found', 16, 1); ROLLBACK TRAN; RETURN; END

-- one advance for Sneha, booked like the app does (a cash expense linked to the advance)
DECLARE @adv INT, @advOn DATE = DATEADD(DAY, -10, @today);
INSERT INTO staff_salary_advances (doctor_id, clinic_id, recep_id, advance_date, amount, reason)
VALUES (@doctor, @clinic, @sneha, @advOn, 3000, N'Festival advance');
SET @adv = SCOPE_IDENTITY();
INSERT INTO clinic_expenses (doctor_id, clinic_id, expense_date, category, amount, note, payment_mode, salary_advance_id)
VALUES (@doctor, @clinic, @advOn, N'Staff salary', 3000, N'Salary advance · Sneha Kamat', 'cash', @adv);

-- person, month, net, paid in parts (date offset from the 5th of the month, amount, mode)
DECLARE @s TABLE (recep INT, name NVARCHAR(50), period DATE, net DECIMAL(10,2));
INSERT INTO @s VALUES (@sneha, N'Sneha Kamat', @lastMonth, 15000), (@sneha, N'Sneha Kamat', @thisMonth, 15000),
                      (@rohan, N'Rohan Naik',  @lastMonth, 12000), (@rohan, N'Rohan Naik',  @thisMonth, 12000);
INSERT INTO staff_salary_entries (doctor_id, clinic_id, recep_id, period, base_salary, bonus, deductions, advance_recovered, net_amount)
SELECT @doctor, @clinic, recep, period, net, 0, 0, 0, net FROM @s;

DECLARE @pay TABLE (recep INT, period DATE, amount DECIMAL(10,2), mode NVARCHAR(10), on_day DATE);
INSERT INTO @pay VALUES
 (@sneha, @lastMonth, 10000, 'upi',  DATEADD(DAY, 4, @lastMonth)),
 (@sneha, @lastMonth,  5000, 'cash', DATEADD(DAY, 14, @lastMonth)),  -- last month: paid in two parts, now paid
 (@sneha, @thisMonth,  6000, 'upi',  DATEADD(DAY, 2, @thisMonth)),   -- this month: part paid
 (@rohan, @lastMonth, 12000, 'upi',  DATEADD(DAY, 4, @lastMonth));   -- Rohan this month: saved, unpaid

-- the first payment books one expense for the net (month end), the rest are payments on it
INSERT INTO clinic_expenses (doctor_id, clinic_id, expense_date, category, amount, note, payment_mode, payment_status, salary_entry_id)
SELECT @doctor, @clinic, EOMONTH(e.period), N'Staff salary', e.net_amount,
       N'Salary · ' + s.name + N' · ' + FORMAT(e.period, 'MMM yyyy'), 'upi',
       CASE WHEN p.paid >= e.net_amount THEN 'paid' ELSE 'partial' END, e.entry_id
FROM staff_salary_entries e
JOIN @s s ON s.recep = e.recep_id AND s.period = e.period
CROSS APPLY (SELECT SUM(amount) AS paid FROM @pay y WHERE y.recep = e.recep_id AND y.period = e.period) p
WHERE e.doctor_id = @doctor AND p.paid > 0;

INSERT INTO expense_payments (expense_id, amount, payment_mode, paid_date)
SELECT x.expense_id, y.amount, y.mode, y.on_day
FROM @pay y
JOIN staff_salary_entries e ON e.recep_id = y.recep AND e.period = y.period AND e.doctor_id = @doctor
JOIN clinic_expenses x ON x.salary_entry_id = e.entry_id;

COMMIT TRAN;

SELECT title, category, amount, payment_status, CONVERT(char(10), expense_date, 23) AS expense_date
FROM clinic_expenses WHERE doctor_id = @doctor ORDER BY expense_date DESC;
