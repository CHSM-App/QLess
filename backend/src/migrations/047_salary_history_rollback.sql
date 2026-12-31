-- Rollback of 047: drops the rate history (months not yet saved go back to the current salary).
IF COL_LENGTH('dbo.receptionist', 'salary_history') IS NOT NULL
    ALTER TABLE dbo.receptionist DROP COLUMN salary_history
GO
