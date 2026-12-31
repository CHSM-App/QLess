-- =============================================================================
-- Backfill appointments.clinic_id for old visits that were saved without a clinic
-- =============================================================================
-- Why: the cashbook, patient account and expense reports show a visit with no clinic
-- under EVERY clinic of the doctor, so a doctor with two clinics sees (and counts) those
-- fees twice. Giving each such visit its clinic fixes that.
--
-- What it does (read the output of steps 1 and 2 before you run step 3):
--   1. counts the visits without a clinic, per doctor, and how many clinics that doctor has
--   2. lists the doctors it will NOT touch (more than one clinic: you must decide)
--   3. sets clinic_id only for doctors that have exactly ONE clinic - no guessing
--
-- Safe to re-run (only rows with clinic_id IS NULL are touched). It runs inside a
-- transaction and ends with ROLLBACK: change the last line to COMMIT when the
-- counts shown look right.
-- =============================================================================

BEGIN TRAN;

-- clinics of each doctor (the clinics table plus doctor_login, like the ownership check)
SELECT doctor_id, COUNT(DISTINCT clinic_id) AS clinics, MIN(clinic_id) AS only_clinic
INTO #dc
FROM (SELECT doctor_id, clinic_id FROM dbo.clinics
      UNION
      SELECT doctor_id, clinic_id FROM dbo.doctor_login WHERE clinic_id IS NOT NULL) x
GROUP BY doctor_id;

-- 1) visits without a clinic, per doctor
SELECT a.doctor_id, COUNT(*) AS visits_without_clinic, ISNULL(d.clinics, 0) AS doctor_clinics
FROM dbo.appointments a
LEFT JOIN #dc d ON d.doctor_id = a.doctor_id
WHERE a.clinic_id IS NULL
GROUP BY a.doctor_id, d.clinics
ORDER BY visits_without_clinic DESC;

-- 2) NOT touched: doctors with 0 or 2+ clinics (decide these by hand)
SELECT a.doctor_id, COUNT(*) AS visits_left_as_they_are, ISNULL(d.clinics, 0) AS doctor_clinics
FROM dbo.appointments a
LEFT JOIN #dc d ON d.doctor_id = a.doctor_id
WHERE a.clinic_id IS NULL AND ISNULL(d.clinics, 0) <> 1
GROUP BY a.doctor_id, d.clinics;

-- 3) doctors with exactly one clinic: every old visit belongs to it
UPDATE a SET a.clinic_id = d.only_clinic
FROM dbo.appointments a
JOIN #dc d ON d.doctor_id = a.doctor_id AND d.clinics = 1
WHERE a.clinic_id IS NULL;
SELECT @@ROWCOUNT AS visits_updated;

DROP TABLE #dc;

ROLLBACK;  -- change to COMMIT once the numbers above are what you expect
