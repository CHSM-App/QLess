// /doctor/stock — the clinic's medicine stock (migration 013). Doctors and
// receptionists of the clinic manage it together; ownStaff checks clinic_id.
//
// Stock is a ledger: balance = SUM(qty) of Clinic_Stock_Movement. Prescriptions
// write the dispense / administer rows (src/queries/prescriptions.js); this
// router lists stock, edits per-clinic settings and records purchases,
// adjustments and returns. Negative balances are allowed on purpose.
const express = require('express');
const sql = require('mssql');
const db = require('../../db');
const log = require('../../middleware/logger');

const router = express.Router();
const ownStaff = require('../../middleware/ownStaff');
ownStaff(router);

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PAY_MODES = ['cash', 'upi', 'card', 'bank'];
const MANUAL_REASONS = ['purchase', 'adjust', 'return']; // dispense/administer come from prescriptions

const num = (v) => (v === undefined || v === null || v === '' ? null : Number(v));
const text = (v, max) => (typeof v === 'string' && v.trim() ? v.trim().slice(0, max) : null);
const fail = (res, where, err) => {
  log.error(`[stock] ${where}: ${err.message}`);
  return res.status(500).json({ success: false, message: 'Failed to update stock' });
};

// What a purchase owes its vendor: a bill of qty x price when there is a vendor
// and a price, and what part of it is paid. Returns { bill, paid } or { error }.
function payPlan(vendor, qty, unitCost, status, amountPaid) {
  if (!vendor || !(unitCost > 0)) return { bill: null, paid: 0 };
  const bill = Math.round(qty * unitCost * 100) / 100;
  const st = status || 'unpaid';
  if (!['paid', 'unpaid', 'partial'].includes(st)) return { error: 'payment_status must be paid, unpaid or partial' };
  if (bill <= 0 || bill >= 1e8) return { error: 'purchase amount is out of range' };
  const paid = st === 'paid' ? bill : st === 'partial' ? Math.round(num(amountPaid) * 100) / 100 : 0;
  if (st === 'partial' && !(paid > 0 && paid < bill)) return { error: 'amount_paid must be more than 0 and less than the bill' };
  return { bill, paid };
}

// GET /doctor/stock/:clinic_id — every medicine the clinic keeps, with balance
router.get('/:clinic_id', async (req, res) => {
  try {
    const r = await db.request()
      .input('clinic_id', sql.NVarChar(50), req.params.clinic_id)
      .query(`
        SELECT cm.medicine_id, mm.medicine_name, mm.brand_name, mm.strength,
               mm.medicine_type_id, mt.Medi_Type_Name,
               cm.unit, cm.reorder_level, cm.sale_price,
               ISNULL(s.balance, 0) AS balance,
               CASE WHEN cm.reorder_level IS NOT NULL AND ISNULL(s.balance, 0) <= cm.reorder_level
                    THEN 1 ELSE 0 END AS is_low
        FROM dbo.Clinic_Medicine cm
        JOIN dbo.Medicine_Master mm ON mm.medicine_id = cm.medicine_id
        LEFT JOIN dbo.Medicine_Type mt ON mt.medicine_type_id = mm.medicine_type_id
        OUTER APPLY (SELECT SUM(m.qty) AS balance FROM dbo.Clinic_Stock_Movement m
                     WHERE m.clinic_id = cm.clinic_id AND m.medicine_id = cm.medicine_id) s
        WHERE cm.clinic_id = @clinic_id
        ORDER BY mm.medicine_name`);
    return res.json({ success: true, data: r.recordset });
  } catch (err) { return fail(res, 'list', err); }
});

// from / to are optional YYYY-MM-DD (both days included).
const DAY = /^\d{4}-\d{2}-\d{2}$/;
const day = (v) => (typeof v === 'string' && DAY.test(v) ? v : null);

// GET /doctor/stock/:clinic_id/ledger?from=&to= — per medicine: opening (before
// from), in, out (within the period) and closing (end of to), summed in SQL so
// they are right however many entries there are.
router.get('/:clinic_id/ledger', async (req, res) => {
  try {
    const r = await db.request()
      .input('clinic_id', sql.NVarChar(50), req.params.clinic_id)
      .input('from', sql.VarChar(10), day(req.query.from))
      .input('to', sql.VarChar(10), day(req.query.to))
      .query(`
        DECLARE @f DATE = TRY_CONVERT(date, @from);
        DECLARE @t DATE = DATEADD(DAY, 1, TRY_CONVERT(date, @to));  -- exclusive end
        SELECT cm.medicine_id, mm.medicine_name, cm.unit,
               ISNULL(SUM(CASE WHEN @f IS NOT NULL AND m.created_at < @f THEN m.qty END), 0) AS opening,
               ISNULL(SUM(CASE WHEN (@f IS NULL OR m.created_at >= @f) AND (@t IS NULL OR m.created_at < @t)
                                AND m.qty > 0 THEN m.qty END), 0) AS in_qty,
               ISNULL(-SUM(CASE WHEN (@f IS NULL OR m.created_at >= @f) AND (@t IS NULL OR m.created_at < @t)
                                 AND m.qty < 0 THEN m.qty END), 0) AS out_qty,
               ISNULL(SUM(CASE WHEN @t IS NULL OR m.created_at < @t THEN m.qty END), 0) AS closing
        FROM dbo.Clinic_Medicine cm
        JOIN dbo.Medicine_Master mm ON mm.medicine_id = cm.medicine_id
        LEFT JOIN dbo.Clinic_Stock_Movement m
               ON m.clinic_id = cm.clinic_id AND m.medicine_id = cm.medicine_id
              -- an edited purchase and the row that cancelled it net to zero: leave both out so In/Out show only what really came and went
              AND m.reverses_id IS NULL
              AND NOT EXISTS (SELECT 1 FROM dbo.Clinic_Stock_Movement x WHERE x.reverses_id = m.movement_id)
        WHERE cm.clinic_id = @clinic_id
        GROUP BY cm.medicine_id, mm.medicine_name, cm.unit
        ORDER BY mm.medicine_name`);
    return res.json({ success: true, data: r.recordset });
  } catch (err) { return fail(res, 'ledger', err); }
});

