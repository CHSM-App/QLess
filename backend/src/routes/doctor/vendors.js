// Vendor / supplier ledger (doctor only).
// GET  /doctor/vendors?clinic_id=      — every bill and payment, oldest first.
// POST /doctor/vendors {clinic_id, vendor, kind: bill|payment, amount, entry_date, ref_no?, note?}
const express = require('express');
const sql = require('mssql');
const db = require('../../db');
const log = require('../../middleware/logger');
const ownStaff = require('../../middleware/ownStaff');

const router = express.Router();
ownStaff(router);

const DAY = /^\d{4}-\d{2}-\d{2}$/;

async function doctorOr401(req, res) {
  const id = await ownStaff.staffDoctorId(req);
  if (!id) res.status(401).json({ success: false, message: 'Session is out of date. Please sign in again.' });
  return id;
}

router.get('/', async (req, res) => {
  const { clinic_id } = req.query;
  if (!clinic_id) return res.status(400).json({ success: false, message: 'clinic_id is required' });
  try {
    const doctorId = await doctorOr401(req, res);
    if (!doctorId) return;
    const r = await db.request()
      .input('doctor_id', sql.Int, doctorId)
      .input('clinic_id', sql.NVarChar(50), String(clinic_id))
      // items: what was bought with this entry (JSON: name, qty, batch, expiry, rate), from the stock lines it came with
      .query(`SELECT TOP 5000 v.entry_id, v.vendor, CONVERT(char(10), v.entry_date, 23) AS date, v.kind, v.amount, v.ref_no, v.note, v.payment_mode,
                     (SELECT mm.medicine_name AS name, m.qty, m.batch_no AS batch, CONVERT(char(10), m.expiry_date, 23) AS expiry, m.unit_cost AS rate
                      FROM dbo.Clinic_Stock_Movement m JOIN dbo.Medicine_Master mm ON mm.medicine_id = m.medicine_id
                      WHERE m.reason = 'purchase' AND m.reverses_id IS NULL
                        AND (m.movement_id = v.movement_id OR (v.bill_group IS NOT NULL AND m.bill_group = v.bill_group))
                      FOR JSON PATH) AS items
              FROM dbo.vendor_entries v WHERE v.doctor_id = @doctor_id AND v.clinic_id = @clinic_id
              ORDER BY v.entry_date, v.entry_id`);
    return res.json({ success: true, entries: r.recordset });
  } catch (err) {
    log.error('vendors load failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load vendors' });
  }
});

router.post('/', async (req, res) => {
  const { clinic_id, kind, entry_date, ref_no, note } = req.body || {};
  const vendor = String(req.body?.vendor || '').trim();
  const amount = Number(req.body?.amount);
  const mode = req.body?.payment_mode ? String(req.body.payment_mode).toLowerCase() : null;
  if (!clinic_id || !vendor || vendor.length > 100 || !['bill', 'payment'].includes(kind)
      || !(amount > 0) || amount >= 1e8 || !DAY.test(String(entry_date))
      || (mode && !['cash', 'upi', 'card', 'bank'].includes(mode))) {
    return res.status(400).json({ success: false, message: 'clinic_id, vendor, kind (bill/payment), amount > 0 and entry_date are required' });
  }
  try {
    const doctorId = await doctorOr401(req, res);
    if (!doctorId) return;
    await db.request()
      .input('doctor_id', sql.Int, doctorId)
      .input('clinic_id', sql.NVarChar(50), String(clinic_id))
      .input('vendor', sql.NVarChar(100), vendor)
      .input('entry_date', sql.VarChar(10), entry_date)
      .input('kind', sql.NVarChar(7), kind)
      .input('amount', sql.Decimal(10, 2), amount)
      .input('ref_no', sql.NVarChar(50), ref_no ? String(ref_no).slice(0, 50) : null)
      .input('note', sql.NVarChar(200), note ? String(note).slice(0, 200) : null)
      .input('mode', sql.NVarChar(10), kind === 'payment' ? mode : null)
      .query(`INSERT INTO dbo.vendor_entries (doctor_id, clinic_id, vendor, entry_date, kind, amount, ref_no, note, payment_mode)
              VALUES (@doctor_id, @clinic_id, @vendor, TRY_CONVERT(date, @entry_date), @kind, @amount, @ref_no, @note, @mode)`);
    return res.json({ success: true });
  } catch (err) {
    log.error('vendors save failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not save entry' });
  }
});

module.exports = router;
