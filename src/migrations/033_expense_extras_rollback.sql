-- Rollback 033: expense extras
ALTER TABLE dbo.clinic_expenses DROP
    CONSTRAINT CK_clinic_expenses_mode, DF_clinic_expenses_mode, DF_clinic_expenses_repeat
GO
ALTER TABLE dbo.clinic_expenses DROP COLUMN payment_mode, repeat_monthly, bill_path
GO
