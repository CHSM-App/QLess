-- =============================================================================
-- Migration 037: vendor_entries
-- =============================================================================
-- Vendor / supplier ledger: a bill raises what the clinic owes, a payment
-- lowers it. One row per bill or payment; the balance is worked out on read.
-- =============================================================================

CREATE TABLE dbo.vendor_entries (
    entry_id   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_vendor_entries PRIMARY KEY,
    doctor_id  INT NOT NULL,
    clinic_id  NVARCHAR(50) NOT NULL,
    vendor     NVARCHAR(100) NOT NULL,
    entry_date DATE NOT NULL,
    kind       NVARCHAR(7) NOT NULL CONSTRAINT CK_vendor_entries_kind CHECK (kind IN ('bill', 'payment')),
    amount     DECIMAL(10,2) NOT NULL CONSTRAINT CK_vendor_entries_amount CHECK (amount > 0),
    ref_no     NVARCHAR(50) NULL,
    note       NVARCHAR(200) NULL,
    created_at DATETIME NOT NULL CONSTRAINT DF_vendor_entries_created DEFAULT (GETDATE())
)
GO
CREATE NONCLUSTERED INDEX IX_vendor_entries_clinic ON dbo.vendor_entries (doctor_id, clinic_id, vendor, entry_date)
GO
