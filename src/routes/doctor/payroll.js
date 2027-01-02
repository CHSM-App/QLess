// /doctor/payroll — salary sheet and advances for a clinic's receptionists (migration 036).
// Doctor only; ownStaff checks clinic_id and recep_id. Same idea as the hotel app: nothing is a
// second set of books. Paying a salary or giving an advance writes a clinic_expenses row
// (category "Staff salary"), so Expenses and the Cashbook count it once.
//   GET    /?clinic_id&month=YYYY-MM       the month's sheet: one row per receptionist
//   PUT    /salary                         set a receptionist's monthly salary
//   PUT    /entry                          save a month's entry (bonus, deductions, advance recovered)
//   POST   /entry/:entry_id/pay            book the net salary as an expense
//   DELETE /entry/:entry_id                remove a month that was never paid
//   POST   /advance                        give an advance (also booked as an expense)
//   GET    /advances?clinic_id&recep_id    a receptionist's advances
const express = require('express');
const sql = require('mssql');
const db = require('../../db');
const log = require('../../middleware/logger');
const ownStaff = require('../../middleware/ownStaff');

const router = express.Router();
ownStaff(router);

const CATEGORY = 'Staff salary';
// What is paid of each salary entry: the payments of its one expense (migration 053).
const PAID_BY_ENTRY = `(SELECT x.salary_entry_id, SUM(p.amount) AS paid FROM dbo.clinic_expenses x
  JOIN dbo.expense_payments p ON p.expense_id = x.expense_id WHERE x.salary_entry_id IS NOT NULL GROUP BY x.salary_entry_id)`;
const MODES = ['cash', 'upi', 'card', 'other'];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const fail = (res, message, status = 400) => res.status(status).json({ success: false, message });
const isDate = (s) => /^\d{4}-\d{2}-\d{2}$/.test(s) && !Number.isNaN(Date.parse(s)) && new Date(s).toISOString().startsWith(s);
const isMonth = (s) => /^\d{4}-(0[1-9]|1[0-2])$/.test(s);
const round2 = (n) => Math.round(n * 100) / 100;
const money = (v) => (v === undefined || v === null || v === '' ? 0 : Number(v));
const monthLabel = (m) => `${MONTHS[Number(m.slice(5)) - 1]} ${m.slice(0, 4)}`;
const today = () => new Date().toISOString().slice(0, 10);
// Pay-rate history (like the hotel app): salary_history = [{before:'YYYY-MM-01', salary}] means that rate
// applied to months before that date. The rate for a month is the first entry that still covers it, else the current one.
const historyOf = (json) => { try { const h = JSON.parse(json || '[]'); return Array.isArray(h) ? h : []; } catch { return []; } };
const salaryFor = (period, current, json) => {
  const older = historyOf(json).sort((a, b) => a.before.localeCompare(b.before)).find((h) => period < h.before);
  return older ? Number(older.salary) : Number(current);
};
const thisMonthIst = () => new Date(Date.now() + 5.5 * 3600 * 1000).toISOString().slice(0, 7);
// The month's base pay for someone who joined or left inside it: calendar days on payroll over days in the
// month (like the hotel app). It is only the default; the doctor can change it in Edit.
function proratedSalary(monthly, period, joining, left) {
  const [y, m] = [Number(period.slice(0, 4)), Number(period.slice(5, 7))];
  const daysInMonth = new Date(Date.UTC(y, m, 0)).getUTCDate();
  let days = 0;
  for (let d = 1; d <= daysInMonth; d += 1) {
    const day = `${period.slice(0, 8)}${String(d).padStart(2, '0')}`;
    if (!(joining && day < joining) && !(left && day > left)) days += 1;
  }
  return { salary: days === daysInMonth ? Number(monthly) : round2((Number(monthly) * days) / daysInMonth), days, daysInMonth };
}
// the default base for a month: the rate in force then (pay-rate history), pro rata for a part month
const defaultBase = (p, period) => proratedSalary(salaryFor(period, p.monthly_salary, p.salary_history), period, p.joining, p.left);
const text = (v, max) => String(v || '').trim().slice(0, max) || null;

