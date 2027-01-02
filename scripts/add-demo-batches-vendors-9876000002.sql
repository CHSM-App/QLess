-- Demo batches / expiry / vendors for the doctor with mobile 9876000002
-- (doctor_id 2, clinic CL002). Adds 5 purchases on top of the stock from
-- add-demo-stock-ledger-9876000002.sql: some expiring soon, one expired, some
-- with a vendor bill (paid / partial / unpaid) and one with no vendor at all.
-- Needs migrations 037, 038 and 039 applied. Notes start "Demo batch" so the
-- undo can find them: scripts/remove-demo-batches-vendors-9876000002.sql

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @doctor INT = 2, @clinic NVARCHAR(50) = 'CL002';

IF NOT EXISTS (SELECT 1 FROM doctor_login WHERE doctor_id = @doctor AND clinic_id = @clinic AND mobile = '9876000002')
BEGIN RAISERROR('Doctor 2 / CL002 / 9876000002 not found', 16, 1); ROLLBACK TRAN; RETURN; END
IF COL_LENGTH('dbo.Clinic_Stock_Movement', 'vendor') IS NULL OR COL_LENGTH('dbo.vendor_entries', 'movement_id') IS NULL
BEGIN RAISERROR('Run migrations 037, 038 and 039 first', 16, 1); ROLLBACK TRAN; RETURN; END
IF (SELECT COUNT(*) FROM Clinic_Medicine WHERE clinic_id = @clinic AND medicine_id IN (1,2,3,5)) < 4
BEGIN RAISERROR('Run add-demo-stock-ledger-9876000002.sql first (CL002 stock items missing)', 16, 1); ROLLBACK TRAN; RETURN; END
IF EXISTS (SELECT 1 FROM Clinic_Stock_Movement WHERE clinic_id = @clinic AND note LIKE N'Demo batch%')
BEGIN RAISERROR('Demo batches already added', 16, 1); ROLLBACK TRAN; RETURN; END

-- medicine, qty, price, batch, days until expiry, vendor, paid, days ago
DECLARE @p TABLE (med INT, qty DECIMAL(10,2), cost DECIMAL(10,2), batch NVARCHAR(50), exp_in INT,
                  vendor NVARCHAR(100), paid DECIMAL(10,2), ago INT);
INSERT INTO @p VALUES
 (1, 400, 1.2, N'PCM-A1',  20,  N'ABC Pharma',           480, 9),   -- expires soon, paid
 (1, 300, 1.3, N'PCM-B2',  425, N'MediCare Distributors', 150, 4),   -- partly paid
 (2, 300, 1.0, N'CTZ-77', -10,  N'ABC Pharma',             0, 8),   -- already expired, unpaid
 (3,  30, 72,  N'AMX-310', 240, N'Sun Wholesale',          0, 3),   -- unpaid
 (5,  40, NULL, N'DOLO-9', NULL, NULL,                     0, 1);   -- no vendor, no expiry, no bill

DECLARE @ids TABLE (movement_id INT, batch NVARCHAR(50));

INSERT INTO Clinic_Stock_Movement (clinic_id, medicine_id, qty, reason, unit_cost, batch_no, expiry_date, vendor,
                                   note, created_by_id, created_by_role, created_at)
OUTPUT inserted.movement_id, inserted.batch_no INTO @ids
SELECT @clinic, med, qty, 'purchase', cost, batch, DATEADD(DAY, exp_in, CAST(GETDATE() AS DATE)), vendor,
       N'Demo batch ' + batch, @doctor, 1, DATEADD(DAY, -ago, GETDATE())
FROM @p;

INSERT INTO vendor_entries (doctor_id, clinic_id, vendor, entry_date, kind, amount, ref_no, note, movement_id)
SELECT @doctor, @clinic, p.vendor, CAST(DATEADD(DAY, -p.ago, GETDATE()) AS DATE), 'bill',
       ROUND(p.qty * p.cost, 2), p.batch, N'Stock purchase', i.movement_id
FROM @p p JOIN @ids i ON i.batch = p.batch
WHERE p.vendor IS NOT NULL AND p.cost > 0;

INSERT INTO vendor_entries (doctor_id, clinic_id, vendor, entry_date, kind, amount, ref_no, note, movement_id)
SELECT @doctor, @clinic, p.vendor, CAST(DATEADD(DAY, -p.ago, GETDATE()) AS DATE), 'payment',
       p.paid, NULL, N'Paid with stock purchase', i.movement_id
FROM @p p JOIN @ids i ON i.batch = p.batch
WHERE p.vendor IS NOT NULL AND p.paid > 0;

COMMIT TRAN;

SELECT vendor, SUM(CASE WHEN kind = 'bill' THEN amount END) AS billed,
       SUM(CASE WHEN kind = 'payment' THEN amount END) AS paid
FROM vendor_entries WHERE clinic_id = @clinic AND movement_id IS NOT NULL GROUP BY vendor;
