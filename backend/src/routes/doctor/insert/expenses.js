// /doctor/insert — Clinic expenses (doctor only). The doctor id always comes
// from the token; clinic_id is ownership-checked by the router-level ownStaff.

const crypto = require('crypto');
const express = require('express');
const fs = require('fs-extra');
const path = require('path');
const db = require('../../../db');
const log = require('../../../middleware/logger');
const authorize = require('../../../middleware/authorize');
const { ROLE } = require('../../../middleware/roles');
const { upload, uploadHandler, verifyImageFiles, cleanupFiles } = require('../../../middleware/upload');
const UPLOADS_DIR = require('../../../uploads');

// Suggestions only: the doctor may type their own.
const CATEGORIES = ['Electricity', 'Staff salary', 'Rent', 'Dental material', 'Lab charges',
  'Water / Internet / Phone', 'Repair / Maintenance', 'Other'];
const MODES = ['cash', 'upi', 'card', 'other'];
const EXT = { 'image/jpeg': '.jpg', 'image/png': '.png', 'image/webp': '.webp' };

const router = express.Router();
const doctorOnly = authorize(ROLE.DOCTOR);
const fail = (res, message, status = 400) => res.status(status).json({ success: false, message });
const notFound = (res) => fail(res, 'Expense not found', 404);
const isDate = (s) => /^\d{4}-\d{2}-\d{2}$/.test(s) && !Number.isNaN(Date.parse(s)) &&
  new Date(s).toISOString().startsWith(s);
// Served by the /xbill/uploads mount in server.js (only the owning doctor).
const billUrl = (req, rel) => (rel
  ? `${req.protocol}://${req.get('host')}/xbill/uploads/${rel.replace(/^expense_bills\//, '')}`
  : null);
const removeBill = (rel) => (rel ? fs.remove(path.join(UPLOADS_DIR, rel)).catch(() => {}) : null);

const COLUMNS = `expense_id, CONVERT(char(10), expense_date, 23) AS expense_date, category, amount, note,
  payment_mode, repeat_monthly, bill_path`;

// One clinic: either `months` months from `month` (1, or 12 for a yearly report)
// or the dates `from`..`to` (both included). Repeating expenses not yet recorded
// come only with a single month.
router.get('/expenses', doctorOnly, async (req, res) => {
  const { clinic_id, month, from, to } = req.query;
  const range = from !== undefined || to !== undefined;
  const months = Number(req.query.months) === 12 ? 12 : 1;
  if (!clinic_id) return fail(res, 'clinic_id is required');
  if (range && !(isDate(String(from)) && isDate(String(to)) && from <= to)) {
    return fail(res, 'from and to must be YYYY-MM-DD, from first');
  }
  if (!range && !isDate(`${month}-01`)) return fail(res, 'month must be YYYY-MM');
  const start = range ? String(from) : `${month}-01`;
  const end = new Date(start); // exclusive
  if (range) end.setTime(Date.parse(String(to)) + 86400000);
  else end.setUTCMonth(end.getUTCMonth() + months);

  const request = () => db.request()
    .input('doctor_id', Number(req.user.uid))
    .input('clinic_id', String(clinic_id))
    .input('start', start)
    .input('end', end.toISOString().slice(0, 10));
  const shape = ({ bill_path, ...e }) => ({ ...e, bill_url: billUrl(req, bill_path) });
  try {
    const list = await request().query(`
      SELECT ${COLUMNS}
      FROM dbo.clinic_expenses
      WHERE doctor_id = @doctor_id AND clinic_id = @clinic_id
        AND expense_date >= @start AND expense_date < @end
      ORDER BY expense_date DESC, expense_id DESC`);
    // shortcut: a visit paid in parts counts in the month of its first payment; needs a
    // payment-history table if part payments across months matter.
    const due = !range && months === 1 ? await request().query(`
      SELECT ${COLUMNS}
      FROM dbo.clinic_expenses
      WHERE doctor_id = @doctor_id AND clinic_id = @clinic_id AND repeat_monthly = 1 AND expense_date < @start
      ORDER BY category, expense_id`) : { recordset: [] };
    return res.json({
      success: true,
      expenses: list.recordset.map(shape),
      due: due.recordset.map(shape),
    });
  } catch (err) {
    log.error('expenses load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load expenses' });
  }
});

