-- Demo setup for Dr. Rahul Samant (doctor_id 2, clinic CL002):
--   * login mobile 9930669551 -> 9404931342 (later changed by hand to
--     9552933351). 9404931342 belonged to his
--     receptionist Taniya (recep_id 2); she gets 'old-9404931342' (no login)
--     and her session is revoked.
--   * weekly schedule: Mon-Sat 11:00-16:00 queue, 19:00-22:00 slots of 15 min,
--     Sunday off. Old sessions are switched off, not deleted (past
--     appointments point at them).
--   * opening clinic stock for his 14 medicines.
--   * 34 demo patients, mobile 5550000101..5550000134. Not valid Indian
--     mobiles on purpose: the WhatsApp reminder job skips them, so no real
--     person is messaged. They cannot log in.
--   * today: 7 in the morning queue + 4 evening slots; the next 5 working
--     days: 4-5 evening slot bookings each (no queue ahead of the day).
--
-- Dates are relative to the day it runs. Stops if the demo patients exist.
-- Undo: scripts/remove-demo-rahul-samant.sql

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @doctor INT = 2, @clinic NVARCHAR(50) = 'CL002';
DECLARE @today DATE = CAST(GETDATE() AS DATE);

IF EXISTS (SELECT 1 FROM Patients WHERE mobile_no BETWEEN '5550000101' AND '5550000134')
BEGIN RAISERROR('Demo patients for Dr. Rahul Samant already exist', 16, 1); ROLLBACK TRAN; RETURN; END

-- ── 1. Login mobile ──────────────────────────────────────────────────────────
IF NOT EXISTS (SELECT 1 FROM doctor_login WHERE doctor_id = @doctor AND mobile IN ('9930669551', '9404931342'))
BEGIN RAISERROR('Doctor 2 does not have the expected mobile', 16, 1); ROLLBACK TRAN; RETURN; END

UPDATE receptionist SET mobile_no = 'old-9404931342' WHERE recep_id = 2 AND mobile_no = '9404931342';
UPDATE RefreshTokens SET revoked = 1 WHERE user_mobile = '9404931342' AND role_id = 3;
UPDATE RefreshTokens SET revoked = 1 WHERE user_mobile = '9930669551' AND role_id = 1;

IF EXISTS (SELECT 1 FROM Patients WHERE mobile_no = '9404931342')
   OR EXISTS (SELECT 1 FROM receptionist WHERE mobile_no = '9404931342')
   OR EXISTS (SELECT 1 FROM doctor_login WHERE mobile = '9404931342' AND doctor_id <> @doctor)
BEGIN RAISERROR('9404931342 is still used by another account', 16, 1); ROLLBACK TRAN; RETURN; END

UPDATE doctor_login SET mobile = '9404931342' WHERE doctor_id = @doctor;

-- ── 2. Weekly schedule ───────────────────────────────────────────────────────
DECLARE @days TABLE (day_of_week VARCHAR(10) PRIMARY KEY, enabled BIT);
INSERT INTO @days VALUES ('Monday',1),('Tuesday',1),('Wednesday',1),('Thursday',1),('Friday',1),('Saturday',1),('Sunday',0);

INSERT INTO doctor_availability (doctor_id, day_of_week, is_enabled, clinic_id)
SELECT @doctor, d.day_of_week, d.enabled, @clinic FROM @days d
WHERE NOT EXISTS (SELECT 1 FROM doctor_availability a
                  WHERE a.doctor_id = @doctor AND a.clinic_id = @clinic AND a.day_of_week = d.day_of_week);

UPDATE a SET is_enabled = d.enabled
FROM doctor_availability a JOIN @days d ON d.day_of_week = a.day_of_week
WHERE a.doctor_id = @doctor AND a.clinic_id = @clinic;

UPDATE s SET is_active = 0
FROM doctor_time_slots s JOIN doctor_availability a ON a.availability_id = s.availability_id
WHERE a.doctor_id = @doctor;

-- booking_mode 1 = queue, 2 = timed slots
DECLARE @sessions TABLE (start_time TIME, end_time TIME, booking_mode INT, slot_duration INT);
INSERT INTO @sessions VALUES ('11:00', '16:00', 1, NULL), ('19:00', '22:00', 2, 15);