// Only advances given by the end of the month can be cut from it, and never more than is still
// unrecovered across all months.
const advanceAvailable = (r) => round2(Math.max(0,
  Math.min(Number(r.given_by_end) - Number(r.recovered_earlier), Number(r.given) - Number(r.recovered))));

// A receptionist belongs to a clinic through receptionist_clinic (migration 044); receptionist.clinic_id
// (the home clinic) still counts for anyone saved before that.
const MEMBER = `(r.clinic_id = @clinic_id OR EXISTS (SELECT 1 FROM dbo.receptionist_clinic rc
  WHERE rc.recep_id = r.recep_id AND rc.clinic_id = @clinic_id))`;

const POSITIONS = `
  SELECT r.recep_id,
    ISNULL((SELECT SUM(a.amount - a.settled_amount) FROM dbo.staff_salary_advances a
            WHERE a.recep_id = r.recep_id AND a.advance_date <= EOMONTH(@period)), 0) AS given_by_end,
    ISNULL((SELECT SUM(a.amount - a.settled_amount) FROM dbo.staff_salary_advances a WHERE a.recep_id = r.recep_id), 0) AS given,
    ISNULL((SELECT SUM(s.advance_recovered) FROM dbo.staff_salary_entries s
            WHERE s.recep_id = r.recep_id AND s.period < @period), 0) AS recovered_earlier,
    ISNULL((SELECT SUM(s.advance_recovered) FROM dbo.staff_salary_entries s
            WHERE s.recep_id = r.recep_id AND s.period <> @period), 0) AS recovered
  FROM dbo.receptionist r
  WHERE r.doctor_id = @doctor_id AND ${MEMBER}`;

async function doctorOf(req, res) {
  const id = await ownStaff.staffDoctorId(req);
  if (!id) fail(res, 'Session is out of date. Please sign in again.', 401);
  return id;
}

const req0 = (doctorId, clinicId) => db.request()
  .input('doctor_id', sql.Int, doctorId)
  .input('clinic_id', sql.NVarChar(50), String(clinicId));

async function staffRow(doctorId, clinicId, recepId) {
  const r = await req0(doctorId, clinicId).input('recep_id', sql.Int, recepId)
    .query(`SELECT r.recep_id, r.name, r.monthly_salary, r.salary_history, CONVERT(char(10), r.joining_date, 23) AS joining,
                   CONVERT(char(10), r.left_date, 23) AS [left] FROM dbo.receptionist r
            WHERE r.recep_id = @recep_id AND r.doctor_id = @doctor_id AND ${MEMBER}`);
  return r.recordset[0] || null;
}

