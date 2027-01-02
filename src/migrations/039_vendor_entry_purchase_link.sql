-- =============================================================================
-- Migration 039: vendor_entries.movement_id
-- =============================================================================
-- A bill / payment that came from a stock purchase points at that purchase
-- (Clinic_Stock_Movement.movement_id), so editing the purchase's vendor or
-- payment status rewrites just its own entries. NULL = typed in by hand.
-- =============================================================================

ALTER TABLE dbo.vendor_entries ADD movement_id INT NULL
GO
CREATE NONCLUSTERED INDEX IX_vendor_entries_movement ON dbo.vendor_entries (movement_id) WHERE movement_id IS NOT NULL
GO
