-- Rollback of 040_purchase_bill_group.sql
DROP INDEX IF EXISTS IX_vendor_entries_bill_group ON dbo.vendor_entries
GO
DROP INDEX IF EXISTS IX_stock_movement_bill_group ON dbo.Clinic_Stock_Movement
GO
ALTER TABLE dbo.vendor_entries DROP COLUMN bill_group
GO
ALTER TABLE dbo.Clinic_Stock_Movement DROP COLUMN bill_group, invoice_no
GO