router.get('/', async (req, res) => {
  const { clinic_id, month } = req.query;
  if (!clinic_id || !isMonth(String(month))) return fail(res, 'clinic_id and month (YYYY-MM) are required');
  try {
    const doctorId = await doctorOf(req, res); if (!doctorId) return;
    const period = `${month}-01`;
    const q = () => req0(doctorId, clinic_id).input('period', sql.VarChar(10), period);
    const [people, entries, pos, pays] = await Promise.all([
      // on the sheet: working this month (joined by its end, not left before its start), or already saved for it
      q().query(`SELECT r.recep_id, r.name, r.active_status, r.monthly_salary, r.salary_history,
                        CONVERT(char(10), r.joining_date, 23) AS joining, CONVERT(char(10), r.left_date, 23) AS [left]
                 FROM dbo.receptionist r
                 WHERE r.doctor_id = @doctor_id AND ${MEMBER}
                   AND (((r.active_status = 1 OR r.left_date >= TRY_CONVERT(date, @period))
                         AND (r.joining_date IS NULL OR r.joining_date <= EOMONTH(TRY_CONVERT(date, @period))))
                        OR EXISTS (SELECT 1 FROM dbo.staff_salary_entries s
                                   WHERE s.recep_id = r.recep_id AND s.period = TRY_CONVERT(date, @period)))
                 ORDER BY r.name`),
      q().query(`SELECT s.*, ISNULL(x.paid, 0) AS paid, c.clinic_name AS booked_in FROM dbo.staff_salary_entries s
                 LEFT JOIN ${PAID_BY_ENTRY} x ON x.salary_entry_id = s.entry_id
                 LEFT JOIN dbo.clinics c ON c.clinic_id = s.clinic_id
                 WHERE s.doctor_id = @doctor_id AND s.period = TRY_CONVERT(date, @period)`),
      q().query(POSITIONS.replace(/@period/g, 'TRY_CONVERT(date, @period)')),
      // each instalment of the month's salaries (shown under "Payments")
      q().query(`SELECT x.salary_entry_id, CONVERT(char(10), p.paid_date, 23) AS date, p.amount, p.payment_mode AS mode
                 FROM dbo.expense_payments p JOIN dbo.clinic_expenses x ON x.expense_id = p.expense_id
                 JOIN dbo.staff_salary_entries s ON s.entry_id = x.salary_entry_id
                 WHERE s.doctor_id = @doctor_id AND s.period = TRY_CONVERT(date, @period)
                 ORDER BY p.paid_date, p.payment_id`),
    ]);
    const paysOf = new Map();
    for (const p of pays.recordset) paysOf.set(p.salary_entry_id, [...(paysOf.get(p.salary_entry_id) || []), { date: p.date, amount: Number(p.amount), mode: p.mode }]);
    const entryOf = new Map(entries.recordset.map((e) => [e.recep_id, e]));
    const owed = new Map(pos.recordset.map((p) => [p.recep_id, advanceAvailable(p)]));
    const rows = people.recordset
      // a month spent entirely away has nothing to pay unless it was saved
      .filter((p) => entryOf.has(p.recep_id) || defaultBase(p, period).days > 0)
      .map((p) => {
      const e = entryOf.get(p.recep_id);
      const share = defaultBase(p, period);
      const base = e ? Number(e.base_salary) : share.salary;
      const net = e ? Number(e.net_amount) : base;
      const paidSoFar = e ? round2(Number(e.paid)) : 0;
      const status = !e ? 'NOT_SET' : paidSoFar <= 0 ? 'UNPAID' : paidSoFar + 0.005 >= net ? 'PAID' : 'PART_PAID';
      return {
        recep_id: p.recep_id, name: p.name, active: p.active_status === 1,
        monthly_salary: Number(p.monthly_salary), entry_id: e ? e.entry_id : null,
        joining_date: p.joining, left_date: p.left,
        // set only for a part month with nothing saved yet
        prorated_days: !e && share.days < share.daysInMonth ? share.days : null, days_in_month: share.daysInMonth,
        base_salary: base, bonus: e ? Number(e.bonus) : 0, deductions: e ? Number(e.deductions) : 0,
        advance_recovered: e ? Number(e.advance_recovered) : 0, net, notes: e ? e.notes : null,
        paid: paidSoFar, status, payments: e ? paysOf.get(e.entry_id) || [] : [], advance_outstanding: owed.get(p.recep_id) || 0,
        // this month was set up (and is paid) from another clinic the person works in
        booked_in: e && e.clinic_id !== String(clinic_id) ? e.booked_in || 'another clinic' : null,
      };
    });
    // a month booked in another clinic is that clinic's cost, not this one's
    const mineRows = rows.filter((r) => !r.booked_in);
    const payable = round2(mineRows.reduce((t, r) => t + r.net, 0));
    const paid = round2(mineRows.reduce((t, r) => t + r.paid, 0));
    return res.json({ success: true, month, rows, totals: { count: rows.length, payable, paid, pending: round2(payable - paid) } });
  } catch (err) {
    log.error('payroll sheet failed: ' + err.message);
    return fail(res, 'Could not load the salary sheet', 500);
  }
});

