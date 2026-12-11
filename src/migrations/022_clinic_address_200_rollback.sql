-- =============================================================================
-- Rollback 022: clinic_address back to nvarchar(50)
-- =============================================================================
-- Refuses when an address is longer than 50 characters (it would be cut).
-- =============================================================================

IF EXISTS (SELECT 1 FROM dbo.clinics WHERE LEN(clinic_address) > 50)
    THROW 50000, 'Rollback 022: some clinic_address values are longer than 50 characters; shorten them first.', 1;
GO

ALTER TABLE dbo.clinics ALTER COLUMN clinic_address nvarchar(50) NULL;
GO
