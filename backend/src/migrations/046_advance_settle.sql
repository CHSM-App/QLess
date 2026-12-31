-- =============================================================================
-- Migration 046: close a salary advance without cutting salary
-- =============================================================================
-- Same as the hotel app. An advance is normally cut from later salary ("advance recovered").
-- It can also be closed in one go:
--   REPAID    the person gave the money back (payment mode kept; the Cashbook shows money in)
--   WRITE_OFF the clinic forgives it (the cost was already booked when the advance was given)
-- settled_amount is what was still open at that moment, so outstanding = amount - settled_amount
-- minus the salary cuts. 0 = not settled.
-- =============================================================================

ALTER TABLE dbo.staff_salary_advances ADD
    settled_amount DECIMAL(10,2) NOT NULL CONSTRAINT DF_staff_advance_settled DEFAULT (0),
    settled_kind   NVARCHAR(10) NULL,
    settled_date   DATE NULL,
    settled_method NVARCHAR(10) NULL
GO
