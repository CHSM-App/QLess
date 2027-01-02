// GET /doctor/ledgerReports/{collection|expenses|refunds|profit}?clinic_id=&from=YYYY-MM-DD&to=YYYY-MM-DD
// Read-only ledger views built from tables that already exist (doctor only, like the cashbook).
const express = require('express');
const sql = require('mssql');
const db = require('../../db');
const log = require('../../middleware/logger');
const ownStaff = require('../../middleware/ownStaff');

const router = express.Router();
ownStaff(router);

const DAY = /^\d{4}-\d{2}-\d{2}$/;
const NAME = `CASE WHEN a.user_type = 2 THEN fm.name ELSE pt.name END`;
const JOINS = `
  JOIN dbo.appointments a ON a.appointment_id = p.appointment_id
  LEFT JOIN dbo.Patients pt ON ISNULL(a.user_type, 1) <> 2 AND pt.patient_id = a.patient_id
  LEFT JOIN dbo.family_members fm ON a.user_type = 2 AND fm.member_id = a.patient_id`;
// shortcut: old visits with no clinic show in every clinic (same as cashbook)
const CLINIC = `(a.clinic_id = @clinic_id OR a.clinic_id IS NULL)`;
const PAID_DAY = `CAST(ISNULL(p.paid_at, p.created_at) AS date)`;
const IN_RANGE = (col) => `${col} >= TRY_CONVERT(date, @from) AND ${col} <= TRY_CONVERT(date, @to)`;

