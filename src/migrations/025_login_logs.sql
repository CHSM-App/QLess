-- =============================================================================
-- Migration 025: login_logs
-- =============================================================================
-- One row per successful login (/login/Createlogin): who, from which IP, and the
-- device string the app sent. Insert-only. RefreshTokens cannot serve as history
-- because it is revoked on every login and trimmed to 5 rows per mobile.
-- =============================================================================

CREATE TABLE dbo.login_logs (
    id          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_login_logs PRIMARY KEY,
    mobile      NVARCHAR(50)  NOT NULL,
    role_id     INT           NULL,
    ip_address  NVARCHAR(64)  NULL,
    device_info NVARCHAR(500) NULL,  -- sent by the app (platform + build)
    user_agent  NVARCHAR(500) NULL,
    created_at  DATETIME2     NOT NULL CONSTRAINT DF_login_logs_created DEFAULT (SYSUTCDATETIME())
)
GO

CREATE NONCLUSTERED INDEX IX_login_logs_mobile
    ON dbo.login_logs (mobile, created_at DESC)
GO
