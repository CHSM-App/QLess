-- =============================================================================
-- Migration 044: receptionist_clinic  (a receptionist can work in several clinics)
-- =============================================================================
-- One row per (receptionist, clinic) the doctor has put them in. receptionist.clinic_id
-- stays as the "home" clinic (the one the login opens first); this table is the full list.
-- The pay is still ONE number on the receptionist (monthly_salary). Existing receptionists
-- are copied in with their current clinic, so nothing changes for them.
-- =============================================================================

CREATE TABLE dbo.receptionist_clinic (
    recep_id  INT NOT NULL,
    clinic_id NVARCHAR(50) NOT NULL,
    CONSTRAINT PK_receptionist_clinic PRIMARY KEY (recep_id, clinic_id),
    CONSTRAINT FK_receptionist_clinic_recep  FOREIGN KEY (recep_id)  REFERENCES dbo.receptionist (recep_id),
    CONSTRAINT FK_receptionist_clinic_clinic FOREIGN KEY (clinic_id) REFERENCES dbo.clinics (clinic_id)
)
GO

INSERT INTO dbo.receptionist_clinic (recep_id, clinic_id)
SELECT recep_id, clinic_id FROM dbo.receptionist r
WHERE clinic_id IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.clinics c WHERE c.clinic_id = r.clinic_id)
GO
