-- Adds medicine types 20-23 (sheet headings that had no type; Orals items use Tablet). Ids must match the app's
-- MedicineType enum order (typeId = index + 1). Needs migration 023 first (ids 10-12 stay unused). Release the app version that knows
-- these ids FIRST. Safe to re-run: each row is skipped if the name or id already exists.
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @t TABLE (id INT, name NVARCHAR(50));
INSERT INTO @t VALUES (20, N'Moisturiser'), (21, N'Night Cream'), (22, N'Hair Care'), (23, N'Derma Range');

SET IDENTITY_INSERT dbo.Medicine_Type ON;
INSERT INTO dbo.Medicine_Type (medicine_type_id, Medi_Type_Name)
SELECT id, name FROM @t x
WHERE NOT EXISTS (SELECT 1 FROM dbo.Medicine_Type m
                  WHERE m.medicine_type_id = x.id OR m.Medi_Type_Name = x.name);
SET IDENTITY_INSERT dbo.Medicine_Type OFF;

COMMIT;
