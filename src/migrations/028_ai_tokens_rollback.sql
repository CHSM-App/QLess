-- Rollback of 028_ai_tokens.
IF COL_LENGTH('dbo.ai_usage', 'input_tokens') IS NOT NULL
    ALTER TABLE dbo.ai_usage DROP COLUMN input_tokens, output_tokens;
GO
