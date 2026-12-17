const express = require('express');
const router = express.Router();
const jwt = require('jsonwebtoken');
const path = require('path');
const crypto = require('crypto');
require('dotenv').config();

const auth = require('../middleware/auth');
const authorize = require('../middleware/authorize');
const { ROLE } = require('../middleware/roles');
const { authLimiter } = require('../middleware/rateLimit');
const db = require('../db');
const log = require('../middleware/logger');
const doctorsSql = require('../queries/doctors');

// There is no admin table — a single shared staff credential (env vars)
// mints a token carrying ROLE.ADMIN. Good enough for one support team;
// revisit with a real admin table if more than one person needs their own
// login.
function constantTimeEqual(a, b) {
	const bufA = Buffer.from(String(a));
	const bufB = Buffer.from(String(b));
	if (bufA.length !== bufB.length) return false;
	return crypto.timingSafeEqual(bufA, bufB);
}

// Unauthenticated static page — it handles its own login form and only
// calls the protected routes below once it has a token.
// Reachable only at the unguessable /admin/<ADMIN_URL_SLUG>; anything else is a
// plain 404 so the panel's existence isn't advertised.
router.get('/:slug', (req, res) => {
	const slug = process.env.ADMIN_URL_SLUG;
	if (!slug || !constantTimeEqual(req.params.slug, slug)) return res.status(404).send('Not found');
	res.sendFile(path.join(__dirname, '..', 'static', 'admin-panel.html'));
});

router.post('/login', authLimiter, (req, res) => {
	const { username, password } = req.body || {};
	const envUser = process.env.ADMIN_USERNAME;
	const envPass = process.env.ADMIN_PASSWORD;

	if (!envUser || !envPass) {
		log.error('admin login attempted but ADMIN_USERNAME/ADMIN_PASSWORD are not set');
		return res.status(500).json({ error: 'Admin panel is not configured.' });
	}

	if (!username || !password ||
		!constantTimeEqual(username, envUser) ||
		!constantTimeEqual(password, envPass)) {
		return res.status(401).json({ error: 'Invalid credentials' });
	}

	const accessToken = jwt.sign(
		{ role_id: ROLE.ADMIN, uid: 'admin' },
		process.env.JWT_SECRET_KEY,
		{ expiresIn: '4h' }
	);

	return res.json({ accessToken });
});

// Everything below requires a valid admin token.
router.use(auth, authorize(ROLE.ADMIN));

router.get('/doctors/pending', async (req, res) => {
	try {
		const result = await db.request()
			.input('operation', 'ListPendingDoctors')
			.run(doctorsSql);
		res.json(result.recordset);
	} catch (err) {
		log.error('admin ListPendingDoctors error: ' + err.message);
		res.status(500).json({ error: err.message });
	}
});

// WhatsApp messages (OUT) that belong to a doctor: reminders / prescriptions by
// the doctor's clinics, plus OTPs sent to the doctor's own number (those carry
// no clinic). "sent" = Meta accepted it; the month starts at 00:00 IST.
const WA_OF_DOCTOR = `m.direction = 'OUT' AND (
	m.clinic_id IN (SELECT clinic_id FROM dbo.clinics WHERE doctor_id = d.doctor_id)
	OR (m.purpose = 'otp' AND RIGHT(m.wa_number, 10) = RIGHT(d.mobile, 10)))`;
const WA_MONTH_START = `DATEADD(MINUTE, -330, CAST(DATEFROMPARTS(
	YEAR(DATEADD(MINUTE, 330, SYSUTCDATETIME())), MONTH(DATEADD(MINUTE, 330, SYSUTCDATETIME())), 1) AS datetime2))`;

