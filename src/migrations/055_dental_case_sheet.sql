-- =============================================================================
-- Migration 055: dentist case sheet (medical + dental history), one row per doctor and patient
-- Roll back: 055_dental_case_sheet_rollback.sql
-- =============================================================================
IF OBJECT_ID('dbo.dental_case_sheet', 'U') IS NULL
    CREATE TABLE dbo.dental_case_sheet (
        doctor_id  INT          NOT NULL,
        patient_id INT          NOT NULL,
        user_type  INT          NOT NULL DEFAULT 1,       -- 1 = patient, 2 = family member
        medical    NVARCHAR(MAX) NULL,                    -- JSON: conditions, allergies, medicines, habits
        dental     NVARCHAR(MAX) NULL,                    -- JSON: past treatment, last visit, problems, hygiene
        updated_at DATETIME2    NOT NULL DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_dental_case_sheet PRIMARY KEY (doctor_id, patient_id, user_type),
        CONSTRAINT CK_dental_case_sheet_json CHECK (
            (medical IS NULL OR ISJSON(medical) = 1) AND (dental IS NULL OR ISJSON(dental) = 1))
    )
GO
