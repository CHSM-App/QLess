-- Roll back migration 051. Tagged categories go back to counting as ordinary expenses.
IF OBJECT_ID('dbo.expense_category_tags') IS NOT NULL DROP TABLE dbo.expense_category_tags
GO
