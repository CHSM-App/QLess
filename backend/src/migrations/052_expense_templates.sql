-- =============================================================================
-- Migration 052: recurring expenses (templates)
-- =============================================================================
-- The Recurring tab of Expenses, as in the hotel app. A template is a cost the clinic pays on a
-- schedule (rent, electricity, AMC): title, category, vendor, how often, when it is next due, and an
-- optional usual amount (electricity changes every month, so it can be left empty).
-- Logging an occurrence writes one ordinary clinic_expenses row (paid in full, linked by
-- clinic_expenses.template_id) and moves next_due_date on by the frequency, so Expenses, the Cashbook
-- and Profit & loss count it as any other expense.
-- The old "Monthly" tick on an expense keeps working; templates are the fuller way.
-- Roll back: 052_expense_templates_rollback.sql
-- =============================================================================

IF OBJECT_ID('dbo.expense_templates') IS NULL
    CREATE TABLE dbo.expense_templates (
        template_id   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_expense_templates PRIMARY KEY,
        doctor_id     INT NOT NULL,
        clinic_id     NVARCHAR(50) NOT NULL,
        title         NVARCHAR(120) NOT NULL,
        category      NVARCHAR(30)  NOT NULL,
        vendor_name   NVARCHAR(100) NULL,
        amount        DECIMAL(10,2) NULL CONSTRAINT CK_expense_templates_amount CHECK (amount > 0),
        frequency     NVARCHAR(9)   NOT NULL CONSTRAINT CK_expense_templates_freq CHECK (frequency IN ('monthly', 'quarterly', 'yearly')),
        next_due_date DATE NOT NULL,
        is_active     BIT NOT NULL CONSTRAINT DF_expense_templates_active DEFAULT (1),
        created_at    DATETIME NOT NULL CONSTRAINT DF_expense_templates_created DEFAULT (GETDATE())
    )
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_expense_templates_clinic')
    CREATE INDEX IX_expense_templates_clinic ON dbo.expense_templates (doctor_id, clinic_id, is_active, next_due_date)
GO

IF COL_LENGTH('dbo.clinic_expenses', 'template_id') IS NULL
    ALTER TABLE dbo.clinic_expenses ADD template_id INT NULL
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_clinic_expenses_template')
    CREATE INDEX IX_clinic_expenses_template ON dbo.clinic_expenses (template_id) WHERE template_id IS NOT NULL
GO