router.put('/salary', async (req, res) => {
  const { clinic_id } = req.body;
  const recepId = Number(req.body.recep_id);
  const hasSalary = req.body.monthly_salary !== undefined && req.body.monthly_salary !== null && req.body.monthly_salary !== '';
  const salary = money(req.body.monthly_salary);
  // joining_date: omit = leave as is; '' or null = clear; else YYYY-MM-DD
  const hasJoin = req.body.joining_date !== undefined;
  const joining = req.body.joining_date ? String(req.body.joining_date) : null;
  if (!clinic_id || !Number.isInteger(recepId)) return fail(res, 'clinic_id and recep_id are required');
  if (hasSalary && !(salary >= 0 && salary < 1e8)) return fail(res, 'monthly_salary must be 0 or more');
  if (joining && (!isDate(joining) || joining > today())) return fail(res, 'joining_date must be a date up to today');
  try {
    const doctorId = await doctorOf(req, res); if (!doctorId) return;
    const staff = await staffRow(doctorId, clinic_id, recepId);
    if (!staff) return fail(res, 'Staff member not found in this clinic', 404);
    // a new rate applies from this month; the old one is kept for earlier months (a rate of 0 = never set: nothing to keep)
    const newSalary = hasSalary ? salary : Number(staff.monthly_salary);
    let history = historyOf(staff.salary_history);
    const before = `${thisMonthIst()}-01`;
    if (staff.left && joining && joining > staff.left) return fail(res, 'Joined cannot be after the last day.');
    if (newSalary !== Number(staff.monthly_salary) && Number(staff.monthly_salary) > 0 && !history.some((h) => h.before === before)) {
      history = [...history, { before, salary: Number(staff.monthly_salary) }];
    }
    const r = await req0(doctorId, clinic_id).input('recep_id', sql.Int, recepId).input('s', sql.Decimal(10, 2), newSalary)
      .input('h', sql.NVarChar(sql.MAX), history.length ? JSON.stringify(history) : null)
      .input('j', sql.VarChar(10), hasJoin ? joining : (staff.joining || null))
      .query(`UPDATE r SET monthly_salary = @s, salary_history = @h, joining_date = TRY_CONVERT(date, @j) FROM dbo.receptionist r
              WHERE r.recep_id = @recep_id AND r.doctor_id = @doctor_id AND ${MEMBER}`);
    return r.rowsAffected[0] ? res.json({ success: true }) : fail(res, 'Staff member not found in this clinic', 404);
  } catch (err) {
    log.error('payroll salary failed: ' + err.message);
    return fail(res, 'Could not save the salary', 500);
  }
});

// Mark as left: the last day worked. Removes the receptionist (active_status = 0, as Remove always did) and keeps
// the date so the last month is paid pro rata. Months already saved are not touched.
router.post('/left', async (req, res) => {
  const { clinic_id } = req.body;
  const recepId = Number(req.body.recep_id);
  const day = String(req.body.date || today());
  if (!clinic_id || !Number.isInteger(recepId)) return fail(res, 'clinic_id and recep_id are required');
  if (!isDate(day) || day > today()) return fail(res, 'date must be a date up to today');
  try {
    const doctorId = await doctorOf(req, res); if (!doctorId) return;
    const staff = await staffRow(doctorId, clinic_id, recepId);
    if (!staff) return fail(res, 'Staff member not found in this clinic', 404);
    if (staff.joining && day < staff.joining) return fail(res, 'The last day cannot be before the joining date.');
    await req0(doctorId, clinic_id).input('recep_id', sql.Int, recepId).input('d', sql.VarChar(10), day)
      .query(`UPDATE r SET left_date = TRY_CONVERT(date, @d), active_status = 0 FROM dbo.receptionist r
              WHERE r.recep_id = @recep_id AND r.doctor_id = @doctor_id AND ${MEMBER}`);
    return res.json({ success: true });
  } catch (err) {
    log.error('payroll left failed: ' + err.message);
    return fail(res, 'Could not mark as left', 500);
  }
});

