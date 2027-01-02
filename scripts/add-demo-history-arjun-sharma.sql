-- Demo history for Dr. Arjun Sharma (doctor_id 3, clinic CL003 apolo): today's first
-- three queue patients have been here before, so the doctor can open their
-- past visits and prescriptions during a demo.
--   Suresh Kamble  (5550000201)  3 visits: hypertension, then pre-diabetes
--   Rekha Naik     (5550000202)  2 visits: palpitations + gastritis, viral fever
--   Anil Parulekar (5550000203)  4 visits: hypertension, diabetes, COPD flare-up
-- Every visit is a completed slot booking with a prescription; clinic-given
-- lines take stock out. Past dates never fall on a Sunday (clinic closed).
--
-- Needs scripts/add-demo-arjun-sharma.sql first. Stops if any of the three
-- already has a prescription from this doctor.
-- Undo: scripts/remove-demo-arjun-sharma.sql removes these with the patients.

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @doctor INT = 3, @clinic NVARCHAR(50) = 'CL003';
DECLARE @today DATE = CAST(GETDATE() AS DATE);

DECLARE @pid TABLE (n INT PRIMARY KEY, patient_id INT);
INSERT INTO @pid SELECT CAST(RIGHT(mobile_no, 1) AS INT), patient_id FROM Patients
WHERE mobile_no IN ('5550000201', '5550000202', '5550000203');

IF (SELECT COUNT(*) FROM @pid) <> 3
BEGIN RAISERROR('Demo patients missing: run add-demo-arjun-sharma.sql first', 16, 1); ROLLBACK TRAN; RETURN; END
IF EXISTS (SELECT 1 FROM patient_records r JOIN @pid p ON p.patient_id = r.patient_id WHERE r.doctor_id = @doctor AND r.user_type = 1)
BEGIN RAISERROR('History already added for these patients', 16, 1); ROLLBACK TRAN; RETURN; END

DECLARE @mid TABLE (brand NVARCHAR(100) PRIMARY KEY, id INT, type_id INT, price DECIMAL(10,2));
INSERT INTO @mid
SELECT m.brand_name, m.medicine_id, m.medicine_type_id, cm.sale_price
FROM Medicine_Master m JOIN Clinic_Medicine cm ON cm.medicine_id = m.medicine_id AND cm.clinic_id = @clinic
WHERE m.brand_name IN (N'Dolo 650', N'Cetzine', N'Pan 40', N'Amlong', N'Azithral', N'Glycomet',
                       N'Ambrodil', N'Voveran', N'Asthalin', N'Dispovan');
IF (SELECT COUNT(*) FROM @mid) <> 10
BEGIN RAISERROR('Clinic medicines missing for CL003', 16, 1); ROLLBACK TRAN; RETURN; END

-- n = patient (1-3), v = visit (oldest first)
DECLARE @visits TABLE (n INT, v INT, days_ago INT, t TIME, symptoms NVARCHAR(500), diagnosis NVARCHAR(500),
                       notes NVARCHAR(500), investigation NVARCHAR(500), advice NVARCHAR(500), follow_up INT,
                       PRIMARY KEY (n, v));
INSERT INTO @visits VALUES
 (1, 1, 92, '10:15', N'Headache in the mornings, heaviness in the head', N'Stage 1 hypertension',
     N'BP 152/96 (repeat 148/94). Pulse 84. Weight 78 kg. ECG normal sinus rhythm.', N'Lipid profile, HbA1c, Serum creatinine',
     N'Cut salt, no pickles/papad. Walk 30 min daily. Check BP twice a week and bring the readings.', 30),
 (1, 2, 50, '10:30', N'BP follow-up, mild acidity after the tablets', N'Hypertension (improving); gastritis',
     N'BP 138/88. HbA1c 6.1 (pre-diabetic). LDL 142. Creatinine normal.', NULL,
     N'Continue BP tablet. Avoid tea on an empty stomach. Reduce sugar and rice.', 30),
 (1, 3, 15, '10:00', N'Routine BP and sugar review', N'Hypertension (controlled); pre-diabetes',
     N'BP 128/82. Fasting sugar 112. Weight 75 kg (down 3 kg).', N'HbA1c after 3 months',
     N'Good progress. Continue walking. Metformin started at low dose with dinner.', 45),
 (2, 1, 64, '10:45', N'Palpitations at night, burning in chest after meals', N'Anxiety-related palpitations; gastritis',
     N'BP 122/78. Pulse 96, regular. ECG normal. No murmur.', N'Thyroid profile (TSH), CBC',
     N'Small frequent meals, no late dinners. Avoid coffee. Breathing exercises before sleep.', 21),
 (2, 2, 22, '10:15', N'Fever since 2 days, body ache, runny nose', N'Viral fever',
     N'Temp 100.8°F, Pulse 98. TSH normal. Palpitations settled.', NULL,
     N'Plenty of fluids, rest for 3 days, steam inhalation twice a day.', 7),
 (3, 1, 120, '10:00', N'Breathlessness on climbing stairs, swelling in feet in the evening', N'Hypertension; type 2 diabetes',
     N'BP 160/98. Fasting sugar 168. Mild pedal oedema. SpO2 96%. Ex-smoker (30 years).', N'HbA1c, Echo, Kidney function test',
     N'Strictly no salt in salad/buttermilk. Leg elevation at night. Daily sugar diary.', 30),
 (3, 2, 78, '10:30', N'Review with reports, occasional wheeze in the morning', N'Hypertension; T2DM; COPD (mild)',
     N'BP 144/90. HbA1c 7.8. Echo: EF 58%, mild LVH. Scattered wheeze on auscultation.', N'Spirometry',
     N'Use the inhaler as shown, rinse mouth after use. Continue BP and sugar tablets.', 45),
 (3, 3, 33, '10:15', N'Cough with yellow phlegm, wheeze worse since 4 days, knee pain', N'COPD exacerbation (infective); osteoarthritis knee',
     N'Temp 99.6°F, SpO2 94%. Wheeze both lungs. BP 138/86. Fasting sugar 142.', N'Chest X-ray',
     N'Complete the antibiotic course. Inhaler 2 puffs when breathless. Come back at once if breathing worsens.', 10),
 (3, 4, 9, '10:45', N'Follow-up after chest infection', N'COPD (stable); hypertension and T2DM (controlled)',
     N'SpO2 97%, chest clear. BP 130/82. Fasting sugar 124. Chest X-ray: no consolidation.', N'HbA1c after 3 months',
     N'Continue all medicines. Get the flu vaccine. Walk slowly daily, stop if breathless.', 30);