// GET /doctor/stock/:clinic_id/vendors — every supplier name the clinic has used
// (stock purchases and the vendor ledger), for the Vendor suggestions.
router.get('/:clinic_id/vendors', async (req, res) => {
  try {
    const r = await db.request()
      .input('clinic_id', sql.NVarChar(50), req.params.clinic_id)
      .query(`SELECT vendor FROM (
                SELECT vendor FROM dbo.Clinic_Stock_Movement WHERE clinic_id = @clinic_id AND vendor IS NOT NULL
                UNION
                SELECT vendor FROM dbo.vendor_entries WHERE clinic_id = @clinic_id) v
              ORDER BY vendor`);
    return res.json({ success: true, data: r.recordset.map((x) => x.vendor) });
  } catch (err) { return fail(res, 'vendors', err); }
});

// GET /doctor/stock/:clinic_id/expiring — batches with stock left that have expired or
// expire within 90 days, earliest first (the "Expiring soon" screen). Same FEFO view
// as /batches; batches without an expiry date are never listed.
router.get('/:clinic_id/expiring', async (req, res) => {
  try {
    const r = await db.request()
      .input('clinic_id', sql.NVarChar(50), req.params.clinic_id)
      .query(`
        WITH u AS (
          SELECT medicine_id, -SUM(qty) AS used FROM dbo.Clinic_Stock_Movement
          WHERE clinic_id = @clinic_id AND qty < 0 AND reverses_id IS NULL GROUP BY medicine_id),
        n AS (
          SELECT m.medicine_id, m.movement_id, m.batch_no, m.expiry_date, m.vendor,
                 m.qty - ISNULL((SELECT -SUM(r.qty) FROM dbo.Clinic_Stock_Movement r WHERE r.reverses_id = m.movement_id), 0) AS received
          FROM dbo.Clinic_Stock_Movement m
          WHERE m.clinic_id = @clinic_id AND m.qty > 0 AND m.expiry_date IS NOT NULL),
        b AS (  -- undated batches are used last, so leaving them out does not change the dated ones
          SELECT *, SUM(received) OVER (PARTITION BY medicine_id ORDER BY expiry_date, movement_id
                                        ROWS UNBOUNDED PRECEDING) - received AS taken_before
          FROM n WHERE received > 0)
        SELECT b.medicine_id, mm.medicine_name, cm.unit, b.batch_no, b.expiry_date, b.vendor,
               CASE WHEN ISNULL(u.used, 0) - b.taken_before <= 0 THEN b.received
                    ELSE b.received - (ISNULL(u.used, 0) - b.taken_before) END AS remaining
        FROM b
        LEFT JOIN u ON u.medicine_id = b.medicine_id
        JOIN dbo.Medicine_Master mm ON mm.medicine_id = b.medicine_id
        LEFT JOIN dbo.Clinic_Medicine cm ON cm.clinic_id = @clinic_id AND cm.medicine_id = b.medicine_id
        WHERE b.expiry_date <= DATEADD(DAY, 90, CAST(GETDATE() AS DATE))
          AND ISNULL(u.used, 0) - b.taken_before < b.received
        ORDER BY b.expiry_date, mm.medicine_name`);
    return res.json({ success: true, data: r.recordset });
  } catch (err) { return fail(res, 'expiring', err); }
});

// GET /doctor/stock/:clinic_id/batches?medicine_id= — the batches (every stock-in
// row) of one medicine with what is left. Everything that went out is taken from
// the batches that expire first (FEFO); undated batches go last. Worked out on
// read, so the total always equals the balance and a deleted prescription's
// dispense simply comes back. shortcut: out-rows are not tied to a batch, so
// "left" is the FEFO view, not a record of which box was handed over.
router.get('/:clinic_id/batches', async (req, res) => {
  const medicineId = num(req.query.medicine_id);
  if (!Number.isInteger(medicineId)) {
    return res.status(400).json({ success: false, message: 'medicine_id is required' });
  }
  try {
    const r = await db.request()
      .input('clinic_id', sql.NVarChar(50), req.params.clinic_id)
      .input('medicine_id', sql.Int, medicineId)
      .query(`
        DECLARE @used DECIMAL(12,2) = (SELECT ISNULL(-SUM(qty), 0) FROM dbo.Clinic_Stock_Movement
                                       WHERE clinic_id = @clinic_id AND medicine_id = @medicine_id AND qty < 0 AND reverses_id IS NULL);
        WITH n AS (   -- received, less what an edit of the purchase cancelled
          SELECT m.movement_id, m.batch_no, m.expiry_date, m.vendor, m.unit_cost, m.created_at,
                 m.qty - ISNULL((SELECT -SUM(r.qty) FROM dbo.Clinic_Stock_Movement r WHERE r.reverses_id = m.movement_id), 0) AS received
          FROM dbo.Clinic_Stock_Movement m
          WHERE m.clinic_id = @clinic_id AND m.medicine_id = @medicine_id AND m.qty > 0),
        b AS (
          SELECT movement_id, batch_no, expiry_date, vendor, unit_cost, received, created_at,
                 SUM(received) OVER (ORDER BY CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END, expiry_date, movement_id
                                ROWS UNBOUNDED PRECEDING) - received AS taken_before
          FROM n WHERE received > 0)
        SELECT movement_id, batch_no, expiry_date, vendor, unit_cost, received, created_at,
               CASE WHEN @used - taken_before <= 0 THEN received
                    WHEN @used - taken_before >= received THEN 0
                    ELSE received - (@used - taken_before) END AS remaining
        FROM b
        ORDER BY CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END, expiry_date, movement_id`);
    return res.json({ success: true, data: r.recordset });
  } catch (err) { return fail(res, 'batches', err); }
});

