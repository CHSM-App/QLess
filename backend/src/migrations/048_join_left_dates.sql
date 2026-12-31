-- =============================================================================
-- Migration 048: joined / left dates for part-month pay (same as the hotel app)
-- =============================================================================
-- joining_date  first day on payroll (NULL = unknown: paid for every month)
-- left_date     last day worked; set when the receptionist is removed ("Mark as left").
-- The month they joined or left in is paid pro rata: days on payroll / days in the month.
-- Roll back: 048_join_left_dates_rollback.sql
-- =============================================================================

IF COL_LENGTH('dbo.receptionist', 'joining_date') IS NULL
    ALTER TABLE dbo.receptionist ADD joining_date DATE NULL
GO
IF COL_LENGTH('dbo.receptionist', 'left_date') IS NULL
    ALTER TABLE dbo.receptionist ADD left_date DATE NULL
GO