-- the visit date: days_ago before today, moved to Saturday if it lands on a Sunday
UPDATE v SET days_ago = days_ago + 1 FROM @visits v
WHERE DATENAME(WEEKDAY, DATEADD(DAY, -days_ago, @today)) = 'Sunday';

DECLARE @lines TABLE (n INT, v INT, brand NVARCHAR(100), frequency VARCHAR(20), duration VARCHAR(20), timing VARCHAR(30),
                      dosage VARCHAR(20), inj_route VARCHAR(20), source VARCHAR(10), administered BIT, qty DECIMAL(10,2));
INSERT INTO @lines VALUES
 (1,1, N'Amlong',   '1-0-0', '30 days', 'After Food',  '1-0-0', NULL, 'outside', 0, NULL),
 (1,1, N'Pan 40',   '1-0-0', '10 days', 'Before Food', '1-0-0', NULL, 'clinic',  0, 10),
 (1,2, N'Amlong',   '1-0-0', '30 days', 'After Food',  '1-0-0', NULL, 'clinic',  0, 30),
 (1,2, N'Pan 40',   '1-0-0', '14 days', 'Before Food', '1-0-0', NULL, 'clinic',  0, 14),
 (1,3, N'Amlong',   '1-0-0', '45 days', 'After Food',  '1-0-0', NULL, 'outside', 0, NULL),
 (1,3, N'Glycomet', '0-0-1', '45 days', 'After Food',  '0-0-1', NULL, 'clinic',  0, 45),
 (2,1, N'Pan 40',   '1-0-0', '14 days', 'Before Food', '1-0-0', NULL, 'clinic',  0, 14),
 (2,1, N'Cetzine',  '0-0-1', '5 days',  'At Bedtime',  '0-0-1', NULL, 'outside', 0, NULL),
 (2,2, N'Dolo 650', '1-1-1', '3 days',  'After Food',  '1-1-1', NULL, 'clinic',  0, 9),
 (2,2, N'Cetzine',  '0-0-1', '5 days',  'At Bedtime',  '0-0-1', NULL, 'clinic',  0, 5),
 (2,2, N'Ambrodil', '1-1-1', '5 days',  'After Food',  '5',     NULL, 'outside', 0, NULL),
 (3,1, N'Amlong',   '1-0-0', '30 days', 'After Food',  '1-0-0', NULL, 'clinic',  0, 30),
 (3,1, N'Glycomet', '1-0-1', '30 days', 'After Food',  '1-0-1', NULL, 'clinic',  0, 60),
 (3,2, N'Amlong',   '1-0-0', '45 days', 'After Food',  '1-0-0', NULL, 'outside', 0, NULL),
 (3,2, N'Glycomet', '1-0-1', '45 days', 'After Food',  '1-0-1', NULL, 'outside', 0, NULL),
 (3,2, N'Asthalin', 'SOS',   '30 days', NULL,          NULL,    NULL, 'clinic',  0, 1),
 (3,3, N'Azithral', '1-0-0', '5 days',  'After Food',  '1-0-0', NULL, 'clinic',  0, 5),
 (3,3, N'Dolo 650', '1-0-1', '3 days',  'After Food',  '1-0-1', NULL, 'clinic',  0, 6),
 (3,3, N'Voveran',  NULL,    NULL,      NULL,          '75mg',  'IM', 'clinic',  1, 1),
 (3,3, N'Dispovan', NULL,    NULL,      NULL,          NULL,    NULL, 'clinic',  0, 1),
 (3,4, N'Amlong',   '1-0-0', '30 days', 'After Food',  '1-0-0', NULL, 'outside', 0, NULL),
 (3,4, N'Glycomet', '1-0-1', '30 days', 'After Food',  '1-0-1', NULL, 'outside', 0, NULL),
 (3,4, N'Asthalin', 'SOS',   '30 days', NULL,          NULL,    NULL, 'outside', 0, NULL);

