// Regressions for the Dec 2026 flow review: success flags that always said
// true, family-member notifications landing in a stranger's inbox, clinic
// leave cancelling every clinic, notification times off by 5:30, and the
// doctor registration gaps.
const request = require('supertest');
const jwt = require('jsonwebtoken');
const { mockDb } = require('../helpers/db');
const { authHeader, ROLE } = require('../helpers/auth');
const appointmentsSql = require('../../src/queries/appointments');
const notificationsSql = require('../../src/queries/notifications');
const doctorsSql = require('../../src/queries/doctors');
const { formatApptTime } = require('../../src/routes/doctor/insert/shared');
const app = require('../../src/server');

app.set('io', { to: () => ({ emit: () => {} }) });

const patient = () => authHeader({ role_id: ROLE.PATIENT, uid: 9 });
const doctor = () => authHeader({ role_id: ROLE.DOCTOR, uid: 1 });
const op = (o) => ({ target, inputs }) => target === 'sp_appointment' && inputs.operation === o;

beforeEach(() => mockDb.reset());

describe('patient cancel / reschedule report the real outcome', () => {
  test.each([
    ['/patient/insert/appointment/cancel', { appointment_id: 77 }],
    ['/patient/insert/cancelAppointment/77', {}],
  ])('%s: SQL success 0 → success false', async (url, body) => {
    mockDb.respond = (c) => (op('CANCEL_APPOINTMENT')(c)
      ? [{ success: 0, message: 'This appointment can no longer be cancelled' }] : []);
    const res = await request(app).post(url).set(patient()).send(body);
    expect(res.body).toEqual({ success: false, message: 'This appointment can no longer be cancelled' });
  });

  test('reschedule: "Slot already booked" is not a success', async () => {
    mockDb.respond = (c) => (op('RESCHEDULE_APPOINTMENT')(c) ? [{ success: 0, message: 'Slot already booked' }] : []);
    const res = await request(app).post('/patient/insert/rescheduleAppointment').set(patient())
      .send({ appointment_id: 77, doctor_id: 1, appointment_date: '2026-12-20', start_time: '10:00:00' });
    expect(res.body.success).toBe(false);
    expect(res.body.message).toBe('Slot already booked');
  });

  test('cancel SQL only cancels a pending visit and decrements once', () => {
    const text = appointmentsSql.ops.CANCEL_APPOINTMENT;
    expect(text).toMatch(/AND status IN \( 'booked', 'skipped' \)/);
    expect(text).toMatch(/IF @@ROWCOUNT = 0/);
  });

  test('reschedule SQL takes doctor from the appointment, only booked, moves slot_id', () => {
    const text = appointmentsSql.ops.RESCHEDULE_APPOINTMENT;
    expect(text).toMatch(/@doctor_id = doctor_id/);
    expect(text).toMatch(/NOT IN \('booked', 'reschedule', 'skipped'\)/);
    expect(text).toMatch(/slot_id = @slot_id/);
  });
});

describe('queueStart', () => {
  const start = () => request(app).post('/doctor/insert/appointment/queueStart').set(doctor()).send({ doctor_id: 1, queue_id: 12 });

  test('a failure row → success false', async () => {
    mockDb.respond = (c) => (op('QUEUE_START')(c) ? [{ success: 0, message: 'Queue not found for today' }] : []);
    const res = await start();
    expect(res.body).toEqual({ success: false, message: 'Queue not found for today' });
  });

  test('token rows only (no status row) → started', async () => {
    mockDb.respond = (c) => (op('QUEUE_START')(c) ? [] : []);
    expect((await start()).body.success).toBe(true);
  });
});

describe('family members: the family head owns the notification', () => {
  test('day-before reminder and stale sweeps resolve the head', () => {
    expect(appointmentsSql.ops.TOMORROW_PATIENT_APPOINTMENTS).toMatch(/ph\.patient_id = fm\.family_id/);
    expect(appointmentsSql.ops.TOMORROW_PATIENT_APPOINTMENTS).not.toMatch(/INNER JOIN patients p/);
  });

  test('prescription for a family member notifies the head, not patient_id', async () => {
    mockDb.respond = ({ target, inputs }) => {
      if (target === 'sp_prescription') return [{ success: 1, prescription_id: 50 }];
      if (String(target).includes('FROM family_members')) {
        expect(inputs.member_id).toBe(3);
        return [{ family_id: 9 }];
      }
      return [];
    };
    const res = await request(app).post('/doctor/insert/insertPrescription').set(doctor())
      .send({ patient_id: 3, user_type: 2, doctor_id: 1, appointment_id: 70 });
    expect(res.body.success).toBe(true);
    const inbox = mockDb.callsTo('sp_notification', 'INSERT').map((c) => c.inputs.patient_id);
    expect(inbox).toEqual([9, 9]);
  });
});