-- Same rule as the app's UPSERT_SLOT: reuse a row at that start time, else add one.
UPDATE s SET end_time = x.end_time, booking_mode = x.booking_mode, slot_duration = x.slot_duration,
             max_queue_length = NULL, is_active = 1, is_deleted = 0
FROM doctor_time_slots s
JOIN doctor_availability a ON a.availability_id = s.availability_id
JOIN @days d ON d.day_of_week = a.day_of_week AND d.enabled = 1
JOIN @sessions x ON x.start_time = s.start_time
WHERE a.doctor_id = @doctor AND a.clinic_id = @clinic;

INSERT INTO doctor_time_slots (availability_id, start_time, end_time, booking_mode, slot_duration, max_queue_length, is_deleted, is_active)
SELECT a.availability_id, x.start_time, x.end_time, x.booking_mode, x.slot_duration, NULL, 0, 1
FROM doctor_availability a
JOIN @days d ON d.day_of_week = a.day_of_week AND d.enabled = 1
CROSS JOIN @sessions x
WHERE a.doctor_id = @doctor AND a.clinic_id = @clinic
  AND NOT EXISTS (SELECT 1 FROM doctor_time_slots s WHERE s.availability_id = a.availability_id AND s.start_time = x.start_time);

-- ── 3. Clinic stock for his medicines ────────────────────────────────────────
DECLARE @stock TABLE (brand NVARCHAR(100), unit NVARCHAR(20), reorder DECIMAL(10,2), price DECIMAL(10,2), cost DECIMAL(10,2), opening DECIMAL(10,2));
INSERT INTO @stock VALUES
 (N'Dolo 650',N'tablet',50,2,1.2,300), (N'Cetzine',N'tablet',30,2,1,200), (N'Pan 40',N'tablet',30,8,5,150),
 (N'Amlong',N'tablet',30,3,1.8,100), (N'Azithral',N'tablet',15,25,18,45), (N'Glycomet',N'tablet',30,2,1.2,120),
 (N'Ambrodil',N'bottle',5,95,70,12), (N'Voveran',N'vial',10,30,18,40), (N'Emeset',N'vial',10,25,14,30),
 (N'Vigamox',N'bottle',3,180,140,6), (N'Electral',N'sachet',20,22,16,60), (N'Asthalin',N'piece',2,160,125,4),
 (N'Lacto Calamine',N'bottle',3,110,85,8), (N'Dispovan',N'piece',50,5,2.5,200);

DECLARE @meds TABLE (medicine_id INT PRIMARY KEY, unit NVARCHAR(20), reorder DECIMAL(10,2), price DECIMAL(10,2), cost DECIMAL(10,2), opening DECIMAL(10,2));
INSERT INTO @meds
SELECT m.medicine_id, s.unit, s.reorder, s.price, s.cost, s.opening
FROM @stock s
JOIN Medicine_Master m ON m.brand_name = s.brand
JOIN Doctor_Medicine dm ON dm.medicine_id = m.medicine_id AND dm.doctor_id = @doctor AND dm.is_active = 1;

INSERT INTO Clinic_Medicine (clinic_id, medicine_id, unit, reorder_level, sale_price)
SELECT @clinic, i.medicine_id, i.unit, i.reorder, i.price FROM @meds i
WHERE NOT EXISTS (SELECT 1 FROM Clinic_Medicine c WHERE c.clinic_id = @clinic AND c.medicine_id = i.medicine_id);

INSERT INTO Clinic_Stock_Movement (clinic_id, medicine_id, qty, reason, unit_cost, note, created_by_id, created_by_role)
SELECT @clinic, i.medicine_id, i.opening, 'purchase', i.cost, N'Opening stock (demo Rahul Samant)', @doctor, 1 FROM @meds i;

