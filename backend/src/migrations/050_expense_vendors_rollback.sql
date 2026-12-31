-- Roll back migration 050. The vendor directory is lost; expenses keep their own vendor fields.
IF OBJECT_ID('dbo.expense_vendors') IS NOT NULL DROP TABLE dbo.expense_vendors
GO
