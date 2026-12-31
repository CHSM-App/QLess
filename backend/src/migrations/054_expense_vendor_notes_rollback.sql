IF COL_LENGTH('dbo.expense_vendors', 'notes') IS NOT NULL
    ALTER TABLE dbo.expense_vendors DROP COLUMN notes
GO
