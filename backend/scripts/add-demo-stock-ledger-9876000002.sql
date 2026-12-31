-- Demo medicine stock ledger for the doctor with mobile 9876000002
-- (doctor_id 2, clinic CL002): 4 medicines with a month of purchases,
-- given/injected, adjustments and returns, so the ledger screen has history.
-- Dates are relative to the day it runs. Stops if CL002 already has stock items.
-- Undo: scripts/remove-demo-stock-ledger-9876000002.sql

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @doctor INT = 2, @clinic NVARCHAR(50) = 'CL002';

IF NOT EXISTS (SELECT 1 FROM doctor_login WHERE doctor_id = @doctor AND clinic_id = @clinic AND mobile = '9876000002')
BEGIN RAISERROR('Doctor 2 / CL002 / 9876000002 not found', 16, 1); ROLLBACK TRAN; RETURN; END
IF EXISTS (SELECT 1 FROM Clinic_Medicine WHERE clinic_id = @clinic)
BEGIN RAISERROR('CL002 already has stock items', 16, 1); ROLLBACK TRAN; RETURN; END

-- medicine_id 1 Paracetamol, 2 Cetirizine, 3 Amoxicillin, 5 dolo 600
DECLARE @m TABLE (id INT PRIMARY KEY, unit NVARCHAR(20), reorder DECIMAL(10,2), price DECIMAL(10,2));
INSERT INTO @m VALUES (1,N'tablet',50,2), (2,N'tablet',130,2), (3,N'bottle',5,95), (5,N'tablet',40,3);

INSERT INTO Doctor_Medicine (doctor_id, medicine_id, is_active)
SELECT @doctor, i.id, 1 FROM @m i
WHERE NOT EXISTS (SELECT 1 FROM Doctor_Medicine d WHERE d.doctor_id = @doctor AND d.medicine_id = i.id);

INSERT INTO Clinic_Medicine (clinic_id, medicine_id, unit, reorder_level, sale_price)
SELECT @clinic, id, unit, reorder, price FROM @m;

-- (medicine, qty, reason, unit_cost, note, days ago)
DECLARE @mv TABLE (id INT, qty DECIMAL(10,2), reason VARCHAR(20), cost DECIMAL(10,2), note NVARCHAR(200), ago INT);
INSERT INTO @mv VALUES
 (1, 300,'purchase',1.2,N'Opening stock',30), (1,-40,'dispense',NULL,N'Given to patients',25),
 (1,-35,'dispense',NULL,N'Given to patients',18), (1,-5,'adjust',NULL,N'Count mismatch',12),
 (1, 200,'purchase',1.2,N'Purchase - Invoice 118',10), (1,-60,'dispense',NULL,N'Given to patients',6),
 (1,-45,'dispense',NULL,N'Given to patients',2), (1, 5,'return',NULL,N'Returned by patient',1),

 (2, 200,'purchase',1,N'Opening stock',30), (2,-30,'dispense',NULL,N'Given to patients',22),
 (2,-25,'dispense',NULL,N'Given to patients',14), (2,-20,'dispense',NULL,N'Given to patients',7),
 (2,-3,'adjust',NULL,N'Damaged strip',5),

 (3, 12,'purchase',70,N'Opening stock',30), (3,-4,'dispense',NULL,N'Given to patients',20),
 (3,-3,'dispense',NULL,N'Given to patients',12), (3, 6,'purchase',70,N'Purchase - Invoice 121',9),
 (3,-5,'dispense',NULL,N'Given to patients',4), (3,-7,'dispense',NULL,N'Given to patients',1),

 (5, 150,'purchase',2,N'Opening stock',28), (5,-50,'dispense',NULL,N'Given to patients',15),
 (5,-40,'dispense',NULL,N'Given to patients',5);

INSERT INTO Clinic_Stock_Movement (clinic_id, medicine_id, qty, reason, unit_cost, note, created_by_id, created_by_role, created_at)
SELECT @clinic, id, qty, reason, cost, note, @doctor, 1, DATEADD(DAY, -ago, GETDATE()) FROM @mv;

COMMIT TRAN;

SELECT m.medicine_name, cm.unit, SUM(s.qty) AS balance, cm.reorder_level
FROM Clinic_Medicine cm
JOIN Medicine_Master m ON m.medicine_id = cm.medicine_id
JOIN Clinic_Stock_Movement s ON s.clinic_id = cm.clinic_id AND s.medicine_id = cm.medicine_id
WHERE cm.clinic_id = @clinic GROUP BY m.medicine_name, cm.unit, cm.reorder_level;
