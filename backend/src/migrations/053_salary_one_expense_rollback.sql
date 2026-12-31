-- Roll back migration 053: split each salary expense back into one expense row per payment.
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UQ_expense_salary_entry' AND object_id = OBJECT_ID('dbo.clinic_expenses'))
    DROP INDEX UQ_expense_salary_entry ON dbo.clinic_expenses
GO

SET XACT_ABORT ON;
BEGIN TRANSACTION;

SELECT expense_id INTO #salary
FROM dbo.clinic_expenses
WHERE salary_entry_id IS NOT NULL AND payment_status IS NOT NULL;

INSERT INTO dbo.clinic_expenses (doctor_id, clinic_id, expense_date, category, amount, note, payment_mode, salary_entry_id)
SELECT e.doctor_id, e.clinic_id, p.paid_date, e.category, p.amount,
       LEFT(e.note + CASE WHEN p.amount < e.amount THEN N' (part)' ELSE N'' END, 200), p.payment_mode, e.salary_entry_id
FROM dbo.expense_payments p
JOIN dbo.clinic_expenses e ON e.expense_id = p.expense_id
JOIN #salary s ON s.expense_id = e.expense_id;

-- the payments go with their expense (ON DELETE CASCADE)
DELETE e FROM dbo.clinic_expenses e JOIN #salary s ON s.expense_id = e.expense_id;

DROP TABLE #salary;
COMMIT;
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_expense_salary_entry' AND object_id = OBJECT_ID('dbo.clinic_expenses'))
    CREATE INDEX IX_expense_salary_entry ON dbo.clinic_expenses (salary_entry_id) WHERE salary_entry_id IS NOT NULL
GO
