-- =============================================================================
-- Migration 030: ai_tokens_default
-- =============================================================================
-- A new doctor starts with 5000 AI tokens instead of no limit. Existing doctors
-- are not changed. Admin panel: "Top up" adds more, "No limit" removes the limit.
-- Rollback: 030_ai_tokens_default_rollback.sql
-- =============================================================================

IF OBJECT_ID('dbo.DF_doctor_login_ai_tokens', 'D') IS NULL
    ALTER TABLE dbo.doctor_login ADD CONSTRAINT DF_doctor_login_ai_tokens DEFAULT (5000) FOR ai_tokens;
GO
