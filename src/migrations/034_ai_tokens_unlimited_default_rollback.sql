-- Rollback of 034_ai_tokens_unlimited_default: new doctors start with 5000 again.
IF OBJECT_ID('dbo.DF_doctor_login_ai_tokens', 'D') IS NULL
    ALTER TABLE dbo.doctor_login ADD CONSTRAINT DF_doctor_login_ai_tokens DEFAULT (5000) FOR ai_tokens;
GO
