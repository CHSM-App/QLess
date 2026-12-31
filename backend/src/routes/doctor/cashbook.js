// GET /doctor/cashbook?clinic_id=&from=YYYY-MM-DD&to=YYYY-MM-DD[&book=cash|bank] — the clinic's
// cashbook for one doctor (doctor only, like expenses): money in = paid visit
// payments, money out = clinic expenses and payments made to vendors. Returns the balance before `from`
// (summed in SQL) and every entry in the period, oldest first.
const express = require('express');
const sql = require('mssql');
const db = require('../../db');
const log = require('../../middleware/logger');
const ownStaff = require('../../middleware/ownStaff');

const router = express.Router();
ownStaff(router);

const DAY = /^\d{4}-\d{2}-\d{2}$/;

// amt is signed: + in, - out. d is the cash date (paid_at, else when it was noted).
const CASH = `
  SELECT CAST(ISNULL(p.paid_at, p.created_at) AS date) AS d, ISNULL(p.paid_at, p.created_at) AS at,
         p.amount AS amt, p.mode,
         CASE WHEN a.user_type = 2 THEN fm.name ELSE pt.name END AS title,
         CAST('Visit fee' AS NVARCHAR(200)) AS detail, p.payment_id AS id, 1 AS src
  FROM dbo.appointment_payments p
  JOIN dbo.appointments a ON a.appointment_id = p.appointment_id
  LEFT JOIN dbo.Patients pt ON ISNULL(a.user_type, 1) <> 2 AND pt.patient_id = a.patient_id
  LEFT JOIN dbo.family_members fm ON a.user_type = 2 AND fm.member_id = a.patient_id
  WHERE p.doctor_id = @doctor_id AND p.status = 'paid'
    -- shortcut: old visits with no clinic on them show in every clinic; backfill appointments.clinic_id if that matters
    AND (a.clinic_id = @clinic_id OR a.clinic_id IS NULL)
  UNION ALL
  SELECT e.expense_date, CAST(e.expense_date AS datetime), -e.amount, e.payment_mode,
         e.category, ISNULL(e.title, e.note), e.expense_id, 2
  FROM dbo.clinic_expenses e
  WHERE e.doctor_id = @doctor_id AND e.clinic_id = @clinic_id AND e.payment_status IS NULL
  UNION ALL
  -- a bill that can be paid in parts: the money leaves when each payment is made
  SELECT p.paid_date, CAST(p.paid_date AS datetime), -p.amount, p.payment_mode,
         e.category, ISNULL(e.title, e.note), e.expense_id, 2
  FROM dbo.expense_payments p JOIN dbo.clinic_expenses e ON e.expense_id = p.expense_id
  WHERE e.doctor_id = @doctor_id AND e.clinic_id = @clinic_id
  UNION ALL
  -- medicine bought on credit costs nothing until it is paid: the payment is the cash going out
  SELECT v.entry_date, v.created_at, -v.amount, v.payment_mode, v.vendor, N'Vendor payment', v.entry_id, 3
  FROM dbo.vendor_entries v
  WHERE v.doctor_id = @doctor_id AND v.clinic_id = @clinic_id AND v.kind = 'payment'
  UNION ALL
  -- an advance the staff member paid back: money in (a written-off one moves no cash)
  SELECT a.settled_date, CAST(a.settled_date AS datetime), a.settled_amount, a.settled_method, r.name, N'Advance repaid', a.advance_id, 4
  FROM dbo.staff_salary_advances a JOIN dbo.receptionist r ON r.recep_id = a.recep_id
  WHERE a.doctor_id = @doctor_id AND a.clinic_id = @clinic_id AND a.settled_kind = 'REPAID'`;

// Cash book = paid in cash (a blank mode counts as cash); bank book = everything else (UPI, card, bank...).
const BOOK = {
  cash: "WHERE ISNULL(NULLIF(LOWER(mode), ''), 'cash') = 'cash'",
  bank: "WHERE ISNULL(NULLIF(LOWER(mode), ''), 'cash') <> 'cash'",
};

