// Test DB only (uses .env DB_NAME). Clears ALL transactional data of the doctor with mobile 9876000002
// (doctor_id 2, clinics CL002 + CL007) and loads a consistent ledger demo: ~70 days of paid visits
// (cash / UPI / card) that cover the expenses, salaries, vendors and stock of the other demo scripts,
// so the cashbook and bank book never go below zero. Keeps: the login, clinics, receptionists,
// patients and the medicine master. A JSON backup of what it deletes is written first.
// Usage: node scripts/reset-ledger-data-9876000002.js <backup-file.json>
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const fs = require('fs');
const path = require('path');
const sql = require('mssql');

const DOCTOR = 2;
const CLINICS = ['CL002', 'CL007'];

(async () => {
  if (!/test/i.test(process.env.DB_NAME || '')) throw new Error('DB_NAME is not a test database: ' + process.env.DB_NAME);
  const visitsOnly = process.env.ONLY_VISITS === '1'; // re-run just step 4
  const backup = process.argv[2];
  if (!backup && !visitsOnly) throw new Error('give a backup file path');
  const pool = await sql.connect({ user: process.env.DB_USER, password: process.env.DB_PASSWORD, server: process.env.DB_SERVER,
    port: Number(process.env.DB_PORT), database: process.env.DB_NAME, options: { encrypt: false, trustServerCertificate: true } });
  const q = async (s) => (await pool.request().query(s)).recordset;
  const who = await q(`SELECT doctor_id FROM doctor_login WHERE doctor_id = ${DOCTOR} AND mobile = '9876000002'`);
  if (!who.length) throw new Error('doctor 9876000002 not found');
  const cl = CLINICS.map((c) => `'${c}'`).join(',');

  if (!visitsOnly) {
  // 1. backup
  const tables = {
    appointments: `SELECT * FROM appointments WHERE doctor_id = ${DOCTOR}`,
    appointment_payments: `SELECT * FROM appointment_payments WHERE doctor_id = ${DOCTOR}`,
    patient_records: `SELECT * FROM patient_records WHERE doctor_id = ${DOCTOR}`,
    clinic_expenses: `SELECT * FROM clinic_expenses WHERE doctor_id = ${DOCTOR}`,
    expense_payments: `SELECT p.* FROM expense_payments p JOIN clinic_expenses e ON e.expense_id = p.expense_id WHERE e.doctor_id = ${DOCTOR}`,
    expense_vendors: `SELECT * FROM expense_vendors WHERE doctor_id = ${DOCTOR}`,
    expense_templates: `SELECT * FROM expense_templates WHERE doctor_id = ${DOCTOR}`,
    staff_salary_entries: `SELECT * FROM staff_salary_entries WHERE doctor_id = ${DOCTOR}`,
    staff_salary_advances: `SELECT * FROM staff_salary_advances WHERE doctor_id = ${DOCTOR}`,
    vendor_entries: `SELECT * FROM vendor_entries WHERE doctor_id = ${DOCTOR}`,
    Clinic_Medicine: `SELECT * FROM Clinic_Medicine WHERE clinic_id IN (${cl})`,
    Clinic_Stock_Movement: `SELECT * FROM Clinic_Stock_Movement WHERE clinic_id IN (${cl})`,
  };
  const dump = {};
  for (const [k, s] of Object.entries(tables)) dump[k] = await q(s);
  fs.writeFileSync(backup, JSON.stringify(dump));
  console.log('backup written:', backup, Object.entries(dump).map(([k, v]) => `${k}=${v.length}`).join(' '));

  // 2. clear (one transaction: all or nothing)
  const tx = new sql.Transaction(pool);
  await tx.begin();
  try {
    const run = (s) => new sql.Request(tx).query(s);
    await run(`DELETE FROM vendor_entries WHERE doctor_id = ${DOCTOR}`);
    await run(`DELETE FROM Clinic_Stock_Movement WHERE clinic_id IN (${cl}) AND reverses_id IS NOT NULL`);
    await run(`DELETE FROM Clinic_Stock_Movement WHERE clinic_id IN (${cl})`);
    await run(`DELETE FROM Clinic_Medicine WHERE clinic_id IN (${cl})`);
    await run(`DELETE p FROM expense_payments p JOIN clinic_expenses e ON e.expense_id = p.expense_id WHERE e.doctor_id = ${DOCTOR}`);
    await run(`DELETE FROM clinic_expenses WHERE doctor_id = ${DOCTOR}`);
    await run(`DELETE FROM staff_salary_entries WHERE doctor_id = ${DOCTOR}`);
    await run(`DELETE FROM staff_salary_advances WHERE doctor_id = ${DOCTOR}`);
    await run(`DELETE FROM expense_templates WHERE doctor_id = ${DOCTOR}`);
    await run(`DELETE FROM expense_vendors WHERE doctor_id = ${DOCTOR}`);
    await run(`DELETE FROM expense_category_tags WHERE doctor_id = ${DOCTOR}`);
    await run(`DELETE m FROM medical_reports m JOIN patient_records r ON r.prescription_id = m.prescription_id WHERE r.doctor_id = ${DOCTOR}`);
    await run(`DELETE pm FROM PrescriptionMedicine pm JOIN patient_records r ON r.prescription_id = pm.prescription_id WHERE r.doctor_id = ${DOCTOR}`);
    await run(`DELETE FROM patient_records WHERE doctor_id = ${DOCTOR}`);
    await run(`DELETE r FROM reviews r JOIN appointments a ON a.appointment_id = r.appointment_id WHERE a.doctor_id = ${DOCTOR}`);
    await run(`DELETE FROM appointment_payments WHERE doctor_id = ${DOCTOR}`);
    await run(`DELETE FROM appointments WHERE doctor_id = ${DOCTOR}`);
    await tx.commit();
    console.log('cleared');
  } catch (e) {
    await tx.rollback();
    throw new Error('clear failed, nothing was deleted: ' + e.message, { cause: e });
  }

  // 3. stock, vendors, expenses, salaries (they need the cleared state)
  for (const f of ['add-demo-stock-ledger-9876000002.sql', 'add-demo-batches-vendors-9876000002.sql', 'add-demo-expenses-9876000002.sql']) {
    await pool.request().batch(fs.readFileSync(path.join(__dirname, f), 'utf8'));
    console.log('loaded', f);
  }

  }
  // 4. paid visits: 70 days, 5-7 a day, no Sundays; fees 800/1000/1200/1500; ~55% UPI, ~40% cash, ~5% card
  await pool.request().batch(`
SET NOCOUNT ON; SET XACT_ABORT ON;
DECLARE @doctor INT = ${DOCTOR}, @clinic NVARCHAR(50) = 'CL002', @today DATE = CAST(GETDATE() AS date);
DECLARE @pool TABLE (i INT IDENTITY(0,1), pid INT);
INSERT INTO @pool (pid) SELECT patient_id FROM Patients WHERE patient_id BETWEEN 4 AND 20 AND patient_id <> 14 ORDER BY patient_id;
DECLARE @np INT = (SELECT COUNT(*) FROM @pool);
DECLARE @src TABLE (k INT, d DATE, v INT, pid INT, fee DECIMAL(10,2), mode NVARCHAR(10), cancelled BIT, bt INT);
;WITH n AS (SELECT TOP (70) ROW_NUMBER() OVER (ORDER BY object_id) AS n FROM sys.all_objects),
 v AS (SELECT TOP (7) ROW_NUMBER() OVER (ORDER BY object_id) AS v FROM sys.all_objects)
INSERT INTO @src
SELECT n.n * 10 + v.v, DATEADD(DAY, -n.n, @today), v.v, p.pid,
       CHOOSE((n.n * 10 + v.v) % 4 + 1, 800, 1000, 1500, 1200),
       CASE WHEN (n.n * 10 + v.v) % 20 < 11 THEN 'upi' WHEN (n.n * 10 + v.v) % 20 < 19 THEN 'cash' ELSE 'card' END,
       CASE WHEN (n.n * 10 + v.v) % 37 = 0 THEN 1 ELSE 0 END,
       2 -- slot bookings only: a token booking needs a queue row (CHK_booking_rules)
FROM n CROSS JOIN v
JOIN @pool p ON p.i = ((n.n * 10 + v.v) * 7) % @np
WHERE v.v <= 5 + n.n % 3 AND DATEDIFF(DAY, '19000107', DATEADD(DAY, -n.n, @today)) % 7 <> 0;
DECLARE @map TABLE (k INT, id INT);
MERGE appointments t USING @src s ON 1 = 0
WHEN NOT MATCHED THEN INSERT (doctor_id, patient_id, appointment_date, start_time, end_time, booking_type, queue_number, status,
                              created_at, user_type, symptoms, clinic_id, is_arrived)
 VALUES (@doctor, s.pid, s.d,
         CASE WHEN s.bt = 2 THEN TIMEFROMPARTS(9 + s.v, (s.k % 4) * 15, 0, 0, 0) END,
         CASE WHEN s.bt = 2 THEN TIMEFROMPARTS(9 + s.v, (s.k % 4) * 15 + 10, 0, 0, 0) END,
         s.bt, CASE WHEN s.bt = 1 THEN s.v END, CASE WHEN s.cancelled = 1 THEN 'CancleD' ELSE 'completed' END,
         DATEADD(MINUTE, 540 + s.v * 40, CAST(s.d AS datetime)), 1, N'Consultation', @clinic, 1)
OUTPUT s.k, inserted.appointment_id INTO @map;
INSERT INTO appointment_payments (appointment_id, patient_id, doctor_id, amount, mode, status, paid_at, created_at)
SELECT m.id, s.pid, @doctor, s.fee, s.mode, 'paid', DATEADD(MINUTE, 560 + s.v * 40, CAST(s.d AS datetime)),
       DATEADD(MINUTE, 560 + s.v * 40, CAST(s.d AS datetime))
FROM @src s JOIN @map m ON m.k = s.k WHERE s.cancelled = 0;
SELECT (SELECT COUNT(*) FROM appointments WHERE doctor_id = @doctor) AS appointments,
       (SELECT COUNT(*) FROM appointment_payments WHERE doctor_id = @doctor) AS payments;`);
  console.log('paid visits loaded');
  await pool.request().batch(fs.readFileSync(path.join(__dirname, 'add-demo-prescriptions-9876000002.sql'), 'utf8'));
  console.log('prescriptions loaded');
  await pool.close();
})().catch((e) => { console.error('FAILED:', e.message); process.exit(1); });
