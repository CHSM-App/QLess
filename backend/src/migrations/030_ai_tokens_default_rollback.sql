-- Rollback of 030_ai_tokens_default.
IF OBJECT_ID('dbo.DF_doctor_login_ai_tokens', 'D') IS NOT NULL
    ALTER TABLE dbo.doctor_login DROP CONSTRAINT DF_doctor_login_ai_tokens;
GO