// GET /doctor/stock/:clinic_id/movements?medicine_id=&from=&to= — latest 1000 changes
router.get('/:clinic_id/movements', async (req, res) => {
  const medicineId = num(req.query.medicine_id);
  if (medicineId !== null && !Number.isInteger(medicineId)) {
    return res.status(400).json({ success: false, message: 'medicine_id must be a number' });
  }
  try {
    const r = await db.request()
      .input('clinic_id', sql.NVarChar(50), req.params.clinic_id)
      .input('medicine_id', sql.Int, medicineId)
      .input('from', sql.VarChar(10), day(req.query.from))
      .input('to', sql.VarChar(10), day(req.query.to))
      .query(`
        SELECT TOP 1000 m.movement_id, m.medicine_id, mm.medicine_name, m.qty, m.reason,
               m.presc_med_id, pm.prescription_id, m.unit_cost, m.batch_no, m.expiry_date, m.vendor,
               m.bill_group, m.invoice_no, m.reverses_id, ve.bill_amount, ve.paid_amount,
               CASE WHEN EXISTS (SELECT 1 FROM dbo.Clinic_Stock_Movement x WHERE x.reverses_id = m.movement_id) THEN 1 ELSE 0 END AS reversed,
               m.note, m.created_by_role, m.created_at,
               CASE m.created_by_role WHEN 1 THEN d.name ELSE r.name END AS created_by_name,
               CASE WHEN pr.user_type = 2 THEN fm.name ELSE pt.name END AS patient_name,
               pr.appointment_id, pr.patient_id
        FROM dbo.Clinic_Stock_Movement m
        JOIN dbo.Medicine_Master mm ON mm.medicine_id = m.medicine_id
        LEFT JOIN dbo.PrescriptionMedicine pm ON pm.presc_med_id = m.presc_med_id
        OUTER APPLY (SELECT SUM(CASE WHEN kind = 'bill' THEN amount END) AS bill_amount,
                            SUM(CASE WHEN kind = 'payment' THEN amount END) AS paid_amount
                     FROM dbo.vendor_entries
                     WHERE movement_id = m.movement_id OR (m.bill_group IS NOT NULL AND bill_group = m.bill_group)) ve
        LEFT JOIN dbo.doctor_login d ON m.created_by_role = 1 AND d.doctor_id = m.created_by_id
        LEFT JOIN dbo.receptionist r ON m.created_by_role = 3 AND r.recep_id = m.created_by_id
        LEFT JOIN dbo.patient_records pr ON pr.prescription_id = pm.prescription_id
        LEFT JOIN dbo.Patients pt ON ISNULL(pr.user_type, 1) <> 2 AND pt.patient_id = pr.patient_id
        LEFT JOIN dbo.family_members fm ON pr.user_type = 2 AND fm.member_id = pr.patient_id
        WHERE m.clinic_id = @clinic_id
          AND (@medicine_id IS NULL OR m.medicine_id = @medicine_id)
          AND (@from IS NULL OR m.created_at >= TRY_CONVERT(date, @from))
          AND (@to IS NULL OR m.created_at < DATEADD(DAY, 1, TRY_CONVERT(date, @to)))
        ORDER BY m.movement_id DESC`);
    return res.json({ success: true, data: r.recordset });
  } catch (err) { return fail(res, 'movements', err); }
});

