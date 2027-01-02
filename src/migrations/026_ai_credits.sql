-- =============================================================================
-- Migration 026: ai_credits
-- =============================================================================
-- AI credits per doctor. 1 credit = 1 Claude request (report summary, consent
-- draft, form photo, translate). Receptionists spend their doctor's credits.
--   doctor_login.ai_credits  total granted by an admin; NULL = not limited.
--   ai_usage                 one row per request that actually called Claude.
-- Remaining = ai_credits - COUNT(ai_usage). Set from the admin panel.
-- Rollback: 026_ai_credits_rollback.sql
-- =============================================================================

IF COL_LENGTH('dbo.doctor_login', 'ai_credits') IS NULL
    ALTER TABLE dbo.doctor_login ADD ai_credits INT NULL;
GO

IF OBJECT_ID('dbo.ai_usage') IS NULL
CREATE TABLE dbo.ai_usage (
    id         bigint IDENTITY(1, 1) NOT NULL CONSTRAINT PK_ai_usage PRIMARY KEY,
    doctor_id  int NOT NULL,
    feature    varchar(30) NOT NULL,
    created_at datetime2 NOT NULL CONSTRAINT DF_ai_usage_created DEFAULT (SYSUTCDATETIME())
);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_ai_usage_doctor')
    CREATE INDEX IX_ai_usage_doctor ON dbo.ai_usage (doctor_id, created_at);
GO