router.put('/entry', async (req, res) => {
  const { clinic_id, month } = req.body;
  const recepId = Number(req.body.recep_id);
  const bonus = money(req.body.bonus), deductions = money(req.body.deductions), recovered = money(req.body.advance_recovered);
  const notes = text(req.body.notes, 200);
  if (!clinic_id || !Number.isInteger(recepId) || !isMonth(String(month))) return fail(res, 'clinic_id, recep_id and month are required');
  if (![bonus, deductions, recovered].every((n) => n >= 0 && n < 1e8)) return fail(res, 'bonus, deductions and advance_recovered must be 0 or more');
  try {
    const doctorId = await doctorOf(req, res); if (!doctorId) return;
    const staff = await staffRow(doctorId, clinic_id, recepId);
    if (!staff) return fail(res, 'Staff member not found in this clinic', 404);
    const period = `${month}-01`;
    const found = await req0(doctorId, clinic_id).input('recep_id', sql.Int, recepId).input('period', sql.VarChar(10), period)
      .query(`SELECT s.entry_id, s.clinic_id, s.base_salary, ISNULL(x.paid, 0) AS paid FROM dbo.staff_salary_entries s
              LEFT JOIN ${PAID_BY_ENTRY} x ON x.salary_entry_id = s.entry_id
              WHERE s.recep_id = @recep_id AND s.period = TRY_CONVERT(date, @period)`);
    const existing = found.recordset[0];
    if (existing && existing.clinic_id !== String(clinic_id)) {
      return fail(res, 'This month is already set up from another clinic this person works in. Change it there.', 409);
    }
    if (existing && Number(existing.paid) > 0) {
      return fail(res, 'Some of this salary is already paid and in Expenses. Delete those expenses first to change it.', 409);
    }
    const base = req.body.base_salary === undefined || req.body.base_salary === ''
      ? (existing ? Number(existing.base_salary) : defaultBase(staff, period).salary) : money(req.body.base_salary);
    if (!(base >= 0 && base < 1e8)) return fail(res, 'base_salary must be 0 or more');
    const pos = await req0(doctorId, clinic_id).input('period', sql.VarChar(10), period)
      .query(POSITIONS.replace(/@period/g, 'TRY_CONVERT(date, @period)') + ' AND r.recep_id = ' + recepId);
    const outstanding = pos.recordset[0] ? advanceAvailable(pos.recordset[0]) : 0;
    if (recovered > outstanding + 0.005) return fail(res, `Only ${outstanding.toFixed(2)} of advance is outstanding for ${staff.name}.`);
    const net = round2(base + bonus - deductions - recovered);
    if (net < 0) return fail(res, 'Deductions and advance recovered are more than the salary.');
    const w = req0(doctorId, clinic_id).input('recep_id', sql.Int, recepId).input('period', sql.VarChar(10), period)
      .input('base', sql.Decimal(10, 2), base).input('bonus', sql.Decimal(10, 2), bonus)
      .input('ded', sql.Decimal(10, 2), deductions).input('rec', sql.Decimal(10, 2), recovered)
      .input('net', sql.Decimal(10, 2), net).input('notes', sql.NVarChar(200), notes);
    const out = existing
      ? await w.input('id', sql.Int, existing.entry_id).query(
        `UPDATE dbo.staff_salary_entries SET base_salary = @base, bonus = @bonus, deductions = @ded,
           advance_recovered = @rec, net_amount = @net, notes = @notes
         OUTPUT INSERTED.entry_id WHERE entry_id = @id AND doctor_id = @doctor_id`)
      : await w.query(
        `INSERT INTO dbo.staff_salary_entries (doctor_id, clinic_id, recep_id, period, base_salary, bonus, deductions, advance_recovered, net_amount, notes)
         OUTPUT INSERTED.entry_id
         VALUES (@doctor_id, @clinic_id, @recep_id, TRY_CONVERT(date, @period), @base, @bonus, @ded, @rec, @net, @notes)`);
    return res.json({ success: true, entry_id: out.recordset[0].entry_id, net });
  } catch (err) {
    log.error('payroll entry failed: ' + err.message);
    return fail(res, 'Could not save the salary entry', 500);
  }
});

