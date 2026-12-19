-- =============================================================================
-- Migration 029: ai_token_balance
-- =============================================================================
-- AI is limited by tokens, not request counts (replaces ai_credits, left unused).
--   doctor_login.ai_tokens  total tokens granted by admin top-ups; NULL = not limited.
--   ai_usage.billed_tokens  cost-weighted tokens of one request (src/aiCredits.js).
-- Remaining = ai_tokens - SUM(billed_tokens).
-- A doctor whose request credits were finished stays blocked (ai_tokens = 0).
-- Other old limits have no token equivalent: top those doctors up by hand.
-- Rollback: 029_ai_token_balance_rollback.sql
-- =============================================================================

IF COL_LENGTH('dbo.ai_usage', 'billed_tokens') IS NULL
    ALTER TABLE dbo.ai_usage ADD billed_tokens BIGINT NULL;
GO

IF COL_LENGTH('dbo.doctor_login', 'ai_tokens') IS NULL
BEGIN
    ALTER TABLE dbo.doctor_login ADD ai_tokens BIGINT NULL;
    EXEC('UPDATE d SET ai_tokens = 0 FROM dbo.doctor_login d
          WHERE d.ai_credits <= (SELECT COUNT(*) FROM dbo.ai_usage u WHERE u.doctor_id = d.doctor_id)');
END
GO
