DROP TABLE IF EXISTS dbo.ai_usage
GO
IF COL_LENGTH('dbo.doctor_login', 'ai_credits') IS NOT NULL
    ALTER TABLE dbo.doctor_login DROP COLUMN ai_credits
GO
