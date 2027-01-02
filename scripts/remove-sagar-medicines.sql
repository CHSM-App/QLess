-- Undo scripts/add-sagar-medicines.sql: unlink all medicines from Dr. Sagar (mobile 8262878298).
DELETE dm FROM dbo.Doctor_Medicine dm
JOIN dbo.doctor_login d ON d.doctor_id = dm.doctor_id
WHERE d.mobile = '8262878298';
