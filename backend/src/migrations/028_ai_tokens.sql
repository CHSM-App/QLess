-- =============================================================================
-- Migration 028: ai_tokens
-- =============================================================================
-- Claude tokens used by each AI request, for cost tracking. Credits are
-- unchanged (still 1 row = 1 credit). NULL = recorded before this migration.
-- Rollback: 028_ai_tokens_rollback.sql
-- =============================================================================

IF COL_LENGTH('dbo.ai_usage', 'input_tokens') IS NULL
    ALTER TABLE dbo.ai_usage ADD input_tokens INT NULL, output_tokens INT NULL;
GO
