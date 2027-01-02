-- Rollback of 048: drops the joined / left dates (part-month pay goes back to the full salary).
IF COL_LENGTH('dbo.receptionist', 'joining_date') IS NOT NULL
    ALTER TABLE dbo.receptionist DROP COLUMN joining_date
GO
IF COL_LENGTH('dbo.receptionist', 'left_date') IS NOT NULL
    ALTER TABLE dbo.receptionist DROP COLUMN left_date
GO
