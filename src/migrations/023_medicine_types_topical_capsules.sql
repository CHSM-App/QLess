-- Adds medicine types 13-19 (ids 10-12 are intentionally unused: they were added and removed again). Ids must match the app's MedicineType enum order
-- (typeId = index + 1). Release the app version that knows these ids FIRST.
-- Safe to re-run: each row is skipped if the name or id already exists.
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @t TABLE (id INT, name NVARCHAR(50));
INSERT INTO @t VALUES
  (13, N'Serums'), (14, N'Sunscreen'),
  (15, N'Face Wash'), (16, N'Shampoo'), (17, N'Soaps'), (18, N'Lip Balm'), (19, N'Hair Colour');

SET IDENTITY_INSERT dbo.Medicine_Type ON;
INSERT INTO dbo.Medicine_Type (medicine_type_id, Medi_Type_Name)
SELECT id, name FROM @t x
WHERE NOT EXISTS (SELECT 1 FROM dbo.Medicine_Type m
                  WHERE m.medicine_type_id = x.id OR m.Medi_Type_Name = x.name);
SET IDENTITY_INSERT dbo.Medicine_Type OFF;

COMMIT;
