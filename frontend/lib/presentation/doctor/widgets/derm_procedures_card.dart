import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:qless/presentation/doctor/widgets/derm_photos_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qless/core/network/auth_image_url.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/presentation/doctor/widgets/treatment_plan_card.dart' show PlanItem, TreatmentPlan;

const _teal = Color(0xFF0F7B6C);
const _red = Color(0xFFD32F2F);

/// What a package keeps besides fee / paid / sessions done: the gap between sessions, each session's date and
/// settings, and the date the consent was recorded. Stored in the plan item's `notes` (300 characters), so no
/// backend change: line 1 "g3 c20251116", then one "20251116 Glycolic 30%" line per session.
/// shortcut: only the latest sessions fit in 300 characters (about 7); older ones drop off the list,
/// upgrade to its own table if packages run longer.
class PackageLog {
  int gapWeeks = 0;
  String area = ''; // where it is done: "Face", "Scalp · crown and temples"
  DateTime? consent, nextDate; // nextDate: the date the doctor set for the next session
  final List<({DateTime date, String text})> sessions = [];

  static String _d(DateTime t) => DateFormat('yyyyMMdd').format(t);
  static DateTime? _p(String s) => s.length == 8 ? DateTime.tryParse(s) : null;

  PackageLog.parse(String notes) {
    final lines = notes.split('\n');
    final head = RegExp(r'^g(\d+)(?: c(\d{8}))?(?: n(\d{8}))?(?: @(.*))?$').firstMatch(lines.first.trim());
    if (head == null) return; // free text from before: not a package log
    gapWeeks = int.parse(head[1]!);
    consent = head[2] == null ? null : _p(head[2]!);
    nextDate = head[3] == null ? null : _p(head[3]!);
    area = head[4] ?? '';
    for (final l in lines.skip(1)) {
      final m = RegExp(r'^(\d{8}) ?(.*)$').firstMatch(l);
      final d = m == null ? null : _p(m[1]!);
      if (d != null) sessions.add((date: d, text: m![2]!));
    }
  }

  PackageLog.empty({this.gapWeeks = 0, this.area = ''});

  String encode() {
    final a = area.trim().replaceAll('\n', ' ');
    final head = 'g$gapWeeks${consent == null ? '' : ' c${_d(consent!)}'}${nextDate == null ? '' : ' n${_d(nextDate!)}'}${a.isEmpty ? '' : ' @${a.length > 40 ? a.substring(0, 40) : a}'}';
    final lines = [for (final s in sessions) '${_d(s.date)} ${s.text}'];
    while (lines.isNotEmpty && ([head, ...lines].join('\n')).length > 300) { lines.removeAt(0); }
    return [head, ...lines].join('\n');
  }

  /// Date of the next session: the last one plus the gap.
  DateTime? get next => nextDate ?? (sessions.isEmpty || gapWeeks == 0 ? null : sessions.last.date.add(Duration(days: gapWeeks * 7))); // gap: older packages
}

/// Dermatologist procedures (chemical peel, PRP, laser…): one package per procedure with its sessions,
/// fee, paid and balance. Reuses the dentist's [TreatmentPlan] (same backend table, tooth = "All"),
/// so the plan, its payments and the visit Amount work the same way.
class DermProceduresCard extends ConsumerStatefulWidget {
  final TreatmentPlan plan;
  final VoidCallback onChanged;
  final int patientId, userType, appointmentId;
  /// True when photos were picked for this visit and are not uploaded yet.
  final bool Function() hasPendingPhotos;
  /// Diagnoses picked in Findings: each can suggest a procedure ("Suggested from findings").
  final Iterable<String> diagnosis;
  /// "Treatment completed": the next visit starts a new case.
  final bool completed;
  final ValueChanged<bool> onCompleted;
  final DateTime? followDate; // the visit's follow-up date, shown as the next session's date
  final Future<void> Function() onPickFollow; // opens the follow-up date + slot picker
  const DermProceduresCard({super.key, required this.followDate, required this.onPickFollow,required this.plan, required this.onChanged, required this.patientId, required this.userType, required this.appointmentId, required this.hasPendingPhotos, this.diagnosis = const [], required this.completed, required this.onCompleted});

  @override
  ConsumerState<DermProceduresCard> createState() => DermProceduresCardState();
}

class DermProceduresCardState extends ConsumerState<DermProceduresCard> {
  static const _strengths = ['Low', 'Medium', 'High']; // shortcut: fixed, not confirmed with a dermatologist
  // no default sessions or gap: the doctor decides them for each patient
  static const _kinds = {'Chemical peel': 1, 'PRP': 1, 'Laser': 1, 'Microneedling': 1, 'Cryotherapy': 1};

