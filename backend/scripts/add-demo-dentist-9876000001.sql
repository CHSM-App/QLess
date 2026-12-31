-- Dentist demo for the doctor with login 9876000001 (doctor_id 1, Dentist, clinic CL001).
-- It uses the demo patient account 9878000001 ("Patient 1", login with the demo OTP):
--   1. FIRST clears everything this patient has with Dr. 1: appointments, visits, prescriptions,
--      reports and payments. Visits with other doctors (2, 5 ...) are NOT touched.
--   2. Then adds a running dental case: two past visits (scaling, root canal access), diabetes +
--      penicillin allergy, 4 tooth findings, a 5-procedure plan with ₹800 paid, and a booking today
--      at 5:00 PM, so open the patient from the doctor's list and everything is filled in.
--   Also adds Sneha Kulkarni (5550000302, a new patient, booked today 5:30 PM): empty form, a first visit.
--      Her number is not a valid Indian mobile on purpose, so the WhatsApp reminder job skips it.
--
-- Needs migrations 055, 056 and 057 first (dentist case sheet, findings, treatment plan).
-- Stops if Sneha already exists. Undo: scripts/remove-demo-dentist-9876000001.sql (the cleared
-- visits cannot be brought back).

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @doctor INT = 1, @clinic NVARCHAR(50) = 'CL001';
DECLARE @today DATE = CAST(GETDATE() AS DATE);

IF NOT EXISTS (SELECT 1 FROM doctor_login WHERE doctor_id = @doctor AND mobile = '9876000001' AND specialization = 'Dentist')
BEGIN RAISERROR('Doctor 1 is not the Dentist with mobile 9876000001', 16, 1); ROLLBACK TRAN; RETURN; END
IF OBJECT_ID('dbo.dental_case_sheet') IS NULL OR OBJECT_ID('dbo.dental_findings') IS NULL OR OBJECT_ID('dbo.treatment_plan_items') IS NULL
BEGIN RAISERROR('Run migrations 055, 056 and 057 first (node src/migrate.js up)', 16, 1); ROLLBACK TRAN; RETURN; END
IF NOT EXISTS (SELECT 1 FROM Patients WHERE mobile_no = '9878000001')
BEGIN RAISERROR('Patient 9878000001 does not exist', 16, 1); ROLLBACK TRAN; RETURN; END
IF EXISTS (SELECT 1 FROM Patients WHERE mobile_no = '5550000302')
BEGIN RAISERROR('Dentist demo patient Sneha already exists', 16, 1); ROLLBACK TRAN; RETURN; END

-- ── Patients ────────────────────────────────────────────────────────────────
-- @kiran is the demo account 9878000001 (name and age stay as the account has them).
DECLARE @kiran INT = (SELECT patient_id FROM Patients WHERE mobile_no = '9878000001');
INSERT INTO Patients (name, mobile_no, Address, gender_id, DOB, role_id, active_status)
VALUES (N'Sneha Kulkarni', '5550000302', N'Kudal', 2, DATEADD(YEAR, -28, @today), 2, 1);
DECLARE @sneha INT = (SELECT patient_id FROM Patients WHERE mobile_no = '5550000302');

-- ── 1. Clear this patient's data with Dr. 1 (other doctors keep theirs) ─────────
DELETE FROM medical_reports WHERE patient_id = @kiran AND (doctor_id = @doctor
    OR prescription_id IN (SELECT prescription_id FROM patient_records WHERE patient_id = @kiran AND doctor_id = @doctor));
DELETE s FROM Clinic_Stock_Movement s
    JOIN PrescriptionMedicine pm ON pm.presc_med_id = s.presc_med_id
    JOIN patient_records r ON r.prescription_id = pm.prescription_id
    WHERE r.patient_id = @kiran AND r.doctor_id = @doctor;
DELETE pm FROM PrescriptionMedicine pm JOIN patient_records r ON r.prescription_id = pm.prescription_id
    WHERE r.patient_id = @kiran AND r.doctor_id = @doctor;
DELETE FROM patient_records WHERE patient_id = @kiran AND doctor_id = @doctor;
DELETE FROM appointment_payments WHERE patient_id = @kiran AND doctor_id = @doctor;
DELETE FROM patient_photos WHERE patient_id = @kiran AND doctor_id = @doctor;
DELETE FROM reviews WHERE patient_id = @kiran AND appointment_id IN (SELECT appointment_id FROM appointments WHERE patient_id = @kiran AND doctor_id = @doctor);
DELETE FROM appointments WHERE patient_id = @kiran AND doctor_id = @doctor;
DELETE FROM treatment_plan_items WHERE patient_id = @kiran AND doctor_id = @doctor;
DELETE FROM dental_findings      WHERE patient_id = @kiran AND doctor_id = @doctor;
DELETE FROM dental_case_sheet    WHERE patient_id = @kiran AND doctor_id = @doctor;

