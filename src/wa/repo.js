// SQL for wa_messages / wa_contacts / wa_prescription_links (migration 017).
// wa_* timestamps are UTC (SYSUTCDATETIME); appointments are IST (GETDATE()).
const sql = require('mssql');
const db = require('../db');

const DUPLICATE_KEY = new Set([2601, 2627]);
const isDuplicate = (err) => DUPLICATE_KEY.has(err?.number ?? err?.originalError?.info?.number);

// Mobile of an appointment's / prescription's patient (alias `x` with
// patient_id + user_type): a family member's own number, else the head's.
const RECIPIENT_JOINS = `
  LEFT JOIN dbo.Patients pt ON ISNULL(x.user_type, 1) = 1 AND pt.patient_id = x.patient_id
  LEFT JOIN dbo.family_members fm ON x.user_type = 2 AND fm.member_id = x.patient_id
  LEFT JOIN dbo.Patients head ON head.patient_id = fm.family_id`;
const RECIPIENT_MOBILE = `CASE WHEN ISNULL(x.user_type, 1) = 1 THEN pt.mobile_no
                               ELSE COALESCE(NULLIF(fm.mobile_no, ''), head.mobile_no) END`;
const RECIPIENT_NAME = `CASE WHEN ISNULL(x.user_type, 1) = 1 THEN pt.name ELSE fm.name END`;

/** Returns the new row id, or null when the insert hit a unique index (already sent). */
async function insertQueued(m) {
  try {
    const r = await db.request()
      .input('wa_number', sql.VarChar(20), m.waNumber)
      .input('clinic_id', sql.NVarChar(50), m.clinicId ?? null)
      .input('appointment_id', sql.Int, m.appointmentId ?? null)
      .input('prescription_id', sql.Int, m.prescriptionId ?? null)
      .input('purpose', sql.VarChar(30), m.purpose)
      .input('template_name', sql.VarChar(200), m.templateName)
      .input('body', sql.NVarChar(sql.MAX), m.body ?? null)
      .query(`INSERT INTO dbo.wa_messages
                (direction, wa_number, clinic_id, appointment_id, prescription_id, purpose, msg_type, template_name, body, status)
              OUTPUT INSERTED.id
              VALUES ('OUT', @wa_number, @clinic_id, @appointment_id, @prescription_id, @purpose, 'template', @template_name, @body, 'queued')`);
    return r.recordset[0]?.id ?? null;
  } catch (err) {
    if (isDuplicate(err)) return null;
    throw err;
  }
}

function markAccepted(id, wamid) {
  return db.request()
    .input('id', sql.BigInt, id)
    .input('wamid', sql.VarChar(200), wamid)
    .query(`UPDATE dbo.wa_messages SET wamid = @wamid, status = 'accepted', updated_at = SYSUTCDATETIME()
            WHERE id = @id AND status = 'queued'`);
}

function markFailed(id, code, text) {
  return db.request()
    .input('id', sql.BigInt, id)
    .input('error_code', sql.Int, Number.isInteger(code) ? code : null)
    .input('error_text', sql.NVarChar(500), String(text ?? '').slice(0, 500))
    .query(`UPDATE dbo.wa_messages SET status = 'failed', error_code = @error_code, error_text = @error_text,
                   failed_at = SYSUTCDATETIME(), updated_at = SYSUTCDATETIME()
            WHERE id = @id`);
}

// Status only moves forward (accepted < sent < delivered < read); 'failed'
// always applies. Each *_at is recorded when its status arrives, in any order.
const RANK = (col) => `CASE ${col} WHEN 'accepted' THEN 1 WHEN 'sent' THEN 2 WHEN 'delivered' THEN 3 WHEN 'read' THEN 4 ELSE 0 END`;
function applyStatus(s) {
  return db.request()
    .input('wamid', sql.VarChar(200), s.wamid)
    .input('status', sql.VarChar(20), s.status)
    .input('at', sql.DateTime2, s.at)
    .input('error_code', sql.Int, Number.isInteger(s.errorCode) ? s.errorCode : null)
    .input('error_text', sql.NVarChar(500), s.errorText ? String(s.errorText).slice(0, 500) : null)
    .input('billable', sql.Bit, typeof s.billable === 'boolean' ? s.billable : null)
    .input('pricing_category', sql.VarChar(30), s.pricingCategory ?? null)
    .query(`UPDATE dbo.wa_messages SET
              status = CASE WHEN @status = 'failed' OR ${RANK('@status')} > ${RANK('status')} THEN @status ELSE status END,
              sent_at      = CASE WHEN @status = 'sent'      THEN COALESCE(sent_at, @at)      ELSE sent_at END,
              delivered_at = CASE WHEN @status = 'delivered' THEN COALESCE(delivered_at, @at) ELSE delivered_at END,
              read_at      = CASE WHEN @status = 'read'      THEN COALESCE(read_at, @at)      ELSE read_at END,
              failed_at    = CASE WHEN @status = 'failed'    THEN @at ELSE failed_at END,
              error_code   = CASE WHEN @status = 'failed'    THEN @error_code ELSE error_code END,
              error_text   = CASE WHEN @status = 'failed'    THEN @error_text ELSE error_text END,
              billable         = COALESCE(@billable, billable),
              pricing_category = COALESCE(@pricing_category, pricing_category),
              updated_at = SYSUTCDATETIME()
            WHERE wamid = @wamid`);
}

