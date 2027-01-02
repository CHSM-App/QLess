-- Rollback 019: constraints
-- Drops every constraint 019 added (FKs and CHECKs first, then the primary
-- keys they reference). Missing ones are skipped.
DECLARE @drop TABLE (seq int IDENTITY, name sysname);
INSERT @drop (name) VALUES
    ('CK_doctor_leave_dates'), ('CK_appointments_user_type'), ('CK_patient_records_user_type'),
    ('CK_medical_reports_user_type'), ('CK_doctor_time_slots_booking_mode'), ('CK_doctor_time_slots_duration'),
    ('CK_doctor_time_slots_max_queue'), ('CK_doctor_queue_status'), ('CK_AccountDeletionRequests_status'),
    ('CK_clinics_fee'), ('CK_clinics_coords'), ('CK_doctor_login_experience'),
    ('CK_Clinic_Medicine_amounts'), ('CK_PrescriptionMedicine_amounts'),
    ('FK_appointments_doctor'), ('FK_appointments_queue'), ('FK_appointments_slot'),
    ('FK_doctor_availability_doctor'), ('FK_doctor_leave_doctor'), ('FK_doctor_queue_doctor'),
    ('FK_doctor_timing_doctor'), ('FK_doctor_unavailability_doctor'), ('FK_Doctor_Medicine_doctor'),
    ('FK_favorite_doctors_patient'), ('FK_favorite_doctors_doctor'),
    ('FK_family_members_family'), ('FK_family_members_gender'), ('FK_family_members_relation'),
    ('FK_notifications_patient'), ('FK_patient_records_doctor'), ('FK_patient_records_appointment'),
    ('FK_Patients_gender'), ('FK_Patients_blood_group'), ('FK_Patients_role'),
    ('FK_Medicine_Master_type'),
    ('FK_receptionist_doctor'), ('FK_receptionist_clinic'), ('FK_receptionist_gender'), ('FK_receptionist_role'),
    ('FK_doctor_login_clinic'), ('FK_doctor_login_gender'), ('FK_doctor_login_role'),
    ('FK_clinics_doctor'), ('FK_reviews_appointment'), ('FK_reviews_doctor'),
    ('FK_medical_reports_doctor'), ('FK_medical_reports_prescription'),
    ('PK_doctor_login'), ('PK_receptionist'), ('PK_Gender'), ('PK_role'), ('PK_Relations');

DECLARE @seq int = 0, @name sysname, @sql nvarchar(400);
WHILE 1 = 1
BEGIN
    SELECT TOP 1 @seq = seq, @name = name FROM @drop WHERE seq > @seq ORDER BY seq;
    IF @@ROWCOUNT = 0 BREAK;
    IF OBJECT_ID(N'dbo.' + @name) IS NULL CONTINUE;
    SELECT @sql = N'ALTER TABLE dbo.' + QUOTENAME(OBJECT_NAME(parent_object_id)) + N' DROP CONSTRAINT ' + QUOTENAME(@name)
    FROM sys.objects WHERE object_id = OBJECT_ID(N'dbo.' + @name);
    EXEC sp_executesql @sql;
END
GO
