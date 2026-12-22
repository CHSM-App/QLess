-- =============================================================================
-- Migration 034: ai_tokens_unlimited_default
-- =============================================================================
-- Reverts migration 030: a new doctor starts with NO limit (ai_tokens = NULL),
-- not 5000. Existing doctors are not changed. Admin panel can still set a balance.
-- Rollback: 034_ai_tokens_unlimited_default_rollback.sql
-- =============================================================================

IF OBJECT_ID('dbo.DF_doctor_login_ai_tokens', 'D') IS NOT NULL
    ALTER TABLE dbo.doctor_login DROP CONSTRAINT DF_doctor_login_ai_tokens;
GO
