-- Demo bookings and medicines for Dr. Arjun Sharma (doctor_id 3, mobile
-- 8262878298, clinic CL003). His own weekly schedule and bookings are kept.
--   * the 14 standard medicines linked to him + opening clinic stock.
--   * 30 demo patients, mobile 5550000201..5550000230. Not valid Indian
--     mobiles on purpose: the WhatsApp reminder job skips them, so no real
--     person is messaged. They cannot log in.
--   * today: 5 more in today's queue session (numbered after the existing
--     tokens) + 3 slot bookings; the next 5 open days: 4-5 slot bookings each.
--     Future days are slot bookings only (a queue opens on the day itself).
--     Slot times skip any time already booked.
--
-- Dates are relative to the day it runs. Stops if the demo patients exist.
-- Undo: scripts/remove-demo-arjun-sharma.sql

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @doctor INT = 3, @clinic NVARCHAR(50) = 'CL003';
DECLARE @today DATE = CAST(GETDATE() AS DATE);

IF NOT EXISTS (SELECT 1 FROM doctor_login WHERE doctor_id = @doctor AND clinic_id = @clinic)
BEGIN RAISERROR('Doctor 3 / clinic CL003 not found', 16, 1); ROLLBACK TRAN; RETURN; END
IF EXISTS (SELECT 1 FROM Patients WHERE mobile_no BETWEEN '5550000201' AND '5550000230')
BEGIN RAISERROR('Demo patients for Dr. Arjun Sharma already exist', 16, 1); ROLLBACK TRAN; RETURN; END

-- ── 1. Medicines + clinic stock ──────────────────────────────────────────────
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
FROM @stock s JOIN Medicine_Master m ON m.brand_name = s.brand;
IF (SELECT COUNT(*) FROM @meds) <> 14
BEGIN RAISERROR('Standard medicines missing from Medicine_Master', 16, 1); ROLLBACK TRAN; RETURN; END

INSERT INTO Doctor_Medicine (doctor_id, medicine_id, is_active)
SELECT @doctor, i.medicine_id, 1 FROM @meds i
WHERE NOT EXISTS (SELECT 1 FROM Doctor_Medicine d WHERE d.doctor_id = @doctor AND d.medicine_id = i.medicine_id);
UPDATE d SET is_active = 1 FROM Doctor_Medicine d JOIN @meds i ON i.medicine_id = d.medicine_id WHERE d.doctor_id = @doctor;

INSERT INTO Clinic_Medicine (clinic_id, medicine_id, unit, reorder_level, sale_price)
SELECT @clinic, i.medicine_id, i.unit, i.reorder, i.price FROM @meds i
WHERE NOT EXISTS (SELECT 1 FROM Clinic_Medicine c WHERE c.clinic_id = @clinic AND c.medicine_id = i.medicine_id);

INSERT INTO Clinic_Stock_Movement (clinic_id, medicine_id, qty, reason, unit_cost, note, created_by_id, created_by_role)
SELECT @clinic, i.medicine_id, i.opening, 'purchase', i.cost, N'Opening stock (demo Arjun Sharma)', @doctor, 1 FROM @meds i;

-- ── 2. Demo patients ─────────────────────────────────────────────────────────
DECLARE @people TABLE (n INT PRIMARY KEY, name NVARCHAR(100), gender_id INT, dob DATE, address NVARCHAR(100));
INSERT INTO @people VALUES
 (1,N'Suresh Kamble',1,'1966-02-11',N'Sawantwadi'),       (2,N'Rekha Naik',2,'1978-06-19',N'Kudal'),
 (3,N'Anil Parulekar',1,'1957-09-03',N'Vengurla'),        (4,N'Kavita Dhuri',2,'1984-12-27',N'Malvan'),
 (5,N'Prakash Gawde',1,'1972-04-15',N'Kankavli'),         (6,N'Meenal Sawant',2,'1991-03-08',N'Sawantwadi'),
 (7,N'Jayant Tendolkar',1,'1960-10-30',N'Banda'),         (8,N'Sneha Pednekar',2,'1988-07-21',N'Dodamarg'),
 (9,N'Raghunath Shetye',1,'1954-01-05',N'Insuli'),        (10,N'Varsha Gaonkar',2,'1981-11-14',N'Sawantwadi'),
 (11,N'Mahesh Kerkar',1,'1976-05-26',N'Kolgaon'),         (12,N'Shilpa Dalvi',2,'1993-08-02',N'Majgaon'),
 (13,N'Ashok Redkar',1,'1962-03-18',N'Shiroda'),          (14,N'Pooja Mhapsekar',2,'1996-09-29',N'Sawantwadi'),
 (15,N'Vasant Kubal',1,'1958-12-09',N'Aronda'),           (16,N'Manasi Lad',2,'1985-02-23',N'Kudal'),
 (17,N'Deepak Marathe',1,'1979-06-07',N'Banda'),          (18,N'Sujata Bandekar',2,'1970-10-16',N'Sawantwadi'),
 (19,N'Gajanan Morje',1,'1964-07-28',N'Madkhol'),         (20,N'Ankita Raut',2,'1998-04-12',N'Charathe'),
 (21,N'Narayan Gawas',1,'1953-11-01',N'Sawantwadi'),      (22,N'Swati Khanolkar',2,'1987-01-25',N'Vengurla'),
 (23,N'Rohit Velip',1,'1990-05-17',N'Dodamarg'),          (24,N'Lata Govekar',2,'1967-08-31',N'Insuli'),
 (25,N'Sanjay Chavan',1,'1975-12-22',N'Kolgaon'),         (26,N'Priti Salgaonkar',2,'1994-03-04',N'Majgaon'),
 (27,N'Vilas Mestry',1,'1961-09-13',N'Shiroda'),          (28,N'Nanda Kudalkar',2,'1971-06-24',N'Sawantwadi'),
 (29,N'Omkar Tari',1,'1992-02-06',N'Aronda'),             (30,N'Sarika Joshi',2,'1983-10-19',N'Banda');