-- ── 4. Demo patients ─────────────────────────────────────────────────────────
DECLARE @people TABLE (n INT PRIMARY KEY, name NVARCHAR(100), gender_id INT, dob DATE, address NVARCHAR(100));
INSERT INTO @people VALUES
 (1,N'Ramesh Gawade',1,'1968-03-14',N'Kudal Bazar'),        (2,N'Sushma Naik',2,'1975-07-22',N'Pinguli, Kudal'),
 (3,N'Vinayak Parab',1,'1959-11-02',N'Oros, Sindhudurg'),   (4,N'Anita Sawant',2,'1982-01-30',N'Kasal'),
 (5,N'Dilip Prabhu',1,'1971-09-18',N'Sawantwadi'),          (6,N'Leena Kamat',2,'1990-05-05',N'Malvan Road, Kudal'),
 (7,N'Shankar Raut',1,'1963-12-11',N'Zarap'),               (8,N'Pallavi Desai',2,'1986-08-27',N'Kudal Station Road'),
 (9,N'Mohan Tendulkar',1,'1955-04-09',N'Nerur'),            (10,N'Kalpana Gaonkar',2,'1979-02-16',N'Mangaon'),
 (11,N'Ajit Shirsat',1,'1984-10-21',N'Vengurla Road, Kudal'),(12,N'Mangal Kadam',2,'1966-06-03',N'Akeri'),
 (13,N'Santosh Khot',1,'1977-03-25',N'Kudal MIDC'),         (14,N'Rohini Marathe',2,'1992-12-08',N'Pinguli'),
 (15,N'Bhaskar Dalvi',1,'1958-07-14',N'Humras'),            (16,N'Shobha Salunkhe',2,'1973-11-29',N'Kasal'),
 (17,N'Prashant Velankar',1,'1989-01-17',N'Oros'),          (18,N'Neelam Patil',2,'1981-04-04',N'Sawantwadi'),
 (19,N'Ganpat Mestry',1,'1961-08-12',N'Bambarde'),          (20,N'Jyoti Chavan',2,'1995-09-23',N'Kudal Bazar'),
 (21,N'Mahadev Kubal',1,'1970-05-30',N'Walawal'),           (22,N'Sarita Parulekar',2,'1987-02-11',N'Nerur'),
 (23,N'Umesh Bandekar',1,'1983-06-19',N'Zarap'),            (24,N'Vaishali Sawant',2,'1976-10-07',N'Kudal Station Road'),
 (25,N'Datta Pednekar',1,'1957-01-28',N'Mangaon'),          (26,N'Rupa Shetye',2,'1991-07-15',N'Akeri'),
 (27,N'Kishor Gawas',1,'1980-03-03',N'Pinguli'),            (28,N'Asha Malvankar',2,'1969-12-20',N'Malvan Road, Kudal'),
 (29,N'Nilesh Morje',1,'1993-08-08',N'Oros'),               (30,N'Sunanda Redkar',2,'1964-04-26',N'Humras'),
 (31,N'Tukaram Lad',1,'1952-09-10',N'Kasal'),               (32,N'Prachi Kerkar',2,'1998-11-13',N'Kudal MIDC'),
 (33,N'Hemant Tari',1,'1974-02-02',N'Walawal'),             (34,N'Madhuri Joshi',2,'1985-05-24',N'Sawantwadi');

DECLARE @pid TABLE (n INT PRIMARY KEY, patient_id INT);
INSERT INTO Patients (name, mobile_no, Address, gender_id, DOB, role_id, active_status)
OUTPUT CAST(RIGHT(INSERTED.mobile_no, 2) AS INT), INSERTED.patient_id INTO @pid
SELECT name, CONCAT('55500001', RIGHT('0' + CAST(n AS VARCHAR), 2)), address, gender_id, dob, 2, 1 FROM @people;

-- ── 5. Bookings ──────────────────────────────────────────────────────────────
-- day 0 = today, 1..5 = the next five days the clinic is open (Sunday skipped)
DECLARE @dates TABLE (day_no INT PRIMARY KEY, d DATE);
INSERT INTO @dates VALUES (0, @today);
DECLARE @k INT = 1, @next DATE = @today;
WHILE @k <= 5
BEGIN
    SET @next = DATEADD(DAY, 1, @next);
    IF DATENAME(WEEKDAY, @next) <> 'Sunday' BEGIN INSERT INTO @dates VALUES (@k, @next); SET @k += 1; END
END

-- day, queue patients, slot patients, first patient n
DECLARE @plan TABLE (day_no INT, queue_n INT, slot_n INT, first_n INT);
-- future days are slot bookings only: a queue opens on the day itself
INSERT INTO @plan VALUES (0,7,4,1), (1,0,5,12), (2,0,4,17), (3,0,5,21), (4,0,4,26), (5,0,5,30);

