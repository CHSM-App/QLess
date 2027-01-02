// /doctor/insert — Stock pushes to a doctor, each sent ONCE (migration 042 remembers it):
//  1. expiry: a batch with an expiry date and stock left alerts as it reaches each
//     tier — 90, 60, 30, 15, 7 days, the expiry day, and once more when it has expired;
//  2. low stock: a medicine at or below its reorder level alerts once, and again only
//     after its stock has gone back above the level.
// The job runs every morning but only sends what has not been sent yet. Same FEFO view
// as GET /doctor/stock/:clinic_id/batches. The full list is the "Expiring soon" screen.
// shortcut: no inbox row (the inbox is patient-only) and doctors only, not receptionists.

const db = require('../../../db');
const sql = require('mssql');
const admin = require('../../../fcm');
const cron = require('node-cron');
const log = require('../../../middleware/logger');

// Batches within 90 days (or expired) not yet alerted at their current tier.
const EXPIRY_SQL = `
  WITH u AS (
    SELECT clinic_id, medicine_id, -SUM(qty) AS used FROM dbo.Clinic_Stock_Movement
    WHERE qty < 0 AND reverses_id IS NULL GROUP BY clinic_id, medicine_id),
  n AS (
    SELECT m.clinic_id, m.medicine_id, m.movement_id, m.expiry_date,
           m.qty - ISNULL((SELECT -SUM(r.qty) FROM dbo.Clinic_Stock_Movement r WHERE r.reverses_id = m.movement_id), 0) AS received
    FROM dbo.Clinic_Stock_Movement m WHERE m.qty > 0 AND m.expiry_date IS NOT NULL),
  b AS (  -- undated batches are used last, so leaving them out does not change the dated ones
    SELECT *, SUM(received) OVER (PARTITION BY clinic_id, medicine_id ORDER BY expiry_date, movement_id
                                  ROWS UNBOUNDED PRECEDING) - received AS taken_before
    FROM n WHERE received > 0)
  SELECT dl.doctor_id, dl.token, b.clinic_id, b.medicine_id, b.movement_id AS ref_id, mm.medicine_name, t.tier
  FROM b
  LEFT JOIN u ON u.clinic_id = b.clinic_id AND u.medicine_id = b.medicine_id
  JOIN dbo.Medicine_Master mm ON mm.medicine_id = b.medicine_id
  JOIN dbo.doctor_login dl ON dl.clinic_id = b.clinic_id
  CROSS APPLY (SELECT DATEDIFF(DAY, CAST(GETDATE() AS DATE), b.expiry_date) AS d) x
  CROSS APPLY (SELECT CASE WHEN x.d < 0 THEN -1 WHEN x.d = 0 THEN 0 WHEN x.d <= 7 THEN 7 WHEN x.d <= 15 THEN 15
                           WHEN x.d <= 30 THEN 30 WHEN x.d <= 60 THEN 60 ELSE 90 END AS tier) t
  WHERE x.d <= 90
    AND ISNULL(u.used, 0) - b.taken_before < b.received
    AND dl.token IS NOT NULL AND ISNULL(dl.active_status, 0) = 0
    AND NOT EXISTS (SELECT 1 FROM dbo.Clinic_Stock_Alert a
                    WHERE a.clinic_id = b.clinic_id AND a.medicine_id = b.medicine_id
                      AND a.kind = 'expiry' AND a.ref_id = b.movement_id AND a.tier = t.tier)
  ORDER BY x.d`;

// A medicine that is back above its reorder level can alert again next time it dips.
const LOW_RESET_SQL = `
  DELETE a FROM dbo.Clinic_Stock_Alert a
  WHERE a.kind = 'low' AND NOT EXISTS (
    SELECT 1 FROM dbo.Clinic_Medicine cm
    WHERE cm.clinic_id = a.clinic_id AND cm.medicine_id = a.medicine_id AND cm.reorder_level IS NOT NULL
      AND ISNULL((SELECT SUM(m.qty) FROM dbo.Clinic_Stock_Movement m
                  WHERE m.clinic_id = cm.clinic_id AND m.medicine_id = cm.medicine_id), 0) <= cm.reorder_level)`;

const LOW_SQL = `
  SELECT dl.doctor_id, dl.token, cm.clinic_id, cm.medicine_id, 0 AS ref_id, mm.medicine_name, 0 AS tier
  FROM dbo.Clinic_Medicine cm
  JOIN dbo.Medicine_Master mm ON mm.medicine_id = cm.medicine_id
  JOIN dbo.doctor_login dl ON dl.clinic_id = cm.clinic_id
  WHERE cm.reorder_level IS NOT NULL
    AND ISNULL((SELECT SUM(m.qty) FROM dbo.Clinic_Stock_Movement m
                WHERE m.clinic_id = cm.clinic_id AND m.medicine_id = cm.medicine_id), 0) <= cm.reorder_level
    AND dl.token IS NOT NULL AND ISNULL(dl.active_status, 0) = 0
    AND NOT EXISTS (SELECT 1 FROM dbo.Clinic_Stock_Alert a
                    WHERE a.clinic_id = cm.clinic_id AND a.medicine_id = cm.medicine_id AND a.kind = 'low')
  ORDER BY mm.medicine_name`;

