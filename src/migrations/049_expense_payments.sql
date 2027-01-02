-- =============================================================================
-- Migration 049: expense title, vendor, payment status and part payments
-- =============================================================================
-- Same Add expense form as the hotel app. A bill can be Paid, Partially paid or Pending;
-- what was paid is kept as payments (expense_payments), each with its own date.
-- payment_status NULL = paid in full on the expense date: every row from before this
-- migration, and the rows Staff salary writes. The Cashbook counts those as before;
-- for the others it counts the payments.
-- Roll back: 049_expense_payments_rollback.sql
-- =============================================================================

IF COL_LENGTH('dbo.clinic_expenses', 'title') IS NULL
    ALTER TABLE dbo.clinic_expenses ADD
        title            NVARCHAR(120) NULL,
        vendor_name      NVARCHAR(100) NULL,
        vendor_contact   NVARCHAR(100) NULL,
        vendor_phone     NVARCHAR(10)  NULL,
        vendor_alt_phone NVARCHAR(10)  NULL,
        vendor_email     NVARCHAR(100) NULL,
        vendor_specialty NVARCHAR(100) NULL,
        payment_status   NVARCHAR(7)   NULL
            CONSTRAINT CK_clinic_expenses_status CHECK (payment_status IN ('paid', 'partial', 'pending'))
GO

IF OBJECT_ID('dbo.expense_payments') IS NULL
    CREATE TABLE dbo.expense_payments (
        payment_id   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_expense_payments PRIMARY KEY,
        expense_id   INT NOT NULL
            CONSTRAINT FK_expense_payments_expense REFERENCES dbo.clinic_expenses (expense_id) ON DELETE CASCADE,
        amount       DECIMAL(10,2) NOT NULL CONSTRAINT CK_expense_payments_amount CHECK (amount > 0),
        payment_mode NVARCHAR(10) NOT NULL CONSTRAINT CK_expense_payments_mode CHECK (payment_mode IN ('cash', 'upi', 'card', 'other')),
        paid_date    DATE NOT NULL,
        reference_no NVARCHAR(50) NULL,
        created_at   DATETIME NOT NULL CONSTRAINT DF_expense_payments_created DEFAULT (GETDATE())
    )
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_expense_payments_expense')
    CREATE INDEX IX_expense_payments_expense ON dbo.expense_payments (expense_id)
GO
