-- =============================================================================
-- Migration 035: ai_consent_draft
-- =============================================================================
-- The plain AI consent draft for a specialty + language (no case, no doctor
-- instructions), so doctors of the same specialty share one AI call.
-- cache_key = sha256 of "<specialization lowercased>|<mr|en>". points is a JSON array of strings.
-- Rollback: 035_ai_consent_draft_rollback.sql
-- =============================================================================

IF OBJECT_ID('dbo.ai_consent_draft', 'U') IS NULL
    CREATE TABLE dbo.ai_consent_draft (
        cache_key  CHAR(64) NOT NULL CONSTRAINT PK_ai_consent_draft PRIMARY KEY,
        title      NVARCHAR(200) NOT NULL,
        title_en   NVARCHAR(200) NOT NULL,
        points     NVARCHAR(MAX) NOT NULL,
        updated_at DATETIME NOT NULL CONSTRAINT DF_ai_consent_draft_updated DEFAULT (GETDATE())
    )
GO
