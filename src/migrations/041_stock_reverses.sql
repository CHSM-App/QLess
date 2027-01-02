-- =============================================================================
-- Migration 041: Clinic_Stock_Movement.reverses_id
-- =============================================================================
-- Editing a purchase bill never changes its stock rows: the old rows are
-- cancelled by an equal and opposite row that points back at them
-- (reverses_id), and the corrected lines are saved as new rows.
-- =============================================================================

ALTER TABLE dbo.Clinic_Stock_Movement ADD reverses_id INT NULL
GO
CREATE NONCLUSTERED INDEX IX_stock_movement_reverses ON dbo.Clinic_Stock_Movement (reverses_id) WHERE reverses_id IS NOT NULL
GO