// PUT /doctor/stock/item — set unit, reorder level and sale price (all three
// are replaced; send the current value to keep one)
router.put('/item', async (req, res) => {
  const { clinic_id } = req.body;
  const medicineId = num(req.body.medicine_id);
  const reorder = num(req.body.reorder_level);
  const price = num(req.body.sale_price);
  if (!clinic_id || !Number.isInteger(medicineId)) {
    return res.status(400).json({ success: false, message: 'clinic_id and medicine_id are required' });
  }
  if ((reorder !== null && !(reorder >= 0)) || (price !== null && !(price >= 0))) {
    return res.status(400).json({ success: false, message: 'reorder_level and sale_price must be 0 or more' });
  }
  try {
    const r = await db.request()
      .input('clinic_id', sql.NVarChar(50), clinic_id)
      .input('medicine_id', sql.Int, medicineId)
      .input('unit', sql.NVarChar(20), text(req.body.unit, 20))
      .input('reorder_level', sql.Decimal(10, 2), reorder)
      .input('sale_price', sql.Decimal(10, 2), price)
      .query(`
        DECLARE @n INT;
        UPDATE dbo.Clinic_Medicine WITH (UPDLOCK, SERIALIZABLE)
        SET unit = @unit, reorder_level = @reorder_level, sale_price = @sale_price
        WHERE clinic_id = @clinic_id AND medicine_id = @medicine_id;
        SET @n = @@ROWCOUNT;
        IF @n = 0
        BEGIN
            INSERT INTO dbo.Clinic_Medicine (clinic_id, medicine_id, unit, reorder_level, sale_price)
            SELECT @clinic_id, medicine_id, @unit, @reorder_level, @sale_price
            FROM dbo.Medicine_Master WHERE medicine_id = @medicine_id;
            SET @n = @@ROWCOUNT;
        END
        SELECT @n AS n;`);
    if (!r.recordset?.[0]?.n) return res.status(404).json({ success: false, message: 'Medicine not found' });
    return res.json({ success: true, message: 'Stock settings saved' });
  } catch (err) { return fail(res, 'item', err); }
});

// POST /doctor/stock/movement — purchase (+), adjust (+/-), return (+/-).
// client_uuid (optional) makes an offline re-send a no-op.
router.post('/movement', async (req, res) => {
  const { clinic_id, reason, client_uuid } = req.body;
  const medicineId = num(req.body.medicine_id);
  const qty = num(req.body.qty);
  const unitCost = num(req.body.unit_cost);
  const expiry = req.body.expiry_date ? new Date(req.body.expiry_date) : null;

  if (!clinic_id || !Number.isInteger(medicineId)) {
    return res.status(400).json({ success: false, message: 'clinic_id and medicine_id are required' });
  }
  if (!MANUAL_REASONS.includes(reason)) {
    return res.status(400).json({ success: false, message: `reason must be one of: ${MANUAL_REASONS.join(', ')}` });
  }
  if (!Number.isFinite(qty) || qty === 0 || Math.abs(qty) >= 1e8 || (reason === 'purchase' && qty < 0)) {
    return res.status(400).json({ success: false, message: 'qty must be a non-zero number (more than 0 for a purchase)' });
  }
  if (unitCost !== null && !(unitCost >= 0)) {
    return res.status(400).json({ success: false, message: 'unit_cost must be 0 or more' });
  }
  if (expiry && Number.isNaN(expiry.getTime())) {
    return res.status(400).json({ success: false, message: 'expiry_date is not a valid date' });
  }
  if (client_uuid && !UUID.test(client_uuid)) {
    return res.status(400).json({ success: false, message: 'client_uuid must be a UUID' });
  }

  // A purchase from a named vendor at a known price is also a bill we owe that
  // vendor (and, if paid now, a payment) — written in the same batch below, so
  // the vendor ledger needs no second entry.
  const vendor = text(req.body.vendor, 100);
  let bill = null, paid = 0, doctorId = null;
  if (reason === 'purchase') {
    const plan = payPlan(vendor, qty, unitCost, req.body.payment_status, req.body.amount_paid);
    if (plan.error) return res.status(400).json({ success: false, message: plan.error });
    ({ bill, paid } = plan);
    if (bill !== null) {
      doctorId = await ownStaff.staffDoctorId(req);
      if (!doctorId) return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
    }
  }

  try {
    const r = await db.request()
      .input('client_uuid', sql.UniqueIdentifier, client_uuid || null)
      .input('clinic_id', sql.NVarChar(50), clinic_id)
      .input('medicine_id', sql.Int, medicineId)
      .input('qty', sql.Decimal(10, 2), qty)
      .input('reason', sql.VarChar(20), reason)
      .input('unit_cost', sql.Decimal(10, 2), unitCost)
      .input('batch_no', sql.NVarChar(50), text(req.body.batch_no, 50))
      .input('expiry_date', sql.Date, expiry)
      .input('vendor', sql.NVarChar(100), vendor)
      .input('bill', sql.Decimal(10, 2), bill)
      .input('paid', sql.Decimal(10, 2), paid)
      .input('doctor_id', sql.Int, doctorId)
      .input('note', sql.NVarChar(200), text(req.body.note, 200))
      .input('created_by_id', sql.Int, Number(req.user.uid))
      .input('created_by_role', sql.TinyInt, Number(req.user.role_id))
      .query(`
        SET XACT_ABORT ON;
        BEGIN TRAN;
        INSERT INTO dbo.Clinic_Medicine (clinic_id, medicine_id)
        SELECT @clinic_id, medicine_id FROM dbo.Medicine_Master
        WHERE medicine_id = @medicine_id
          AND NOT EXISTS (SELECT 1 FROM dbo.Clinic_Medicine WITH (UPDLOCK, HOLDLOCK)
                          WHERE clinic_id = @clinic_id AND medicine_id = @medicine_id);

        IF NOT EXISTS (SELECT 1 FROM dbo.Clinic_Medicine WHERE clinic_id = @clinic_id AND medicine_id = @medicine_id)
        BEGIN
            COMMIT;
            SELECT CAST(NULL AS INT) AS movement_id;
            RETURN;
        END

        INSERT INTO dbo.Clinic_Stock_Movement
            (client_uuid, clinic_id, medicine_id, qty, reason, unit_cost, batch_no, expiry_date, vendor,
             note, created_by_id, created_by_role)
        VALUES
            (@client_uuid, @clinic_id, @medicine_id, @qty, @reason, @unit_cost, @batch_no, @expiry_date, @vendor,
             @note, @created_by_id, @created_by_role);
        DECLARE @mid INT = SCOPE_IDENTITY();

        IF @bill IS NOT NULL
        BEGIN
            INSERT INTO dbo.vendor_entries (doctor_id, clinic_id, vendor, entry_date, kind, amount, ref_no, note, movement_id)
            VALUES (@doctor_id, @clinic_id, @vendor, CONVERT(date, GETDATE()), 'bill', @bill, @batch_no, N'Stock purchase', @mid);
            IF @paid > 0
                INSERT INTO dbo.vendor_entries (doctor_id, clinic_id, vendor, entry_date, kind, amount, ref_no, note, movement_id)
                VALUES (@doctor_id, @clinic_id, @vendor, CONVERT(date, GETDATE()), 'payment', @paid, NULL, N'Paid with stock purchase', @mid);
        END
        COMMIT;

        SELECT @mid AS movement_id,
               (SELECT SUM(qty) FROM dbo.Clinic_Stock_Movement
                WHERE clinic_id = @clinic_id AND medicine_id = @medicine_id) AS balance;`);
    const row = r.recordset?.[0];
    if (!row?.movement_id) return res.status(404).json({ success: false, message: 'Medicine not found' });
    return res.json({ success: true, movement_id: row.movement_id, balance: row.balance });
  } catch (err) {
    // the same offline change sent twice: it is already recorded
    if ([2601, 2627].includes(err.number) && /client_uuid/i.test(err.message)) {
      return res.json({ success: true, duplicate: true, message: 'Already recorded' });
    }
    return fail(res, 'movement', err);
  }
});

