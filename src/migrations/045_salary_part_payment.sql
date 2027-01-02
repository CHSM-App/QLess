-- =============================================================================
-- Migration 045: pay a salary in parts
-- =============================================================================
-- Until now one salary entry could be booked as ONE expense (unique index on
-- clinic_expenses.salary_entry_id). A month's salary can now be paid in several
-- instalments: each is its own "Staff salary" expense linked to the entry, and the
-- entry is Paid once the instalments add up to the net. The app (payroll.js) refuses
-- to pay more than is left, so the unique index is replaced by a plain one.
-- =============================================================================

DROP INDEX UQ_expense_salary_entry ON dbo.clinic_expenses
GO
CREATE INDEX IX_expense_salary_entry ON dbo.clinic_expenses (salary_entry_id) WHERE salary_entry_id IS NOT NULL
GO