  TreatmentPlan get plan => widget.plan;
  List<Map<String, dynamic>> _photos = []; // this patient's saved photos (for the session details popup)
  Set<String> _photoDays = {}; // yyyyMMdd of every day a photo was saved for this patient

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPhotoDays());
  }

  Future<void> _loadPhotoDays() async {
    try {
      final dio = ref.read(dioProvider).value;
      if (dio == null) return;
      final r = await dio.get('doctor/insert/patientPhotos/${widget.patientId}', queryParameters: {'user_type': widget.userType});
      final days = {
        for (final p in (r.data['photos'] as List? ?? const []))
          if (DateTime.tryParse('${(p as Map)['taken_at']}')?.toLocal() case final t?) PackageLog._d(t),
      };
      if (mounted) setState(() { _photoDays = days; _photos = [for (final p in (r.data['photos'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)]; });
    } catch (_) {} // offline: "Photo ✓" just stays off for old sessions
  }

  // Before / after photos taken in the session sheet, uploaded when the visit is saved ("Chemical peel S3" → label + body_area).
  final Map<String, ({String label, String area, XFile file, Uint8List bytes})> _sessionPhotos = {};
  bool get hasPending => _sessionPhotos.isNotEmpty;

  /// Uploads the session photos. Null = ok (or none), else the error to show.
  Future<String?> uploadPending() async {
    if (_sessionPhotos.isEmpty) return null;
    final dio = ref.read(dioProvider).value;
    if (dio == null) return 'Not connected. Photos were not uploaded.';
    for (final k in _sessionPhotos.keys.toList()) {
      final p = _sessionPhotos[k]!;
      try {
        final form = FormData.fromMap({
          'appointment_id': widget.appointmentId, 'label': p.label, 'body_area': p.area.length > 50 ? p.area.substring(0, 50) : p.area,
          'photos': [MultipartFile.fromBytes(p.bytes, filename: p.file.name.isEmpty ? 'photo.jpg' : p.file.name)],
        });
        final r = await dio.post('doctor/insert/patientPhoto', data: form);
        if (r.data['success'] != true) return (r.data['message'] ?? 'Photo upload failed').toString();
        if (mounted) setState(() => _sessionPhotos.remove(k));
      } on DioException catch (e) {
        return (e.response?.data is Map ? e.response?.data['message'] : null)?.toString() ?? 'Photo upload failed. Check your connection.';
      } catch (_) {
        return 'Photo upload failed.';
      }
    }
    await _loadPhotoDays();
    return null;
  }

  bool _hasPhoto(DateTime day) =>
      (DateUtils.isSameDay(day, DateTime.now()) && _sessionPhotos.isNotEmpty) ||
      _photoDays.contains(PackageLog._d(day)) || (DateUtils.isSameDay(day, DateTime.now()) && widget.hasPendingPhotos());

  final _tableScroll = ScrollController();
  final _tick = ValueNotifier(0); // redraws the details popup, which sits outside this widget's build
  void _change(VoidCallback f) { setState(f); _tick.value++; widget.onChanged(); }

  @override
  void dispose() { _tick.dispose(); _tableScroll.dispose(); super.dispose(); }

  Future<void> _tickCompleted(bool v) async {
    final open = plan.items.where((i) => i.status != 'Done').length;
    if (v && open > 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Close this plan?'),
          content: Text('$open procedure${open == 1 ? ' is' : 's are'} not done yet. Close the plan anyway?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Go back')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Close plan')),
          ],
        ),
      );
      if (ok != true) return;
    }
    widget.onCompleted(v);
  }

  /// A finished procedure has no inline card: its details open in a popup.
  void _showDetails(PlanItem i) => showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          insetPadding: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: ValueListenableBuilder<int>(
                valueListenable: _tick,
                builder: (_, __, ___) => plan.items.contains(i) ? _item(i) : const SizedBox(height: 40),
              ),
            ),
          ),
        ),
      );

  static String _rs(num n) => '₹${n.round()}';
  static String _day(DateTime d) => DateFormat('d MMM').format(d);

  Future<num?> _askAmount(String title, {num? initial}) async {
    final c = TextEditingController(text: initial == null || initial == 0 ? '' : '${initial.round()}');
    final v = await showDialog<num>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, keyboardType: TextInputType.number, decoration: const InputDecoration(prefixText: '₹ ')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, num.tryParse(c.text.trim())), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    return v == null || v < 0 ? null : v;
  }

  Widget _pill(String t, bool on, VoidCallback tap) => GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: on ? const Color(0xFFE3F5F1) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: on ? _teal : const Color(0xFFE2E8F0)),
          ),
          child: Text(on ? '✓ $t' : t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? _teal : const Color(0xFF2D3748))),
        ),
      );

  Widget _cap(String t) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text(t, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .4)));

  InputDecoration _field(String hint, {String? prefix}) => InputDecoration(isDense: true, hintText: hint, prefixText: prefix, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)));

  Widget _stepper(int v, int min, VoidCallback dec, VoidCallback inc, {String unit = ''}) {
    Widget btn(IconData ic, VoidCallback? on) => Material(
          color: on == null ? const Color(0xFFF1F5F9) : _teal,
          shape: const CircleBorder(),
          child: InkWell(customBorder: const CircleBorder(), onTap: on, child: SizedBox(width: 34, height: 34, child: Icon(ic, size: 18, color: on == null ? const Color(0xFF94A3B8) : Colors.white))),
        );
    return Row(children: [
      btn(Icons.remove_rounded, v > min ? dec : null),
      Expanded(child: Text('$v${unit.isEmpty ? '' : ' $unit'}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
      btn(Icons.add_rounded, inc),
    ]);
  }

  Widget _sheet(String title, {String? subtitle, required Widget body, required List<Widget> actions}) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFD9DEE3), borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                if (subtitle != null) Text(subtitle, style: const TextStyle(fontSize: 13, color: Color(0xFF4A5568))),
              ])),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ]),
            body,
            const SizedBox(height: 16),
            Row(children: [for (var k = 0; k < actions.length; k++) ...[if (k > 0) const SizedBox(width: 10), Expanded(child: actions[k])]]),
          ])),
        ),
      );

  ButtonStyle get _fill => FilledButton.styleFrom(backgroundColor: _teal, padding: const EdgeInsets.symmetric(vertical: 15), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)));
  ButtonStyle get _outline => OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)));

  /// "+ Add": procedure type, area / note, sessions and gap, price, paid now, and the dates the sessions fall on.
  Future<void> _add() async {
    // Names typed under "+ Other" earlier are offered as ready choices (kept on this device).
    final prefs = await SharedPreferences.getInstance();
    final mine = [for (final n in prefs.getStringList('derm_custom_procs') ?? const <String>[]) if (!_kinds.containsKey(n)) n];
    if (!mounted) return;
    var kind = 'Chemical peel';
    var sessions = _kinds[kind]!;
    final other = TextEditingController(), area = TextEditingController(), fee = TextEditingController(), paid = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        return _sheet(
          'Add procedure',
          body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _cap('PROCEDURE TYPE'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final k in [..._kinds.keys, ...mine]) _pill(k, kind == k, () => set(() { kind = k; sessions = _kinds[k] ?? 1; })),
              _pill('+ Other', kind == 'Other', () => set(() { kind = 'Other'; sessions = 1; })),
            ]),
            if (kind == 'Other') ...[const SizedBox(height: 10), TextField(controller: other, maxLength: 60, decoration: _field('Procedure name'))],
            _cap('AREA / NOTE'),
            TextField(controller: area, maxLength: 40, decoration: _field('e.g. Scalp · crown and temples').copyWith(counterText: '')),
            _cap('SESSIONS'),
            Row(children: [
              Expanded(child: _stepper(sessions, 1, () => set(() => sessions--), () => set(() => sessions++))),
            ]),
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_cap('PACKAGE PRICE ₹'), TextField(controller: fee, keyboardType: TextInputType.number, decoration: _field('[PRICE]'))])),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_cap('PAID NOW ₹'), TextField(controller: paid, keyboardType: TextInputType.number, decoration: _field('[PAID]'))])),
            ]),
          ]),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(ctx, false), style: _outline, child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, kind != 'Other' || other.text.trim().isNotEmpty), style: _fill, child: const Text('Add to plan')),
          ],
        );
      }),
    );
    final name = kind == 'Other' ? other.text.trim() : kind;
    final f = num.tryParse(fee.text.trim()) ?? 0, p = num.tryParse(paid.text.trim()) ?? 0, a = area.text.trim();
    other.dispose(); area.dispose(); fee.dispose(); paid.dispose();
    if (ok != true || !mounted) return;
    if (!_kinds.containsKey(name) && !mine.contains(name)) await prefs.setStringList('derm_custom_procs', [...mine, name]);
    if (!mounted) return;
    _change(() {
      final item = plan.add('All', name)..visitsTotal = sessions..fee = f..paid = p..paidToday = p;
      item.status = 'Planned';
      item.notes = PackageLog.empty(area: a).encode();
    });
  }

  /// Pencil: change the number of sessions (never below those already done) and the area / note.
  Future<void> _edit(PlanItem i) async {
    var sessions = i.visitsTotal;
    final area = TextEditingController(text: PackageLog.parse(i.notes).area);
    final fee = TextEditingController(text: i.fee == 0 ? '' : '${i.fee.round()}');
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => _sheet(
            'Edit ${i.procedure}',
            subtitle: '${i.visitsDone} session${i.visitsDone == 1 ? '' : 's'} done already',
            body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _cap('SESSIONS IN PACKAGE'),
              _stepper(sessions, i.visitsDone < 1 ? 1 : i.visitsDone, () => set(() => sessions--), () => set(() => sessions++)),
              _cap('AREA / NOTE'),
              TextField(controller: area, maxLength: 40, decoration: _field('e.g. Scalp · crown and temples').copyWith(counterText: '')),
              _cap('PACKAGE PRICE ₹'),
              TextField(controller: fee, keyboardType: TextInputType.number, decoration: _field('[PRICE]')),
            ]),
            actions: [
              OutlinedButton(onPressed: () => Navigator.pop(ctx, false), style: _outline, child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), style: _fill, child: const Text('Save')),
            ],
          )),
    );
    final a = area.text.trim(), f = num.tryParse(fee.text.trim());
    area.dispose();
    fee.dispose();
    if (ok != true || !mounted) return;
    _change(() {
      i.visitsTotal = sessions;
      if (f != null && f >= 0) i.fee = f;
      i.status = i.visitsDone >= sessions ? 'Done' : i.visitsDone == 0 ? 'Planned' : 'Ongoing';
      i.notes = (PackageLog.parse(i.notes)..area = a).encode();
      i.touched = true;
    });
  }

  /// "Start session N of M": peel type / settings, strength, note, paid today, and the next session's date.
  Future<void> _startSession(PlanItem i) async {
    final log0 = PackageLog.parse(i.notes);
    final multi = i.visitsTotal > 1;
    final isPeel = i.procedure == 'Chemical peel';
    final last = log0.sessions.isEmpty ? null : log0.sessions.last;
    final lastStrength = last == null ? null : _strengths.where((s) => last.text.contains(s)).firstOrNull;
    final type = TextEditingController(), note = TextEditingController(), paid = TextEditingController();
    var strength = lastStrength ?? '';
    final shots = <String, ({XFile file, Uint8List bytes})>{}; // Before / After
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final todayPaid = num.tryParse(paid.text.trim()) ?? 0;
        final due = i.due - todayPaid;
        return _sheet(
          multi ? 'Start session ${i.visitsDone + 1} of ${i.visitsTotal}' : i.procedure,
          subtitle: last == null ? i.procedure : '${i.procedure} · last: S${i.visitsDone} on ${_day(last.date)}',
          body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _cap(isPeel ? 'PEEL TYPE' : 'SETTINGS USED'),
            TextField(controller: type, maxLength: 24, decoration: _field(isPeel ? '[Peel type]' : 'e.g. energy, passes').copyWith(counterText: '')),
            _cap('STRENGTH'),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final s in _strengths) _pill(s, strength == s, () => set(() => strength = strength == s ? '' : s))]),
            if (lastStrength != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Last session used $lastStrength', style: const TextStyle(fontSize: 12.5, color: Color(0xFF4A5568)))),
            _cap('NOTE'),
            TextField(controller: note, maxLength: 24, decoration: _field('e.g. mild redness, settled in 10 min').copyWith(counterText: '')),
            _cap('PHOTO'),
            Row(children: [
              for (final side in const ['Before', 'After']) ...[
                if (side == 'After') const SizedBox(width: 12),
                Expanded(child: GestureDetector(
                  onTap: () async {
                    if (shots.containsKey(side)) {
                      final a = await showPhotoViewer(ctx, image: MemoryImage(shots[side]!.bytes), title: '$side photo');
                      if (a == 'remove') { set(() => shots.remove(side)); return; }
                      if (a != 'retake' || !ctx.mounted) return;
                    }
                    final src = await pickPhotoSource(ctx, title: '$side photo', onRemove: shots.containsKey(side) ? () => set(() => shots.remove(side)) : null);
                    if (src == null) return;
                    try {
                      final x = await ImagePicker().pickImage(source: src, imageQuality: 80, maxWidth: 1600);
                      if (x != null) { final b = await x.readAsBytes(); set(() => shots[side] = (file: x, bytes: b)); }
                    } catch (_) {}
                  },
                  child: Container(
                    height: 110, clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(color: const Color(0xFFF7F9FA), borderRadius: BorderRadius.circular(14), border: Border.all(color: shots.containsKey(side) ? _teal : const Color(0xFFCBD5E0), width: shots.containsKey(side) ? 1.6 : 1)),
                    child: shots[side] != null
                        ? Stack(fit: StackFit.expand, children: [Image.memory(shots[side]!.bytes, fit: BoxFit.cover), Positioned(left: 0, right: 0, bottom: 0, child: Container(color: Colors.black54, padding: const EdgeInsets.symmetric(vertical: 3), child: Text(side, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))))])
                        : Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.photo_camera_outlined, size: 28, color: Color(0xFF8A94A6)), const SizedBox(height: 6), Text(side, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF4A5568)))]),
                  ),
                )),
              ],
            ]),

            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_cap('PAID TODAY ₹'), TextField(controller: paid, keyboardType: TextInputType.number, onChanged: (_) => set(() {}), decoration: _field('[PAID]'))])),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _cap('BALANCE'),
                Container(
                  height: 48, alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: const Color(0xFFFDE8E8), borderRadius: BorderRadius.circular(12)),
                  child: Text(i.fee == 0 ? '₹[DUE]' : _rs(due < 0 ? 0 : due), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _red)),
                ),
              ])),
            ]),
          ]),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(ctx, false), style: _outline, child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), style: _fill, child: Text(multi ? 'Save session' : 'Mark done')),
          ],
        );
      }),
    );
    final text = [type.text.trim(), strength, note.text.trim()].where((s) => s.isNotEmpty).join(' · ');
    final p = num.tryParse(paid.text.trim()) ?? 0;
    type.dispose(); note.dispose(); paid.dispose();
    final sessionNo = i.visitsDone + 1;
    if (ok != true || !mounted) return;
    _change(() {
      final log = PackageLog.parse(i.notes)..sessions.add((date: DateTime.now(), text: text));
      log.nextDate = null; // the next session's date now lives in the follow-up card
      i.notes = log.encode();
      i.visitsDone++;
      for (final e in shots.entries) {
        _sessionPhotos['${i.procedure} S$sessionNo ${e.key}'] = (label: e.key.toLowerCase(), area: '${i.procedure} S$sessionNo', file: e.value.file, bytes: e.value.bytes);
      }
      i.touched = true;
      i.status = i.visitsDone >= i.visitsTotal ? 'Done' : 'Ongoing';
      if (p > 0) { i.paid += p; i.paidToday += p; }
    });
  }

  /// After a session: start the next one now, or only note the date it is planned for.
  Future<void> _nextSessionChoice(PlanItem i, DateTime? next) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Session ${i.visitsDone + 1} of ${i.visitsTotal}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              FilledButton(onPressed: () => Navigator.pop(ctx, 'now'), style: _fill, child: const Text('Start session now')),
              const SizedBox(height: 10),
              OutlinedButton(onPressed: () => Navigator.pop(ctx, 'date'), style: _outline, child: Text(next == null ? 'Pick a date for later' : 'Change planned date (${_day(next)})')),
            ]),
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'now') {
      await _startSession(i);
    } else {
      await widget.onPickFollow(); // same date + slot picker as the follow-up card
    }
  }

  /// Takes back the session recorded today (pressed by mistake): one session, its settings and the count.
  void _undoSession(PlanItem i) => _change(() {
        final log = PackageLog.parse(i.notes);
        if (log.sessions.isEmpty) return;
        log.sessions.removeLast();
        i.notes = log.encode();
        i.visitsDone = i.visitsDone > 0 ? i.visitsDone - 1 : 0;
        i.status = i.visitsDone == 0 ? 'Planned' : 'Ongoing';
      });

  void _toggleConsent(PlanItem i) => _change(() {
        final log = PackageLog.parse(i.notes);
        log.consent = log.consent == null ? DateTime.now() : null;
        i.notes = log.encode();
        i.touched = true;
      });

  Future<void> _remove(PlanItem i) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${i.procedure}?'),
        content: Text(i.paid > 0 ? 'Payments recorded on it (${_rs(i.paid)}) stay on earlier visits.' : 'It has no payments.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (yes == true && mounted) _change(() => plan.items.remove(i));
  }

  Widget _tile(String label, String value, Color color, {VoidCallback? onTap}) => Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE2E8F0))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: .4, color: Color(0xFF718096))),
              const SizedBox(height: 2),
              FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color))),
            ]),
          ),
        ),
      );

  /// Tap a finished session: what was done and its Before / After photos.
  void _showSession(PlanItem i, int n, ({DateTime date, String text}) s) {
    final tag = '${i.procedure} S$n';
    bool mine(Map<String, dynamic> p) {
      final area = '${p['body_area']}';
      if (area == tag) return true;
      final t = DateTime.tryParse('${p['taken_at']}')?.toLocal();
      return t != null && DateUtils.isSameDay(t, s.date) && area.startsWith('${i.procedure} S');
    }
    final shots = _photos.where(mine).toList();
    final parts = s.text.split(' · ').where((e) => e.trim().isNotEmpty).toList();
    final tok = ref.read(authImageUrlProvider);
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('Session $n of ${i.visitsTotal}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                InkWell(onTap: () => Navigator.pop(ctx), child: const Icon(Icons.close)),
              ]),
              Text('${i.procedure} · ${DateFormat('d MMM yyyy').format(s.date)}', style: const TextStyle(fontSize: 13, color: Color(0xFF4A5568))),
              const SizedBox(height: 14),
              if (parts.isEmpty) const Text('No details were written for this session.', style: TextStyle(color: Color(0xFF718096)))
              else Wrap(spacing: 8, runSpacing: 8, children: [
                for (final p in parts) Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(color: const Color(0xFFE3F5F1), borderRadius: BorderRadius.circular(16)),
                  child: Text(p, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _teal)),
                ),
              ]),
              if (shots.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Text('PHOTOS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .4, color: Color(0xFF718096))),
                const SizedBox(height: 8),
                Row(children: [
                  for (var k = 0; k < shots.length && k < 2; k++) ...[
                    if (k > 0) const SizedBox(width: 10),
                    Expanded(child: GestureDetector(
                      onTap: () => showPhotoViewer(ctx, image: NetworkImage(tok(shots[k]['url'] as String?) ?? ''), title: '${shots[k]['label'] ?? 'Photo'}'.toUpperCase(), canEdit: false),
                      child: Column(children: [
                        Container(
                          height: 110, clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(color: const Color(0xFFEFE4DC), borderRadius: BorderRadius.circular(12)),
                          child: SizedBox.expand(child: Image.network(tok(shots[k]['url'] as String?) ?? '', fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox())),
                        ),
                        const SizedBox(height: 4),
                        Text('${shots[k]['label'] ?? 'photo'}'.replaceFirstMapped(RegExp(r'^.'), (m) => m[0]!.toUpperCase()), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ]),
                    )),
                  ],
                ]),
              ] else if (_hasPhoto(s.date)) ...[
                const SizedBox(height: 12),
                const Text('Photo ✓ saved on this day', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _teal)),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _sessionRow(PlanItem i, int n, ({DateTime date, String text}) s, {required bool last}) {
    final photo = _hasPhoto(s.date);
    return InkWell(onTap: () => _showSession(i, n, s), child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: Color(0xFFE2E8F0)))),
      child: Row(children: [
        Container(
          width: 30, height: 30, alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xFFE3F5F1), borderRadius: BorderRadius.circular(8)),
          child: Text('S$n', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _teal)),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text.rich(TextSpan(children: [
          TextSpan(text: _day(s.date), style: const TextStyle(fontWeight: FontWeight.w800)),
          TextSpan(text: s.text.isEmpty ? '' : ' · ${s.text}'),
        ]), style: const TextStyle(fontSize: 13.5, color: Color(0xFF2D3748)))),
        if (photo) const Padding(padding: EdgeInsets.only(left: 8), child: Text('Photo ✓', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _teal))),
        const Icon(Icons.chevron_right, size: 20, color: Color(0xFF8A94A6)),
      ]),
    ));
  }

  Widget _item(PlanItem i) {
    final multi = i.visitsTotal > 1;
    final log = PackageLog.parse(i.notes);
    final (chipBg, chipFg) = switch (i.status) {
      'Done' => (const Color(0xFFE3F5F1), _teal),
      'Ongoing' => (const Color(0xFFFFEFE3), const Color(0xFFC2571A)),
      _ => (const Color(0xFFEDF1F2), const Color(0xFF4A5568)),
    };
    final next = widget.followDate; // one date for the visit: the follow-up date
    final doneToday = log.sessions.isNotEmpty && DateUtils.isSameDay(log.sessions.last.date, DateTime.now());
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFF4FAF9), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFD5EAE6))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(i.procedure, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: chipBg, borderRadius: BorderRadius.circular(10)),
            child: Text(i.status, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: chipFg)),
          ),
          InkWell(onTap: () => _edit(i), child: const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.edit_outlined, size: 18, color: Color(0xFF718096)))),
          if (i.status != 'Done') InkWell(onTap: () => _remove(i), child: const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.close, size: 18, color: Color(0xFF718096)))),
        ]),
        const SizedBox(height: 2),
        Text(multi ? 'Package · ${i.visitsTotal} sessions${log.gapWeeks > 0 ? ' · every ${log.gapWeeks} weeks' : ''}' : 'Single session', style: const TextStyle(fontSize: 13, color: Color(0xFF4A5568))),
        if (multi) ...[
          const SizedBox(height: 10),
          Row(children: [
            for (var s = 0; s < i.visitsTotal; s++)
              Expanded(child: Container(height: 6, margin: const EdgeInsets.only(right: 4), decoration: BoxDecoration(color: s < i.visitsDone ? _teal : const Color(0xFFD9DEE3), borderRadius: BorderRadius.circular(3)))),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Text('${i.visitsDone} of ${i.visitsTotal} done', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF4A5568))),
            const Spacer(),
            if (i.visitsDone < i.visitsTotal && i.visitsDone > 0 && next != null)
              Text.rich(TextSpan(children: [const TextSpan(text: 'Next: '), TextSpan(text: _day(next), style: const TextStyle(fontWeight: FontWeight.w800))]), style: const TextStyle(fontSize: 13, color: Color(0xFF4A5568))),
          ]),
        ],
        if (log.sessions.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE2E8F0))),
            child: Column(children: [
              for (var k = 0; k < log.sessions.length; k++)
                _sessionRow(i, i.visitsDone - log.sessions.length + k + 1, log.sessions[k], last: k == log.sessions.length - 1),
            ]),
          ),
        ],
        const SizedBox(height: 8),
        Row(children: [
          _tile('PACKAGE', _rs(i.net), const Color(0xFF2D3748), onTap: () async {
            final v = await _askAmount('Package price', initial: i.fee);
            if (v != null) _change(() { i.fee = v; i.touched = true; });
          }),
          const SizedBox(width: 8),
          _tile('PAID', _rs(i.paid), _teal, onTap: () async {
            final v = await _askAmount('Received now');
            if (v != null && v > 0) _change(() { i.paid += v; i.paidToday += v; i.touched = true; });
          }),
          const SizedBox(width: 8),
          _tile('BALANCE', _rs(i.due < 0 ? 0 : i.due), _red),
        ]),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () => _toggleConsent(i),
          child: Row(children: [
            Icon(log.consent == null ? Icons.radio_button_unchecked : Icons.check, size: 18, color: log.consent == null ? const Color(0xFF8A94A6) : _teal),
            const SizedBox(width: 8),
            Expanded(child: Text(log.consent == null ? 'Consent form signed? Tap to record' : 'Consent form signed · ${_day(log.consent!)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: log.consent == null ? const Color(0xFF718096) : _teal))),
          ]),
        ),
        const SizedBox(height: 8),
        // the planned date is only a note: Start session is never blocked by it
        if (next != null && i.visitsDone < i.visitsTotal && !doneToday) ...[
          Builder(builder: (_) {
            final today = DateUtils.dateOnly(DateTime.now()), due = DateUtils.dateOnly(next);
            final (msg, color, bg) = due.isAfter(today)
                ? ('Next session planned for ${_day(next)}. You can still start it now.', const Color(0xFF8A5A00), const Color(0xFFFFF4DC))
                : due.isAtSameMomentAs(today)
                    ? ('Next session is planned for today.', _teal, const Color(0xFFE3F5F1))
                    : ('Next session was planned for ${_day(next)}.', _red, const Color(0xFFFDE8E8));
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
              child: Row(children: [Icon(Icons.event_outlined, size: 17, color: color), const SizedBox(width: 8), Expanded(child: Text(msg, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)))]),
            );
          }),
        ],
        if (doneToday) ...[
          // session done: say so, then the one next step - when to come back
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(color: const Color(0xFFE3F5F1), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              const Icon(Icons.check_circle, size: 20, color: _teal),
              const SizedBox(width: 8),
              Expanded(child: Text('Session ${i.visitsDone} done today', style: const TextStyle(fontWeight: FontWeight.w800, color: _teal))),
              GestureDetector(onTap: () => _undoSession(i), child: Text('Undo', style: TextStyle(fontWeight: FontWeight.w700, color: Colors.red.shade700))),
            ]),
          ),
          if (i.visitsDone < i.visitsTotal) ...[
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _nextSessionChoice(i, next),
                icon: const Icon(Icons.arrow_forward),
                label: Text(next == null ? 'Next session' : 'Next session · ${_day(next)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                style: FilledButton.styleFrom(backgroundColor: _teal, padding: const EdgeInsets.symmetric(vertical: 10), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ),
          ],
        ] else
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: i.visitsDone >= i.visitsTotal ? null : () => _startSession(i),
              style: FilledButton.styleFrom(backgroundColor: _teal, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              child: Text(i.visitsDone >= i.visitsTotal ? 'All sessions done' : multi ? 'Start session ${i.visitsDone + 1}' : 'Mark done', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            ),
          ),
      ]),
    );
  }

  /// What a finding usually needs (design: hair fall → PRP package). shortcut: fixed list, not confirmed with a dermatologist.
  static const _suggestFor = {'Hair fall': 'PRP', 'Warts': 'Cryotherapy'};

  List<Widget> _suggestions() {
    final have = plan.items.map((i) => i.procedure).toSet();
    final todo = {
      for (final d in widget.diagnosis)
        if (_suggestFor[d] != null && !have.contains(_suggestFor[d])) d: _suggestFor[d]!,
    };
    if (todo.isEmpty) return const [];
    return [
      const SizedBox(height: 14),
      const Text('Suggested from findings', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
      for (final e in todo.entries)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          decoration: BoxDecoration(color: const Color(0xFFF4FAF9), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFD5EAE6))),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.key, style: const TextStyle(fontSize: 12.5, color: Color(0xFF4A5568))),
              Text(e.value == 'PRP' ? 'PRP package' : e.value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ])),
            FilledButton(
              onPressed: () => _change(() {
                final sessions = _kinds[e.value] ?? 1;
                final item = plan.add('All', e.value)..visitsTotal = sessions;
                item.notes = PackageLog.empty().encode();
              }),
              style: FilledButton.styleFrom(backgroundColor: _teal, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              child: const Text('Add'),
            ),
          ]),
        ),
    ];
  }

  /// Procedure / Sessions / ₹ / Status; tap a row to open its package below.
  Widget _table() {
    const head = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .4, color: Color(0xFF718096));
    const cell = TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5);
    Widget chip(PlanItem i) {
      final (bg, fg) = switch (i.status) {
        'Done' => (const Color(0xFFE3F5F1), _teal),
        'Ongoing' => (const Color(0xFFFFEFE3), const Color(0xFFC2571A)),
        _ => (const Color(0xFFEDF1F2), const Color(0xFF4A5568)),
      };
      return Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)), child: Text(i.status, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)));
    }
    String money(num v) => v == 0 ? '—' : '${v.round()}';
    num dueOf(PlanItem i) => i.due < 0 ? 0 : i.due;
    final paidAll = plan.items.fold<num>(0, (t, i) => t + i.paid);
    final dueAll = plan.items.fold<num>(0, (t, i) => t + dueOf(i));
    return LayoutBuilder(builder: (context, box) {
      // fixed column widths; a narrow screen scrolls sideways, a wide one gives the spare room to the procedure name
      const fixed = [84.0, 72.0, 72.0, 72.0, 100.0]; // sessions, price, paid, due, status
      final nameW = (box.maxWidth - 24 - fixed.fold<double>(0, (t, w) => t + w)).clamp(140.0, 1000.0);
      final width = 24 + nameW + fixed.fold<double>(0, (t, w) => t + w);
      Widget row(List<Widget> c, {Color? color, Border? border, EdgeInsets? pad, CrossAxisAlignment? align}) => Container(
            width: width, color: color, padding: pad ?? const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: border == null ? null : BoxDecoration(color: color, border: border),
            child: Row(crossAxisAlignment: align ?? CrossAxisAlignment.start, children: [
              SizedBox(width: nameW, child: c[0]),
              for (var k = 1; k < c.length; k++) SizedBox(width: fixed[k - 1], child: c[k]),
            ]),
          );
      Widget right(Widget w) => Align(alignment: Alignment.topRight, child: w);
      return Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE2E8F0))),
        clipBehavior: Clip.antiAlias,
        child: Scrollbar(
          controller: _tableScroll, thumbVisibility: width > box.maxWidth,
          child: SingleChildScrollView(
            controller: _tableScroll, scrollDirection: Axis.horizontal,
            child: Column(children: [
              row([const Text('PROCEDURE', style: head), const Text('SESSIONS', style: head), right(const Text('PRICE', style: head)), right(const Text('PAID', style: head)), right(const Text('DUE', style: head)), right(const Text('STATUS', style: head))],
                  color: const Color(0xFFF7FAFC), pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 9)),
              for (final i in plan.items)
                InkWell(
                  // running procedures have their own card below; a finished one opens in a popup
                  onTap: i.status == 'Done' ? () => _showDetails(i) : null,
                  child: row([
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(i.procedure, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      if (PackageLog.parse(i.notes).area.isNotEmpty) Text(PackageLog.parse(i.notes).area, style: const TextStyle(fontSize: 12, color: Color(0xFF718096))),
                    ]),
                    Text('${i.visitsDone} of ${i.visitsTotal}', style: const TextStyle(fontSize: 13.5)),
                    right(Text(money(i.net), style: cell)),
                    right(Text(money(i.paid), style: cell.copyWith(color: i.paid > 0 ? _teal : null))),
                    right(Text(i.fee == 0 ? '—' : money(dueOf(i)), style: cell.copyWith(color: i.fee > 0 && dueOf(i) > 0 ? _red : null))),
                    right(chip(i)),
                  ], border: const Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
                ),
              row([
                const Text('Total', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(),
                right(Text(money(plan.estimate), style: cell.copyWith(fontWeight: FontWeight.w800))),
                right(Text(money(paidAll), style: cell.copyWith(fontWeight: FontWeight.w800, color: paidAll > 0 ? _teal : null))),
                right(Text(plan.estimate == 0 ? '—' : money(dueAll), style: cell.copyWith(fontWeight: FontWeight.w800, color: dueAll > 0 ? _red : null))),
                const SizedBox(),
              ], color: const Color(0xFFF7FAFC)),
            ]),
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget box(Widget child) => Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE2E8F0))),
          child: child,
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // the fold header above already shows the title and count
        if (plan.items.isNotEmpty) ...[_table(), const SizedBox(height: 12)],
        TextButton.icon(
          onPressed: _add,
          style: TextButton.styleFrom(foregroundColor: _teal, padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add procedure', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 4),
        const Text('A finished procedure moves here; tap it to see its details. Prices are typed in for each package.', style: TextStyle(fontSize: 12, color: Color(0xFF718096))),
      ])),
      for (final i in plan.items.where((x) => x.status != 'Done')) box(_item(i)),
      if (_suggestions().isNotEmpty) box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: _suggestions().skip(1).toList())),
      if (plan.items.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE2E8F0))),
          child: CheckboxListTile(
            value: widget.completed,
            onChanged: (v) => _tickCompleted(v ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: _teal,
            title: const Text('Close this plan – all treatment is finished', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
            subtitle: const Text('Tick only when every procedure is done. The next visit starts with an empty plan and empty Findings; this one stays in the records.', style: TextStyle(fontSize: 12)),
          ),
        ),
    ]);
  }

}
