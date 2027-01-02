// /doctor/insert — Before / after / progress photos for a patient (all doctors).
// Stored under UPLOADS_DIR/patient_photos/<patient_id>/<random>.<ext>; served by
// the JWT-gated /uploads mount. Only the doctor who took a photo (and their
// receptionist) can list or delete it.

const crypto = require('crypto');
const express = require('express');
const fs = require('fs-extra');
const path = require('path');
const db = require('../../../db');
const log = require('../../../middleware/logger');
const ownStaff = require('../../../middleware/ownStaff');
const { upload, uploadHandler, verifyImageFiles, cleanupFiles } = require('../../../middleware/upload');
const UPLOADS_DIR = require('../../../uploads');

// Built from the request, not PUBLIC_BASE_URL: a local/dev server must serve its own files.
const baseUrl = (req) => `${req.protocol}://${req.get('host')}`;
// rel = patient_photos/<id>/<file>; served by the /pphoto/uploads mount in server.js.
const photoUrl = (req, rel) => `${baseUrl(req)}/pphoto/uploads/${rel.replace(/^patient_photos\//, '')}`;
const LABELS = ['before', 'after', 'progress'];
const MAX_PHOTOS = 5;
const EXT = { 'image/jpeg': '.jpg', 'image/png': '.png', 'image/webp': '.webp' };

const router = express.Router();
ownStaff.params(router); // :patient_id in the URL must be this doctor's patient

// multipart body is only parsed by multer, so ownership of the body ids
// (appointment_id) is checked after it with ownStaff.check.
router.post(
  '/patientPhoto',
  uploadHandler(upload.array('photos', MAX_PHOTOS)),
  ownStaff.check,
  async (req, res) => {
    const { appointment_id, label, body_area, note } = req.body;
    const files = req.files || [];
    const fail = async (status, message) => {
      await cleanupFiles(req).catch(() => {});
      return res.status(status).json({ success: false, message });
    };

    if (!Number(appointment_id)) return fail(400, 'appointment_id is required');
    if (!LABELS.includes(label)) return fail(400, 'label must be before, after or progress');
    if (files.length === 0) return fail(400, 'Attach at least one photo');
    if (!(await verifyImageFiles(req, res))) return undefined; // answered + cleaned up

    try {
      const a = await db.request()
        .input('appointment_id', Number(appointment_id))
        .query('SELECT patient_id, doctor_id, user_type FROM appointments WHERE appointment_id = @appointment_id');
      const appt = a.recordset[0];
      if (!appt) return fail(404, 'Appointment not found');

      const dir = path.join(UPLOADS_DIR, 'patient_photos', String(appt.patient_id));
      await fs.ensureDir(dir);

      const saved = [];
      for (const f of files) {
        const name = crypto.randomBytes(16).toString('hex') + (EXT[f.mimetype] || '.jpg');
        await fs.move(f.path, path.join(dir, name), { overwrite: false });
        const rel = `patient_photos/${appt.patient_id}/${name}`;
        const r = await db.request()
          .input('patient_id', appt.patient_id)
          .input('user_type', appt.user_type ?? null)
          .input('doctor_id', appt.doctor_id)
          .input('appointment_id', Number(appointment_id))
          .input('label', label)
          .input('body_area', body_area ? String(body_area).slice(0, 50) : null)
          .input('note', note ? String(note).slice(0, 500) : null)
          .input('file_path', rel)
          .query(`INSERT INTO patient_photos (patient_id, user_type, doctor_id, appointment_id, label, body_area, note, file_path)
                  OUTPUT INSERTED.photo_id
                  VALUES (@patient_id, @user_type, @doctor_id, @appointment_id, @label, @body_area, @note, @file_path)`);
        saved.push({ photo_id: r.recordset[0].photo_id, url: photoUrl(req, rel) });
      }
      return res.json({ success: true, message: 'Photos saved', photos: saved });
    } catch (err) {
      log.error('patientPhoto upload failed: ' + err.message);
      await cleanupFiles(req).catch(() => {});
      return res.status(500).json({ success: false, message: 'Could not save photos' });
    }
  },
);

// Newest first. Only this doctor's photos of the patient.
router.get('/patientPhotos/:patient_id', async (req, res) => {
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Please sign in again' });
    // user_type is optional: ids of patients (1) and family members (2) overlap,
    // so callers that know which one it is pass it; without it, no filter.
    const rawType = req.query.user_type;
    const isMember = rawType === undefined || rawType === '' ? null : (Number(rawType) === 2 ? 1 : 0);
    const r = await db.request()
      .input('patient_id', Number(req.params.patient_id))
      .input('doctor_id', doctorId)
      .input('is_member', isMember)
      .query(`SELECT photo_id, appointment_id, label, body_area, note, file_path, taken_at
              FROM patient_photos
              WHERE patient_id = @patient_id AND doctor_id = @doctor_id
                AND (@is_member IS NULL OR (CASE WHEN user_type = 2 THEN 1 ELSE 0 END) = @is_member)
              ORDER BY taken_at DESC, photo_id DESC`);
    return res.json({
      success: true,
      photos: r.recordset.map(({ file_path, ...p }) => ({ ...p, url: photoUrl(req, file_path) })),
    });
  } catch (err) {
    log.error('patientPhotos list failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not load photos' });
  }
});

router.post('/patientPhoto/delete', async (req, res) => {
  const photoId = Number(req.body.photo_id);
  if (!photoId) return res.status(400).json({ success: false, message: 'photo_id is required' });
  try {
    const doctorId = await ownStaff.staffDoctorId(req);
    if (!doctorId) return res.status(401).json({ success: false, message: 'Please sign in again' });
    const r = await db.request()
      .input('photo_id', photoId)
      .input('doctor_id', doctorId)
      .query('DELETE FROM patient_photos OUTPUT DELETED.file_path WHERE photo_id = @photo_id AND doctor_id = @doctor_id');
    const row = r.recordset[0];
    if (!row) return res.status(404).json({ success: false, message: 'Photo not found' });
    await fs.remove(path.join(UPLOADS_DIR, row.file_path)).catch(() => {});
    return res.json({ success: true, message: 'Photo deleted' });
  } catch (err) {
    log.error('patientPhoto delete failed: ' + err.message);
    return res.status(500).json({ success: false, message: 'Could not delete photo' });
  }
});

module.exports = router;