DECLARE @rx TABLE (n INT, v INT, prescription_id INT, patient_id INT, PRIMARY KEY (n, v));
DECLARE @n INT, @v INT, @date DATE, @t TIME, @aid INT, @patient INT;
DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT n, v FROM @visits ORDER BY n, v;
OPEN c;
FETCH NEXT FROM c INTO @n, @v;
WHILE @@FETCH_STATUS = 0
BEGIN
    SELECT @date = DATEADD(DAY, -days_ago, @today), @t = t FROM @visits WHERE n = @n AND v = @v;
    SELECT @patient = patient_id FROM @pid WHERE n = @n;

    -- booking_type 2 = time slot (CHK_booking_rules: no queue row needed)
    INSERT INTO appointments (doctor_id, patient_id, appointment_date, start_time, end_time, booking_type, queue_number,
                              status, created_at, user_type, symptoms, is_reviewed, clinic_id, is_arrived, arrived_at)
    SELECT @doctor, @patient, @date, @t, DATEADD(MINUTE, 15, @t), 2, NULL, 'completed',
           DATEADD(DAY, -1, CAST(@date AS DATETIME) + CAST(@t AS DATETIME)), 1, symptoms, 0,
           @clinic, 1, CAST(@date AS DATETIME) + CAST(DATEADD(MINUTE, -10, @t) AS DATETIME)
    FROM @visits WHERE n = @n AND v = @v;
    SET @aid = SCOPE_IDENTITY();

    INSERT INTO patient_records (patient_id, doctor_id, prescription_date, symptoms, diagnosis, clinical_notes,
                                 follow_up_date, follow_up_time, advice, created_at, user_type, appointment_id, clinic_id, investigation)
    SELECT @patient, @doctor, CAST(@date AS DATETIME) + CAST(DATEADD(MINUTE, 12, @t) AS DATETIME), symptoms, diagnosis, notes,
           DATEADD(DAY, follow_up, @date), '10:00', advice,
           CAST(@date AS DATETIME) + CAST(DATEADD(MINUTE, 12, @t) AS DATETIME), 1, @aid, @clinic, investigation
    FROM @visits WHERE n = @n AND v = @v;

    INSERT INTO @rx VALUES (@n, @v, SCOPE_IDENTITY(), @patient);
    FETCH NEXT FROM c INTO @n, @v;
END
CLOSE c; DEALLOCATE c;

INSERT INTO PrescriptionMedicine (prescription_id, medicine_id, medicine_type_id, frequency, duration, timing,
                                  tablet_dosage, syrup_dosage_ml, inj_dosage, inj_route,
                                  source, administered_at_clinic, qty_given, unit_price)
SELECT r.prescription_id, i.id, i.type_id, l.frequency, l.duration, l.timing,
       IIF(i.type_id = 1, l.dosage, NULL), IIF(i.type_id = 2, l.dosage, NULL),
       IIF(i.type_id = 4, l.dosage, NULL), l.inj_route,
       l.source, l.administered, l.qty, IIF(l.source = 'clinic', i.price, NULL)
FROM @lines l JOIN @rx r ON r.n = l.n AND r.v = l.v JOIN @mid i ON i.brand = l.brand;

-- Stock out for every clinic-given line, dated at that visit.
INSERT INTO Clinic_Stock_Movement (clinic_id, medicine_id, qty, reason, presc_med_id, note, created_by_id, created_by_role, created_at)
SELECT @clinic, p.medicine_id, -p.qty_given, IIF(p.administered_at_clinic = 1, 'administer', 'dispense'),
       p.presc_med_id, pt.name, @doctor, 1, pr.prescription_date
FROM PrescriptionMedicine p
JOIN patient_records pr ON pr.prescription_id = p.prescription_id
JOIN @rx r ON r.prescription_id = pr.prescription_id
JOIN Patients pt ON pt.patient_id = r.patient_id
WHERE p.source = 'clinic';

COMMIT TRAN;

SELECT pt.name, pt.mobile_no, COUNT(DISTINCT pr.prescription_id) AS prescriptions, COUNT(pm.presc_med_id) AS medicine_lines,
       CONVERT(varchar(10), MIN(pr.prescription_date), 23) AS first_visit, CONVERT(varchar(10), MAX(pr.prescription_date), 23) AS last_visit
FROM @rx r JOIN Patients pt ON pt.patient_id = r.patient_id
JOIN patient_records pr ON pr.prescription_id = r.prescription_id
LEFT JOIN PrescriptionMedicine pm ON pm.prescription_id = pr.prescription_id
GROUP BY pt.name, pt.mobile_no ORDER BY pt.mobile_no;