describe('leave is per clinic', () => {
  test('cancel and notification context both get clinic_id', async () => {
    mockDb.respond = ({ inputs }) => (inputs.operation === 'ADD_LEAVE' ? [{ leave_id: 5 }]
      : inputs.operation === 'COUNT_AFFECTED' ? [{ cnt: 0 }] : []);
    await request(app).post('/doctor/insert/addDoctorLeave').set(doctor())
      .send({ doctor_id: 1, from_date: '2026-12-20', to_date: '2026-12-21', clinic_id: 'CL001' });
    expect(mockDb.callsTo('sp_doctor_leave', 'APPLY_LEAVE_CANCEL')[0].inputs.clinic_id).toBe('CL001');
    expect(mockDb.callsTo('sp_notification', 'APPT_CONTEXT_DOCTOR_RANGE')[0].inputs.clinic_id).toBe('CL001');
    expect(notificationsSql.ops.APPT_CONTEXT_DOCTOR_RANGE).toMatch(/@clinic_id IS NULL OR da\.clinic_id = @clinic_id/);
  });

  test('booking checks leave for the booked clinic', async () => {
    mockDb.respond = ({ inputs }) => (inputs.operation === 'IS_BLOCKED' ? [{ blocked: 1 }] : []);
    await request(app).post('/patient/insert/appointment/book').set(patient())
      .send({ doctor_id: 1, patient_id: 9, appointment_date: '2026-12-20', slot_id: 4, clinic_id: 'CL001' });
    expect(mockDb.callsTo('sp_doctor_leave', 'IS_BLOCKED')[0].inputs.clinic_id).toBe('CL001');
  });

  test('booking into an already started queue notifies the late booker', async () => {
    mockDb.respond = (c) => {
      if (c.inputs.operation === 'IS_BLOCKED') return [{ blocked: 0 }];
      if (op('BOOK')(c)) return [{ success: 1, message: 'ok' }];
      return [{ queue_status: 1, token: 'tok', doctor_name: 'X' }];
    };
    const res = await request(app).post('/patient/insert/appointment/book').set(patient())
      .send({ doctor_id: 1, patient_id: 9, appointment_date: '2026-12-20', slot_id: 4, user_type: 1 });
    expect(res.body.success).toBe(true);
    await new Promise((r) => setTimeout(r, 50));
    expect(mockDb.callsTo('LEFT JOIN family_members fm').length).toBe(1);
  });
});

describe('staff family lookup', () => {
  const lookup = (q = '') => request(app).get('/patient/users/fetchFamilyMembers/9' + q).set(doctor());

  test('mobile that matches the head → list', async () => {
    expect((await lookup('?mobile=9876543210')).status).toBe(200);
  });

  test('not this clinic\'s and wrong mobile → 403', async () => {
    mockDb.owns = false;
    expect((await lookup('?mobile=9000000000')).status).toBe(403);
  });
});

test('formatApptTime reads TIME as UTC (tedious useUTC default)', () => {
  expect(formatApptTime(new Date(Date.UTC(1970, 0, 1, 9, 0)))).toBe('9:00 AM');
  expect(formatApptTime(new Date(Date.UTC(1970, 0, 1, 14, 30)))).toBe('2:30 PM');
  expect(formatApptTime('17:05:00')).toBe('5:05 PM');
});

describe('doctor registration', () => {
  // registration always needs the /verify-otp ticket for its mobile
  const loginTicket = jwt.sign({ mobile: '9123400000', purpose: 'login' }, process.env.JWT_SECRET_KEY, { expiresIn: '5m' });
  const register = (fields) => {
    let r = request(app).post('/login/doctor');
    for (const [k, v] of Object.entries({ name: 'Dr New', mobile: '9123400000', clinic_name: 'C', loginTicket, ...fields })) r = r.field(k, v);
    return r;
  };

  test('role is always doctor; an unset location is NULL, not 0,0', async () => {
    mockDb.respond = ({ target }) => (target === 'sp_doctor_login' ? [{ doctor_id: 9, clinic_id: 'CL009' }] : []);
    await register({ role_id: '3', latitude: '0', longitude: '' });
    const { inputs } = mockDb.callsTo('sp_doctor_login', 'Insert')[0];
    expect(inputs.role_id).toBe(ROLE.DOCTOR);
    expect(inputs.latitude).toBeNull();
    expect(inputs.longitude).toBeNull();
  });

  test('rejection → 400 with the SQL message', async () => {
    mockDb.respond = () => [{ success: 0, message: 'This mobile number is blocked. Please contact support.' }];
    const res = await register();
    expect(res.status).toBe(400);
    expect(res.body.message).toMatch(/blocked/);
  });

  test('SQL refuses a blocked number and keeps 4-digit clinic ids unique', () => {
    expect(doctorsSql.ops.Insert).toMatch(/IF EXISTS \(SELECT 1 FROM dbo\.doctor_login WHERE mobile = @mobile\)/);
    expect(doctorsSql.ops.Insert).toMatch(/WHEN @next_no < 1000/);
    expect(doctorsSql.ops.Update).not.toMatch(/image_url = @image_url/);
  });
});
