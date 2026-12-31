-- =============================================================================
-- Migration 040: purchase bill group
-- =============================================================================
-- One supplier invoice with several medicines: its stock rows share a
-- bill_group (a UUID made by the app, which also dedupes a re-sent save), and
-- its vendor-ledger bill / payments carry the same bill_group. Single-medicine
-- purchases keep bill_group NULL and link by movement_id (migration 039).
-- =============================================================================

ALTER TABLE dbo.Clinic_Stock_Movement ADD bill_group UNIQUEIDENTIFIER NULL, invoice_no NVARCHAR(50) NULL
GO
ALTER TABLE dbo.vendor_entries ADD bill_group UNIQUEIDENTIFIER NULL
GO
CREATE NONCLUSTERED INDEX IX_stock_movement_bill_group ON dbo.Clinic_Stock_Movement (bill_group) WHERE bill_group IS NOT NULL
GO
CREATE NONCLUSTERED INDEX IX_vendor_entries_bill_group ON dbo.vendor_entries (bill_group) WHERE bill_group IS NOT NULL
GO