// ── Purchase bills: one supplier invoice with several medicines ───────────────
// Body (create and edit): { clinic_id, bill_group (UUID of THIS version of the bill,
// dedupes a re-send), vendor?, invoice_no?, bill_date?, payment_status?, amount_paid?,
// payment_mode?, lines: [{ medicine_id, qty, unit_cost?, batch_no?, expiry_date? }] }.
function readBill(req) {
  const { clinic_id, bill_group } = req.body;
  const lines = Array.isArray(req.body.lines) ? req.body.lines : [];
  if (!clinic_id || !UUID.test(String(bill_group))) return { error: 'clinic_id and bill_group (UUID) are required' };
  if (lines.length < 1 || lines.length > 50) return { error: 'a bill needs 1 to 50 medicines' };
  const clean = [];
  let total = 0;
  for (const [i, l] of lines.entries()) {
    const medicineId = num(l.medicine_id), qty = num(l.qty), cost = num(l.unit_cost);
    const expiry = l.expiry_date ? new Date(l.expiry_date) : null;
    const at = `line ${i + 1}`;
    if (!Number.isInteger(medicineId)) return { error: `${at}: medicine_id is required` };
    if (!(qty > 0) || qty >= 1e8) return { error: `${at}: qty must be more than 0` };
    if (cost !== null && !(cost >= 0)) return { error: `${at}: unit_cost must be 0 or more` };
    if (expiry && Number.isNaN(expiry.getTime())) return { error: `${at}: expiry_date is not a valid date` };
    if (cost > 0) total += Math.round(qty * cost * 100) / 100;
    clean.push({ medicine_id: medicineId, qty, unit_cost: cost, batch_no: text(l.batch_no, 50),
      expiry_date: expiry ? expiry.toISOString().slice(0, 10) : null });
  }
  const vendor = text(req.body.vendor, 100);
  const mode = req.body.payment_mode ? String(req.body.payment_mode).toLowerCase() : null;
  if (mode && !PAY_MODES.includes(mode)) return { error: `payment_mode must be one of: ${PAY_MODES.join(', ')}` };
  // shortcut: allows today in any timezone (UTC+14 is the furthest ahead), so a server on UTC still accepts an IST date
  const billDate = req.body.bill_date ? String(req.body.bill_date) : null;
  if (billDate && (!DAY.test(billDate) || billDate > new Date(Date.now() + 14 * 36e5).toISOString().slice(0, 10))) {
    return { error: 'bill_date must be YYYY-MM-DD and not in the future' };
  }
  total = Math.round(total * 100) / 100;
  const plan = payPlan(vendor, 1, total, req.body.payment_status, req.body.amount_paid);
  if (plan.error) return { error: plan.error };
  return { clinic_id, grp: bill_group, clean, total, vendor, mode, billDate, plan,
    invoice: text(req.body.invoice_no, 50) };
}

// Binds shared by create and edit.
function billRequest(b, req, doctorId) {
  return db.request()
    .input('clinic_id', sql.NVarChar(50), b.clinic_id)
    .input('grp', sql.UniqueIdentifier, b.grp)
    .input('lines', sql.NVarChar(sql.MAX), JSON.stringify(b.clean))
    .input('n', sql.Int, b.clean.length)
    .input('vendor', sql.NVarChar(100), b.vendor)
    .input('invoice_no', sql.NVarChar(50), b.invoice)
    .input('bill_date', sql.VarChar(10), b.billDate)
    .input('mode', sql.NVarChar(10), b.mode)
    .input('bill', sql.Decimal(10, 2), b.plan.bill)
    .input('paid', sql.Decimal(10, 2), b.plan.paid)
    .input('doctor_id', sql.Int, doctorId)
    .input('created_by_id', sql.Int, Number(req.user.uid))
    .input('created_by_role', sql.TinyInt, Number(req.user.role_id));
}

