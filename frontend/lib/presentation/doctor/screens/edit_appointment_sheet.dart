import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/core/network/token_provider.dart';
import 'package:qless/core/ui/date_picker_theme.dart';
import 'package:qless/data/api/api_service.dart';
import 'package:qless/domain/models/appointment_list.dart';
import 'package:qless/domain/models/available_slots.dart';
import 'package:qless/domain/models/doctor_schedule_model.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';

const _kTeal = Color(0xFF2BB5A0);

/// Doctor / receptionist moves a booked SLOT appointment to another free time
/// (patient phoned in). Queue bookings are never editable. The server frees the
/// old slot and refuses a taken one.
Future<void> showEditAppointmentSheet(BuildContext context, AppointmentList appt) {
  return showDialog<void>(
    context: context,
    builder: (_) => _EditAppointmentSheet(appt: appt),
  );
}

class _EditAppointmentSheet extends ConsumerStatefulWidget {
  final AppointmentList appt;
  const _EditAppointmentSheet({required this.appt});

  @override
  ConsumerState<_EditAppointmentSheet> createState() => _EditAppointmentSheetState();
}

class _EditAppointmentSheetState extends ConsumerState<_EditAppointmentSheet> {
  bool _loading = true, _saving = false;
  String? _error;
  DoctorScheduleModel? _schedule;
  List<MonthSlotData> _booked = [];
  late DateTime _date;
  int? _slotId;       // chosen session
  int? _startMins;    // chosen time

  int get _doctorId {
    final r = ref.read(tokenProvider).roleId == 3;
    return (r
            ? ref.read(receptionistLoginViewModelProvider).doctorId
            : ref.read(doctorLoginViewModelProvider).doctorId) ??
        0;
  }

  String? get _clinicId =>
      widget.appt.clinicId ?? ref.read(doctorLoginViewModelProvider).clinicId;

  @override
  void initState() {
    super.initState();
    final today = DateUtils.dateOnly(DateTime.now());
    final d = DateTime.tryParse(widget.appt.appointmentDate ?? '');
    // Start on the booked date when it falls inside the 28-day strip, else today.
    _date = (d != null &&
            !DateUtils.dateOnly(d).isBefore(today) &&
            DateUtils.dateOnly(d).difference(today).inDays < 28)
        ? DateUtils.dateOnly(d)
        : today;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final dio = ref.read(dioProvider).value;
    if (dio == null || _doctorId == 0) {
      setState(() { _loading = false; _error = 'Doctor not linked'; });
      return;
    }
    final api = ApiService(dio);
    try {
      final schedule = await api.getDoctorSchedule(_doctorId, clinicId: _clinicId);
      var booked = <MonthSlotData>[];
      if (_clinicId != null) booked = await api.getBookedSlots(_doctorId, _clinicId!);
      if (!mounted) return;
      setState(() { _schedule = schedule; _booked = booked; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = 'Could not load slots'; });
    }
  }

  int? _mins(String? t) {
    if (t == null || t.isEmpty) return null;
    final dt = DateTime.tryParse(t);
    if (dt != null) return dt.hour * 60 + dt.minute;
    final p = t.split(':');
    final h = int.tryParse(p[0]);
    return h == null ? null : h * 60 + (p.length > 1 ? (int.tryParse(p[1]) ?? 0) : 0);
  }

