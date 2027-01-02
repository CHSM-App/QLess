-- =============================================================================
-- Migration 020: patient_photos
-- =============================================================================
-- Before / after / progress photos a doctor attaches to a patient (skin, wound,
-- dental ...). Tied to the patient, not one visit, so earlier photos show up
-- at the next visit. patient_id holds a family_members.member_id when
-- user_type = 2, so it has no foreign key (same as appointments).
-- =============================================================================

CREATE TABLE dbo.patient_photos (
    photo_id       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_patient_photos PRIMARY KEY,
    patient_id     INT NOT NULL,
    user_type      INT NULL,
    doctor_id      INT NOT NULL,
    appointment_id INT NULL,
    label          NVARCHAR(10) NOT NULL
        CONSTRAINT CK_patient_photos_label CHECK (label IN ('before', 'after', 'progress')),
    body_area      NVARCHAR(50) NULL,
    note           NVARCHAR(500) NULL,
    file_path      NVARCHAR(300) NOT NULL,
    taken_at       DATETIME NOT NULL CONSTRAINT DF_patient_photos_taken DEFAULT (GETDATE())
)
GO

CREATE NONCLUSTERED INDEX IX_patient_photos_patient_doctor
    ON dbo.patient_photos (patient_id, doctor_id, taken_at)
GO
