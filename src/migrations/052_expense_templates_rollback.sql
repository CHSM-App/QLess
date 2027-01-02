-- Roll back migration 052. Templates are lost; the expenses they already logged stay.
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_clinic_expenses_template')
    DROP INDEX IX_clinic_expenses_template ON dbo.clinic_expenses
GO
IF COL_LENGTH('dbo.clinic_expenses', 'template_id') IS NOT NULL
    ALTER TABLE dbo.clinic_expenses DROP COLUMN template_id
GO
IF OBJECT_ID('dbo.expense_templates') IS NOT NULL DROP TABLE dbo.expense_templates
GO
