-- Rollback of 036_staff_payroll. The salary / advance expenses stay as plain expenses.
IF COL_LENGTH('dbo.clinic_expenses', 'salary_entry_id') IS NOT NULL
BEGIN
    DROP INDEX IF EXISTS UQ_expense_salary_entry ON dbo.clinic_expenses;
    DROP INDEX IF EXISTS UQ_expense_salary_advance ON dbo.clinic_expenses;
    ALTER TABLE dbo.clinic_expenses DROP CONSTRAINT FK_expense_salary_entry, FK_expense_salary_advance;
    ALTER TABLE dbo.clinic_expenses DROP COLUMN salary_entry_id, salary_advance_id;
END
GO
IF OBJECT_ID('dbo.staff_salary_advances', 'U') IS NOT NULL DROP TABLE dbo.staff_salary_advances;
GO
IF OBJECT_ID('dbo.staff_salary_entries', 'U') IS NOT NULL DROP TABLE dbo.staff_salary_entries;
GO
IF COL_LENGTH('dbo.receptionist', 'monthly_salary') IS NOT NULL
BEGIN
    ALTER TABLE dbo.receptionist DROP CONSTRAINT CK_receptionist_salary, DF_receptionist_salary;
    ALTER TABLE dbo.receptionist DROP COLUMN monthly_salary;
END
GO