  String _hhmm(int m) =>
      '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  String _label(int m) {
    final h = m ~/ 60, mm = (m % 60).toString().padLeft(2, '0');
    return '${h % 12 == 0 ? 12 : h % 12}:$mm ${h < 12 ? 'AM' : 'PM'}';
  }

  String get _dateStr =>
      '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  /// Slot-mode (2) sessions enabled on _date.
  List<dynamic> get _sessions {
    final dayName = const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][_date.weekday - 1];
    return (_schedule?.schedule ?? [])
        .where((d) => d.day == dayName && (d.isEnabled ?? 0) == 1)
        .expand((d) => d.slots ?? [])
        .where((s) => s.bookingMode == 2)
        .toList();
  }

  /// Untaken start times of a session on _date; today, only those still ahead.
  List<int> _freeTimes(dynamic s) {
    final step = (s.slotDuration ?? 0) as int;
    final start = _mins(s.startTime), end = _mins(s.endTime);
    if (step <= 0 || start == null || end == null) return const [];
    final taken = {
      for (final b in _booked)
        if (b.bookingDate?.startsWith(_dateStr) == true) _mins(b.startTime),
    };
    final now = DateTime.now();
    final nowMins = DateUtils.isSameDay(_date, now) ? now.hour * 60 + now.minute : -1;
    return [for (var m = start; m < end; m += step) if (!taken.contains(m) && m > nowMins) m];
  }

  /// Today + the next 27 days, then a calendar chip (last item) for any later date.
  Widget _dateStrip() {
    final today = DateUtils.dateOnly(DateTime.now());
    final far = _date.difference(today).inDays >= 28; // picked past the strip
    const mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    Widget chip({required bool sel, required VoidCallback onTap, required List<Widget> kids}) => GestureDetector(
          onTap: onTap,
          child: Container(
            width: 46,
            decoration: BoxDecoration(
              color: sel ? _kTeal : const Color(0xFFE6F7F3),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: sel ? _kTeal : const Color(0xFF9FE1CB)),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: kids),
          ),
        );
    void pick(DateTime d) => setState(() { _date = d; _slotId = null; _startMins = null; _error = null; });
    return SizedBox(
      height: 54,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: 29,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          if (i == 28) {
            return chip(
              sel: far,
              onTap: () async {
                final d = await pickDate(
                  context,
                  primary: _kTeal,
                  initial: _date,
                  first: today,
                  last: DateTime(today.year, today.month + 12, 0), // booked slots load 12 months (GET_MONTH_SLOTS)
                );
                if (d != null) pick(DateUtils.dateOnly(d));
              },
              kids: far
                  ? [
                      // Keep the icon so it still reads as the calendar button.
                      const Icon(Icons.calendar_month_rounded, size: 16, color: Colors.white),
                      const SizedBox(height: 2),
                      Text('${mon[_date.month - 1]} ${_date.day}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                    ]
                  : const [Icon(Icons.calendar_month_rounded, color: _kTeal)],
            );
          }
          final d = DateTime(today.year, today.month, today.day + i);
          final sel = DateUtils.isSameDay(d, _date);
          return chip(
            sel: sel,
            onTap: () => pick(d),
            kids: [
              Text(i == 0 ? 'Today' : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1],
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500,
                      color: sel ? Colors.white70 : Colors.black54)),
              const SizedBox(height: 2),
              Text('${d.day}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700,
                  color: sel ? Colors.white : Colors.black87)),
            ],
          );
        },
      ),
    );
  }

  Future<void> _save() async {
    final dio = ref.read(dioProvider).value;
    if (dio == null || _startMins == null || _slotId == null) return;
    setState(() { _saving = true; _error = null; });
    try {
      final res = await ApiService(dio).rescheduleByDoctor({
        'appointment_id': widget.appt.appointmentId,
        'doctor_id': _doctorId,
        'appointment_date': _dateStr,
        'start_time': '${_hhmm(_startMins!)}:00',
      });
      if (!mounted) return;
      if (res.success == true) {
        await ref.read(appointmentViewModelProvider.notifier)
            .fetchPatientAppointments(_doctorId, isOnline: true, silent: true);
        if (!mounted) return;
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res.message ?? 'Appointment rescheduled')),
        );
      } else {
        setState(() { _saving = false; _error = res.message ?? 'Reschedule failed'; });
      }
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = 'Reschedule failed. Check connection.'; });
    }
  }


  @override
  Widget build(BuildContext context) {
    final sessions = _sessions;
    // Fixed-size dialog (like walk-in): picking another date never resizes it;
    // the middle scrolls and Save stays pinned at the bottom.
    final h = MediaQuery.of(context).size.height;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 460, maxHeight: h * 0.8 < 520 ? h * 0.8 : 520),
        child: SizedBox(
          height: h * 0.8 < 520 ? h * 0.8 : 520,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Edit appointment · ${widget.appt.patientName ?? 'Patient'}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                if (_loading)
                  const Expanded(child: Center(child: CircularProgressIndicator()))
                else ...[
                  _dateStrip(),
                  const SizedBox(height: 10),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (sessions.isEmpty)
                            const Text('No slot sessions on this day.')
                          else
                            for (final s in sessions) ...[
                              Text('${_label(_mins(s.startTime) ?? 0)} – ${_label(_mins(s.endTime) ?? 0)}',
                                  style: const TextStyle(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 6),
                              Builder(builder: (_) {
                                final free = _freeTimes(s);
                                if (free.isEmpty) return const Text('No free slots', style: TextStyle(color: Colors.grey));
                                return Wrap(spacing: 8, runSpacing: 8, children: [
                                  for (final m in free)
                                    ChoiceChip(
                                      label: Text(_label(m)),
                                      selected: _slotId == s.slotId && _startMins == m,
                                      selectedColor: _kTeal,
                                      onSelected: (_) => setState(() { _slotId = s.slotId; _startMins = m; }),
                                    ),
                                ]);
                              }),
                              const SizedBox(height: 10),
                            ],
                        ],
                      ),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!, style: const TextStyle(color: Colors.red)),
                    ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving ? null : () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: (_startMins == null || _saving) ? null : _save,
                        style: ElevatedButton.styleFrom(backgroundColor: _kTeal, foregroundColor: Colors.white),
                        child: _saving
                            ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Save'),
                      ),
                    ),
                  ]),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
