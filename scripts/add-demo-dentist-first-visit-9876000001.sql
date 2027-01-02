-- Adds the FIRST VISIT of a dentist case for Dr. 1 (9876000001, Dentist, clinic CL001), so you can see
-- how a finished first visit looks and what the second visit opens with.
--
--   Sneha Kulkarni (5550000302, made by add-demo-dentist-9876000001.sql) gets her first visit, 3 days ago:
--     healthy, no allergy; findings 36 deep caries + 46 caries, gingivitis; a plan of 4 procedures,
--     ₹1,000 paid by UPI for the root canal; IOPA advised; Crocin + Mox prescribed; advice and next visit.
--     Her booking today (5:30 PM) is then the SECOND visit: history, findings and plan open filled in.
--   Rohan Patil (5550000303) is a brand new patient booked today 6:00 PM: an empty form, the real first visit.
--     (His number is not a valid Indian mobile on purpose, so the WhatsApp reminder job skips it.)
--
-- Needs migrations 055-057 and add-demo-dentist-9876000001.sql first. Stops if Sneha already has a visit
-- with Dr. 1 or Rohan exists.
-- Undo: scripts/remove-demo-dentist-first-visit-9876000001.sql

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @doctor INT = 1, @clinic NVARCHAR(50) = 'CL001';
DECLARE @today DATE = CAST(GETDATE() AS DATE);
DECLARE @sneha INT = (SELECT patient_id FROM Patients WHERE mobile_no = '5550000302');

IF @sneha IS NULL
BEGIN RAISERROR('Run add-demo-dentist-9876000001.sql first (Sneha is missing)', 16, 1); ROLLBACK TRAN; RETURN; END
IF EXISTS (SELECT 1 FROM patient_records WHERE patient_id = @sneha AND doctor_id = @doctor)
   OR EXISTS (SELECT 1 FROM Patients WHERE mobile_no = '5550000303')
BEGIN RAISERROR('First-visit demo already added', 16, 1); ROLLBACK TRAN; RETURN; END

-- Rohan: new patient, booked today (the empty first visit)
INSERT INTO Patients (name, mobile_no, Address, gender_id, DOB, role_id, active_status)
VALUES (N'Rohan Patil', '5550000303', N'Malvan', 1, DATEADD(YEAR, -41, @today), 2, 1);
DECLARE @rohan INT = (SELECT patient_id FROM Patients WHERE mobile_no = '5550000303');
INSERT INTO appointments (doctor_id, patient_id, appointment_date, start_time, end_time, booking_type, queue_number,
                          status, created_at, user_type, symptoms, is_reviewed, clinic_id, is_arrived)
VALUES (@doctor, @rohan, @today, '18:00', '18:15', 2, NULL, 'booked', DATEADD(DAY, -1, GETDATE()), 1, N'Swelling in the gum, pain while eating', 0, @clinic, 0);

-- Her booking today is the second visit: open again if it was skipped in an earlier demo run
UPDATE appointments SET status = 'booked' WHERE patient_id = @sneha AND doctor_id = @doctor AND appointment_date = @today AND status = 'skipped';

-- Sneha's first visit, 3 days ago (never on a Sunday)
DECLARE @d DATE = DATEADD(DAY, -3, @today);
IF DATENAME(WEEKDAY, @d) = 'Sunday' SET @d = DATEADD(DAY, -1, @d);
DECLARE @t TIME = '11:00';
DECLARE @aid INT, @rid INT;

INSERT INTO appointments (doctor_id, patient_id, appointment_date, start_time, end_time, booking_type, queue_number,
                          status, created_at, user_type, symptoms, is_reviewed, clinic_id, is_arrived, arrived_at)
VALUES (@doctor, @sneha, @d, @t, DATEADD(MINUTE, 15, @t), 2, NULL, 'completed', DATEADD(DAY, -1, CAST(@d AS DATETIME)),
        1, N'Tooth ache, pain while chewing', 0, @clinic, 1, CAST(@d AS DATETIME) + CAST(@t AS DATETIME));
SET @aid = SCOPE_IDENTITY();

INSERT INTO patient_records (patient_id, doctor_id, prescription_date, symptoms, diagnosis, clinical_notes,
                             follow_up_date, advice, created_at, user_type, appointment_id, clinic_id, investigation)