// Add, or edit when expense_id is sent. repeat_from = the earlier entry of a
// repeating expense that this new one replaces as "the latest".
router.post('/expense', doctorOnly, async (req, res) => {
  const { clinic_id, expense_date } = req.body;
  const typed = String(req.body.category || '').trim();
  // "rent" and "Rent" must total together
  const category = CATEGORIES.find((c) => c.toLowerCase() === typed.toLowerCase()) || typed;
  const id = Number(req.body.expense_id) || null;
  const repeatFrom = id ? null : Number(req.body.repeat_from) || null;
  const amount = Number(req.body.amount);
  const mode = req.body.payment_mode || 'cash';
  const note = String(req.body.note || '').trim().slice(0, 200) || null;

  if (!clinic_id) return fail(res, 'clinic_id is required');
  if (!isDate(String(expense_date))) return fail(res, 'expense_date must be YYYY-MM-DD');
  if (!category || category.length > 30) return fail(res, 'category must be 1 to 30 characters');
  if (!MODES.includes(mode)) return fail(res, 'payment_mode must be cash, upi, card or other');
  if (!Number.isFinite(amount) || amount <= 0 || amount >= 1e8) return fail(res, 'amount must be more than 0');

  try {
    const r = await db.request()
      .input('expense_id', id)
      .input('repeat_from', repeatFrom)
      .input('doctor_id', Number(req.user.uid))
      .input('clinic_id', String(clinic_id))
      .input('expense_date', String(expense_date))
      .input('category', category)
      .input('amount', amount)
      .input('note', note)
      .input('payment_mode', mode)
      .input('repeat_monthly', req.body.repeat_monthly === true ? 1 : 0)
      .query(id
        ? `UPDATE dbo.clinic_expenses SET clinic_id = @clinic_id, expense_date = @expense_date,
             category = @category, amount = @amount, note = @note,
             payment_mode = @payment_mode, repeat_monthly = @repeat_monthly
           OUTPUT INSERTED.expense_id
           WHERE expense_id = @expense_id AND doctor_id = @doctor_id`
        // the flag is taken from the old entry first, so a double tap records once
        : `SET XACT_ABORT ON;
           BEGIN TRANSACTION;
           DECLARE @ok BIT = 1;
           IF @repeat_from IS NOT NULL
           BEGIN
             UPDATE dbo.clinic_expenses SET repeat_monthly = 0
             WHERE expense_id = @repeat_from AND doctor_id = @doctor_id AND repeat_monthly = 1;
             IF @@ROWCOUNT = 0 SET @ok = 0;
           END
           INSERT INTO dbo.clinic_expenses
             (doctor_id, clinic_id, expense_date, category, amount, note, payment_mode, repeat_monthly)
           OUTPUT INSERTED.expense_id
           SELECT @doctor_id, @clinic_id, @expense_date, @category, @amount, @note, @payment_mode, @repeat_monthly
           WHERE @ok = 1;
           COMMIT;`);
    const saved = r.recordset[0];
    if (!saved) return repeatFrom ? fail(res, 'Already recorded', 409) : notFound(res);
    return res.json({ success: true, message: 'Expense saved', expense_id: saved.expense_id });
  } catch (err) {
    log.error('expense save failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save expense' });
  }
});

// The bill / receipt photo of one expense (replaces an earlier one).
router.post('/expense/:expense_id/bill', doctorOnly, uploadHandler(upload.single('bill')), async (req, res) => {
  const drop = () => cleanupFiles(req).catch(() => {});
  if (!req.file) return fail(res, 'Attach a photo of the bill');
  if (!(await verifyImageFiles(req, res))) return undefined; // answered + cleaned up
  try {
    const doctorId = Number(req.user.uid);
    const rel = `expense_bills/${doctorId}/${crypto.randomBytes(16).toString('hex')}${EXT[req.file.mimetype] || '.jpg'}`;
    await fs.move(req.file.path, path.join(UPLOADS_DIR, rel));
    const r = await db.request()
      .input('expense_id', Number(req.params.expense_id) || 0)
      .input('doctor_id', doctorId)
      .input('bill_path', rel)
      .query(`UPDATE dbo.clinic_expenses SET bill_path = @bill_path
              OUTPUT DELETED.bill_path
              WHERE expense_id = @expense_id AND doctor_id = @doctor_id`);
    if (!r.recordset[0]) {
      await removeBill(rel);
      return notFound(res);
    }
    await removeBill(r.recordset[0].bill_path);
    return res.json({ success: true, message: 'Bill saved', bill_url: billUrl(req, rel) });
  } catch (err) {
    await drop();
    log.error('expense bill upload failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save the bill photo' });
  }
});

router.delete('/expense/:expense_id', doctorOnly, async (req, res) => {
  try {
    const r = await db.request()
      .input('expense_id', Number(req.params.expense_id) || 0)
      .input('doctor_id', Number(req.user.uid))
      .query(`DELETE FROM dbo.clinic_expenses OUTPUT DELETED.bill_path
              WHERE expense_id = @expense_id AND doctor_id = @doctor_id`);
    if (!r.recordset[0]) return notFound(res);
    await removeBill(r.recordset[0].bill_path);
    return res.json({ success: true, message: 'Expense deleted' });
  } catch (err) {
    log.error('expense delete failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not delete expense' });
  }
});

module.exports = router;
