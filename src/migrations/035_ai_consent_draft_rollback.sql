-- Rollback of 035_ai_consent_draft.
IF OBJECT_ID('dbo.ai_consent_draft', 'U') IS NOT NULL
    DROP TABLE dbo.ai_consent_draft;
GO
