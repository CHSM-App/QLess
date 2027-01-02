-- Rollback of 039_vendor_entry_purchase_link.sql
DROP INDEX IF EXISTS IX_vendor_entries_movement ON dbo.vendor_entries
GO
ALTER TABLE dbo.vendor_entries DROP COLUMN movement_id
GO
