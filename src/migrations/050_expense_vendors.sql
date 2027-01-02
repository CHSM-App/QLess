-- =============================================================================
-- Migration 050: expense vendors (a clinic's supplier directory)
-- =============================================================================
-- The Vendors tab of Expenses, as in the hotel app. One row per vendor per clinic: add,
-- edit and delete it once instead of typing it on every expense. An expense still keeps its
-- own copy of the vendor fields (migration 049), so editing or deleting a vendor never
-- changes a past expense.
-- Vendors already typed on past expenses are copied in (latest details per name).
-- Roll back: 050_expense_vendors_rollback.sql
-- =============================================================================

IF OBJECT_ID('dbo.expense_vendors') IS NULL
    CREATE TABLE dbo.expense_vendors (
        vendor_id  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_expense_vendors PRIMARY KEY,
        doctor_id  INT NOT NULL,
        clinic_id  NVARCHAR(50) NOT NULL,
        name       NVARCHAR(100) NOT NULL,
        contact    NVARCHAR(100) NULL,
        phone      NVARCHAR(10)  NULL,
        alt_phone  NVARCHAR(10)  NULL,
        email      NVARCHAR(100) NULL,
        specialty  NVARCHAR(100) NULL,
        created_at DATETIME NOT NULL CONSTRAINT DF_expense_vendors_created DEFAULT (GETDATE())
    )
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_expense_vendors_name')
    CREATE UNIQUE INDEX UX_expense_vendors_name ON dbo.expense_vendors (doctor_id, clinic_id, name)
GO

INSERT INTO dbo.expense_vendors (doctor_id, clinic_id, name, contact, phone, alt_phone, email, specialty)
SELECT doctor_id, clinic_id, vendor_name, vendor_contact, vendor_phone, vendor_alt_phone, vendor_email, vendor_specialty
FROM (SELECT *, ROW_NUMBER() OVER (PARTITION BY doctor_id, clinic_id, vendor_name ORDER BY expense_id DESC) AS n
      FROM dbo.clinic_expenses WHERE vendor_name IS NOT NULL) x
WHERE n = 1
  AND NOT EXISTS (SELECT 1 FROM dbo.expense_vendors v
                  WHERE v.doctor_id = x.doctor_id AND v.clinic_id = x.clinic_id AND v.name = x.vendor_name)
GO
