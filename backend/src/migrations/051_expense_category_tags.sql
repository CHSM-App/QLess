-- =============================================================================
-- Migration 051: expense category tags (Interest / Income Tax)
-- =============================================================================
-- The Categories tab of Expenses, as in the hotel app. A category exists only once an expense
-- has used it (nothing to add or delete here). Tagging one as Interest (loan EMI) or Income Tax
-- moves it out of "Expenses" into its own rows in the Profit & loss report, below the operating
-- expenses. No tag = an ordinary expense, as before.
-- Roll back: 051_expense_category_tags_rollback.sql
-- =============================================================================

IF OBJECT_ID('dbo.expense_category_tags') IS NULL
    CREATE TABLE dbo.expense_category_tags (
        doctor_id INT NOT NULL,
        clinic_id NVARCHAR(50) NOT NULL,
        category  NVARCHAR(30) NOT NULL,
        tag       NVARCHAR(8)  NOT NULL CONSTRAINT CK_expense_category_tags_tag CHECK (tag IN ('interest', 'tax')),
        CONSTRAINT PK_expense_category_tags PRIMARY KEY (doctor_id, clinic_id, category)
    )
GO