// Every onboarded doctor with their clinic and latest activity (device + time)
// from RefreshTokens: a row is written at login and again at every token refresh
// (~15 min while the app is in use), so its time is the last-active time. Mobiles are matched on the last 10 digits because the
// app may store them with or without a country code.
router.get('/doctors/all', async (req, res) => {
	try {
		const result = await db.request()
			.input('doctor_role', ROLE.DOCTOR)
			.query(`
				SELECT d.doctor_id, d.name, d.mobile, d.email, d.specialization,
				       d.created_at, d.active_status, d.is_verified,
				       d.last_heartbeat, d.is_online,
				       CAST(d.ai_tokens AS float) AS ai_tokens, d.ai_enabled,
				       (SELECT CAST(ISNULL(SUM(billed_tokens), 0) AS float) FROM dbo.ai_usage WHERE doctor_id = d.doctor_id) AS ai_used,
				       (SELECT COUNT(*) FROM dbo.clinics WHERE doctor_id = d.doctor_id) AS clinic_count,
				       (SELECT COUNT(*) FROM dbo.wa_messages m WHERE ${WA_OF_DOCTOR}
				          AND m.status IN ('accepted', 'sent', 'delivered', 'read') AND m.created_at >= ${WA_MONTH_START}) AS wa_sent_month,
				       (SELECT COUNT(*) FROM dbo.wa_messages m WHERE ${WA_OF_DOCTOR}
				          AND m.status = 'failed' AND m.created_at >= ${WA_MONTH_START}) AS wa_failed_month,
				       (SELECT COUNT(*) FROM dbo.receptionist WHERE doctor_id = d.doctor_id) AS staff_count,
				       (SELECT COUNT(*) FROM dbo.appointments WHERE doctor_id = d.doctor_id) AS appt_count,
				       (SELECT COUNT(*) FROM dbo.appointments WHERE doctor_id = d.doctor_id
				          AND appointment_date = CAST(GETDATE() AS date)) AS appt_today,
				       c.clinic_name,
				       s.device_info, s.created_at AS last_login_at,
				       (SELECT COUNT(*) FROM dbo.login_logs l
				         WHERE l.role_id = @doctor_role
				           AND RIGHT(l.mobile, 10) = RIGHT(d.mobile, 10)) AS login_count
				FROM dbo.doctor_login d
				OUTER APPLY (SELECT TOP 1 clinic_name FROM dbo.clinics
				              WHERE doctor_id = d.doctor_id ORDER BY created_at) c
				OUTER APPLY (SELECT TOP 1 device_info, created_at FROM dbo.RefreshTokens t
				              WHERE t.role_id = @doctor_role
				                AND RIGHT(t.user_mobile, 10) = RIGHT(d.mobile, 10)
				              ORDER BY t.created_at DESC) s
				ORDER BY d.created_at DESC
			`);
		res.json(result.recordset);
	} catch (err) {
		log.error('admin list all doctors error: ' + err.message);
		res.status(500).json({ error: err.message });
	}
});

// Header counters for the dashboard.
router.get('/dashboard/stats', async (req, res) => {
	try {
		const r = await db.request().query(`
			SELECT
			  (SELECT COUNT(*) FROM dbo.doctor_login) AS doctors,
			  (SELECT COUNT(*) FROM dbo.doctor_login WHERE active_status = 0 AND is_verified = 1) AS pending,
			  (SELECT COUNT(*) FROM dbo.doctor_login WHERE active_status <> 0) AS rejected,
			  (SELECT COUNT(*) FROM dbo.Patients) AS patients,
			  (SELECT COUNT(*) FROM dbo.appointments) AS appointments,
			  (SELECT COUNT(*) FROM dbo.appointments
			    WHERE appointment_date = CAST(GETDATE() AS date)) AS appointments_today
		`);
		res.json(r.recordset[0]);
	} catch (err) {
		log.error('admin stats error: ' + err.message);
		res.status(500).json({ error: err.message });
	}
});

