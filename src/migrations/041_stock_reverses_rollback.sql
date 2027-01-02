-- Rollback of 041_stock_reverses.sql
DROP INDEX IF EXISTS IX_stock_movement_reverses ON dbo.Clinic_Stock_Movement
GO
ALTER TABLE dbo.Clinic_Stock_Movement DROP COLUMN reverses_id
GO
