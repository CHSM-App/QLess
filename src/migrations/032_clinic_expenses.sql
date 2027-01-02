-- =============================================================================
-- Migration 032: clinic_expenses
-- =============================================================================
-- What a doctor spent on running a clinic (rent, salary, light bill, ...).
-- Entered by the doctor on Profile → Expenses. One row per expense.
-- =============================================================================

CREATE TABLE dbo.clinic_expenses (
    expense_id   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_clinic_expenses PRIMARY KEY,
    doctor_id    INT NOT NULL,
    clinic_id    NVARCHAR(50) NOT NULL,
    expense_date DATE NOT NULL,
    category     NVARCHAR(30) NOT NULL,
    amount       DECIMAL(10,2) NOT NULL CONSTRAINT CK_clinic_expenses_amount CHECK (amount > 0),
    note         NVARCHAR(200) NULL,
    created_at   DATETIME NOT NULL CONSTRAINT DF_clinic_expenses_created DEFAULT (GETDATE())
)
GO

CREATE NONCLUSTERED INDEX IX_clinic_expenses_doctor
    ON dbo.clinic_expenses (doctor_id, clinic_id, expense_date)
GO
