// POST /consent/draft { specialization, lang: 'mr'|'en' } -> { points: [...] }
// AI-drafted consent wording; the app lets the doctor edit it before saving. Cost: one small Haiku call.
const express = require('express');
const crypto = require('crypto');
const path = require('path');
const fs = require('fs-extra');
const db = require('../db');
const ai = require('../ai');
const credits = require('../aiCredits');
const log = require('../middleware/logger');
const ownStaff = require('../middleware/ownStaff');
const { reportUpload, uploadHandler, verifyReportFiles, cleanupFiles } = require('../middleware/upload');

const router = express.Router();
// 1 credit per AI request, charged to the doctor (a receptionist spends their doctor's).
async function creditGate(req, res) {
  req._aiDoctor = await ownStaff.staffDoctorId(req);
  const no = await credits.denial(req._aiDoctor);
  if (!no) return true;
  res.status(no.status).json({ code: no.code, error: no.error });
  return false;
}

const SPEC = /^[\p{L}\p{N} .,&()'-]{2,60}$/u;

router.post('/draft', async (req, res) => {
  const { specialization, lang, instructions } = req.body || {};
  const extra = typeof instructions === 'string' ? instructions.trim().slice(0, 500) : '';
  // Optional clinical details of this patient (label -> text), capped; used only to tailor the wording.
  const c = req.body && req.body.case;
  const caseInfo = c && typeof c === 'object' && !Array.isArray(c)
    ? Object.entries(c).slice(0, 8).filter(([k, v]) => typeof v === 'string' && v.trim())
      .map(([k, v]) => `${String(k).slice(0, 30)}: ${v.trim().slice(0, 200)}`).join('; ') : '';
  if (typeof specialization !== 'string' || !SPEC.test(specialization)) return res.status(400).json({ error: 'specialization required' });
  if (!ai.enabled()) return res.status(503).json({ error: 'AI is not available right now.' });
  const l = lang === 'en' ? 'en' : 'mr';
  // The plain specialty draft is the same for every doctor of that specialty: made once, then served free.
  const key = !extra && !caseInfo
    ? crypto.createHash('sha256').update(`${specialization.trim().toLowerCase()}|${l}`).digest('hex') : null;
  try {
    req._aiDoctor = await ownStaff.staffDoctorId(req);
    const no = await credits.denial(req._aiDoctor);
    // Finished tokens still allow a saved draft; AI switched off allows nothing.
    if (key && !(no && no.code !== 'AI_CREDITS_FINISHED')) {
      const hit = (await db.request().input('k', key)
        .query('SELECT title, title_en, points FROM dbo.ai_consent_draft WHERE cache_key = @k')
        .catch((e) => { log.error('ai_consent_draft read failed: ' + e.message); return { recordset: [] }; })).recordset[0];
      if (hit) return res.json({ points: JSON.parse(hit.points), title: hit.title, title_en: hit.title_en });
    }
    if (no) return res.status(no.status).json({ code: no.code, error: no.error });
    const out = await ai.draftConsent(specialization, l, extra, caseInfo);
    await credits.spend(req._aiDoctor, 'consent_draft', out.usage);
    if (key) {
      await db.request().input('k', key).input('t', out.title).input('te', out.titleEn).input('p', JSON.stringify(out.points))
        .query(`MERGE dbo.ai_consent_draft WITH (HOLDLOCK) AS t
                USING (SELECT @k AS k) AS s ON t.cache_key = s.k
                WHEN MATCHED THEN UPDATE SET title = @t, title_en = @te, points = @p, updated_at = GETDATE()
                WHEN NOT MATCHED THEN INSERT (cache_key, title, title_en, points) VALUES (@k, @t, @te, @p);`)
        .catch((e) => log.error('ai_consent_draft write failed: ' + e.message));
    }
    res.json({ points: out.points, title: out.title, title_en: out.titleEn });
  } catch (e) {
    res.status(e.status || 500).json({ error: e.message });
  }
});


// POST /consent/from-photo — multipart `files` (1–6 photos or one PDF of the clinic's own consent form)
// -> { blocks: [...] } (the whole form, redrawn by the app). Temp uploads are always deleted. Cap: 10 reads per user per day.
// shortcut: the cap is in memory, so a restart resets it; move to a table if it gets abused.
const photoCount = new Map();
router.post('/from-photo', async (req, res, next) => {
  if (!ai.enabled()) return res.status(503).json({ error: 'AI is not available right now.' });
  try { if (!(await creditGate(req, res))) return; } catch (e) { return res.status(500).json({ error: 'Could not check AI credits.' }); }
  const key = `${req.user.uid}:${new Date().toDateString()}`;
  if ((photoCount.get(key) || 0) >= 10) return res.status(429).json({ error: 'Daily limit reached. Try again tomorrow.' });
  photoCount.set(key, (photoCount.get(key) || 0) + 1);
  res.on('finish', () => cleanupFiles(req).catch(() => { }));
  next();
}, uploadHandler(reportUpload.array('files')), async (req, res) => {
  try {
    if (!(await verifyReportFiles(req, res))) return;
    const { blocks, usage } = await ai.formFromPhoto(req.files);
    await credits.spend(req._aiDoctor, 'form_photo', usage);
    res.json({ blocks });
  } catch (e) {
    res.status(e.status || 500).json({ error: e.status ? e.message : 'Could not read the photo.' });
  }
});

// POST /consent/translate { blocks, lang: 'en'|'mr' } -> { blocks } the same form in the other language.
router.post('/translate', async (req, res) => {
  const { blocks, lang } = req.body || {};
  if (!Array.isArray(blocks) || blocks.length < 1 || blocks.length > 120 || JSON.stringify(blocks).length > 60000) {
    return res.status(400).json({ error: 'blocks required' });
  }
  if (!ai.enabled()) return res.status(503).json({ error: 'AI is not available right now.' });
  try {
    if (!(await creditGate(req, res))) return;
    const out = await ai.translateForm(blocks, lang === 'en' ? 'en' : 'mr');
    await credits.spend(req._aiDoctor, 'form_translate', out.usage);
    res.json({ blocks: out.blocks });
  } catch (e) {
    res.status(e.status || 500).json({ error: e.status ? e.message : 'Could not translate the form.' });
  }
});
// The consent kept with a visit: form.pdf as printed, and signed-* = the photo of the signed paper.
// Under uploads/reports because that folder is never served by /uploads; file names are random.
// shortcut: files only, no DB table; add one when consent status must be queried or audited.
const RECORDS = path.join(require('../uploads'), 'reports', 'consent');
const visitDir = (req) => {
  const id = Number(req.params.appointment_id);
  return Number.isInteger(id) && id > 0 ? path.join(RECORDS, String(id)) : null; // 0 would skip the ownership check
};
const find = async (dir, kind) => ((await fs.pathExists(dir)) ? (await fs.readdir(dir)).find((n) => n.startsWith(kind + '-')) : undefined);

router.get('/record/:appointment_id', ownStaff.check, async (req, res, next) => {
  try {
    const dir = visitDir(req);
    if (!dir) return res.status(400).json({ error: 'appointment_id required' });
    res.json({ form: !!(await find(dir, 'form')), signed: !!(await find(dir, 'signed')) });
  } catch (e) { next(e); }
});

router.get('/record/:appointment_id/:kind', ownStaff.check, async (req, res, next) => {
  try {
    const dir = visitDir(req);
    const name = dir && ['form', 'signed'].includes(req.params.kind) && (await find(dir, req.params.kind));
    if (!name) return res.status(404).json({ error: 'Not found.' });
    res.sendFile(path.join(dir, name));
  } catch (e) { next(e); }
});

// Only the signed copy can be removed (a wrong or unclear upload).
router.delete('/record/:appointment_id/signed', ownStaff.check, async (req, res, next) => {
  try {
    const dir = visitDir(req);
    const name = dir && (await find(dir, 'signed'));
    if (!name) return res.status(404).json({ error: 'Not found.' });
    await fs.remove(path.join(dir, name));
    res.json({ success: true });
  } catch (e) { next(e); }
});

// multipart `files`: one file. ?kind=form (the PDF) or ?kind=signed (photo or PDF of the signed paper).
router.post('/record/:appointment_id', ownStaff.check, (req, res, next) => {
  res.on('finish', () => cleanupFiles(req).catch(() => { }));
  next();
}, uploadHandler(reportUpload.array('files', 1)), async (req, res, next) => {
  try {
    const dir = visitDir(req);
    const kind = req.query.kind;
    if (!dir || !['form', 'signed'].includes(kind)) return res.status(400).json({ error: 'appointment_id and kind required' });
    if (!(await verifyReportFiles(req, res))) return;
    const file = req.files[0];
    await fs.ensureDir(dir);
    const old = await find(dir, kind);
    const ext = { 'image/jpeg': '.jpg', 'image/png': '.png', 'image/webp': '.webp', 'application/pdf': '.pdf' }[file.realType];
    await fs.move(file.path, path.join(dir, kind + '-' + crypto.randomUUID() + ext));
    if (old) await fs.remove(path.join(dir, old)); // only after the new one is in place
    res.json({ success: true });
  } catch (e) { next(e); }
});

module.exports = router;
