-- Demo bookings again for Dr. Arjun Sharma (doctor_id 3, mobile 8262878298,
-- clinic CL003 apolo), reusing the 30 demo patients made by add-demo-arjun-sharma.sql
-- (5550000201..5550000230; the WhatsApp reminder job skips them). His schedule,
-- login and own bookings are not touched; run it whenever the demo dates have passed.
--   * today: 7 in today's queue session (numbered after any existing tokens),
--     patients 1-3 first: they have visit history (add-demo-history-arjun-sharma.sql)
--     + 4 slot bookings at free times later today.
--   * the next 5 days with a slot session: 3-4 slot bookings each.
--
-- Stops if demo bookings from today on already exist.
-- Undo: scripts/remove-demo-arjun-sharma.sql removes all demo patients' data.

SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRAN;

DECLARE @doctor INT = 3, @clinic NVARCHAR(50) = 'CL003';
DECLARE @today DATE = CAST(GETDATE() AS DATE);

DECLARE @pid TABLE (n INT PRIMARY KEY, patient_id INT);
INSERT INTO @pid SELECT CAST(RIGHT(mobile_no, 2) AS INT), patient_id FROM Patients
WHERE mobile_no BETWEEN '5550000201' AND '5550000230';
IF (SELECT COUNT(*) FROM @pid) <> 30
BEGIN RAISERROR('Demo patients missing: run add-demo-arjun-sharma.sql first', 16, 1); ROLLBACK TRAN; RETURN; END
IF EXISTS (SELECT 1 FROM appointments a JOIN @pid p ON p.patient_id = a.patient_id
           WHERE a.doctor_id = @doctor AND a.user_type = 1 AND a.appointment_date >= @today
             AND a.status IN ('booked', 'in_progress', 'skipped'))
BEGIN RAISERROR('Demo bookings from today on already exist', 16, 1); ROLLBACK TRAN; RETURN; END

-- ── Bookings ──────────────────────────────────────────────────────────────
-- day 0 = today, 1..5 = the next five days with an enabled SLOT session
-- (future days are slot bookings only, so a queue-only day is skipped)
DECLARE @dates TABLE (day_no INT PRIMARY KEY, d DATE);
INSERT INTO @dates VALUES (0, @today);
DECLARE @k INT = 1, @next DATE = @today;
WHILE @k <= 5
BEGIN
    SET @next = DATEADD(DAY, 1, @next);
    IF EXISTS (SELECT 1 FROM doctor_availability a JOIN doctor_time_slots s ON s.availability_id = a.availability_id
               WHERE a.doctor_id = @doctor AND a.clinic_id = @clinic AND a.is_enabled = 1 AND s.is_active = 1
                 AND s.booking_mode IN (2, 3) AND a.day_of_week = DATENAME(WEEKDAY, @next))
    BEGIN INSERT INTO @dates VALUES (@k, @next); SET @k += 1; END
END

-- day, queue patients (today only), slot patients, first patient n
DECLARE @plan TABLE (day_no INT, queue_n INT, slot_n INT, first_n INT);
-- patients 1-3 (with visit history) are the first three in today's queue
INSERT INTO @plan VALUES (0,7,4,1), (1,0,4,12), (2,0,4,16), (3,0,4,20), (4,0,4,24), (5,0,3,28);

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
