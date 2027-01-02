-- =============================================================================
-- Migration 017: whatsapp
-- =============================================================================
-- WhatsApp Cloud API (src/wa/): message log, contacts / opt-in, and the
-- 7-day prescription links behind https://qless.vengurlatech.com/p/<code>.
-- All timestamps UTC (SYSUTCDATETIME).
-- wamid is unique only once set (queued rows have none yet), and an
-- appointment can hold one reminder row only — that index is what stops a
-- reminder ever going out twice (src/wa/reminderJob.js).
-- Rollback: 017_whatsapp_rollback.sql
-- =============================================================================

IF OBJECT_ID('dbo.wa_messages') IS NULL
CREATE TABLE dbo.wa_messages (
    id               bigint IDENTITY(1, 1) NOT NULL CONSTRAINT PK_wa_messages PRIMARY KEY,
    wamid            varchar(200) NULL,
    project          varchar(30) NOT NULL CONSTRAINT DF_wa_messages_project DEFAULT ('qless'),
    direction        char(3) NOT NULL CONSTRAINT CK_wa_messages_direction CHECK (direction IN ('OUT', 'IN')),
    wa_number        varchar(20) NOT NULL,
    clinic_id        nvarchar(50) NULL,
    appointment_id   int NULL,
    prescription_id  int NULL,
    purpose          varchar(30) NOT NULL CONSTRAINT CK_wa_messages_purpose CHECK (purpose IN ('otp', 'prescription', 'reminder', 'inbound')),
    msg_type         varchar(30) NULL,
    template_name    varchar(200) NULL,
    body             nvarchar(max) NULL,
    status           varchar(20) NOT NULL CONSTRAINT CK_wa_messages_status
                         CHECK (status IN ('queued', 'accepted', 'sent', 'delivered', 'read', 'failed', 'received')),
    error_code       int NULL,
    error_text       nvarchar(500) NULL,
    billable         bit NULL,
    pricing_category varchar(30) NULL,
    created_at       datetime2 NOT NULL CONSTRAINT DF_wa_messages_created_at DEFAULT (SYSUTCDATETIME()),
    updated_at       datetime2 NULL,
    sent_at          datetime2 NULL,
    delivered_at     datetime2 NULL,
    read_at          datetime2 NULL,
    failed_at        datetime2 NULL
);
GO

CREATE UNIQUE INDEX UX_wa_messages_wamid ON dbo.wa_messages (wamid) WHERE wamid IS NOT NULL;
CREATE UNIQUE INDEX UX_wa_messages_reminder ON dbo.wa_messages (appointment_id)
    WHERE purpose = 'reminder' AND appointment_id IS NOT NULL;
CREATE INDEX IX_wa_messages_appointment ON dbo.wa_messages (appointment_id, purpose);
CREATE INDEX IX_wa_messages_number ON dbo.wa_messages (wa_number, created_at);
CREATE INDEX IX_wa_messages_created ON dbo.wa_messages (created_at);
GO

IF OBJECT_ID('dbo.wa_contacts') IS NULL
CREATE TABLE dbo.wa_contacts (
    wa_number        varchar(20) NOT NULL CONSTRAINT PK_wa_contacts PRIMARY KEY,
    profile_name     nvarchar(200) NULL,
    whatsapp_opt_in  bit NOT NULL CONSTRAINT DF_wa_contacts_opt_in DEFAULT (0),
    opt_in_at        datetime2 NULL,
    opt_in_source    nvarchar(100) NULL,
    last_inbound_at  datetime2 NULL
);
GO

IF OBJECT_ID('dbo.wa_prescription_links') IS NULL
CREATE TABLE dbo.wa_prescription_links (
    code             varchar(64) NOT NULL CONSTRAINT PK_wa_prescription_links PRIMARY KEY,
    prescription_id  int NOT NULL,
    wa_number        varchar(20) NOT NULL,
    created_at       datetime2 NOT NULL CONSTRAINT DF_wa_prescription_links_created_at DEFAULT (SYSUTCDATETIME()),
    expires_at       datetime2 NOT NULL,
    opened_count     int NOT NULL CONSTRAINT DF_wa_prescription_links_opened DEFAULT (0),
    last_opened_at   datetime2 NULL
);
GO

CREATE INDEX IX_wa_prescription_links_created ON dbo.wa_prescription_links (created_at);
GO
