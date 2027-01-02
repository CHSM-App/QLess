-- =============================================================================
-- Migration 021: appointment_payments
-- =============================================================================
-- A record of what a patient paid (or still owes) for a visit: amount, mode and
-- status. Nothing is charged through the app; the doctor / receptionist notes
-- it on the prescription screen. One row per appointment, optional.
-- patient_id holds a family_members.member_id when user_type = 2, so it has no
-- foreign key (same as appointments).
-- =============================================================================

CREATE TABLE dbo.appointment_payments (
    payment_id     INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_appointment_payments PRIMARY KEY,
    appointment_id INT NOT NULL CONSTRAINT UQ_appointment_payments_appt UNIQUE,
    patient_id     INT NOT NULL,
    doctor_id      INT NOT NULL,
    amount         DECIMAL(10,2) NOT NULL CONSTRAINT CK_appointment_payments_amount CHECK (amount >= 0),
    mode           NVARCHAR(10) NOT NULL
        CONSTRAINT CK_appointment_payments_mode CHECK (mode IN ('cash', 'upi', 'card', 'other')),
    status         NVARCHAR(10) NOT NULL
        CONSTRAINT CK_appointment_payments_status CHECK (status IN ('paid', 'pending')),
    paid_at        DATETIME NULL,
    created_at     DATETIME NOT NULL CONSTRAINT DF_appointment_payments_created DEFAULT (GETDATE())
)
GO

CREATE NONCLUSTERED INDEX IX_appointment_payments_doctor
    ON dbo.appointment_payments (doctor_id, created_at)
GO
