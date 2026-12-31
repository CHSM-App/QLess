-- Roll back migration 049. Part payments recorded on Pending / Partial expenses are lost.
IF OBJECT_ID('dbo.expense_payments') IS NOT NULL DROP TABLE dbo.expense_payments
GO
IF COL_LENGTH('dbo.clinic_expenses', 'payment_status') IS NOT NULL
    ALTER TABLE dbo.clinic_expenses DROP CONSTRAINT CK_clinic_expenses_status
GO
IF COL_LENGTH('dbo.clinic_expenses', 'title') IS NOT NULL
    ALTER TABLE dbo.clinic_expenses DROP COLUMN title, vendor_name, vendor_contact, vendor_phone,
        vendor_alt_phone, vendor_email, vendor_specialty, payment_status
GO