router.get('/', async (req, res) => {
  const { clinic_id, from, to, book } = req.query;
  if (book !== undefined && !BOOK[book]) {
    return res.status(400).json({ success: false, message: 'book must be cash or bank' });
  }
  if (!clinic_id || !DAY.test(String(from)) || !DAY.test(String(to)) || from > to) {
    return res.status(400).json({ success: false, message: 'clinic_id, from and to (YYYY-MM-DD, from first) are required' });
  }
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const request = () => db.request()
      .input('doctor_id', sql.Int, doctorId)
      .input('clinic_id', sql.NVarChar(50), String(clinic_id))
      .input('from', sql.VarChar(10), from)
      .input('to', sql.VarChar(10), to);
    const opening = await request().query(
      `SELECT ISNULL(SUM(amt), 0) AS opening FROM (SELECT * FROM (${CASH}) k ${BOOK[book] || ''}) c WHERE d < TRY_CONVERT(date, @from)`);
    const entries = await request().query(
      // a visit fee also carries its appointment and patient, for the detail dialog in the app
      `SELECT TOP 5000 CONVERT(char(10), c.d, 23) AS date, c.at, c.amt AS amount, c.mode, c.title, c.detail, c.id, c.src,
              pt2.mobile_no AS mobile, CONVERT(char(10), a2.appointment_date, 23) AS appt_date,
              CONVERT(varchar(5), a2.start_time, 108) AS appt_time, a2.queue_number, a2.booking_type, a2.status AS appt_status,
              (SELECT STRING_AGG(CAST(mm.medicine_name + ISNULL(' ' + pm.frequency, '') AS nvarchar(max)), ', ')
               FROM dbo.patient_records pr
               JOIN dbo.PrescriptionMedicine pm ON pm.prescription_id = pr.prescription_id
               JOIN dbo.Medicine_Master mm ON mm.medicine_id = pm.medicine_id
               WHERE pr.appointment_id = a2.appointment_id) AS medicines,
              e2.vendor_name, e2.vendor_phone, e2.category AS exp_category, e2.note AS exp_note, e2.amount AS exp_total,
              CASE WHEN e2.expense_id IS NULL THEN NULL ELSE ISNULL(e2.payment_status, 'paid') END AS exp_status,
              CASE WHEN e2.expense_id IS NULL THEN NULL WHEN e2.payment_status IS NULL THEN e2.amount
                   ELSE ISNULL((SELECT SUM(x.amount) FROM dbo.expense_payments x WHERE x.expense_id = e2.expense_id), 0) END AS exp_paid,
              v2.ref_no AS invoice_no,
              -- the medicines bought with this vendor entry (one stock line, or every line of its bill)
              (SELECT STRING_AGG(CAST(mm.medicine_name + ' x' + CAST(CAST(m.qty AS float) AS varchar(20))
                        + ISNULL(' @ Rs ' + CAST(CAST(m.unit_cost AS float) AS varchar(20)), '') AS nvarchar(max)), ', ')
               FROM dbo.Clinic_Stock_Movement m JOIN dbo.Medicine_Master mm ON mm.medicine_id = m.medicine_id
               WHERE v2.entry_id IS NOT NULL AND m.reason = 'purchase'
                 AND (m.movement_id = v2.movement_id OR (v2.bill_group IS NOT NULL AND m.bill_group = v2.bill_group))) AS purchase_items,
              -- what this clinic still owes the vendor: bills minus payments, all dates
              CASE WHEN v2.entry_id IS NULL THEN NULL ELSE (SELECT SUM(CASE WHEN t.kind = 'bill' THEN t.amount ELSE -t.amount END)
                   FROM dbo.vendor_entries t WHERE t.doctor_id = v2.doctor_id AND t.clinic_id = v2.clinic_id AND t.vendor = v2.vendor) END AS vendor_owed
       FROM (SELECT * FROM (${CASH}) k ${BOOK[book] || ''}) c
       LEFT JOIN dbo.appointment_payments p2 ON c.src = 1 AND p2.payment_id = c.id
       LEFT JOIN dbo.appointments a2 ON a2.appointment_id = p2.appointment_id
       LEFT JOIN dbo.clinic_expenses e2 ON c.src = 2 AND e2.expense_id = c.id
       LEFT JOIN dbo.vendor_entries v2 ON c.src = 3 AND v2.entry_id = c.id
       LEFT JOIN dbo.Patients pt2 ON ISNULL(a2.user_type, 1) <> 2 AND pt2.patient_id = a2.patient_id
       WHERE c.d >= TRY_CONVERT(date, @from) AND c.d <= TRY_CONVERT(date, @to)
       ORDER BY c.d, c.at, c.src, c.id`);
    return res.json({ success: true, opening: Number(opening.recordset[0].opening), entries: entries.recordset });
  } catch (err) {
    log.error('cashbook load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load cashbook' });
  }
});

module.exports = router;
