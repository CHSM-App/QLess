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
const CATEGORIES = ['Electricity', 'Rent', 'Dental material', 'Lab charges',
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

const STATUSES = ['paid', 'partial', 'pending'];
const PHONE = /^[6-9]\d{9}$/;
// payment_status NULL = paid in full (rows from before part payments, and Staff salary's)
const COLUMNS = `expense_id, CONVERT(char(10), expense_date, 23) AS expense_date, category, amount, note,
  payment_mode, repeat_monthly, bill_path, title, vendor_name, vendor_contact, vendor_phone,
  vendor_alt_phone, vendor_email, vendor_specialty, ISNULL(payment_status, 'paid') AS payment_status,
  salary_entry_id, salary_advance_id,
  CASE WHEN payment_status IS NULL THEN amount
       ELSE ISNULL((SELECT SUM(p.amount) FROM dbo.expense_payments p WHERE p.expense_id = clinic_expenses.expense_id), 0) END AS amount_paid`;
const text = (v, max) => String(v ?? '').trim().slice(0, max) || null;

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
  // Pay goes through Staff salary & advance (it writes this category itself); typing it here would count it twice.
  const id = Number(req.body.expense_id) || null;
  const templateId = id ? null : Number(req.body.template_id) || null;
  if (/^staff salary$/i.test(category)) {
    // An existing salary / advance expense mirrors Staff salary: only its notes, title and vendor can be
    // changed here (amount, date and category stay), as in the hotel app.
    const linked = id && await db.request().input('id', id).input('doctor_id', Number(req.user.uid))
      .query('SELECT expense_id FROM dbo.clinic_expenses WHERE expense_id = @id AND doctor_id = @doctor_id AND (salary_entry_id IS NOT NULL OR salary_advance_id IS NOT NULL)');
    if (!linked || !linked.recordset[0]) {
      return res.status(400).json({ success: false, message: 'Pay staff from Ledgers → Staff salary & advance, not from Expenses.' });
    }
    try {
      await db.request().input('id', id).input('doctor_id', Number(req.user.uid))
        .input('note', String(req.body.note || '').trim().slice(0, 200) || null).input('title', text(req.body.title, 120))
        .query('UPDATE dbo.clinic_expenses SET note = @note, title = @title WHERE expense_id = @id AND doctor_id = @doctor_id');
      return res.json({ success: true, message: 'Expense saved', expense_id: id });
    } catch (err) {
      log.error('salary expense note failed: ' + err.message);
      return res.status(500).json({ success: false, message: 'Could not save expense' });
    }
  }
  const repeatFrom = id ? null : Number(req.body.repeat_from) || null;
  const amount = Number(req.body.amount);
  const mode = req.body.payment_mode || 'cash';
  const note = String(req.body.note || '').trim().slice(0, 200) || null;
  const title = text(req.body.title, 120);
  const vendor = {
    vendor_name: text(req.body.vendor_name, 100), vendor_contact: text(req.body.vendor_contact, 100),
    vendor_phone: text(req.body.vendor_phone, 10), vendor_alt_phone: text(req.body.vendor_alt_phone, 10),
    vendor_email: text(req.body.vendor_email, 100), vendor_specialty: text(req.body.vendor_specialty, 100),
  };
  const status = req.body.payment_status || 'paid';
  // only a new expense takes these; later payments go through /expense/:id/payments
  const paidNow = status === 'paid' ? amount : status === 'partial' ? Number(req.body.amount_paid) : 0;
  const reference = text(req.body.reference_no, 50);

  if (!clinic_id) return fail(res, 'clinic_id is required');
  if (!STATUSES.includes(status)) return fail(res, 'payment_status must be paid, partial or pending');
  for (const phone of [vendor.vendor_phone, vendor.vendor_alt_phone]) {
    if (phone && !PHONE.test(phone)) return fail(res, 'Enter a valid 10-digit mobile number');
  }
  if (!id && status === 'partial' && !(paidNow > 0 && paidNow < amount)) {
    return fail(res, 'Amount paid so far must be more than 0 and less than the amount');
  }
  if (!isDate(String(expense_date))) return fail(res, 'expense_date must be YYYY-MM-DD');
  if (!category || category.length > 30) return fail(res, 'category must be 1 to 30 characters');
  if (!MODES.includes(mode)) return fail(res, 'payment_mode must be cash, upi, card or other');
  if (!Number.isFinite(amount) || amount <= 0 || amount >= 1e8) return fail(res, 'amount must be more than 0');

  try {
    const r = await db.request()
      .input('expense_id', id)
      .input('repeat_from', repeatFrom)
      .input('template_id', templateId)
      .input('doctor_id', Number(req.user.uid))
      .input('clinic_id', String(clinic_id))
      .input('expense_date', String(expense_date))
      .input('category', category)
      .input('amount', amount)
      .input('note', note)
      .input('payment_mode', mode)
      .input('repeat_monthly', req.body.repeat_monthly === true ? 1 : 0)
      .input('title', title)
      .input('vendor_name', vendor.vendor_name)
      .input('vendor_contact', vendor.vendor_contact)
      .input('vendor_phone', vendor.vendor_phone)
      .input('vendor_alt_phone', vendor.vendor_alt_phone)
      .input('vendor_email', vendor.vendor_email)
      .input('vendor_specialty', vendor.vendor_specialty)
      .input('status', status)
      .input('paid_now', paidNow)
      .input('reference_no', reference)
      .query(id
        // the amount can't go below what is already paid; the status follows the payments
        ? `UPDATE e SET clinic_id = @clinic_id, expense_date = @expense_date,
             category = @category, amount = @amount, note = @note,
             payment_mode = @payment_mode, repeat_monthly = @repeat_monthly,
             title = @title, vendor_name = @vendor_name, vendor_contact = @vendor_contact,
             vendor_phone = @vendor_phone, vendor_alt_phone = @vendor_alt_phone,
             vendor_email = @vendor_email, vendor_specialty = @vendor_specialty,
             payment_status = CASE WHEN e.payment_status IS NULL THEN NULL
               WHEN x.paid >= @amount THEN 'paid' WHEN x.paid > 0 THEN 'partial' ELSE 'pending' END
           OUTPUT INSERTED.expense_id
           FROM dbo.clinic_expenses e
           OUTER APPLY (SELECT ISNULL(SUM(p.amount), 0) AS paid FROM dbo.expense_payments p WHERE p.expense_id = e.expense_id) x
           WHERE e.expense_id = @expense_id AND e.doctor_id = @doctor_id AND x.paid <= @amount`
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
           -- Log this month: the due date moves first and only for an active template, so a double tap records once
           IF @template_id IS NOT NULL
           BEGIN
             UPDATE dbo.expense_templates
                SET next_due_date = DATEADD(month, CASE frequency WHEN 'monthly' THEN 1 WHEN 'quarterly' THEN 3 ELSE 12 END, next_due_date)
              WHERE template_id = @template_id AND doctor_id = @doctor_id AND is_active = 1;
             IF @@ROWCOUNT = 0 SET @ok = 0;
           END
           DECLARE @new INT;
           INSERT INTO dbo.clinic_expenses
             (doctor_id, clinic_id, expense_date, category, amount, note, payment_mode, repeat_monthly,
              title, vendor_name, vendor_contact, vendor_phone, vendor_alt_phone, vendor_email, vendor_specialty, payment_status, template_id)
           SELECT @doctor_id, @clinic_id, @expense_date, @category, @amount, @note, @payment_mode, @repeat_monthly,
              @title, @vendor_name, @vendor_contact, @vendor_phone, @vendor_alt_phone, @vendor_email, @vendor_specialty, @status, @template_id
           WHERE @ok = 1;
           SET @new = CASE WHEN @@ROWCOUNT = 1 THEN SCOPE_IDENTITY() END;
           IF @new IS NOT NULL AND @paid_now > 0
             INSERT INTO dbo.expense_payments (expense_id, amount, payment_mode, paid_date, reference_no)
             VALUES (@new, @paid_now, @payment_mode, @expense_date, @reference_no);
           COMMIT;
           SELECT @new AS expense_id WHERE @new IS NOT NULL;`);
    const saved = r.recordset[0];
    if (!saved && id) {
      // not found, or the new amount is below what has been paid
      const own = await db.request().input('id', id).input('doctor_id', Number(req.user.uid))
        .query('SELECT expense_id FROM dbo.clinic_expenses WHERE expense_id = @id AND doctor_id = @doctor_id');
      if (own.recordset[0]) return fail(res, 'The amount cannot be less than what is already paid');
    }
    if (!saved) return repeatFrom ? fail(res, 'Already recorded', 409) : notFound(res);
    // a vendor typed on an expense joins the Vendors directory (never changes one already there)
    if (vendor.vendor_name) {
      await db.request().input('doctor_id', Number(req.user.uid)).input('clinic_id', String(clinic_id))
        .input('name', vendor.vendor_name).input('contact', vendor.vendor_contact).input('phone', vendor.vendor_phone)
        .input('alt_phone', vendor.vendor_alt_phone).input('email', vendor.vendor_email).input('specialty', vendor.vendor_specialty)
        .query(`IF NOT EXISTS (SELECT 1 FROM dbo.expense_vendors WHERE doctor_id = @doctor_id AND clinic_id = @clinic_id AND name = @name)
                 INSERT INTO dbo.expense_vendors (doctor_id, clinic_id, name, contact, phone, alt_phone, email, specialty)
                 VALUES (@doctor_id, @clinic_id, @name, @contact, @phone, @alt_phone, @email, @specialty)`)
        .catch((e) => log.error('vendor directory add failed: ' + e.message));
    }
    return res.json({ success: true, message: 'Expense saved', expense_id: saved.expense_id });
  } catch (err) {
    log.error('expense save failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save expense' });
  }
});

// Titles and vendors used before in this clinic, offered again in the form.
router.get('/expense-suggestions', doctorOnly, async (req, res) => {
  if (!req.query.clinic_id) return fail(res, 'clinic_id is required');
  try {
    const q = (sql) => db.request().input('doctor_id', Number(req.user.uid))
      .input('clinic_id', String(req.query.clinic_id)).query(sql);
    const titles = await q(`SELECT DISTINCT TOP 200 title FROM dbo.clinic_expenses
      WHERE doctor_id = @doctor_id AND clinic_id = @clinic_id AND title IS NOT NULL ORDER BY title`);
    // the Vendors directory (its details win), then any vendor only ever typed on an expense
    const vendors = await q(`SELECT TOP 200 vendor_name, vendor_contact, vendor_phone, vendor_alt_phone, vendor_email, vendor_specialty
      FROM (SELECT name AS vendor_name, contact AS vendor_contact, phone AS vendor_phone, alt_phone AS vendor_alt_phone,
                   email AS vendor_email, specialty AS vendor_specialty
            FROM dbo.expense_vendors WHERE doctor_id = @doctor_id AND clinic_id = @clinic_id
            UNION ALL
            SELECT vendor_name, vendor_contact, vendor_phone, vendor_alt_phone, vendor_email, vendor_specialty
            FROM (SELECT *, ROW_NUMBER() OVER (PARTITION BY vendor_name ORDER BY expense_id DESC) AS n FROM dbo.clinic_expenses
                  WHERE doctor_id = @doctor_id AND clinic_id = @clinic_id AND vendor_name IS NOT NULL) e
            WHERE n = 1 AND NOT EXISTS (SELECT 1 FROM dbo.expense_vendors d
                  WHERE d.doctor_id = @doctor_id AND d.clinic_id = @clinic_id AND d.name = e.vendor_name)) v
      ORDER BY vendor_name`);
    return res.json({ success: true, titles: titles.recordset.map((t) => t.title), vendors: vendors.recordset });
  } catch (err) {
    log.error('expense suggestions failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load suggestions' });
  }
});

// ── Vendors (the Vendors tab): a clinic's supplier directory. An expense keeps its own copy of the
// vendor fields, so editing or deleting a vendor here never changes a past expense.
const VENDOR_COLS = 'vendor_id, name, contact, phone, alt_phone, email, specialty, notes';

router.get('/expense-vendors', doctorOnly, async (req, res) => {
  if (!req.query.clinic_id) return fail(res, 'clinic_id is required');
  try {
    const r = await db.request().input('doctor_id', Number(req.user.uid)).input('clinic_id', String(req.query.clinic_id))
      .query(`SELECT TOP 500 ${VENDOR_COLS} FROM dbo.expense_vendors
              WHERE doctor_id = @doctor_id AND clinic_id = @clinic_id ORDER BY name`);
    return res.json({ success: true, vendors: r.recordset });
  } catch (err) {
    log.error('vendors load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load vendors' });
  }
});

// Add, or edit when vendor_id is sent.
router.post('/expense-vendor', doctorOnly, async (req, res) => {
  const id = Number(req.body.vendor_id) || null;
  const v = {
    name: text(req.body.name, 100), contact: text(req.body.contact, 100), phone: text(req.body.phone, 10),
    alt_phone: text(req.body.alt_phone, 10), email: text(req.body.email, 100), specialty: text(req.body.specialty, 100),
    notes: text(req.body.notes, 500),
  };
  if (!req.body.clinic_id) return fail(res, 'clinic_id is required');
  if (!v.name) return fail(res, 'Vendor name is required');
  for (const phone of [v.phone, v.alt_phone]) {
    if (phone && !PHONE.test(phone)) return fail(res, 'Enter a valid 10-digit mobile number');
  }
  try {
    const request = db.request().input('vendor_id', id).input('doctor_id', Number(req.user.uid))
      .input('clinic_id', String(req.body.clinic_id));
    for (const [k, x] of Object.entries(v)) request.input(k, x);
    const r = await request.query(id
      ? `UPDATE dbo.expense_vendors SET name = @name, contact = @contact, phone = @phone, alt_phone = @alt_phone,
                email = @email, specialty = @specialty, notes = @notes
         OUTPUT INSERTED.vendor_id
         WHERE vendor_id = @vendor_id AND doctor_id = @doctor_id AND clinic_id = @clinic_id`
      : `INSERT INTO dbo.expense_vendors (doctor_id, clinic_id, name, contact, phone, alt_phone, email, specialty, notes)
         OUTPUT INSERTED.vendor_id
         VALUES (@doctor_id, @clinic_id, @name, @contact, @phone, @alt_phone, @email, @specialty, @notes)`);
    if (!r.recordset[0]) return fail(res, 'Vendor not found', 404);
    return res.json({ success: true, message: 'Vendor saved', vendor_id: r.recordset[0].vendor_id });
  } catch (err) {
    if (err.number === 2601 || err.number === 2627) return fail(res, 'A vendor with this name already exists', 409);
    log.error('vendor save failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save vendor' });
  }
});

router.delete('/expense-vendor/:vendor_id', doctorOnly, async (req, res) => {
  try {
    const r = await db.request().input('id', Number(req.params.vendor_id) || 0).input('doctor_id', Number(req.user.uid))
      .query('DELETE FROM dbo.expense_vendors OUTPUT DELETED.vendor_id WHERE vendor_id = @id AND doctor_id = @doctor_id');
    if (!r.recordset[0]) return fail(res, 'Vendor not found', 404);
    return res.json({ success: true, message: 'Vendor deleted' });
  } catch (err) {
    log.error('vendor delete failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not delete vendor' });
  }
});

// ── Categories (the Categories tab). A category exists once an expense used it; tagging it Interest
// or Income Tax moves it to its own rows in Profit & loss (see ledgerReports.js).
router.get('/expense-categories', doctorOnly, async (req, res) => {
  if (!req.query.clinic_id) return fail(res, 'clinic_id is required');
  try {
    const r = await db.request().input('doctor_id', Number(req.user.uid)).input('clinic_id', String(req.query.clinic_id))
      .query(`SELECT e.category, COUNT(*) AS expenses, SUM(e.amount) AS total, MAX(t.tag) AS tag
              FROM dbo.clinic_expenses e
              LEFT JOIN dbo.expense_category_tags t
                ON t.doctor_id = e.doctor_id AND t.clinic_id = e.clinic_id AND t.category = e.category
              WHERE e.doctor_id = @doctor_id AND e.clinic_id = @clinic_id AND e.salary_advance_id IS NULL
              GROUP BY e.category ORDER BY e.category`);
    return res.json({ success: true, categories: r.recordset });
  } catch (err) {
    log.error('categories load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load categories' });
  }
});

// tag: 'interest' | 'tax', or null to remove it.
router.put('/expense-category-tag', doctorOnly, async (req, res) => {
  const { clinic_id } = req.body;
  const category = String(req.body.category || '').trim();
  const tag = req.body.tag ?? null;
  if (!clinic_id || !category) return fail(res, 'clinic_id and category are required');
  if (tag !== null && !['interest', 'tax'].includes(tag)) return fail(res, "tag must be 'interest', 'tax' or null");
  try {
    const request = db.request().input('doctor_id', Number(req.user.uid)).input('clinic_id', String(clinic_id))
      .input('category', category).input('tag', tag);
    // only a category this clinic really has can be tagged
    const used = await request.query(`SELECT TOP 1 1 AS ok FROM dbo.clinic_expenses
      WHERE doctor_id = @doctor_id AND clinic_id = @clinic_id AND category = @category`);
    if (!used.recordset[0]) return fail(res, 'Category not found', 404);
    await db.request().input('doctor_id', Number(req.user.uid)).input('clinic_id', String(clinic_id))
      .input('category', category).input('tag', tag)
      .query(`MERGE dbo.expense_category_tags AS t
              USING (SELECT @doctor_id AS doctor_id, @clinic_id AS clinic_id, @category AS category) AS s
                ON t.doctor_id = s.doctor_id AND t.clinic_id = s.clinic_id AND t.category = s.category
              WHEN MATCHED AND @tag IS NULL THEN DELETE
              WHEN MATCHED THEN UPDATE SET tag = @tag
              WHEN NOT MATCHED AND @tag IS NOT NULL THEN INSERT (doctor_id, clinic_id, category, tag) VALUES (s.doctor_id, s.clinic_id, s.category, @tag);`);
    return res.json({ success: true, message: 'Category saved' });
  } catch (err) {
    log.error('category tag failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save category' });
  }
});

// ── Recurring (the Recurring tab): a cost paid on a schedule. Logging an occurrence writes one
// ordinary expense (paid in full, linked by template_id) and moves next_due_date on.
const FREQUENCIES = { monthly: 1, quarterly: 3, yearly: 12 }; // months per period

router.get('/expense-templates', doctorOnly, async (req, res) => {
  if (!req.query.clinic_id) return fail(res, 'clinic_id is required');
  try {
    const r = await db.request().input('doctor_id', Number(req.user.uid)).input('clinic_id', String(req.query.clinic_id))
      .query(`SELECT template_id, title, category, vendor_name, amount, frequency, is_active,
                     CONVERT(char(10), next_due_date, 23) AS next_due_date
              FROM dbo.expense_templates WHERE doctor_id = @doctor_id AND clinic_id = @clinic_id
              ORDER BY is_active DESC, next_due_date, title`);
    return res.json({ success: true, templates: r.recordset });
  } catch (err) {
    log.error('templates load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load recurring expenses' });
  }
});

// Add, or edit when template_id is sent. is_active false = paused.
router.post('/expense-template', doctorOnly, async (req, res) => {
  const id = Number(req.body.template_id) || null;
  const typed = String(req.body.category || '').trim();
  const category = CATEGORIES.find((c) => c.toLowerCase() === typed.toLowerCase()) || typed;
  const title = text(req.body.title, 120);
  const amount = req.body.amount === null || req.body.amount === '' || req.body.amount === undefined ? null : Number(req.body.amount);
  const frequency = req.body.frequency;
  if (!req.body.clinic_id) return fail(res, 'clinic_id is required');
  if (!title) return fail(res, 'Title is required');
  if (!category || category.length > 30) return fail(res, 'category must be 1 to 30 characters');
  if (/^staff salary$/i.test(category)) return fail(res, 'Pay staff from Ledgers → Staff salary & advance, not from Expenses.');
  if (!FREQUENCIES[frequency]) return fail(res, 'frequency must be monthly, quarterly or yearly');
  if (!isDate(String(req.body.next_due_date))) return fail(res, 'next_due_date must be YYYY-MM-DD');
  if (amount !== null && !(Number.isFinite(amount) && amount > 0 && amount < 1e8)) return fail(res, 'amount must be more than 0, or empty');
  try {
    const r = await db.request().input('template_id', id).input('doctor_id', Number(req.user.uid))
      .input('clinic_id', String(req.body.clinic_id)).input('title', title).input('category', category)
      .input('vendor_name', text(req.body.vendor_name, 100)).input('amount', amount).input('frequency', frequency)
      .input('next_due_date', String(req.body.next_due_date)).input('is_active', req.body.is_active === false ? 0 : 1)
      .query(id
        ? `UPDATE dbo.expense_templates SET title = @title, category = @category, vendor_name = @vendor_name, amount = @amount,
                  frequency = @frequency, next_due_date = @next_due_date, is_active = @is_active
           OUTPUT INSERTED.template_id
           WHERE template_id = @template_id AND doctor_id = @doctor_id AND clinic_id = @clinic_id`
        : `INSERT INTO dbo.expense_templates (doctor_id, clinic_id, title, category, vendor_name, amount, frequency, next_due_date, is_active)
           OUTPUT INSERTED.template_id
           VALUES (@doctor_id, @clinic_id, @title, @category, @vendor_name, @amount, @frequency, @next_due_date, @is_active)`);
    if (!r.recordset[0]) return fail(res, 'Recurring expense not found', 404);
    return res.json({ success: true, message: 'Saved', template_id: r.recordset[0].template_id });
  } catch (err) {
    log.error('template save failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save recurring expense' });
  }
});

router.delete('/expense-template/:template_id', doctorOnly, async (req, res) => {
  try {
    const r = await db.request().input('id', Number(req.params.template_id) || 0).input('doctor_id', Number(req.user.uid))
      .query('DELETE FROM dbo.expense_templates OUTPUT DELETED.template_id WHERE template_id = @id AND doctor_id = @doctor_id');
    if (!r.recordset[0]) return fail(res, 'Recurring expense not found', 404);
    return res.json({ success: true, message: 'Deleted' }); // expenses it already logged stay
  } catch (err) {
    log.error('template delete failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not delete recurring expense' });
  }
});

// Log one occurrence: an expense paid in full today (or expense_date), then the next due date moves on.
router.post('/expense-template/:template_id/log', doctorOnly, async (req, res) => {
  const amount = Number(req.body.amount);
  const mode = req.body.payment_mode || 'cash';
  const date = String(req.body.expense_date);
  if (!isDate(date)) return fail(res, 'expense_date must be YYYY-MM-DD');
  if (!MODES.includes(mode)) return fail(res, 'payment_mode must be cash, upi, card or other');
  if (!Number.isFinite(amount) || amount <= 0 || amount >= 1e8) return fail(res, 'amount must be more than 0');
  try {
    const r = await db.request().input('id', Number(req.params.template_id) || 0).input('doctor_id', Number(req.user.uid))
      .input('expense_date', date).input('amount', amount).input('payment_mode', mode)
      .query(`SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        DECLARE @t TABLE (title NVARCHAR(120), category NVARCHAR(30), vendor_name NVARCHAR(100), clinic_id NVARCHAR(50));
        -- the date moves first and only for an active template, so a double tap records once
        UPDATE dbo.expense_templates
           SET next_due_date = DATEADD(month, CASE frequency WHEN 'monthly' THEN 1 WHEN 'quarterly' THEN 3 ELSE 12 END, next_due_date)
        OUTPUT INSERTED.title, INSERTED.category, INSERTED.vendor_name, INSERTED.clinic_id INTO @t
        WHERE template_id = @id AND doctor_id = @doctor_id AND is_active = 1;
        DECLARE @new INT;
        INSERT INTO dbo.clinic_expenses (doctor_id, clinic_id, expense_date, category, amount, payment_mode, title, vendor_name, payment_status, template_id)
        SELECT @doctor_id, clinic_id, @expense_date, category, @amount, @payment_mode, title, vendor_name, 'paid', @id FROM @t;
        SET @new = CASE WHEN @@ROWCOUNT = 1 THEN SCOPE_IDENTITY() END;
        IF @new IS NOT NULL
          INSERT INTO dbo.expense_payments (expense_id, amount, payment_mode, paid_date) VALUES (@new, @amount, @payment_mode, @expense_date);
        COMMIT;
        SELECT @new AS expense_id WHERE @new IS NOT NULL;`);
    if (!r.recordset[0]) return fail(res, 'Recurring expense not found or paused', 404);
    return res.json({ success: true, message: 'Expense logged', expense_id: r.recordset[0].expense_id });
  } catch (err) {
    log.error('template log failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not log expense' });
  }
});

// What a template has logged so far, newest first.
router.get('/expense-template/:template_id/history', doctorOnly, async (req, res) => {
  try {
    const r = await db.request().input('id', Number(req.params.template_id) || 0).input('doctor_id', Number(req.user.uid))
      .query(`SELECT expense_id, CONVERT(char(10), expense_date, 23) AS expense_date, amount, payment_mode
              FROM dbo.clinic_expenses WHERE template_id = @id AND doctor_id = @doctor_id
              ORDER BY expense_date DESC, expense_id DESC`);
    return res.json({ success: true, history: r.recordset });
  } catch (err) {
    log.error('template history failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load history' });
  }
});

router.get('/expense/:expense_id/payments', doctorOnly, async (req, res) => {
  try {
    const r = await db.request()
      .input('expense_id', Number(req.params.expense_id) || 0)
      .input('doctor_id', Number(req.user.uid))
      .query(`SELECT p.payment_id, p.amount, p.payment_mode, CONVERT(char(10), p.paid_date, 23) AS paid_date, p.reference_no
              FROM dbo.expense_payments p JOIN dbo.clinic_expenses e ON e.expense_id = p.expense_id
              WHERE p.expense_id = @expense_id AND e.doctor_id = @doctor_id ORDER BY p.paid_date, p.payment_id`);
    return res.json({ success: true, payments: r.recordset });
  } catch (err) {
    log.error('expense payments load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load payments' });
  }
});

// One more payment against an expense; the status follows what has been paid.
router.post('/expense/:expense_id/payments', doctorOnly, async (req, res) => {
  const amount = Number(req.body.amount);
  const mode = req.body.payment_mode || 'cash';
  const paidDate = String(req.body.paid_date);
  if (!Number.isFinite(amount) || amount <= 0 || amount >= 1e8) return fail(res, 'Enter a valid amount');
  if (!MODES.includes(mode)) return fail(res, 'payment_mode must be cash, upi, card or other');
  if (!isDate(paidDate)) return fail(res, 'Enter when this was paid');
  try {
    const r = await db.request()
      .input('expense_id', Number(req.params.expense_id) || 0)
      .input('doctor_id', Number(req.user.uid))
      .input('amount', amount)
      .input('mode', mode)
      .input('paid_date', paidDate)
      .input('reference_no', text(req.body.reference_no, 50))
      .query(`SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        DECLARE @total DECIMAL(10,2), @paid DECIMAL(10,2);
        SELECT @total = amount FROM dbo.clinic_expenses WITH (UPDLOCK)
          WHERE expense_id = @expense_id AND doctor_id = @doctor_id AND payment_status IS NOT NULL;
        IF @total IS NULL BEGIN ROLLBACK; SELECT 'missing' AS result; RETURN; END
        SELECT @paid = ISNULL(SUM(amount), 0) FROM dbo.expense_payments WHERE expense_id = @expense_id;
        IF @paid + @amount > @total BEGIN ROLLBACK; SELECT 'over' AS result; RETURN; END
        INSERT INTO dbo.expense_payments (expense_id, amount, payment_mode, paid_date, reference_no)
          VALUES (@expense_id, @amount, @mode, @paid_date, @reference_no);
        UPDATE dbo.clinic_expenses SET payment_status = CASE WHEN @paid + @amount >= @total THEN 'paid' ELSE 'partial' END
          WHERE expense_id = @expense_id;
        COMMIT;
        SELECT 'ok' AS result;`);
    const result = r.recordset[0]?.result;
    if (result === 'over') return fail(res, 'That is more than is left to pay');
    if (result !== 'ok') return fail(res, 'Expense not found, or already paid in full', 404);
    return res.json({ success: true, message: 'Payment added' });
  } catch (err) {
    log.error('expense payment failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not add the payment' });
  }
});

router.delete('/expense/:expense_id/payments/:payment_id', doctorOnly, async (req, res) => {
  try {
    const r = await db.request()
      .input('expense_id', Number(req.params.expense_id) || 0)
      .input('payment_id', Number(req.params.payment_id) || 0)
      .input('doctor_id', Number(req.user.uid))
      .query(`SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        DELETE p FROM dbo.expense_payments p JOIN dbo.clinic_expenses e ON e.expense_id = p.expense_id
          WHERE p.payment_id = @payment_id AND p.expense_id = @expense_id AND e.doctor_id = @doctor_id;
        IF @@ROWCOUNT = 0 BEGIN ROLLBACK; SELECT 'missing' AS result; RETURN; END
        UPDATE e SET payment_status = CASE WHEN x.paid >= e.amount THEN 'paid' WHEN x.paid > 0 THEN 'partial' ELSE 'pending' END
          FROM dbo.clinic_expenses e
          OUTER APPLY (SELECT ISNULL(SUM(p.amount), 0) AS paid FROM dbo.expense_payments p WHERE p.expense_id = e.expense_id) x
          WHERE e.expense_id = @expense_id;
        -- a salary expense exists because of its first payment: with none left it goes (the entry is unpaid again)
        DELETE FROM dbo.clinic_expenses WHERE expense_id = @expense_id AND salary_entry_id IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM dbo.expense_payments WHERE expense_id = @expense_id);
        COMMIT;
        SELECT 'ok' AS result;`);
    if (r.recordset[0]?.result !== 'ok') return fail(res, 'Payment not found', 404);
    return res.json({ success: true, message: 'Payment removed' });
  } catch (err) {
    log.error('expense payment delete failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not remove the payment' });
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