router.post('/entry/:entry_id/pay', async (req, res) => {
  const id = Number(req.params.entry_id);
  const { payment_mode, paid_date, clinic_id } = req.body;
  // amount is optional: leave it out to pay whatever is left
  const given = req.body.amount === undefined || req.body.amount === null || req.body.amount === '' ? null : Number(req.body.amount);
  if (!Number.isInteger(id) || !clinic_id) return fail(res, 'entry_id and clinic_id are required');
  if (!MODES.includes(payment_mode)) return fail(res, 'payment_mode must be cash, upi, card or other');
  if (!isDate(String(paid_date)) || paid_date > today()) return fail(res, 'paid_date must be YYYY-MM-DD and not in the future');
  if (given !== null && !(given > 0 && given < 1e8)) return fail(res, 'amount must be more than 0');
  try {
    const doctorId = await doctorOf(req, res); if (!doctorId) return;
    const found = await req0(doctorId, clinic_id).input('id', sql.Int, id)
      .query(`SELECT s.entry_id, s.net_amount, CONVERT(char(7), s.period, 23) AS month, r.name, ISNULL(x.paid, 0) AS paid
              FROM dbo.staff_salary_entries s
              JOIN dbo.receptionist r ON r.recep_id = s.recep_id
              LEFT JOIN ${PAID_BY_ENTRY} x ON x.salary_entry_id = s.entry_id
              WHERE s.entry_id = @id AND s.doctor_id = @doctor_id AND s.clinic_id = @clinic_id`);
    const e = found.recordset[0];
    if (!e) return fail(res, 'Salary entry not found', 404);
    const left = round2(Number(e.net_amount) - Number(e.paid));
    if (!(Number(e.net_amount) > 0)) return fail(res, 'There is nothing to pay for this month');
    if (left <= 0.005) return fail(res, 'This salary is already paid', 409);
    const amount = given === null ? left : round2(given);
    if (amount > left + 0.005) return fail(res, `Only ${left.toFixed(2)} is left to pay.`, 409);
    // The first payment books ONE expense for the net salary; every payment (part, then the rest) is a
    // payment on it, as in the hotel app. The entry row is locked while it is checked and written, so
    // two taps cannot together pay more than the net.
    const r = await req0(doctorId, clinic_id).input('id', sql.Int, id).input('d', sql.VarChar(10), paid_date)
      .input('period', sql.VarChar(10), `${e.month}-01`)
      .input('cat', sql.NVarChar(30), CATEGORY).input('amt', sql.Decimal(10, 2), amount)
      .input('note', sql.NVarChar(200), `Salary · ${e.name} · ${monthLabel(e.month)}`.slice(0, 200))
      .input('mode', sql.NVarChar(10), payment_mode)
      .query(`SET XACT_ABORT ON; BEGIN TRANSACTION;
              DECLARE @net DECIMAL(12,2), @paid DECIMAL(12,2), @exp INT;
              SELECT @net = s.net_amount FROM dbo.staff_salary_entries s WITH (UPDLOCK, HOLDLOCK) WHERE s.entry_id = @id;
              SELECT @exp = expense_id FROM dbo.clinic_expenses WHERE salary_entry_id = @id;
              SELECT @paid = ISNULL(SUM(amount), 0) FROM dbo.expense_payments WHERE expense_id = @exp;
              IF @amt <= @net - @paid + 0.005
              BEGIN
                IF @exp IS NULL
                BEGIN
                  INSERT INTO dbo.clinic_expenses (doctor_id, clinic_id, expense_date, category, amount, note, payment_mode, payment_status, salary_entry_id)
                  VALUES (@doctor_id, @clinic_id, EOMONTH(TRY_CONVERT(date, @period)), @cat, @net, @note, @mode, 'pending', @id);
                  SET @exp = SCOPE_IDENTITY();
                END
                INSERT INTO dbo.expense_payments (expense_id, amount, payment_mode, paid_date) VALUES (@exp, @amt, @mode, TRY_CONVERT(date, @d));
                UPDATE dbo.clinic_expenses SET payment_status = CASE WHEN @paid + @amt + 0.005 >= @net THEN 'paid' ELSE 'partial' END
                  WHERE expense_id = @exp;
                COMMIT;
                SELECT @exp AS expense_id;
              END
              ELSE BEGIN ROLLBACK; SELECT CAST(NULL AS INT) AS expense_id; END`);
    const expenseId = r.recordset[0] && r.recordset[0].expense_id;
    if (!expenseId) return fail(res, 'This salary was just paid. Reload and check.', 409);
    return res.json({ success: true, expense_id: expenseId, paid: round2(Number(e.paid) + amount), left: round2(left - amount) });
  } catch (err) {
    log.error('payroll pay failed: ' + err.message);
    return fail(res, 'Could not book the salary', 500);
  }
});

router.delete('/entry/:entry_id', async (req, res) => {
  const id = Number(req.params.entry_id);
  if (!Number.isInteger(id)) return fail(res, 'entry_id must be a number');
  try {
    const doctorId = await doctorOf(req, res); if (!doctorId) return;
    const r = await db.request().input('id', sql.Int, id).input('d', sql.Int, doctorId)
      .query(`DELETE FROM dbo.staff_salary_entries WHERE entry_id = @id AND doctor_id = @d
              AND NOT EXISTS (SELECT 1 FROM dbo.clinic_expenses x JOIN dbo.expense_payments p ON p.expense_id = x.expense_id
                                WHERE x.salary_entry_id = @id)`);
    return r.rowsAffected[0] ? res.json({ success: true }) : fail(res, 'Entry not found or already paid', 404);
  } catch (err) {
    log.error('payroll discard failed: ' + err.message);
    return fail(res, 'Could not remove the entry', 500);
  }
});

