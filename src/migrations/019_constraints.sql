-- =============================================================================
-- Migration 019: constraints
-- =============================================================================
-- The schema had almost no foreign keys, and doctor_login, receptionist, Gender,
-- role and Relations had no primary key, so nothing could reference them.
-- This adds the missing keys plus CHECKs for value domains the code relies on.
--
-- Every rule is checked against the existing rows FIRST. If any row breaks
-- one, nothing is changed and the error lists each rule with its bad-row
-- count: fix those rows, then rerun. Each ADD is skipped when the constraint
-- already exists, so a rerun after a partial failure is safe.
--
-- Deliberately NOT constrained:
--  * appointments / patient_records / reviews / medical_reports .patient_id:
--    holds a family_members.member_id when user_type = 2.
--  * clinic_id FKs other than doctor_login / receptionist: the column is
--    nvarchar(20) or varchar, clinics.clinic_id is nvarchar(50), and an FK
--    needs the same type. Widen those columns first.
--  * doctor_queue.slot_id / current_patient_id: default 0, not a real row.
--  * wa_* tables: message log, must survive the rows it mentions.
--  * slot end_time > start_time: a slot may run past midnight.
-- =============================================================================

DECLARE @rules TABLE (
    seq  int IDENTITY,
    name sysname,
    tbl  sysname,
    def  nvarchar(400),   -- text after ADD CONSTRAINT <name>
    bad  nvarchar(400)    -- WHERE clause matching rows that break the rule (alias c)
);

-- Primary keys (before the FKs that reference them)
INSERT @rules (name, tbl, def, bad)
SELECT 'PK_' + t, t, 'PRIMARY KEY CLUSTERED (' + col + ')',
       'c.' + col + ' IN (SELECT ' + col + ' FROM dbo.' + t + ' GROUP BY ' + col + ' HAVING COUNT(*) > 1)'
FROM (VALUES ('doctor_login', 'doctor_id'), ('receptionist', 'recep_id'),
             ('Gender', 'gender_id'), ('role', 'role_id'), ('Relations', 'relation_id')) v(t, col);

-- Foreign keys: child.col -> parent.ref_col
INSERT @rules (name, tbl, def, bad)
SELECT name, t, 'FOREIGN KEY (' + col + ') REFERENCES dbo.' + ref + ' (' + ref_col + ')',
       'c.' + col + ' IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.' + ref + ' p WHERE p.' + ref_col + ' = c.' + col + ')'
FROM (VALUES
    ('FK_appointments_doctor',             'appointments',          'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_appointments_queue',              'appointments',          'queue_id',         'doctor_queue',      'queue_id'),
    ('FK_appointments_slot',               'appointments',          'slot_id',          'doctor_time_slots', 'slot_id'),
    ('FK_doctor_availability_doctor',      'doctor_availability',   'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_doctor_leave_doctor',             'doctor_leave',          'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_doctor_queue_doctor',             'doctor_queue',          'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_doctor_timing_doctor',            'doctor_timing',         'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_doctor_unavailability_doctor',    'doctor_unavailability', 'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_Doctor_Medicine_doctor',          'Doctor_Medicine',       'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_favorite_doctors_patient',        'favorite_doctors',      'patient_id',       'Patients',          'patient_id'),
    ('FK_favorite_doctors_doctor',         'favorite_doctors',      'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_family_members_family',           'family_members',        'family_id',        'Patients',          'patient_id'),
    ('FK_family_members_gender',           'family_members',        'Gender_id',        'Gender',            'gender_id'),
    ('FK_family_members_relation',         'family_members',        'relation_id',      'Relations',         'relation_id'),
    ('FK_notifications_patient',           'notifications',         'patient_id',       'Patients',          'patient_id'),
    ('FK_patient_records_doctor',          'patient_records',       'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_patient_records_appointment',     'patient_records',       'appointment_id',   'appointments',      'appointment_id'),
    ('FK_Patients_gender',                 'Patients',              'gender_id',        'Gender',            'gender_id'),
    ('FK_Patients_blood_group',            'Patients',              'blood_group_id',   'blood_groups',      'blood_group_id'),
    ('FK_Patients_role',                   'Patients',              'role_id',          'role',              'role_id'),
    ('FK_Medicine_Master_type',            'Medicine_Master',       'medicine_type_id', 'Medicine_Type',     'medicine_type_id'),
    ('FK_receptionist_doctor',             'receptionist',          'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_receptionist_clinic',             'receptionist',          'clinic_id',        'clinics',           'clinic_id'),
    ('FK_receptionist_gender',             'receptionist',          'gender_id',        'Gender',            'gender_id'),
    ('FK_receptionist_role',               'receptionist',          'role_id',          'role',              'role_id'),
    ('FK_doctor_login_clinic',             'doctor_login',          'clinic_id',        'clinics',           'clinic_id'),
    ('FK_doctor_login_gender',             'doctor_login',          'gender_id',        'Gender',            'gender_id'),
    ('FK_doctor_login_role',               'doctor_login',          'role_id',          'role',              'role_id'),
    ('FK_clinics_doctor',                  'clinics',               'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_reviews_appointment',             'reviews',               'appointment_id',   'appointments',      'appointment_id'),
    ('FK_reviews_doctor',                  'reviews',               'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_medical_reports_doctor',          'medical_reports',       'doctor_id',        'doctor_login',      'doctor_id'),
    ('FK_medical_reports_prescription',    'medical_reports',       'prescription_id',  'patient_records',   'prescription_id')
) v(name, t, col, ref, ref_col);

