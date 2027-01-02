IF COL_LENGTH('dbo.doctor_login', 'ai_enabled') IS NOT NULL
BEGIN
    ALTER TABLE dbo.doctor_login DROP CONSTRAINT DF_doctor_login_ai_enabled
    ALTER TABLE dbo.doctor_login DROP COLUMN ai_enabled
END
GO
