-- =============================================================================
-- Migration 031: ai_visit_line
-- =============================================================================
-- One AI summary line per visit, so a visit is read by the AI (and billed) once.
-- source_hash changes when the visit is edited, and the line is made again.
-- alerts is a JSON array of strings.
-- Rollback: 031_ai_visit_line_rollback.sql
-- =============================================================================

IF OBJECT_ID('dbo.ai_visit_line', 'U') IS NULL
    CREATE TABLE dbo.ai_visit_line (
        prescription_id INT NOT NULL CONSTRAINT PK_ai_visit_line PRIMARY KEY,
        source_hash     CHAR(64) NOT NULL,
        line            NVARCHAR(500) NOT NULL,
        alerts          NVARCHAR(1000) NOT NULL,
        pending         NVARCHAR(500) NOT NULL,
        updated_at      DATETIME NOT NULL CONSTRAINT DF_ai_visit_line_updated DEFAULT (GETDATE())
    )
GO
