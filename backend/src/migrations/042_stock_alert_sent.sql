-- =============================================================================
-- Migration 042: Clinic_Stock_Alert
-- =============================================================================
-- Remembers which stock push was already sent, so each alert goes out once:
--   kind 'expiry': per purchase row (ref_id = movement_id) and tier
--                  (90, 60, 30, 15, 7, 0 = expires today, -1 = expired)
--   kind 'low'   : per medicine (ref_id = 0, tier 0); the row is deleted when the
--                  stock is back above the reorder level, so the next dip alerts again
-- =============================================================================

CREATE TABLE dbo.Clinic_Stock_Alert (
    alert_id    INT IDENTITY(1,1) PRIMARY KEY,
    clinic_id   NVARCHAR(50) NOT NULL,
    medicine_id INT          NOT NULL,
    kind        VARCHAR(10)  NOT NULL,
    ref_id      INT          NOT NULL,
    tier        INT          NOT NULL,
    sent_at     DATETIME     NOT NULL DEFAULT GETDATE()
)
GO
CREATE UNIQUE INDEX UX_stock_alert ON dbo.Clinic_Stock_Alert (clinic_id, medicine_id, kind, ref_id, tier)
GO