DECLARE @symptoms TABLE (k INT PRIMARY KEY, s NVARCHAR(200));
INSERT INTO @symptoms VALUES (0,N'Chest discomfort on walking'), (1,N'Fever and body ache since 2 days'),
 (2,N'Palpitations at night'), (3,N'BP follow-up'), (4,N'Breathlessness on climbing stairs'),
 (5,N'Cough and cold'), (6,N'Routine check-up'), (7,N'Swelling in feet');

DECLARE @day INT, @d DATE, @qn INT, @sn INT, @first INT, @queue_slot INT, @eve_slot INT, @queue_id INT, @i INT, @n INT;
DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT p.day_no, x.d, p.queue_n, p.slot_n, p.first_n FROM @plan p JOIN @dates x ON x.day_no = p.day_no;
OPEN c;
FETCH NEXT FROM c INTO @day, @d, @qn, @sn, @first;
WHILE @@FETCH_STATUS = 0
BEGIN
    SELECT @queue_slot = MAX(CASE WHEN s.booking_mode = 1 THEN s.slot_id END),
           @eve_slot   = MAX(CASE WHEN s.booking_mode = 2 THEN s.slot_id END)
    FROM doctor_time_slots s JOIN doctor_availability a ON a.availability_id = s.availability_id
    WHERE a.doctor_id = @doctor AND a.clinic_id = @clinic AND a.day_of_week = DATENAME(WEEKDAY, @d) AND s.is_active = 1;

    -- morning queue: one doctor_queue row, not started (queue_status 0)
    IF @qn > 0
    BEGIN
        INSERT INTO doctor_queue (slot_id, doctor_id, queue_date, total_queue, current_serving, current_patient_id,
                                  queue_status, completed_count, max_queue, clinic_id)
        VALUES (@queue_slot, @doctor, @d, @qn, 0, 0, 0, 0, NULL, @clinic);
        SET @queue_id = SCOPE_IDENTITY();
    END

    SET @i = 1;
    WHILE @i <= @qn
    BEGIN
        SET @n = @first + @i - 1;
        INSERT INTO appointments (doctor_id, patient_id, user_type, appointment_date, booking_type, queue_number,
                                  queue_id, slot_id, symptoms, clinic_id, status)
        SELECT @doctor, p.patient_id, 1, @d, 1, @i, @queue_id, @queue_slot,
               (SELECT s FROM @symptoms WHERE k = @n % 8), @clinic, 'booked'
        FROM @pid p WHERE p.n = @n;
        SET @i += 1;
    END

    -- evening slots: 19:00, 19:15, 19:30 ...
    SET @i = 1;
    WHILE @i <= @sn
    BEGIN
        SET @n = @first + @qn + @i - 1;
        INSERT INTO appointments (doctor_id, patient_id, user_type, appointment_date, start_time, end_time,
                                  booking_type, slot_id, symptoms, clinic_id, status)
        SELECT @doctor, p.patient_id, 1, @d,
               DATEADD(MINUTE, 15 * (@i - 1), CAST('19:00' AS TIME)),
               DATEADD(MINUTE, 15 * @i, CAST('19:00' AS TIME)),
               2, @eve_slot, (SELECT s FROM @symptoms WHERE k = @n % 8), @clinic, 'booked'
        FROM @pid p WHERE p.n = @n;
        SET @i += 1;
    END

    FETCH NEXT FROM c INTO @day, @d, @qn, @sn, @first;
END
CLOSE c; DEALLOCATE c;

COMMIT TRAN;

SELECT x.d AS appointment_date, DATENAME(WEEKDAY, x.d) AS day,
       SUM(CASE WHEN a.booking_type = 1 THEN 1 ELSE 0 END) AS queue,
       SUM(CASE WHEN a.booking_type = 2 THEN 1 ELSE 0 END) AS slots
FROM @dates x JOIN appointments a ON a.appointment_date = x.d AND a.doctor_id = @doctor
JOIN Patients p ON p.patient_id = a.patient_id AND p.mobile_no BETWEEN '5550000101' AND '5550000134'
GROUP BY x.d ORDER BY x.d;
