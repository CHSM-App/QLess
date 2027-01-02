-- =============================================================================
-- Migration 036: staff payroll (receptionists)
-- =============================================================================
-- Monthly salary sheet and advances for a clinic's receptionists, as in the hotel app.
-- receptionist.monthly_salary  = the default base pay for a month.
-- staff_salary_entries         = one row per receptionist per month:
--                                base + bonus - deductions - advance recovered = net.
-- staff_salary_advances        = money handed over ahead of salary; recovered through a
--                                month's entry.
-- Nothing is a second set of books: paying a salary or giving an advance writes an
-- ordinary clinic_expenses row (category "Staff salary"), so Expenses and the Cashbook
-- count it once. clinic_expenses.salary_entry_id / salary_advance_id mark those rows and
-- the unique indexes stop one salary or advance being booked twice.
-- =============================================================================

ALTER TABLE dbo.receptionist ADD monthly_salary DECIMAL(10,2) NOT NULL
    CONSTRAINT DF_receptionist_salary DEFAULT (0) CONSTRAINT CK_receptionist_salary CHECK (monthly_salary >= 0)
GO

CREATE TABLE dbo.staff_salary_entries (
    entry_id          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_staff_salary_entries PRIMARY KEY,
    doctor_id         INT NOT NULL,
    clinic_id         NVARCHAR(50) NOT NULL,
    recep_id          INT NOT NULL,
    period            DATE NOT NULL,           -- first day of the month the salary is for
    base_salary       DECIMAL(10,2) NOT NULL CONSTRAINT CK_staff_salary_base CHECK (base_salary >= 0),
    bonus             DECIMAL(10,2) NOT NULL CONSTRAINT DF_staff_salary_bonus DEFAULT (0) CONSTRAINT CK_staff_salary_bonus CHECK (bonus >= 0),
    deductions        DECIMAL(10,2) NOT NULL CONSTRAINT DF_staff_salary_ded DEFAULT (0) CONSTRAINT CK_staff_salary_ded CHECK (deductions >= 0),
    advance_recovered DECIMAL(10,2) NOT NULL CONSTRAINT DF_staff_salary_rec DEFAULT (0) CONSTRAINT CK_staff_salary_rec CHECK (advance_recovered >= 0),
    net_amount        DECIMAL(10,2) NOT NULL CONSTRAINT CK_staff_salary_net CHECK (net_amount >= 0),
    notes             NVARCHAR(200) NULL,
    created_at        DATETIME NOT NULL CONSTRAINT DF_staff_salary_created DEFAULT (GETDATE())
)
GO
CREATE UNIQUE INDEX UQ_staff_salary_month ON dbo.staff_salary_entries (recep_id, period)
GO
CREATE INDEX IX_staff_salary_clinic ON dbo.staff_salary_entries (doctor_id, clinic_id, period)
GO

CREATE TABLE dbo.staff_salary_advances (
    advance_id   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_staff_salary_advances PRIMARY KEY,
    doctor_id    INT NOT NULL,
    clinic_id    NVARCHAR(50) NOT NULL,
    recep_id     INT NOT NULL,
    advance_date DATE NOT NULL,
    amount       DECIMAL(10,2) NOT NULL CONSTRAINT CK_staff_advance_amount CHECK (amount > 0),
    reason       NVARCHAR(200) NULL,
    created_at   DATETIME NOT NULL CONSTRAINT DF_staff_advance_created DEFAULT (GETDATE())
)
GO
CREATE INDEX IX_staff_advance_recep ON dbo.staff_salary_advances (recep_id, advance_date)
GO

ALTER TABLE dbo.clinic_expenses ADD
    salary_entry_id   INT NULL CONSTRAINT FK_expense_salary_entry REFERENCES dbo.staff_salary_entries (entry_id),
    salary_advance_id INT NULL CONSTRAINT FK_expense_salary_advance REFERENCES dbo.staff_salary_advances (advance_id)
GO
CREATE UNIQUE INDEX UQ_expense_salary_entry ON dbo.clinic_expenses (salary_entry_id) WHERE salary_entry_id IS NOT NULL
GO
CREATE UNIQUE INDEX UQ_expense_salary_advance ON dbo.clinic_expenses (salary_advance_id) WHERE salary_advance_id IS NOT NULL
GO