// One doctor for the Manage drawer: profile, clinics, and receptionists with
// the device each last logged in from.
router.get('/doctors/:id/detail', async (req, res) => {
	const doctorId = parseInt(req.params.id, 10);
	if (!doctorId) return res.status(400).json({ error: 'Invalid doctor id' });
	try {
		const doctor = await db.request().input('id', doctorId).query(`
			SELECT doctor_id, name, mobile, email, qualification, license_no, experience, specialization
			FROM dbo.doctor_login WHERE doctor_id = @id`);
		if (!doctor.recordset.length) return res.status(404).json({ error: 'Doctor not found' });
		const clinics = await db.request().input('id', doctorId).query(`
			SELECT clinic_id, clinic_name, clinic_address, clinic_contact, consultation_fee, is_verified, active_status
			FROM dbo.clinics WHERE doctor_id = @id ORDER BY created_at`);
		const staff = await db.request().input('id', doctorId).input('role', ROLE.RECEPTIONIST).query(`
			SELECT r.name, r.mobile_no, r.active_status, s.device_info, s.created_at AS last_login_at
			FROM dbo.receptionist r
			OUTER APPLY (SELECT TOP 1 device_info, created_at FROM dbo.RefreshTokens t
			              WHERE t.role_id = @role AND RIGHT(t.user_mobile, 10) = RIGHT(r.mobile_no, 10)
			              ORDER BY t.created_at DESC) s
			WHERE r.doctor_id = @id ORDER BY r.name`);
		const wa = await db.request().input('id', doctorId).query(`
			SELECT m.purpose,
			       SUM(CASE WHEN m.status IN ('accepted', 'sent', 'delivered', 'read') AND m.created_at >= ${WA_MONTH_START} THEN 1 ELSE 0 END) AS sent_month,
			       SUM(CASE WHEN m.status = 'failed' AND m.created_at >= ${WA_MONTH_START} THEN 1 ELSE 0 END) AS failed_month,
			       SUM(CASE WHEN m.status IN ('accepted', 'sent', 'delivered', 'read') THEN 1 ELSE 0 END) AS sent_total,
			       SUM(CASE WHEN m.status = 'failed' THEN 1 ELSE 0 END) AS failed_total
			FROM dbo.wa_messages m
			JOIN dbo.doctor_login d ON d.doctor_id = @id
			WHERE ${WA_OF_DOCTOR}
			GROUP BY m.purpose ORDER BY m.purpose`);
		res.json({ doctor: doctor.recordset[0], clinics: clinics.recordset, staff: staff.recordset, whatsapp: wa.recordset });
	} catch (err) {
		log.error('admin doctor detail error: ' + err.message);
		res.status(500).json({ error: err.message });
	}
});

// Last 30 logins of one doctor (IP, device string, time) from login_logs.
router.get('/doctors/:id/logins', async (req, res) => {
	const doctorId = parseInt(req.params.id, 10);
	if (!doctorId) return res.status(400).json({ error: 'Invalid doctor id' });
	try {
		const result = await db.request()
			.input('doctor_id', doctorId)
			.input('doctor_role', ROLE.DOCTOR)
			.query(`
				SELECT TOP 30 l.ip_address, l.device_info, l.user_agent, l.created_at
				FROM dbo.login_logs l
				JOIN dbo.doctor_login d ON RIGHT(l.mobile, 10) = RIGHT(d.mobile, 10)
				WHERE d.doctor_id = @doctor_id AND l.role_id = @doctor_role
				ORDER BY l.created_at DESC
			`);
		res.json(result.recordset);
	} catch (err) {
		log.error('admin doctor logins error: ' + err.message);
		res.status(500).json({ error: err.message });
	}
});

router.post('/doctors/:id/verify', async (req, res) => {
	const doctorId = parseInt(req.params.id, 10);
	if (!doctorId) return res.status(400).json({ error: 'Invalid doctor id' });

	try {
		const result = await db.request()
			.input('operation', 'VerifyDoctor')
			.input('doctor_id', doctorId)
			.run(doctorsSql);
		res.json(result.recordset?.[0] || { success: true });
	} catch (err) {
		log.error('admin VerifyDoctor error: ' + err.message);
		res.status(500).json({ error: err.message });
	}
});

