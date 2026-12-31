-- =============================================================================
-- Migration 053: a month's salary is ONE expense, its instalments are payments
-- =============================================================================
-- Same as the hotel app. Until now every instalment of a salary was its own "Staff salary"
-- expense row (migration 045). From now on the first payment books one expense for the NET
-- salary (clinic_expenses.salary_entry_id) and every payment, part or rest, is a row in
-- expense_payments of that expense. The expense date is the month worked (month end).
--
-- This converts what is already there: per salary entry the oldest instalment row becomes the
-- expense (amount = net, status paid/partial), every instalment becomes a payment on it, and the
-- other instalment rows are deleted. Safe to run twice (a converted entry has a status).
-- Roll back: 053_salary_one_expense_rollback.sql
-- =============================================================================

SET XACT_ABORT ON;
BEGIN TRANSACTION;

SELECT salary_entry_id, MIN(expense_id) AS keep_id
INTO #keep
FROM dbo.clinic_expenses
WHERE salary_entry_id IS NOT NULL
GROUP BY salary_entry_id;

-- 1. every instalment becomes a payment on the kept row (only for entries not converted yet)
INSERT INTO dbo.expense_payments (expense_id, amount, payment_mode, paid_date)
SELECT k.keep_id, x.amount, ISNULL(x.payment_mode, 'cash'), x.expense_date
FROM dbo.clinic_expenses x
JOIN #keep k ON k.salary_entry_id = x.salary_entry_id
JOIN dbo.clinic_expenses kept ON kept.expense_id = k.keep_id
WHERE kept.payment_status IS NULL
  AND x.salary_entry_id IS NOT NULL
  AND x.payment_status IS NULL;

-- 2. the kept row becomes the month's expense for the net salary
UPDATE kept
SET kept.amount         = s.net_amount,
    kept.expense_date   = EOMONTH(s.period),
    kept.note           = REPLACE(kept.note, N' (part)', N''),
    kept.payment_status = CASE WHEN ISNULL(p.paid, 0) >= s.net_amount THEN 'paid' ELSE 'partial' END
FROM dbo.clinic_expenses kept
JOIN #keep k ON k.keep_id = kept.expense_id
JOIN dbo.staff_salary_entries s ON s.entry_id = k.salary_entry_id
OUTER APPLY (SELECT SUM(amount) AS paid FROM dbo.expense_payments WHERE expense_id = kept.expense_id) p
WHERE kept.payment_status IS NULL;

-- 3. the other instalment rows are now payments
DELETE x
FROM dbo.clinic_expenses x
JOIN #keep k ON k.salary_entry_id = x.salary_entry_id
WHERE x.expense_id <> k.keep_id;

DROP TABLE #keep;
COMMIT;
GO

-- one expense per salary entry again
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_expense_salary_entry' AND object_id = OBJECT_ID('dbo.clinic_expenses'))
    DROP INDEX IX_expense_salary_entry ON dbo.clinic_expenses
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UQ_expense_salary_entry' AND object_id = OBJECT_ID('dbo.clinic_expenses'))
    CREATE UNIQUE INDEX UQ_expense_salary_entry ON dbo.clinic_expenses (salary_entry_id) WHERE salary_entry_id IS NOT NULL
GO
