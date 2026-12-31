-- Undo add-demo-batches-vendors-9876000002.sql (the "Demo batch" purchases and their vendor entries only).
SET XACT_ABORT ON;
BEGIN TRAN;
DELETE FROM vendor_entries WHERE clinic_id = 'CL002'
  AND movement_id IN (SELECT movement_id FROM Clinic_Stock_Movement WHERE clinic_id = 'CL002' AND note LIKE N'Demo batch%');
DELETE FROM Clinic_Stock_Movement WHERE clinic_id = 'CL002' AND note LIKE N'Demo batch%';
COMMIT TRAN;