router.post('/advance', async (req, res) => {
  const { clinic_id, advance_date, payment_mode } = req.body;
  const recepId = Number(req.body.recep_id);
  const amount = Number(req.body.amount);
  const reason = text(req.body.reason, 200);
  if (!clinic_id || !Number.isInteger(recepId)) return fail(res, 'clinic_id and recep_id are required');
  if (!(amount > 0 && amount < 1e8)) return fail(res, 'amount must be more than 0');
  if (!isDate(String(advance_date)) || advance_date > today()) return fail(res, 'advance_date must be YYYY-MM-DD and not in the future');
  if (!MODES.includes(payment_mode)) return fail(res, 'payment_mode must be cash, upi, card or other');
  try {
    const doctorId = await doctorOf(req, res); if (!doctorId) return;
    const staff = await staffRow(doctorId, clinic_id, recepId);
    if (!staff) return fail(res, 'Staff member not found in this clinic', 404);
    const r = await req0(doctorId, clinic_id).input('recep_id', sql.Int, recepId)
      .input('d', sql.VarChar(10), advance_date).input('amt', sql.Decimal(10, 2), amount)
      .input('reason', sql.NVarChar(200), reason).input('cat', sql.NVarChar(30), CATEGORY)
      .input('note', sql.NVarChar(200), `Salary advance · ${staff.name}`.slice(0, 200)).input('mode', sql.NVarChar(10), payment_mode)
      .query(`SET XACT_ABORT ON; BEGIN TRANSACTION;
              DECLARE @id INT;
              INSERT INTO dbo.staff_salary_advances (doctor_id, clinic_id, recep_id, advance_date, amount, reason)
              VALUES (@doctor_id, @clinic_id, @recep_id, TRY_CONVERT(date, @d), @amt, @reason);
              SET @id = SCOPE_IDENTITY();
              INSERT INTO dbo.clinic_expenses (doctor_id, clinic_id, expense_date, category, amount, note, payment_mode, salary_advance_id)
              VALUES (@doctor_id, @clinic_id, TRY_CONVERT(date, @d), @cat, @amt, @note, @mode, @id);
              COMMIT; SELECT @id AS advance_id;`);
    return res.json({ success: true, advance_id: r.recordset[0].advance_id });
  } catch (err) {
    log.error('payroll advance failed: ' + err.message);
    return fail(res, 'Could not save the advance', 500);
  }
});