-- ── 2. The dental case ──────────────────────────────────────────────────────────
-- Two past visits (never on a Sunday)
DECLARE @d1 DATE = DATEADD(DAY, -46, @today), @d2 DATE = DATEADD(DAY, -12, @today);
IF DATENAME(WEEKDAY, @d1) = 'Sunday' SET @d1 = DATEADD(DAY, -1, @d1);
IF DATENAME(WEEKDAY, @d2) = 'Sunday' SET @d2 = DATEADD(DAY, -1, @d2);
DECLARE @t1 TIME = '17:00', @t2 TIME = '17:30';

DECLARE @a1 INT, @a2 INT, @r1 INT, @r2 INT;

-- booking_type 2 = time slot (CHK_booking_rules: no queue row needed)
INSERT INTO appointments (doctor_id, patient_id, appointment_date, start_time, end_time, booking_type, queue_number,
                          status, created_at, user_type, symptoms, is_reviewed, clinic_id, is_arrived, arrived_at)
VALUES (@doctor, @kiran, @d1, @t1, DATEADD(MINUTE, 15, @t1), 2, NULL, 'completed', DATEADD(DAY, -1, CAST(@d1 AS DATETIME)),
        1, N'Bleeding gums and tooth pain', 0, @clinic, 1, CAST(@d1 AS DATETIME) + CAST(@t1 AS DATETIME));
SET @a1 = SCOPE_IDENTITY();
INSERT INTO appointments (doctor_id, patient_id, appointment_date, start_time, end_time, booking_type, queue_number,
                          status, created_at, user_type, symptoms, is_reviewed, clinic_id, is_arrived, arrived_at)
VALUES (@doctor, @kiran, @d2, @t2, DATEADD(MINUTE, 15, @t2), 2, NULL, 'completed', DATEADD(DAY, -1, CAST(@d2 AS DATETIME)),
        1, N'Pain in the upper left back tooth', 0, @clinic, 1, CAST(@d2 AS DATETIME) + CAST(@t2 AS DATETIME));
SET @a2 = SCOPE_IDENTITY();

-- Visit 1: the case sheet is written once (first visit), scaling done and paid.
INSERT INTO patient_records (patient_id, doctor_id, prescription_date, symptoms, diagnosis, clinical_notes,
                             follow_up_date, advice, created_at, user_type, appointment_id, clinic_id, investigation)
VALUES (@kiran, @doctor, CAST(@d1 AS DATETIME) + CAST(@t1 AS DATETIME), N'Bleeding gums and tooth pain', NULL,
  CONCAT(N'Medical history: Diabetes, Allergy: Penicillin, On Metformin 500 mg, Gutkha / tobacco', CHAR(10),
         N'Dental history: Last visit > 1 year, Past: Filling (Tooth 36)/Extraction (Tooth 27 · 2024), Problems: Sensitivity/Bleeding gums, Brushing Twice', CHAR(10),
         N'Findings: 11 Fractured (Incisal) – incisal edge; 16 Caries (O); 26 Deep caries (O,D) – Pain on percussion, sensitive to cold; 27 Missing. Whole mouth: Calculus, Stains', CHAR(10),
         N'Treatment plan: 26 Root canal treatment (Planned) 4000; 26 Crown (PFM) (Planned) 3500; 16 Composite filling (Planned) 1000; 11 Composite build-up (Planned) 1200; All Scaling & polishing (Done) 800 paid 800', CHAR(10),
         N'Work details: Scaling – 1st sitting', CHAR(10), N'Total amount: 10500'),
  DATEADD(DAY, 7, @d1), N'Warm salt-water rinse, Soft brush', CAST(@d1 AS DATETIME) + CAST(@t1 AS DATETIME), 1, @a1, @clinic, N'IOPA (26); RBS (sugar)');
SET @r1 = SCOPE_IDENTITY();

-- Visit 2: root canal started, nothing paid
INSERT INTO patient_records (patient_id, doctor_id, prescription_date, symptoms, diagnosis, clinical_notes,
                             follow_up_date, advice, created_at, user_type, appointment_id, clinic_id, investigation)
VALUES (@kiran, @doctor, CAST(@d2 AS DATETIME) + CAST(@t2 AS DATETIME), N'Pain in the upper left back tooth', NULL,
  CONCAT(N'Medical history: Diabetes, Allergy: Penicillin, On Metformin 500 mg, Gutkha / tobacco', CHAR(10),
         N'Dental history: Last visit > 1 year, Past: Filling (Tooth 36)/Extraction (Tooth 27 · 2024), Problems: Sensitivity/Bleeding gums, Brushing Twice', CHAR(10),
         N'Findings: 11 Fractured (Incisal) – incisal edge; 16 Caries (O); 26 Deep caries (O,D) – Pain on percussion, sensitive to cold; 27 Missing. Whole mouth: Calculus, Stains', CHAR(10),
         N'Treatment plan: 26 Root canal treatment (Ongoing) 4000; 26 Crown (PFM) (Planned) 3500; 16 Composite filling (Planned) 1000; 11 Composite build-up (Planned) 1200; All Scaling & polishing (Done) 800 paid 800', CHAR(10),
         N'Work details: Root canal – access opened', CHAR(10), N'Tooth no: 26', CHAR(10), N'Working length: 21 mm', CHAR(10), N'Total amount: 10500'),
  DATEADD(DAY, 7, @d2), N'Don''t chew on that side', CAST(@d2 AS DATETIME) + CAST(@t2 AS DATETIME), 1, @a2, @clinic, NULL);
