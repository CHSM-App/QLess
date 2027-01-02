-- =============================================================================
-- Migration 054: a Notes box on a vendor (as in the hotel app's Add vendor form)
-- Roll back: 054_expense_vendor_notes_rollback.sql
-- =============================================================================
IF COL_LENGTH('dbo.expense_vendors', 'notes') IS NULL
    ALTER TABLE dbo.expense_vendors ADD notes NVARCHAR(500) NULL
GO