// The bill's stock-in rows, dated to the bill date. Needs @clinic_id @grp @lines @n
// @vendor @invoice_no @bill_date @created_by_id @created_by_role; leaves @d for the ledger.
const BILL_LINES_SQL = `
        DECLARE @d DATE = ISNULL(TRY_CONVERT(date, @bill_date), CONVERT(date, GETDATE()));
        DECLARE @at DATETIME = DATEADD(DAY, DATEDIFF(DAY, CONVERT(date, GETDATE()), @d), GETDATE());

        INSERT INTO dbo.Clinic_Medicine (clinic_id, medicine_id)
        SELECT DISTINCT @clinic_id, j.medicine_id
        FROM OPENJSON(@lines) WITH (medicine_id INT '$.medicine_id') j
        JOIN dbo.Medicine_Master mm ON mm.medicine_id = j.medicine_id
        WHERE NOT EXISTS (SELECT 1 FROM dbo.Clinic_Medicine WITH (UPDLOCK, HOLDLOCK)
                          WHERE clinic_id = @clinic_id AND medicine_id = j.medicine_id);

        INSERT INTO dbo.Clinic_Stock_Movement
            (clinic_id, medicine_id, qty, reason, unit_cost, batch_no, expiry_date, vendor, bill_group, invoice_no,
             note, created_by_id, created_by_role, created_at)
        SELECT @clinic_id, j.medicine_id, j.qty, 'purchase', j.unit_cost, j.batch_no, j.expiry_date, @vendor, @grp, @invoice_no,
               CASE WHEN @invoice_no IS NULL THEN NULL ELSE N'Invoice ' + @invoice_no END, @created_by_id, @created_by_role, @at
        FROM OPENJSON(@lines) WITH (medicine_id INT '$.medicine_id', qty DECIMAL(10,2) '$.qty',
             unit_cost DECIMAL(10,2) '$.unit_cost', batch_no NVARCHAR(50) '$.batch_no', expiry_date DATE '$.expiry_date') j
        JOIN dbo.Clinic_Medicine cm ON cm.clinic_id = @clinic_id AND cm.medicine_id = j.medicine_id;
        IF @@ROWCOUNT <> @n THROW 50001, 'A medicine was not found', 1;`;

// POST /doctor/stock/purchase — every line is a stock-in row; with a vendor and
// prices the invoice is also ONE bill in the vendor ledger (and a payment if paid
// now) — all in one transaction.
router.post('/purchase', async (req, res) => {
  const b = readBill(req);
  if (b.error) return res.status(400).json({ success: false, message: b.error });
  const doctorId = b.plan.bill !== null ? await ownStaff.staffDoctorId(req) : null;
  if (b.plan.bill !== null && !doctorId) {
    return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
  }
  try {
    const r = await billRequest(b, req, doctorId).query(`
        SET XACT_ABORT ON;
        BEGIN TRAN;
        IF EXISTS (SELECT 1 FROM dbo.Clinic_Stock_Movement WITH (UPDLOCK, HOLDLOCK) WHERE bill_group = @grp)
        BEGIN
            COMMIT;
            SELECT CAST(1 AS BIT) AS duplicate;
            RETURN;
        END
        ${BILL_LINES_SQL}

        IF @bill IS NOT NULL
        BEGIN
            INSERT INTO dbo.vendor_entries (doctor_id, clinic_id, vendor, entry_date, kind, amount, ref_no, note, bill_group)
            VALUES (@doctor_id, @clinic_id, @vendor, @d, 'bill', @bill, @invoice_no, N'Stock purchase', @grp);
            IF @paid > 0
                INSERT INTO dbo.vendor_entries (doctor_id, clinic_id, vendor, entry_date, kind, amount, ref_no, note, bill_group, payment_mode)
                VALUES (@doctor_id, @clinic_id, @vendor, @d, 'payment', @paid, NULL,
                        N'Paid with stock purchase' + ISNULL(N' (' + @mode + N')', N''), @grp, @mode);
        END
        COMMIT;
        SELECT CAST(0 AS BIT) AS duplicate;`);
    return res.json({ success: true, duplicate: !!r.recordset?.[0]?.duplicate, total: b.total });
  } catch (err) {
    if (err.number === 50001) return res.status(404).json({ success: false, message: 'A medicine was not found' });
    return fail(res, 'purchase', err);
  }
});

