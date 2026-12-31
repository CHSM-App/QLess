-- =============================================================================
-- Migration 038: stock movement vendor
-- =============================================================================
-- Optional supplier name on a purchase row (batch_no and expiry_date already
-- exist). Plain text, same as vendor_entries.vendor, so the names match.
-- =============================================================================

ALTER TABLE dbo.Clinic_Stock_Movement ADD vendor NVARCHAR(100) NULL
GO
