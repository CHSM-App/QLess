-- Link every Medicine_Master row to Dr. Sagar (mobile 8262878298). Safe to rerun.
-- Undo: scripts/remove-sagar-medicines.sql
DECLARE @doctor_id INT = (SELECT doctor_id FROM dbo.doctor_login WHERE mobile = '8262878298');
IF @doctor_id IS NULL BEGIN RAISERROR('Doctor 8262878298 not found', 16, 1); RETURN; END

INSERT INTO dbo.Doctor_Medicine (doctor_id, medicine_id)
SELECT @doctor_id, m.medicine_id
FROM dbo.Medicine_Master m
WHERE NOT EXISTS (SELECT 1 FROM dbo.Doctor_Medicine dm
                  WHERE dm.doctor_id = @doctor_id AND dm.medicine_id = m.medicine_id);

SELECT COUNT(*) AS linked FROM dbo.Doctor_Medicine WHERE doctor_id = @doctor_id;