// Top up a doctor's AI tokens. { add: n } adds n (negative corrects a mistake);
// { add: null } removes the limit. The first top-up starts from what is already used.
router.post('/doctors/:id/ai-tokens', async (req, res) => {
	const doctorId = parseInt(req.params.id, 10);
	if (!doctorId) return res.status(400).json({ error: 'Invalid doctor id' });
	const add = (req.body || {}).add;
	if (add !== null && !(Number.isInteger(add) && add !== 0 && Math.abs(add) <= 1e9)) {
		return res.status(400).json({ error: 'add must be a whole non-zero number up to 1000000000, or null' });
	}
	try {
		const result = await db.request().input('id', doctorId).input('a', add).query(`
			UPDATE d SET ai_tokens = CASE WHEN @a IS NULL THEN NULL
			         WHEN t.total < 0 THEN 0 ELSE t.total END
			OUTPUT CAST(inserted.ai_tokens AS float) AS ai_tokens
			FROM dbo.doctor_login d
			CROSS APPLY (SELECT ISNULL(d.ai_tokens,
			    (SELECT ISNULL(SUM(billed_tokens), 0) FROM dbo.ai_usage WHERE doctor_id = d.doctor_id)) + @a AS total) t
			WHERE d.doctor_id = @id`);
		if (!result.recordset.length) return res.status(404).json({ error: 'Doctor not found' });
		log.info(`admin ai-tokens: doctor ${doctorId}, add ${add}`);
		res.json({ success: true, tokens: result.recordset[0].ai_tokens });
	} catch (err) {
		log.error('admin ai-tokens error: ' + err.message);
		res.status(500).json({ error: err.message });
	}
});

// Switch a doctor's AI (and their receptionists') on or off. { enabled: true|false }
router.put('/doctors/:id/ai-enabled', async (req, res) => {
	const doctorId = parseInt(req.params.id, 10);
	if (!doctorId) return res.status(400).json({ error: 'Invalid doctor id' });
	const enabled = (req.body || {}).enabled;
	if (typeof enabled !== 'boolean') return res.status(400).json({ error: 'enabled must be true or false' });
	try {
		await db.request().input('id', doctorId).input('e', enabled ? 1 : 0)
			.query('UPDATE dbo.doctor_login SET ai_enabled = @e WHERE doctor_id = @id');
		res.json({ success: true, enabled });
	} catch (err) {
		log.error('admin ai-enabled error: ' + err.message);
		res.status(500).json({ error: err.message });
	}
});

// Undo a reject: the doctor can log in again and shows as Approved.
router.post('/doctors/:id/restore', async (req, res) => {
	const doctorId = parseInt(req.params.id, 10);
	if (!doctorId) return res.status(400).json({ error: 'Invalid doctor id' });
	try {
		await db.request().input('id', doctorId)
			.query('UPDATE dbo.doctor_login SET active_status = 0, is_verified = 0 WHERE doctor_id = @id');
		res.json({ success: true });
	} catch (err) {
		log.error('admin restore doctor error: ' + err.message);
		res.status(500).json({ error: err.message });
	}
});

router.post('/doctors/:id/reject', async (req, res) => {
	const doctorId = parseInt(req.params.id, 10);
	if (!doctorId) return res.status(400).json({ error: 'Invalid doctor id' });

	try {
		// Reuses the existing soft-delete operation — a rejected doctor should
		// disappear from the pending queue and be unable to log in, exactly
		// like a deleted one.
		const result = await db.request()
			.input('operation', 'DeleteDoctor')
			.input('doctor_id', doctorId)
			.run(doctorsSql);
		res.json(result.recordset?.[0] || { success: true });
	} catch (err) {
		log.error('admin reject doctor error: ' + err.message);
		res.status(500).json({ error: err.message });
	}
});

module.exports = router;
