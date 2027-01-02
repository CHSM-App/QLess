-- Undo add-demo-stock-ledger-9876000002.sql (clinic CL002 stock only).
SET XACT_ABORT ON;
BEGIN TRAN;
DELETE FROM Clinic_Stock_Movement WHERE clinic_id = 'CL002';
DELETE FROM Clinic_Medicine WHERE clinic_id = 'CL002';
DELETE FROM Doctor_Medicine WHERE doctor_id = 2 AND medicine_id IN (1,2,3,5);
COMMIT TRAN;
