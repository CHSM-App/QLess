-- Fails if any salary was already paid in more than one part: merge or delete those expenses first.
DROP INDEX IF EXISTS IX_expense_salary_entry ON dbo.clinic_expenses
GO
CREATE UNIQUE INDEX UQ_expense_salary_entry ON dbo.clinic_expenses (salary_entry_id) WHERE salary_entry_id IS NOT NULL
GO