VALUES (@sneha, @doctor, CAST(@d AS DATETIME) + CAST(@t AS DATETIME), N'Tooth ache, pain while chewing', NULL,
  CONCAT(N'Medical history: Nil – healthy', CHAR(10),
         N'Dental history: Last visit 6–12 months, Past: Scaling, Problems: Sensitivity/Pain on chewing, Brushing Twice', CHAR(10),
         N'Findings: 36 Deep caries (O) – pain on biting; 46 Caries (O,B). Whole mouth: Gingivitis, Bleeding gums', CHAR(10),
         N'Treatment plan: 36 Root canal treatment (Ongoing) 4000; 36 Crown (PFM) (Planned) 3500; 46 Composite filling (Planned) 1000; All Scaling & polishing (Planned) 1000', CHAR(10),
         N'Work details: Root canal – access opened', CHAR(10), N'Tooth no: 36', CHAR(10), N'Working length: 20 mm', CHAR(10), N'Total amount: 9500'),
  @today, N'Warm salt-water rinse, Soft brush, Don''t chew on that side', CAST(@d AS DATETIME) + CAST(@t AS DATETIME), 1, @aid, @clinic, N'IOPA (36)');
SET @rid = SCOPE_IDENTITY();

-- Crocin and Mox from the doctor's own list (this clinic has no stock list, so both are bought outside)
INSERT INTO PrescriptionMedicine (prescription_id, medicine_id, medicine_type_id, frequency, duration, timing,
                                  tablet_dosage, syrup_dosage_ml, source, administered_at_clinic)
SELECT @rid, m.medicine_id, m.medicine_type_id, x.frequency, x.duration, x.timing,
       IIF(m.medicine_type_id = 1, x.dosage, NULL), IIF(m.medicine_type_id = 2, x.dosage, NULL), 'outside', 0
FROM (VALUES (N'Crocin', '1-0-1', '3 days', 'After Food', '1-0-1'), (N'Mox', '1-1-1', '5 days', 'After Food', '5')) x(brand, frequency, duration, timing, dosage)
JOIN Medicine_Master m ON m.brand_name = x.brand
WHERE m.medicine_id IN (SELECT medicine_id FROM Doctor_Medicine WHERE doctor_id = @doctor);

INSERT INTO appointment_payments (appointment_id, patient_id, doctor_id, amount, mode, status, paid_at)
VALUES (@aid, @sneha, @doctor, 1000, 'upi', 'paid', CAST(@d AS DATETIME) + CAST(@t AS DATETIME));

-- Structured case sheet, findings and plan: what the second visit loads
INSERT INTO dental_case_sheet (doctor_id, patient_id, user_type, medical, dental) VALUES (@doctor, @sneha, 1,
  N'{"healthy":true,"conditions":[],"allergies":["None known"],"habits":[],"medicines":[]}',
  N'{"last_visit":"6–12 months","past_treatment":["Scaling"],"past_details":{},"problems":["Sensitivity","Pain on chewing"],"brushing":"Twice","floss":false,"mouthwash":false,"notes":""}');

INSERT INTO dental_findings (doctor_id, patient_id, user_type, tooth, condition, surfaces, note) VALUES
 (@doctor, @sneha, 1, '36', N'Deep caries', 'O',   N'pain on biting'),
 (@doctor, @sneha, 1, '46', N'Caries',      'O,B', NULL),
 (@doctor, @sneha, 1, 'ALL', N'Gingivitis, Bleeding gums', NULL, NULL);

INSERT INTO treatment_plan_items (doctor_id, patient_id, user_type, sort_order, tooth, surfaces, procedure_name, visits_total, visits_done, fee, discount, paid, status, notes) VALUES
 (@doctor, @sneha, 1, 0, '36',  'O',   N'Root canal treatment', 3, 1, 4000, 0, 1000, 'Ongoing', N'Access opened'),
 (@doctor, @sneha, 1, 1, '36',  NULL,  N'Crown (PFM)',          2, 0, 3500, 0, 0,    'Planned', N'After RCT'),
 (@doctor, @sneha, 1, 2, '46',  'O,B', N'Composite filling',    1, 0, 1000, 0, 0,    'Planned', NULL),
 (@doctor, @sneha, 1, 3, 'All', NULL,  N'Scaling & polishing',  1, 0, 1000, 0, 0,    'Planned', NULL);

COMMIT TRAN;

SELECT p.name, p.mobile_no,
       (SELECT COUNT(*) FROM patient_records r WHERE r.patient_id = p.patient_id AND r.doctor_id = @doctor) AS visits_with_dr1,
       (SELECT COUNT(*) FROM dental_findings f WHERE f.patient_id = p.patient_id) AS findings,
       (SELECT COUNT(*) FROM treatment_plan_items i WHERE i.patient_id = p.patient_id) AS plan_items,
       (SELECT COUNT(*) FROM PrescriptionMedicine pm JOIN patient_records r ON r.prescription_id = pm.prescription_id WHERE r.patient_id = p.patient_id) AS medicine_lines
FROM Patients p WHERE p.mobile_no IN ('5550000302', '5550000303');