DECLARE @pid TABLE (n INT PRIMARY KEY, patient_id INT);
INSERT INTO Patients (name, mobile_no, Address, gender_id, DOB, role_id, active_status)
OUTPUT CAST(RIGHT(INSERTED.mobile_no, 2) AS INT), INSERTED.patient_id INTO @pid
SELECT name, CONCAT('55500002', RIGHT('0' + CAST(n AS VARCHAR), 2)), address, gender_id, dob, 2, 1 FROM @people;

-- ── 3. Bookings ──────────────────────────────────────────────────────────────
-- day 0 = today, 1..5 = the next five days with an enabled session
DECLARE @dates TABLE (day_no INT PRIMARY KEY, d DATE);
INSERT INTO @dates VALUES (0, @today);
DECLARE @k INT = 1, @next DATE = @today;
WHILE @k <= 5
BEGIN
    SET @next = DATEADD(DAY, 1, @next);
    IF EXISTS (SELECT 1 FROM doctor_availability a JOIN doctor_time_slots s ON s.availability_id = a.availability_id
               WHERE a.doctor_id = @doctor AND a.clinic_id = @clinic AND a.is_enabled = 1 AND s.is_active = 1
                 AND a.day_of_week = DATENAME(WEEKDAY, @next))
    BEGIN INSERT INTO @dates VALUES (@k, @next); SET @k += 1; END
END

-- day, queue patients (today only), slot patients, first patient n
DECLARE @plan TABLE (day_no INT, queue_n INT, slot_n INT, first_n INT);
INSERT INTO @plan VALUES (0,5,3,1), (1,0,4,9), (2,0,5,13), (3,0,4,18), (4,0,5,22), (5,0,4,27);

DECLARE @symptoms TABLE (k INT PRIMARY KEY, s NVARCHAR(200));
INSERT INTO @symptoms VALUES (0,N'Chest pain on exertion'), (1,N'Fever and body ache since 2 days'),
 (2,N'Palpitations and giddiness'), (3,N'BP follow-up'), (4,N'Breathlessness at night'),
 (5,N'Cough and cold'), (6,N'Routine check-up'), (7,N'Swelling in feet');

