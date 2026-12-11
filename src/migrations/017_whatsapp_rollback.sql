-- =============================================================================
-- Rollback 017: whatsapp — drops the three wa_* tables (and their indexes).
-- Set WA_ENABLED=false first; back up wa_messages if the log matters.
-- =============================================================================

IF OBJECT_ID('dbo.wa_prescription_links') IS NOT NULL DROP TABLE dbo.wa_prescription_links;
IF OBJECT_ID('dbo.wa_contacts') IS NOT NULL DROP TABLE dbo.wa_contacts;
IF OBJECT_ID('dbo.wa_messages') IS NOT NULL DROP TABLE dbo.wa_messages;
GO