SET @r2 = SCOPE_IDENTITY();

INSERT INTO appointment_payments (appointment_id, patient_id, doctor_id, amount, mode, status, paid_at)
VALUES (@a1, @kiran, @doctor, 800, 'cash', 'paid', CAST(@d1 AS DATETIME) + CAST(@t1 AS DATETIME));

-- ── Kiran's structured case sheet, findings and plan ────────────────────────────
INSERT INTO dental_case_sheet (doctor_id, patient_id, user_type, medical, dental) VALUES (@doctor, @kiran, 1,
  N'{"healthy":false,"conditions":["Diabetes"],"allergies":["Penicillin"],"habits":["Gutkha / tobacco"],"medicines":["Metformin 500 mg"],"controlled":"Yes","diabetes_since":"2 years"}',
  N'{"last_visit":"> 1 year","past_treatment":["Filling","Extraction"],"past_details":{"Filling":"Tooth 36","Extraction":"Tooth 27 · 2024"},"problems":["Sensitivity","Bleeding gums"],"brushing":"Twice","floss":false,"mouthwash":false,"notes":""}');

INSERT INTO dental_findings (doctor_id, patient_id, user_type, tooth, condition, surfaces, note) VALUES
 (@doctor, @kiran, 1, '26', N'Deep caries', 'O,D', N'Pain on percussion, sensitive to cold'),
 (@doctor, @kiran, 1, '16', N'Caries',      'O',   NULL),
 (@doctor, @kiran, 1, '27', N'Missing',     NULL,  NULL),
 (@doctor, @kiran, 1, '11', N'Fractured',   NULL,  N'incisal edge'),
 (@doctor, @kiran, 1, 'ALL', N'Calculus, Stains', NULL, NULL);

INSERT INTO treatment_plan_items (doctor_id, patient_id, user_type, sort_order, tooth, surfaces, procedure_name, visits_total, visits_done, fee, discount, paid, status, notes) VALUES
 (@doctor, @kiran, 1, 0, '26',  'O,D', N'Root canal treatment',  3, 1, 4000, 0,   0,   'Ongoing', N'Access opened'),
 (@doctor, @kiran, 1, 1, '26',  NULL,  N'Crown (PFM)',           2, 0, 3500, 0,   0,   'Planned', N'After RCT'),
 (@doctor, @kiran, 1, 2, '16',  'O',   N'Composite filling',     1, 0, 1000, 0,   0,   'Planned', NULL),
 (@doctor, @kiran, 1, 3, '11',  NULL,  N'Composite build-up',    1, 0, 1200, 0,   0,   'Planned', NULL),
 (@doctor, @kiran, 1, 4, 'All', NULL,  N'Scaling & polishing',   1, 1, 1000, 200, 800, 'Done',    N'Paid on the first visit');

-- ── Today's bookings: open them from the doctor's list ─────────────────────────
DECLARE @ts TIME = '17:00';
INSERT INTO appointments (doctor_id, patient_id, appointment_date, start_time, end_time, booking_type, queue_number,
                          status, created_at, user_type, symptoms, is_reviewed, clinic_id, is_arrived)
VALUES (@doctor, @kiran, @today, @ts, DATEADD(MINUTE, 15, @ts), 2, NULL, 'booked', DATEADD(DAY, -2, GETDATE()), 1, N'Root canal – 2nd sitting', 0, @clinic, 0),
       (@doctor, @sneha, @today, DATEADD(MINUTE, 30, @ts), DATEADD(MINUTE, 45, @ts), 2, NULL, 'booked', DATEADD(DAY, -1, GETDATE()), 1, N'Tooth ache', 0, @clinic, 0);

COMMIT TRAN;

SELECT p.name, p.mobile_no, (SELECT COUNT(*) FROM patient_records r WHERE r.patient_id = p.patient_id AND r.doctor_id = @doctor) AS visits_with_dr1,
       (SELECT COUNT(*) FROM dental_findings f WHERE f.patient_id = p.patient_id) AS findings,
       (SELECT COUNT(*) FROM treatment_plan_items i WHERE i.patient_id = p.patient_id) AS plan_items
FROM Patients p WHERE p.mobile_no IN ('9878000001', '5550000302');
