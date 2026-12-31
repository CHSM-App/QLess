-- =============================================================================
-- Migration 043: vendor_entries.payment_mode
-- =============================================================================
-- How a vendor payment was made (cash / upi / card / bank), so the clinic
-- cashbook can show it as money out. NULL = not recorded (older payments).
-- =============================================================================

ALTER TABLE dbo.vendor_entries ADD payment_mode NVARCHAR(10) NULL
GO