-- Checks: a row breaks the rule when NOT (expr) is true (NULL passes, as in a CHECK)
INSERT @rules (name, tbl, def, bad)
SELECT name, t, 'CHECK (' + expr + ')', 'NOT (' + expr + ')'
FROM (VALUES
    ('CK_doctor_leave_dates',             'doctor_leave',            'to_date >= from_date'),
    ('CK_appointments_user_type',         'appointments',            'user_type IN (1, 2)'),
    ('CK_patient_records_user_type',      'patient_records',         'user_type IN (1, 2)'),
    ('CK_medical_reports_user_type',      'medical_reports',         'user_type IN (1, 2)'),
    ('CK_doctor_time_slots_booking_mode', 'doctor_time_slots',       'booking_mode IN (1, 2, 3)'),
    ('CK_doctor_time_slots_duration',     'doctor_time_slots',       'slot_duration > 0'),
    ('CK_doctor_time_slots_max_queue',    'doctor_time_slots',       'max_queue_length > 0'),
    ('CK_doctor_queue_status',            'doctor_queue',            'queue_status IN (0, 1, 2, 3, 4)'),
    ('CK_AccountDeletionRequests_status', 'AccountDeletionRequests', 'status IN (''pending'', ''cancelled'', ''completed'')'),
    ('CK_clinics_fee',                    'clinics',                 'consultation_fee >= 0'),
    ('CK_clinics_coords',                 'clinics',                 'latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180'),
    ('CK_doctor_login_experience',        'doctor_login',            'experience >= 0'),
    ('CK_Clinic_Medicine_amounts',        'Clinic_Medicine',         'sale_price >= 0 AND reorder_level >= 0'),
    ('CK_PrescriptionMedicine_amounts',   'PrescriptionMedicine',    'qty_given >= 0 AND unit_price >= 0')
) v(name, t, expr);

-- 1. Check every rule; stop before changing anything if a row breaks one.
DECLARE @seq int = 0, @name sysname, @tbl sysname, @def nvarchar(400), @bad nvarchar(400),
        @n int, @sql nvarchar(max), @report nvarchar(max) = N'';
WHILE 1 = 1
BEGIN
    SELECT TOP 1 @seq = seq, @name = name, @tbl = tbl, @bad = bad FROM @rules WHERE seq > @seq ORDER BY seq;
    IF @@ROWCOUNT = 0 BREAK;
    IF OBJECT_ID(N'dbo.' + @name) IS NOT NULL CONTINUE;
    SET @sql = N'SELECT @n = COUNT(*) FROM dbo.' + QUOTENAME(@tbl) + N' c WHERE ' + @bad;
    EXEC sp_executesql @sql, N'@n int OUTPUT', @n OUTPUT;
    IF @n > 0 SET @report += CONCAT(@name, N' (', @n, N' rows: ', @tbl, N' WHERE ', @bad, N'); ');
END
IF @report <> N''
BEGIN
    SET @report = LEFT(N'019: existing rows break these rules, nothing changed: ' + @report, 2047);
    THROW 50019, @report, 1;
END

-- 2. Add them.
SET @seq = 0;
WHILE 1 = 1
BEGIN
    SELECT TOP 1 @seq = seq, @name = name, @tbl = tbl, @def = def FROM @rules WHERE seq > @seq ORDER BY seq;
    IF @@ROWCOUNT = 0 BREAK;
    IF OBJECT_ID(N'dbo.' + @name) IS NOT NULL CONTINUE;
    -- a table that already has a primary key under another name keeps it
    IF @name LIKE 'PK[_]%' AND OBJECTPROPERTY(OBJECT_ID(N'dbo.' + @tbl), 'TableHasPrimaryKey') = 1 CONTINUE;
    SET @sql = N'ALTER TABLE dbo.' + QUOTENAME(@tbl) + N' WITH CHECK ADD CONSTRAINT ' + QUOTENAME(@name) + N' ' + @def;
    EXEC sp_executesql @sql;
END
GO
