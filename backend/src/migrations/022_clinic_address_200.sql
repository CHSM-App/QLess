-- =============================================================================
-- Migration 022: clinic_address nvarchar(50) -> nvarchar(200)
-- =============================================================================
-- Real addresses did not fit in 50 characters. The query parameter in
-- src/queries/doctors.js is widened to match.
-- =============================================================================

IF EXISTS (SELECT 1 FROM sys.columns
           WHERE object_id = OBJECT_ID('dbo.clinics') AND name = 'clinic_address' AND max_length < 400)
    ALTER TABLE dbo.clinics ALTER COLUMN clinic_address nvarchar(200) NULL;
GO