DECLARE @day INT, @d DATE, @qn INT, @sn INT, @first INT, @queue_slot INT, @queue_id INT, @qno INT, @i INT, @n INT;
DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT p.day_no, x.d, p.queue_n, p.slot_n, p.first_n FROM @plan p JOIN @dates x ON x.day_no = p.day_no;
OPEN c;
FETCH NEXT FROM c INTO @day, @d, @qn, @sn, @first;
WHILE @@FETCH_STATUS = 0
BEGIN
    -- queue (today only): join the day's queue row, or open one (not started)
    IF @qn > 0
    BEGIN
        SET @queue_slot = NULL; SET @queue_id = NULL;
        SELECT TOP 1 @queue_slot = s.slot_id
        FROM doctor_time_slots s JOIN doctor_availability a ON a.availability_id = s.availability_id
        WHERE a.doctor_id = @doctor AND a.clinic_id = @clinic AND a.day_of_week = DATENAME(WEEKDAY, @d)
          AND s.is_active = 1 AND s.booking_mode IN (1, 3)
        ORDER BY s.start_time;
        IF @queue_slot IS NULL
        BEGIN RAISERROR('No queue session today for Dr. Arjun Sharma', 16, 1); ROLLBACK TRAN; RETURN; END

        SELECT @queue_id = queue_id FROM doctor_queue
        WHERE doctor_id = @doctor AND queue_date = @d AND slot_id = @queue_slot;
        IF @queue_id IS NULL
        BEGIN
            INSERT INTO doctor_queue (slot_id, doctor_id, queue_date, total_queue, current_serving, current_patient_id,
                                      queue_status, completed_count, max_queue, clinic_id)
            VALUES (@queue_slot, @doctor, @d, 0, 0, 0, 0, 0, NULL, @clinic);
            SET @queue_id = SCOPE_IDENTITY();
        END

        SELECT @qno = ISNULL(MAX(queue_number), 0) FROM appointments
        WHERE doctor_id = @doctor AND appointment_date = @d AND slot_id = @queue_slot;

        SET @i = 1;
        WHILE @i <= @qn
        BEGIN
            SET @n = @first + @i - 1;
            INSERT INTO appointments (doctor_id, patient_id, user_type, appointment_date, booking_type, queue_number,
                                      queue_id, slot_id, symptoms, clinic_id, status)
            SELECT @doctor, p.patient_id, 1, @d, 1, @qno + @i, @queue_id, @queue_slot,
                   (SELECT s FROM @symptoms WHERE k = @n % 8), @clinic, 'booked'
            FROM @pid p WHERE p.n = @n;
            SET @i += 1;
        END
        UPDATE doctor_queue SET total_queue = ISNULL(total_queue, 0) + @qn WHERE queue_id = @queue_id;
    END

    -- slots: the earliest free times in the day's slot sessions (today: from now on)
    IF @sn > 0
    BEGIN
        DECLARE @free TABLE (rn INT PRIMARY KEY, slot_id INT, t TIME, dur INT);
        DELETE FROM @free;
        ;WITH sess AS (
            SELECT s.slot_id, s.start_time, s.end_time, s.slot_duration
            FROM doctor_time_slots s JOIN doctor_availability a ON a.availability_id = s.availability_id
            WHERE a.doctor_id = @doctor AND a.clinic_id = @clinic AND a.day_of_week = DATENAME(WEEKDAY, @d)
              AND s.is_active = 1 AND s.booking_mode IN (2, 3) AND s.slot_duration > 0
        ), digits AS (SELECT v FROM (VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9)) d(v)),
        steps AS (SELECT a.v * 100 + b.v * 10 + c.v AS k FROM digits a CROSS JOIN digits b CROSS JOIN digits c)
        INSERT INTO @free (rn, slot_id, t, dur)
        SELECT TOP (@sn) ROW_NUMBER() OVER (ORDER BY x.t), x.slot_id, x.t, x.slot_duration
        FROM (SELECT ss.slot_id, ss.slot_duration, DATEADD(MINUTE, ss.slot_duration * st.k, ss.start_time) AS t, ss.end_time
              FROM sess ss CROSS JOIN steps st
              -- TIME wraps at midnight, so bound the step count by the session length
              WHERE st.k < DATEDIFF(MINUTE, ss.start_time, ss.end_time) / ss.slot_duration) x
        WHERE NOT EXISTS (SELECT 1 FROM appointments a
                          WHERE a.doctor_id = @doctor AND a.appointment_date = @d AND a.start_time = x.t
                            AND a.status IN ('booked', 'in_progress', 'completed', 'skipped'))
          AND (@d > @today OR x.t > CAST(DATEADD(MINUTE, 30, GETDATE()) AS TIME))
        ORDER BY x.t;

        IF (SELECT COUNT(*) FROM @free) < @sn
        BEGIN RAISERROR('Not enough free slot times', 16, 1); ROLLBACK TRAN; RETURN; END

        INSERT INTO appointments (doctor_id, patient_id, user_type, appointment_date, start_time, end_time,
                                  booking_type, slot_id, symptoms, clinic_id, status)
        SELECT @doctor, p.patient_id, 1, @d, f.t, DATEADD(MINUTE, f.dur, f.t), 2, f.slot_id,
               (SELECT s FROM @symptoms WHERE k = (@first + @qn + f.rn - 1) % 8), @clinic, 'booked'
        FROM @free f JOIN @pid p ON p.n = @first + @qn + f.rn - 1;
    END

    FETCH NEXT FROM c INTO @day, @d, @qn, @sn, @first;
END
CLOSE c; DEALLOCATE c;

COMMIT TRAN;

SELECT x.d AS appointment_date, DATENAME(WEEKDAY, x.d) AS day,
       SUM(CASE WHEN a.booking_type = 1 THEN 1 ELSE 0 END) AS queue,
       SUM(CASE WHEN a.booking_type = 2 THEN 1 ELSE 0 END) AS slots,
       STRING_AGG(CONVERT(varchar(5), a.start_time), ' ') WITHIN GROUP (ORDER BY a.start_time) AS slot_times
FROM @dates x JOIN appointments a ON a.appointment_date = x.d AND a.doctor_id = @doctor
JOIN Patients p ON p.patient_id = a.patient_id AND p.mobile_no BETWEEN '5550000201' AND '5550000230'
GROUP BY x.d ORDER BY x.d;
