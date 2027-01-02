-- Rollback of 029_ai_token_balance.
IF COL_LENGTH('dbo.ai_usage', 'billed_tokens') IS NOT NULL
    ALTER TABLE dbo.ai_usage DROP COLUMN billed_tokens;
GO
IF COL_LENGTH('dbo.doctor_login', 'ai_tokens') IS NOT NULL
    ALTER TABLE dbo.doctor_login DROP COLUMN ai_tokens;
GO
