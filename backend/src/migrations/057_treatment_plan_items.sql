-- =============================================================================
-- Migration 057: dentist treatment plan, one row per procedure of the patient's running case
-- A case ends when the doctor ticks "Treatment completed": its rows get closed = 1 and the next visit starts empty.
-- Roll back: 057_treatment_plan_items_rollback.sql
-- =============================================================================
IF OBJECT_ID('dbo.treatment_plan_items', 'U') IS NULL
    CREATE TABLE dbo.treatment_plan_items (
        item_id      INT IDENTITY(1,1) PRIMARY KEY,
        doctor_id    INT           NOT NULL,
        patient_id   INT           NOT NULL,
        user_type    INT           NOT NULL DEFAULT 1,
        sort_order   INT           NOT NULL DEFAULT 0,
        tooth        NVARCHAR(3)   NOT NULL,          -- FDI number, or 'All'
        surfaces     NVARCHAR(20)  NULL,              -- e.g. 'O,D'
        procedure_name NVARCHAR(100) NOT NULL,
        visits_total INT           NOT NULL DEFAULT 1,
        visits_done  INT           NOT NULL DEFAULT 0,
        fee          DECIMAL(10,2) NOT NULL DEFAULT 0,
        discount     DECIMAL(10,2) NOT NULL DEFAULT 0,
        paid         DECIMAL(10,2) NOT NULL DEFAULT 0,   -- received so far for this procedure
        status       NVARCHAR(10)  NOT NULL DEFAULT 'Planned',
        notes        NVARCHAR(300) NULL,
        closed       BIT           NOT NULL DEFAULT 0,
        updated_at   DATETIME2     NOT NULL DEFAULT SYSUTCDATETIME(),
        CONSTRAINT CK_tpi_status CHECK (status IN ('Planned', 'Ongoing', 'Done')),
        CONSTRAINT CK_tpi_money  CHECK (fee >= 0 AND discount >= 0 AND discount <= fee AND paid >= 0 AND paid <= fee - discount),
        CONSTRAINT CK_tpi_visits CHECK (visits_total >= 1 AND visits_done >= 0 AND visits_done <= visits_total)
    )
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_tpi_patient' AND object_id = OBJECT_ID('dbo.treatment_plan_items'))
    CREATE INDEX IX_tpi_patient ON dbo.treatment_plan_items (doctor_id, patient_id, user_type, closed)
GO
