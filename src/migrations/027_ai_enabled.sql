-- =============================================================================
-- Migration 027: ai_enabled
-- =============================================================================
-- Admin on/off switch for a doctor's AI (and their receptionists' AI).
-- Default 1 = on, so nothing changes for existing doctors until an admin turns it off.
-- Rollback: 027_ai_enabled_rollback.sql
-- =============================================================================

IF COL_LENGTH('dbo.doctor_login', 'ai_enabled') IS NULL
    ALTER TABLE dbo.doctor_login ADD ai_enabled BIT NOT NULL CONSTRAINT DF_doctor_login_ai_enabled DEFAULT (1);
GO