const QUERIES = {
  // every paid visit fee: when, who, how
  collection: `SELECT TOP 5000 CONVERT(char(10), ${PAID_DAY}, 23) AS date, ${NAME} AS title, p.mode, p.amount
    FROM dbo.appointment_payments p ${JOINS}
    WHERE p.doctor_id = @doctor_id AND p.status = 'paid' AND ${CLINIC} AND ${IN_RANGE(PAID_DAY)}
    ORDER BY ${PAID_DAY}, p.payment_id`,
  // clinic_expenses already includes salary and advances (payroll writes there)
  expenses: `SELECT TOP 5000 CONVERT(char(10), e.expense_date, 23) AS date, e.category AS title, ISNULL(e.title, e.note) AS detail,
           e.payment_mode AS mode, e.amount, e.vendor_name, e.vendor_phone, e.note, e.title AS bill_title,
           ISNULL(e.payment_status, 'paid') AS status,
           CASE WHEN e.payment_status IS NULL THEN e.amount
                ELSE ISNULL((SELECT SUM(x.amount) FROM dbo.expense_payments x WHERE x.expense_id = e.expense_id), 0) END AS amount_paid
    FROM dbo.clinic_expenses e
    WHERE e.doctor_id = @doctor_id AND e.clinic_id = @clinic_id AND ${IN_RANGE('e.expense_date')}
    ORDER BY e.expense_date, e.expense_id`,
  // Staff ledger (same four views as the hotel app). Salary is by salary month, advances by the day they were given.
  // staff: one row per person. Advance owed = given - closed (repaid / written off) - cut from salaries, up to the end date.
  staff: `SELECT r.recep_id, r.name AS title,
      ISNULL((SELECT SUM(e.net_amount) FROM dbo.staff_salary_entries e WHERE e.recep_id = r.recep_id AND e.doctor_id = @doctor_id
              AND e.clinic_id = @clinic_id AND e.period >= DATEFROMPARTS(YEAR(TRY_CONVERT(date, @from)), MONTH(TRY_CONVERT(date, @from)), 1) AND e.period <= TRY_CONVERT(date, @to)), 0) AS salary,
      ISNULL((SELECT SUM(p.amount) FROM dbo.staff_salary_entries e JOIN dbo.clinic_expenses x ON x.salary_entry_id = e.entry_id
              JOIN dbo.expense_payments p ON p.expense_id = x.expense_id WHERE e.recep_id = r.recep_id AND e.doctor_id = @doctor_id
              AND e.clinic_id = @clinic_id AND e.period >= DATEFROMPARTS(YEAR(TRY_CONVERT(date, @from)), MONTH(TRY_CONVERT(date, @from)), 1) AND e.period <= TRY_CONVERT(date, @to)), 0) AS paid,
      ISNULL((SELECT SUM(a.amount) FROM dbo.staff_salary_advances a WHERE a.recep_id = r.recep_id AND a.doctor_id = @doctor_id
              AND a.clinic_id = @clinic_id AND ${IN_RANGE('a.advance_date')}), 0) AS advance_given,
      ISNULL((SELECT SUM(e.advance_recovered) FROM dbo.staff_salary_entries e WHERE e.recep_id = r.recep_id AND e.doctor_id = @doctor_id
              AND e.clinic_id = @clinic_id AND e.period >= DATEFROMPARTS(YEAR(TRY_CONVERT(date, @from)), MONTH(TRY_CONVERT(date, @from)), 1) AND e.period <= TRY_CONVERT(date, @to)), 0) AS advance_recovered,
      CASE WHEN ISNULL((SELECT SUM(a.amount - a.settled_amount) FROM dbo.staff_salary_advances a WHERE a.recep_id = r.recep_id
              AND a.doctor_id = @doctor_id AND a.clinic_id = @clinic_id AND a.advance_date <= TRY_CONVERT(date, @to)), 0)
              - ISNULL((SELECT SUM(e.advance_recovered) FROM dbo.staff_salary_entries e WHERE e.recep_id = r.recep_id
              AND e.period <= TRY_CONVERT(date, @to)), 0) > 0
           THEN ISNULL((SELECT SUM(a.amount - a.settled_amount) FROM dbo.staff_salary_advances a WHERE a.recep_id = r.recep_id
              AND a.doctor_id = @doctor_id AND a.clinic_id = @clinic_id AND a.advance_date <= TRY_CONVERT(date, @to)), 0)
              - ISNULL((SELECT SUM(e.advance_recovered) FROM dbo.staff_salary_entries e WHERE e.recep_id = r.recep_id
              AND e.period <= TRY_CONVERT(date, @to)), 0)
           ELSE 0 END AS advance_owed
    FROM dbo.receptionist r WHERE r.doctor_id = @doctor_id AND (r.clinic_id = @clinic_id OR EXISTS (SELECT 1 FROM dbo.receptionist_clinic rc WHERE rc.recep_id = r.recep_id AND rc.clinic_id = @clinic_id))
    ORDER BY r.name`,
  // salary register: one line per person per month
  staff_register: `SELECT e.entry_id, e.recep_id, r.name AS title, CONVERT(char(7), e.period, 23) AS month, e.base_salary AS base, e.bonus, e.deductions,
      e.advance_recovered, e.net_amount AS net,
      ISNULL((SELECT SUM(p.amount) FROM dbo.clinic_expenses x JOIN dbo.expense_payments p ON p.expense_id = x.expense_id
              WHERE x.salary_entry_id = e.entry_id), 0) AS paid
    FROM dbo.staff_salary_entries e JOIN dbo.receptionist r ON r.recep_id = e.recep_id
    WHERE e.doctor_id = @doctor_id AND e.clinic_id = @clinic_id AND e.period >= DATEFROMPARTS(YEAR(TRY_CONVERT(date, @from)), MONTH(TRY_CONVERT(date, @from)), 1) AND e.period <= TRY_CONVERT(date, @to)
    ORDER BY e.period, r.name`,
  // advances & loans: every advance given in the period
  // 'cut' = how much of it was taken from later salaries (oldest advance first, from the salary sheets' advance_recovered)
  staff_advances: `SELECT * FROM (
    SELECT a.advance_id, a.recep_id, r.name AS title, CONVERT(char(10), a.advance_date, 23) AS date, a.advance_date AS d0, a.amount, a.reason,
      a.settled_amount, a.settled_kind, CONVERT(char(10), a.settled_date, 23) AS settled_date,
      CASE WHEN pool.p - bef.b <= 0 THEN 0 WHEN pool.p - bef.b >= a.amount - a.settled_amount THEN a.amount - a.settled_amount ELSE pool.p - bef.b END AS cut
    FROM dbo.staff_salary_advances a JOIN dbo.receptionist r ON r.recep_id = a.recep_id
    CROSS APPLY (SELECT ISNULL(SUM(x.advance_recovered), 0) AS p FROM dbo.staff_salary_entries x WHERE x.recep_id = a.recep_id AND x.period <= TRY_CONVERT(date, @to)) pool
    CROSS APPLY (SELECT ISNULL(SUM(y.amount - y.settled_amount), 0) AS b FROM dbo.staff_salary_advances y WHERE y.recep_id = a.recep_id AND y.doctor_id = @doctor_id AND y.clinic_id = @clinic_id
                 AND (y.advance_date < a.advance_date OR (y.advance_date = a.advance_date AND y.advance_id < a.advance_id))) bef
    WHERE a.doctor_id = @doctor_id AND a.clinic_id = @clinic_id AND a.advance_date <= TRY_CONVERT(date, @to)) t
    WHERE ${IN_RANGE('t.d0')}
    ORDER BY t.d0, t.advance_id`,
  // salary paid: each instalment actually paid in the period
  staff_paid: `SELECT e.recep_id, r.name AS title, CONVERT(char(10), p.paid_date, 23) AS date, CONVERT(char(7), e.period, 23) AS month,
      p.amount, p.payment_mode AS mode
    FROM dbo.expense_payments p JOIN dbo.clinic_expenses x ON x.expense_id = p.expense_id
      JOIN dbo.staff_salary_entries e ON e.entry_id = x.salary_entry_id JOIN dbo.receptionist r ON r.recep_id = e.recep_id
    WHERE e.doctor_id = @doctor_id AND e.clinic_id = @clinic_id AND ${IN_RANGE('p.paid_date')}
    ORDER BY p.paid_date, p.payment_id`,
  // cancelled visits whose fee was already paid: money that may have to go back
  refunds: `SELECT TOP 5000 CONVERT(char(10), a.appointment_date, 23) AS date, ${NAME} AS title, p.mode, p.amount
    FROM dbo.appointment_payments p ${JOINS}
    WHERE p.doctor_id = @doctor_id AND p.status = 'paid' AND a.status IN ('cancelled', 'cancled')
      AND ${CLINIC} AND ${IN_RANGE('a.appointment_date')}
    ORDER BY a.appointment_date, p.payment_id`,
  // income by mode, expenses by category, plus the medicine bought (bill amount, else the
  // lines' total: same as the Expenses screen; an edited bill counts once, as its newest version)
  profit: `WITH c AS (
      SELECT MIN(m.movement_id) AS movement_id, MAX(CAST(m.bill_group AS CHAR(36))) AS grp,
             SUM(m.qty * ISNULL(m.unit_cost, 0)) AS total
      FROM dbo.Clinic_Stock_Movement m
      WHERE m.clinic_id = @clinic_id AND m.reason = 'purchase'
        AND NOT EXISTS (SELECT 1 FROM dbo.Clinic_Stock_Movement x WHERE x.reverses_id = m.movement_id)
        AND ${IN_RANGE('CAST(m.created_at AS date)')}
      GROUP BY ISNULL(CAST(m.bill_group AS CHAR(36)), CAST(m.movement_id AS VARCHAR(20))))
    SELECT 'income' AS kind, p.mode AS label, SUM(p.amount) AS amount
    FROM dbo.appointment_payments p ${JOINS}
    WHERE p.doctor_id = @doctor_id AND p.status = 'paid' AND ${CLINIC} AND ${IN_RANGE(PAID_DAY)}
    GROUP BY p.mode
    UNION ALL
    -- a category tagged Interest / Income Tax (Expenses > Categories) gets its own rows
    SELECT CASE t.tag WHEN 'interest' THEN 'interest' WHEN 'tax' THEN 'tax' ELSE 'expense' END, e.category, SUM(e.amount)
    FROM dbo.clinic_expenses e
    LEFT JOIN dbo.expense_category_tags t ON t.doctor_id = e.doctor_id AND t.clinic_id = e.clinic_id AND t.category = e.category
    WHERE e.doctor_id = @doctor_id AND e.clinic_id = @clinic_id AND ${IN_RANGE('e.expense_date')}
      -- like the hotel app: an advance is money the person owes, not a cost. It reaches the P&L when it
      -- is cut from pay or written off (the three rows below); the cashbook still shows the cash out
      AND e.salary_advance_id IS NULL
    GROUP BY e.category, t.tag
    UNION ALL
    -- advances cut from pay, in the month the salary is for
    SELECT 'expense', N'Staff salary: advances cut from pay', SUM(s.advance_recovered)
    FROM dbo.staff_salary_entries s
    WHERE s.doctor_id = @doctor_id AND s.clinic_id = @clinic_id AND ${IN_RANGE('EOMONTH(s.period)')}
    HAVING SUM(s.advance_recovered) > 0
    UNION ALL
    -- saved salaries with no payment yet (once paid in part or full, the salary is one expense for the net above)
    SELECT 'expense', N'Staff salary: earned, not paid yet', SUM(s.net_amount)
    FROM dbo.staff_salary_entries s
    WHERE s.doctor_id = @doctor_id AND s.clinic_id = @clinic_id AND ${IN_RANGE('EOMONTH(s.period)')}
      AND NOT EXISTS (SELECT 1 FROM dbo.clinic_expenses x WHERE x.salary_entry_id = s.entry_id)
    HAVING SUM(s.net_amount) > 0
    UNION ALL
    SELECT 'expense', N'Staff advances written off', SUM(a.settled_amount)
    FROM dbo.staff_salary_advances a
    WHERE a.doctor_id = @doctor_id AND a.clinic_id = @clinic_id AND a.settled_kind = 'WRITE_OFF' AND ${IN_RANGE('a.settled_date')}
    HAVING SUM(a.settled_amount) > 0
    UNION ALL
    SELECT 'expense', 'Medicine purchases', SUM(ISNULL(v.bill_amount, c.total))
    FROM c
    OUTER APPLY (SELECT SUM(CASE WHEN kind = 'bill' THEN amount END) AS bill_amount
                 FROM dbo.vendor_entries
                 WHERE clinic_id = @clinic_id
                   AND ((c.grp IS NOT NULL AND bill_group = TRY_CAST(c.grp AS UNIQUEIDENTIFIER))
                        OR (c.grp IS NULL AND movement_id = c.movement_id))) v
    HAVING SUM(ISNULL(v.bill_amount, c.total)) > 0`,
};

router.get('/:report', async (req, res) => {
  const q = Object.hasOwn(QUERIES, req.params.report) ? QUERIES[req.params.report] : null;
  const { clinic_id, from, to } = req.query;
  if (!q) return res.status(404).json({ success: false, message: 'Unknown ledger' });
  if (!clinic_id || !DAY.test(String(from)) || !DAY.test(String(to)) || from > to) {
    return res.status(400).json({ success: false, message: 'clinic_id, from and to (YYYY-MM-DD, from first) are required' });
  }
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    const r = await db.request()
      .input('doctor_id', sql.Int, doctorId)
      .input('clinic_id', sql.NVarChar(50), String(clinic_id))
      .input('from', sql.VarChar(10), from)
      .input('to', sql.VarChar(10), to)
      .query(q);
    return res.json({ success: true, rows: r.recordset });
  } catch (err) {
    log.error(`ledgerReports ${req.params.report} failed: ` + err.message);
    return res.status(500).json({ success: false, message: 'Could not load ledger' });
  }
});

module.exports = router;