const names = (rows) => [...new Set(rows.map((r) => r.medicine_name))];
const shownNames = (list) => list.slice(0, 3).join(', ') + (list.length > 3 ? ` and ${list.length - 3} more` : '');

// rows: one doctor's newly-reached tiers. tier -1 = expired, 0 = expires today.
function expiryText(rows) {
  const parts = [];
  const expired = names(rows.filter((r) => r.tier < 0));
  if (expired.length) parts.push(`${expired.length} expired`);
  const today = names(rows.filter((r) => r.tier === 0));
  if (today.length) parts.push(`${today.length} expiring today`);
  for (const tier of [7, 15, 30, 60, 90]) {
    const at = names(rows.filter((r) => r.tier === tier));
    if (at.length) parts.push(`${at.length} expiring within ${tier} days`);
  }
  return { title: 'Medicine expiry', body: `${parts.join(' · ')}: ${shownNames(names(rows))}` };
}

function lowText(rows) {
  const list = names(rows);
  return { title: 'Low stock', body: `${list.length} medicine${list.length === 1 ? '' : 's'} running low: ${shownNames(list)}` };
}

const markSql = (marks) => db.request()
  .input('marks', sql.NVarChar(sql.MAX), JSON.stringify(marks))
  .query(`INSERT INTO dbo.Clinic_Stock_Alert (clinic_id, medicine_id, kind, ref_id, tier)
          SELECT j.clinic_id, j.medicine_id, j.kind, j.ref_id, j.tier
          FROM OPENJSON(@marks) WITH (clinic_id NVARCHAR(50), medicine_id INT, kind VARCHAR(10), ref_id INT, tier INT) j`);
const unmarkSql = (marks) => db.request()
  .input('marks', sql.NVarChar(sql.MAX), JSON.stringify(marks))
  .query(`DELETE a FROM dbo.Clinic_Stock_Alert a
          JOIN OPENJSON(@marks) WITH (clinic_id NVARCHAR(50), medicine_id INT, kind VARCHAR(10), ref_id INT, tier INT) j
            ON a.clinic_id = j.clinic_id AND a.medicine_id = j.medicine_id AND a.kind = j.kind AND a.ref_id = j.ref_id AND a.tier = j.tier`);

// One push per doctor. The alerts are marked as sent BEFORE sending, so a second server
// running the same job cannot send them again (the unique index refuses it); a failed
// send takes the marks back so the next morning tries again.
async function pushPerDoctor(query, text, kind) {
  const r = await db.request().query(query);
  const byDoctor = new Map();
  for (const row of r.recordset || []) {
    if (!byDoctor.has(row.doctor_id)) byDoctor.set(row.doctor_id, { token: row.token, rows: [] });
    byDoctor.get(row.doctor_id).rows.push(row);
  }
  let sent = 0;
  for (const { token, rows } of byDoctor.values()) {
    const marks = rows.map((x) => ({ clinic_id: x.clinic_id, medicine_id: x.medicine_id, kind, ref_id: x.ref_id, tier: x.tier }));
    try {
      await markSql(marks);
    } catch (err) {
      if ([2601, 2627].includes(err.number)) continue; // another server already sent these
      throw err;
    }
    try {
      await admin.messaging().send({ token, notification: text(rows), data: { type: `stock_${kind}` } });
      sent++;
    } catch (err) {
      log.error(`[stock ${kind}] FCM Error: ` + err.message);
      await unmarkSql(marks).catch((e) => log.error(`[stock ${kind}] could not undo marks: ` + e.message));
    }
  }
  log.info(`[cron 09:00] Stock ${kind} pushes: ${sent} sent / ${byDoctor.size} doctors`);
  return sent;
}

const sendStockExpiry = () => pushPerDoctor(EXPIRY_SQL, expiryText, 'expiry');
const sendLowStock = async () => {
  await db.request().query(LOW_RESET_SQL);
  return pushPerDoctor(LOW_SQL, lowText, 'low');
};

cron.schedule('0 9 * * *', () => {
  for (const job of [sendStockExpiry, sendLowStock]) {
    job().catch((err) => log.error('[cron 09:00] Stock push failed: ' + err.message));
  }
}, { timezone: 'Asia/Kolkata' });

module.exports = { sendStockExpiry, sendLowStock, expiryText, lowText };