/** false when this wamid was already stored (Meta redelivered the webhook). */
async function insertInbound(m) {
  try {
    await db.request()
      .input('wamid', sql.VarChar(200), m.wamid)
      .input('wa_number', sql.VarChar(20), m.waNumber)
      .input('msg_type', sql.VarChar(30), m.type)
      .input('body', sql.NVarChar(sql.MAX), m.body)
      .query(`INSERT INTO dbo.wa_messages (wamid, direction, wa_number, purpose, msg_type, body, status)
              VALUES (@wamid, 'IN', @wa_number, 'inbound', @msg_type, @body, 'received')`);
    return true;
  } catch (err) {
    if (isDuplicate(err)) return false;
    throw err;
  }
}

// STOP / UNSUBSCRIBE tags the contact with opt_in_source = 'stop'; sends skip it.
function touchInbound(number, profileName, optOut) {
  return db.request()
    .input('wa_number', sql.VarChar(20), number)
    .input('profile_name', sql.NVarChar(200), profileName ?? null)
    .input('opt_out', sql.Bit, optOut)
    .query(`MERGE dbo.wa_contacts WITH (HOLDLOCK) AS t
            USING (SELECT @wa_number AS wa_number) AS s ON t.wa_number = s.wa_number
            WHEN MATCHED THEN UPDATE SET
              profile_name = COALESCE(@profile_name, t.profile_name),
              last_inbound_at = SYSUTCDATETIME(),
              whatsapp_opt_in = CASE WHEN @opt_out = 1 THEN 0 ELSE t.whatsapp_opt_in END,
              opt_in_source = CASE WHEN @opt_out = 1 THEN 'stop' ELSE t.opt_in_source END
            WHEN NOT MATCHED THEN INSERT (wa_number, profile_name, last_inbound_at, opt_in_source)
              VALUES (@wa_number, @profile_name, SYSUTCDATETIME(), CASE WHEN @opt_out = 1 THEN 'stop' END);`);
}

async function isOptedOut(number) {
  const r = await db.request()
    .input('wa_number', sql.VarChar(20), number)
    .query("SELECT 1 AS x FROM dbo.wa_contacts WHERE wa_number = @wa_number AND opt_in_source = 'stop'");
  return r.recordset.length > 0;
}

function createLink(code, prescriptionId, number) {
  return db.request()
    .input('code', sql.VarChar(64), code)
    .input('prescription_id', sql.Int, prescriptionId)
    .input('wa_number', sql.VarChar(20), number)
    .query(`INSERT INTO dbo.wa_prescription_links (code, prescription_id, wa_number, expires_at)
            VALUES (@code, @prescription_id, @wa_number, DATEADD(DAY, 7, SYSUTCDATETIME()))`);
}

/** Counts the open and returns the prescription id, or null if unknown/expired. */
async function openLink(code) {
  const r = await db.request()
    .input('code', sql.VarChar(64), code)
    .query(`UPDATE dbo.wa_prescription_links
            SET opened_count = opened_count + 1, last_opened_at = SYSUTCDATETIME()
            OUTPUT INSERTED.prescription_id
            WHERE code = @code AND expires_at > SYSUTCDATETIME()`);
  return r.recordset[0]?.prescription_id ?? null;
}

async function prescriptionRows(prescriptionId) {
  const r = await db.request()
    .input('prescription_id', sql.Int, prescriptionId)
    .query('SELECT * FROM dbo.prescription_vw WHERE prescription_id = @prescription_id ORDER BY presc_med_id');
  return r.recordset;
}

