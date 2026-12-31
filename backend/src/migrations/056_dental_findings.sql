-- =============================================================================
-- Migration 056: dentist tooth findings, one row per tooth (tooth 'ALL' = whole-mouth findings)
-- Roll back: 056_dental_findings_rollback.sql
-- =============================================================================
IF OBJECT_ID('dbo.dental_findings', 'U') IS NULL
    CREATE TABLE dbo.dental_findings (
        doctor_id  INT           NOT NULL,
        patient_id INT           NOT NULL,
        user_type  INT           NOT NULL DEFAULT 1,
        tooth      NVARCHAR(3)   NOT NULL,      -- FDI number 11-48, or 'ALL'
        condition  NVARCHAR(200) NOT NULL,      -- comma-joined conditions ('Deep caries'); for 'ALL' the mouth findings
        surfaces   NVARCHAR(20)  NULL,          -- e.g. 'O,D'
        note       NVARCHAR(500) NULL,
        updated_at DATETIME2     NOT NULL DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_dental_findings PRIMARY KEY (doctor_id, patient_id, user_type, tooth)
    )
GO