// GET /doctor/stock/:clinic_id/bills?from=&to= (optional YYYY-MM-DD) — the purchase bills, newest first, one row per bill
// (a bill with several medicines is one row), with total, paid and status. An edited bill
// shows once, as its newest version. `movement_id` is any line of it: open it with
// GET /purchase?movement_id= or PUT /purchase.
router.get('/:clinic_id/bills', async (req, res) => {
  try {
    const r = await db.request()
      .input('clinic_id', sql.NVarChar(50), req.params.clinic_id)
      .input('from', sql.VarChar(10), day(req.query.from))
      .input('to', sql.VarChar(10), day(req.query.to))
      .query(`
        WITH c AS (
          SELECT MIN(m.movement_id) AS movement_id, MAX(CAST(m.bill_group AS CHAR(36))) AS grp,
                 MAX(CONVERT(char(10), m.created_at, 23)) AS bill_date, MAX(m.created_at) AS at,
                 MAX(m.vendor) AS vendor, MAX(m.invoice_no) AS invoice_no, COUNT(*) AS items,
                 SUM(m.qty * ISNULL(m.unit_cost, 0)) AS total,
                 STRING_AGG(mm.medicine_name, N', ') AS medicines
          FROM dbo.Clinic_Stock_Movement m
          JOIN dbo.Medicine_Master mm ON mm.medicine_id = m.medicine_id
          WHERE m.clinic_id = @clinic_id AND m.reason = 'purchase'
            AND NOT EXISTS (SELECT 1 FROM dbo.Clinic_Stock_Movement x WHERE x.reverses_id = m.movement_id)
            AND (@from IS NULL OR m.created_at >= TRY_CONVERT(date, @from))
            AND (@to IS NULL OR m.created_at < DATEADD(DAY, 1, TRY_CONVERT(date, @to)))
          GROUP BY ISNULL(CAST(m.bill_group AS CHAR(36)), CAST(m.movement_id AS VARCHAR(20))))
        SELECT TOP 200 c.movement_id, c.bill_date, c.vendor, c.invoice_no, c.items, c.total, c.medicines,
               e.bill_amount, e.paid_amount
        FROM c
        OUTER APPLY (SELECT SUM(CASE WHEN kind = 'bill' THEN amount END) AS bill_amount,
                            SUM(CASE WHEN kind = 'payment' THEN amount END) AS paid_amount
                     FROM dbo.vendor_entries
                     WHERE clinic_id = @clinic_id
                       AND ((c.grp IS NOT NULL AND bill_group = TRY_CAST(c.grp AS UNIQUEIDENTIFIER))
                            OR (c.grp IS NULL AND movement_id = c.movement_id))) e
        ORDER BY c.at DESC, c.movement_id DESC`);
    return res.json({ success: true, data: r.recordset });
  } catch (err) { return fail(res, 'bills', err); }
});

// GET /doctor/stock/:clinic_id/purchase?movement_id= — the whole bill a purchase row
// belongs to (every line), with what it owes and what is paid, to open it for editing.
router.get('/:clinic_id/purchase', async (req, res) => {
  const id = num(req.query.movement_id);
  if (!Number.isInteger(id)) return res.status(400).json({ success: false, message: 'movement_id is required' });
  try {
    const r = await db.request()
      .input('clinic_id', sql.NVarChar(50), req.params.clinic_id)
      .input('id', sql.Int, id)
      .query(`
        DECLARE @grp UNIQUEIDENTIFIER = (SELECT bill_group FROM dbo.Clinic_Stock_Movement
                                         WHERE movement_id = @id AND clinic_id = @clinic_id AND reason = 'purchase');
        SELECT m.movement_id, m.medicine_id, mm.medicine_name, m.qty, m.unit_cost, m.batch_no, m.expiry_date,
               m.vendor, m.invoice_no, CONVERT(char(10), m.created_at, 23) AS bill_date,
               CASE WHEN EXISTS (SELECT 1 FROM dbo.Clinic_Stock_Movement x WHERE x.reverses_id = m.movement_id)
                    THEN 1 ELSE 0 END AS reversed
        FROM dbo.Clinic_Stock_Movement m
        JOIN dbo.Medicine_Master mm ON mm.medicine_id = m.medicine_id
        WHERE m.clinic_id = @clinic_id AND m.reason = 'purchase'
          AND (m.movement_id = @id OR (@grp IS NOT NULL AND m.bill_group = @grp))
        ORDER BY m.movement_id;
        SELECT SUM(CASE WHEN kind = 'bill' THEN amount END) AS bill_amount,
               SUM(CASE WHEN kind = 'payment' THEN amount END) AS paid_amount
        FROM dbo.vendor_entries
        WHERE clinic_id = @clinic_id AND (movement_id = @id OR (@grp IS NOT NULL AND bill_group = @grp));`);
    const lines = r.recordsets[0];
    if (!lines.length) return res.status(404).json({ success: false, message: 'Purchase not found' });
    const e = r.recordsets[1][0] || {};
    return res.json({ success: true, data: {
      vendor: lines[0].vendor, invoice_no: lines[0].invoice_no, bill_date: lines[0].bill_date,
      reversed: lines.some((l) => l.reversed), bill_amount: e.bill_amount, paid_amount: e.paid_amount, lines } });
  } catch (err) { return fail(res, 'purchase detail', err); }
});