// Tomorrow's booked appointments (IST, DB clock) with no reminder row yet.
// Dates/times are formatted here: the stored values already are IST
// wall-clock, so no JS timezone conversion can shift them.
async function dueReminders() {
  const r = await db.request()
    .query(`SELECT x.appointment_id, x.clinic_id, c.clinic_name,
                   ${RECIPIENT_NAME} AS patient_name, ${RECIPIENT_MOBILE} AS mobile,
                   FORMAT(x.appointment_date, 'd MMM yyyy', 'en-US') AS date_text,
                   FORMAT(s.starts_at, 'hh:mm tt', 'en-US') AS time_text
            FROM dbo.appointments x
            LEFT JOIN dbo.doctor_time_slots ts ON ts.slot_id = x.slot_id
            LEFT JOIN dbo.clinics c ON c.clinic_id = x.clinic_id
            ${RECIPIENT_JOINS}
            CROSS APPLY (SELECT CAST(x.appointment_date AS DATETIME)
                                + CAST(COALESCE(x.start_time, ts.start_time) AS DATETIME) AS starts_at) s
            WHERE x.status = 'booked'
              AND x.appointment_date = CAST(DATEADD(DAY, 1, GETDATE()) AS DATE)
              AND NOT EXISTS (SELECT 1 FROM dbo.wa_messages m
                              WHERE m.appointment_id = x.appointment_id AND m.purpose = 'reminder')`);
  return r.recordset;
}

// ponytail: from/to are compared against UTC created_at as whole UTC days;
// shift by +05:30 if reports must follow IST midnights.
async function stats(from, to) {
  const r = await db.request()
    .input('from', sql.Date, from)
    .input('to', sql.Date, to)
    .query(`DECLARE @end DATETIME2 = DATEADD(DAY, 1, CAST(@to AS DATETIME2));
            SELECT purpose,
                   COUNT(*) AS total,
                   SUM(CASE WHEN sent_at IS NOT NULL OR status IN ('delivered', 'read') THEN 1 ELSE 0 END) AS sent,
                   SUM(CASE WHEN delivered_at IS NOT NULL OR status = 'read' THEN 1 ELSE 0 END) AS delivered,
                   SUM(CASE WHEN read_at IS NOT NULL THEN 1 ELSE 0 END) AS [read],
                   SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END) AS failed
            FROM dbo.wa_messages WHERE created_at >= @from AND created_at < @end
            GROUP BY purpose;
            SELECT TOP 10 error_code, MAX(error_text) AS error_text, COUNT(*) AS count
            FROM dbo.wa_messages WHERE status = 'failed' AND created_at >= @from AND created_at < @end
            GROUP BY error_code ORDER BY COUNT(*) DESC;
            SELECT COUNT(*) AS created,
                   ISNULL(SUM(CASE WHEN opened_count > 0 THEN 1 ELSE 0 END), 0) AS opened,
                   ISNULL(SUM(opened_count), 0) AS opens
            FROM dbo.wa_prescription_links WHERE created_at >= @from AND created_at < @end;`);
  const [purposes = [], errors = [], links = []] = r.recordsets;
  return { purposes, errors, links: links[0] || { created: 0, opened: 0, opens: 0 } };
}

async function messages({ appointmentId = null, from = null, to = null }) {
  const r = await db.request()
    .input('appointment_id', sql.Int, appointmentId)
    .input('from', sql.Date, from)
    .input('to', sql.Date, to)
    .query(`SELECT TOP 500 id, wamid, direction, wa_number, clinic_id, appointment_id, prescription_id, purpose,
                   msg_type, template_name, body, status, error_code, error_text, billable, pricing_category,
                   created_at, updated_at, sent_at, delivered_at, read_at, failed_at
            FROM dbo.wa_messages
            WHERE (@appointment_id IS NULL OR appointment_id = @appointment_id)
              AND (@from IS NULL OR created_at >= @from)
              AND (@to IS NULL OR created_at < DATEADD(DAY, 1, CAST(@to AS DATETIME2)))
            ORDER BY id DESC`);
  return r.recordset;
}

module.exports = {
  insertQueued, markAccepted, markFailed, applyStatus, insertInbound, touchInbound,
  isOptedOut, createLink, openLink, prescriptionRows,
  dueReminders, stats, messages,
};
