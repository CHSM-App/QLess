-- =============================================================================
-- Migration 047: pay-rate history (same as the hotel app)
-- =============================================================================
-- A new monthly salary applies from the month it is set; earlier months keep the old rate.
-- salary_history is JSON: [{"before":"2026-12-01","salary":12000}] = "that rate applied to months
-- before 2026-12-01". NULL = the salary was never changed. Roll back: 047_salary_history_rollback.sql
-- =============================================================================

IF COL_LENGTH('dbo.receptionist', 'salary_history') IS NULL
    ALTER TABLE dbo.receptionist ADD salary_history NVARCHAR(MAX) NULL
GO
