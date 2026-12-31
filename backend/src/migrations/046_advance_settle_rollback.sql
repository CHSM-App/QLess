ALTER TABLE dbo.staff_salary_advances DROP CONSTRAINT IF EXISTS DF_staff_advance_settled
GO
ALTER TABLE dbo.staff_salary_advances DROP COLUMN IF EXISTS settled_amount, settled_kind, settled_date, settled_method
GO