// Closes what is left of an advance without cutting salary: REPAID (money came back, shows as money
// in) or WRITE_OFF (forgiven; the cost was booked when it was given). Only what is still open is closed.
router.post('/advance/:advance_id/settle', async (req, res) => {
  const id = Number(req.params.advance_id);
  const { clinic_id, kind, date, payment_mode } = req.body;
  if (!Number.isInteger(id) || !clinic_id) return fail(res, 'advance_id and clinic_id are required');
  if (!['REPAID', 'WRITE_OFF'].includes(kind)) return fail(res, 'kind must be REPAID or WRITE_OFF');
  if (kind === 'REPAID' && !MODES.includes(payment_mode)) return fail(res, 'Choose how it was repaid: cash, upi, card or other');
  if (!isDate(String(date)) || date > today()) return fail(res, 'date must be YYYY-MM-DD and not in the future');
  try {
    const doctorId = await doctorOf(req, res); if (!doctorId) return;
    const found = await req0(doctorId, clinic_id).input('id', sql.Int, id).query(`
      SELECT a.recep_id, a.amount, a.settled_amount, CONVERT(char(10), a.advance_date, 23) AS advance_date,
             ISNULL((SELECT SUM(x.amount - x.settled_amount) FROM dbo.staff_salary_advances x WHERE x.recep_id = a.recep_id), 0) AS open_total,
             ISNULL((SELECT SUM(s.advance_recovered) FROM dbo.staff_salary_entries s WHERE s.recep_id = a.recep_id), 0) AS recovered
      FROM dbo.staff_salary_advances a
      JOIN dbo.receptionist r ON r.recep_id = a.recep_id AND r.doctor_id = a.doctor_id
      WHERE a.advance_id = @id AND a.doctor_id = @doctor_id AND ${MEMBER}`);
    const a = found.recordset[0];
    if (!a) return fail(res, 'Advance not found in this clinic', 404);
    if (Number(a.settled_amount) > 0) return fail(res, 'This advance is already settled.', 409);
    if (date < a.advance_date) return fail(res, 'It cannot be settled before it was given.');
    const amount = round2(Math.min(Number(a.amount), Number(a.open_total) - Number(a.recovered)));
    if (amount <= 0) return fail(res, 'Salary cuts have already recovered this advance.', 409);
    const r = await req0(doctorId, clinic_id).input('id', sql.Int, id).input('amt', sql.Decimal(10, 2), amount)
      .input('kind', sql.NVarChar(10), kind).input('d', sql.VarChar(10), date)
      .input('mode', sql.NVarChar(10), kind === 'REPAID' ? payment_mode : null)
      .query(`UPDATE dbo.staff_salary_advances
              SET settled_amount = @amt, settled_kind = @kind, settled_date = TRY_CONVERT(date, @d), settled_method = @mode
              WHERE advance_id = @id AND doctor_id = @doctor_id AND settled_amount = 0`);
    if (!r.rowsAffected[0]) return fail(res, 'This advance is already settled.', 409);
    return res.json({ success: true, settled: amount });
  } catch (err) {
    log.error('payroll settle failed: ' + err.message);
    return fail(res, 'Could not settle the advance', 500);
  }
});

router.get('/advances', async (req, res) => {
  const { clinic_id } = req.query;
  // recep_id is optional: leave it out for every advance given in this clinic (the Advances tab)
  const recepId = req.query.recep_id === undefined ? null : Number(req.query.recep_id);
  if (!clinic_id || (recepId !== null && !Number.isInteger(recepId))) return fail(res, 'clinic_id is required, recep_id must be a number');
  try {
    const doctorId = await doctorOf(req, res); if (!doctorId) return;
    const r = await req0(doctorId, clinic_id).input('recep_id', sql.Int, recepId)
      .query(`SELECT a.advance_id, a.recep_id, r.name, CONVERT(char(10), a.advance_date, 23) AS date, a.amount, a.reason,
                     a.settled_amount, a.settled_kind, CONVERT(char(10), a.settled_date, 23) AS settled_date
              FROM dbo.staff_salary_advances a JOIN dbo.receptionist r ON r.recep_id = a.recep_id
              WHERE a.doctor_id = @doctor_id AND a.clinic_id = @clinic_id AND (@recep_id IS NULL OR a.recep_id = @recep_id)
              ORDER BY a.advance_date DESC, a.advance_id DESC`);
    // still owed per person (what the Advances tab shows first): given - settled - cut from salaries
    const sum = await req0(doctorId, clinic_id).input('recep_id', sql.Int, recepId)
      .query(`SELECT r.recep_id, r.name,
                     SUM(a.amount - a.settled_amount) - ISNULL((SELECT SUM(s.advance_recovered) FROM dbo.staff_salary_entries s
                                                               WHERE s.recep_id = r.recep_id), 0) AS outstanding
              FROM dbo.staff_salary_advances a JOIN dbo.receptionist r ON r.recep_id = a.recep_id
              WHERE a.doctor_id = @doctor_id AND a.clinic_id = @clinic_id AND (@recep_id IS NULL OR a.recep_id = @recep_id)
              GROUP BY r.recep_id, r.name ORDER BY r.name`);
    const summary = sum.recordset.map((x) => ({ recep_id: x.recep_id, name: x.name, outstanding: Math.max(0, Number(x.outstanding)) }))
      .filter((x) => x.outstanding > 0);
    return res.json({ success: true, advances: r.recordset, summary });
  } catch (err) {
    log.error('payroll advances failed: ' + err.message);
    return fail(res, 'Could not load advances', 500);
  }
});

module.exports = router;