// PUT /doctor/stock/purchase — edit a bill. Same body as POST plus `replaces` (the
// movement_id of any line of the bill being edited) and a NEW bill_group. The stock
// ledger stays append-only: each old line is cancelled by an equal and opposite row
// (reverses_id) and the corrected lines are saved as new rows. The vendor ledger
// bill moves to the new version; payments already made stay, and a higher "paid"
// adds a payment dated today (a lower one rebuilds the payments).
router.put('/purchase', async (req, res) => {
  const replaces = num(req.body.replaces);
  if (!Number.isInteger(replaces)) return res.status(400).json({ success: false, message: 'replaces (a movement_id) is required' });
  const b = readBill(req);
  if (b.error) return res.status(400).json({ success: false, message: b.error });
  const doctorId = b.plan.bill !== null ? await ownStaff.staffDoctorId(req) : null;
  if (b.plan.bill !== null && !doctorId) {
    return res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
  }
  try {
    const r = await billRequest(b, req, doctorId).input('replaces', sql.Int, replaces).query(`
        SET XACT_ABORT ON;
        BEGIN TRAN;
        IF EXISTS (SELECT 1 FROM dbo.Clinic_Stock_Movement WITH (UPDLOCK, HOLDLOCK) WHERE bill_group = @grp)
        BEGIN
            COMMIT;
            SELECT CAST(1 AS BIT) AS duplicate;
            RETURN;
        END

        DECLARE @oldgrp UNIQUEIDENTIFIER = (SELECT bill_group FROM dbo.Clinic_Stock_Movement
                                            WHERE movement_id = @replaces AND clinic_id = @clinic_id AND reason = 'purchase');
        DECLARE @old TABLE (movement_id INT PRIMARY KEY, medicine_id INT, qty DECIMAL(10,2),
                            batch_no NVARCHAR(50), expiry_date DATE, vendor NVARCHAR(100));
        INSERT INTO @old
        SELECT movement_id, medicine_id, qty, batch_no, expiry_date, vendor FROM dbo.Clinic_Stock_Movement WITH (UPDLOCK, HOLDLOCK)
        WHERE clinic_id = @clinic_id AND reason = 'purchase'
          AND (movement_id = @replaces OR (@oldgrp IS NOT NULL AND bill_group = @oldgrp));
        IF NOT EXISTS (SELECT 1 FROM @old) THROW 50002, 'Purchase not found', 1;
        IF EXISTS (SELECT 1 FROM dbo.Clinic_Stock_Movement WHERE reverses_id IN (SELECT movement_id FROM @old))
            THROW 50003, 'This purchase was already edited', 1;

        INSERT INTO dbo.Clinic_Stock_Movement
            (clinic_id, medicine_id, qty, reason, batch_no, expiry_date, vendor, reverses_id, note, created_by_id, created_by_role)
        SELECT @clinic_id, medicine_id, -qty, 'adjust', batch_no, expiry_date, vendor, movement_id,
               N'Purchase edited: old entry cancelled', @created_by_id, @created_by_role
        FROM @old;
        ${BILL_LINES_SQL}

        -- the vendor-ledger bill follows the edited bill
        UPDATE dbo.vendor_entries SET bill_group = @grp, movement_id = NULL
        WHERE clinic_id = @clinic_id
          AND (movement_id IN (SELECT movement_id FROM @old) OR (@oldgrp IS NOT NULL AND bill_group = @oldgrp));
        IF @bill IS NULL
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.vendor_entries WHERE clinic_id = @clinic_id AND bill_group = @grp AND kind = 'payment')
                THROW 50004, 'Payments exist', 1;
            DELETE FROM dbo.vendor_entries WHERE clinic_id = @clinic_id AND bill_group = @grp;
        END
        ELSE
        BEGIN
            DECLARE @p0 DECIMAL(12,2) = ISNULL((SELECT SUM(amount) FROM dbo.vendor_entries
                WHERE clinic_id = @clinic_id AND bill_group = @grp AND kind = 'payment'), 0);
            IF EXISTS (SELECT 1 FROM dbo.vendor_entries WHERE clinic_id = @clinic_id AND bill_group = @grp AND kind = 'bill')
                UPDATE dbo.vendor_entries SET vendor = @vendor,
                       entry_date = CASE WHEN kind = 'bill' THEN @d ELSE entry_date END,
                       amount = CASE WHEN kind = 'bill' THEN @bill ELSE amount END,
                       ref_no = CASE WHEN kind = 'bill' THEN @invoice_no ELSE ref_no END
                WHERE clinic_id = @clinic_id AND bill_group = @grp;
            ELSE
                INSERT INTO dbo.vendor_entries (doctor_id, clinic_id, vendor, entry_date, kind, amount, ref_no, note, bill_group)
                VALUES (@doctor_id, @clinic_id, @vendor, @d, 'bill', @bill, @invoice_no, N'Stock purchase', @grp);
            IF @paid < @p0
            BEGIN
                DELETE FROM dbo.vendor_entries WHERE clinic_id = @clinic_id AND bill_group = @grp AND kind = 'payment';
                SET @p0 = 0;
            END
            IF @paid > @p0
                INSERT INTO dbo.vendor_entries (doctor_id, clinic_id, vendor, entry_date, kind, amount, ref_no, note, bill_group, payment_mode)
                VALUES (@doctor_id, @clinic_id, @vendor, CONVERT(date, GETDATE()), 'payment', @paid - @p0, NULL,
                        N'Paid against stock purchase' + ISNULL(N' (' + @mode + N')', N''), @grp, @mode);
        END
        COMMIT;
        SELECT CAST(0 AS BIT) AS duplicate;`);
    return res.json({ success: true, duplicate: !!r.recordset?.[0]?.duplicate, total: b.total });
  } catch (err) {
    if (err.number === 50001) return res.status(404).json({ success: false, message: 'A medicine was not found' });
    if (err.number === 50002) return res.status(404).json({ success: false, message: 'Purchase not found' });
    if (err.number === 50003) return res.status(409).json({ success: false, message: 'This purchase was already edited. Reopen it.' });
    if (err.number === 50004) return res.status(409).json({ success: false, message: 'This bill has payments. Keep the vendor and prices, or remove the payments first.' });
    return fail(res, 'purchase edit', err);
  }
});

module.exports = router;
