-- =============================================================================
-- Migration 033: payment mode, monthly repeat and bill photo on clinic_expenses
-- =============================================================================
-- repeat_monthly is 1 only on the LATEST entry of a repeating expense: the app
-- asks "paid this month?" for flagged rows of earlier months.
-- =============================================================================

ALTER TABLE dbo.clinic_expenses ADD
    payment_mode   NVARCHAR(10) NOT NULL CONSTRAINT DF_clinic_expenses_mode DEFAULT ('cash')
        CONSTRAINT CK_clinic_expenses_mode CHECK (payment_mode IN ('cash', 'upi', 'card', 'other')),
    repeat_monthly BIT NOT NULL CONSTRAINT DF_clinic_expenses_repeat DEFAULT (0),
    bill_path      NVARCHAR(200) NULL
GO
