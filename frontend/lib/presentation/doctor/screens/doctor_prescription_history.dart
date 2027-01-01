import 'package:qless/core/clinical_notes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qless/core/network/token_provider.dart';
import 'package:qless/presentation/doctor/widgets/dental_history_card.dart' show noteItems;
import 'package:qless/presentation/doctor/widgets/plan_rows_view.dart';
import 'package:qless/presentation/doctor/widgets/dental_visit_table.dart';
import 'package:qless/domain/models/appointment_list.dart';
import 'package:qless/presentation/doctor/providers/doctor_usecase_provider.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';
import 'package:qless/presentation/doctor/screens/doctor_precriptionentry_screen.dart' show PatientVisitHistoryList;
import 'package:qless/presentation/patient/screens/patient_prescription_list.dart';
import 'package:qless/presentation/patient/screens/print_prescription_screen.dart';
import 'package:qless/presentation/doctor/widgets/patient_photos_section.dart';
import 'package:qless/presentation/doctor/widgets/payment_section.dart';
import 'package:qless/presentation/shared/widgets/skeleton.dart';
import 'package:qless/core/feature_flags.dart';
import 'package:qless/presentation/doctor/screens/consent_form_card.dart';
import 'package:qless/presentation/doctor/screens/consent_form_screen.dart';
import 'package:qless/presentation/shared/reports/report_screens.dart';

// ════════════════════════════════════════════════════════════════════
//  DESIGN TOKENS — exact match with PatientListScreen
// ════════════════════════════════════════════════════════════════════
const kPrimary        = Color(0xFF26C6B0);
const kPrimaryDark    = Color(0xFF2BB5A0);
const kPrimaryLight   = Color(0xFFD9F5F1);
const kPrimaryLighter = Color(0xFFF2FCFA);

const kTextPrimary   = Color(0xFF2D3748);
const kTextSecondary = Color(0xFF718096);
const kTextMuted     = Color(0xFFA0AEC0);

const kBorder  = Color(0xFFEDF2F7);
const kDivider = Color(0xFFE5E7EB);
const kBg      = Color(0xFFF7F8FA);

const kSuccess    = Color(0xFF68D391);
const kGreenLight = Color(0xFFDCFCE7);
const kGreenDark  = Color(0xFF276749);

const kError    = Color(0xFFFC8181);
const kRedLight = Color(0xFFFEE2E2);

const kPurple      = Color(0xFF9F7AEA);
const kPurpleLight = Color(0xFFEDE9FE);

const kInfo      = Color(0xFF3B82F6);
const kInfoLight = Color(0xFFDBEAFE);
const kInfoDark  = Color(0xFF1E40AF);

const kAmberLight = Color(0xFFFEF3C7);
const kAmberDark  = Color(0xFF975A16);
const kWarning    = Color(0xFFF6AD55);

// ── Medicine type maps — exact match with PatientPrescriptionViewScreen ──
const _typeColor = {
  1: kInfo, 2: kPurple, 3: kError,
  4: kPrimary, 5: kSuccess, 6: kWarning,
  7: Color(0xFF4DD9C8),
  8: Color(0xFF1E40AF),
};
const _typeLabel = {
  1: 'Tablet', 2: 'Syrup', 3: 'Injection',
  4: 'Drops',  5: 'Lotion', 6: 'Spray',
  7: 'Powder', 8: 'Inhaler',
};
const _typeIcon = {
  1: Icons.medication_rounded,
  2: Icons.local_drink_rounded,
  3: Icons.vaccines_rounded,
  4: Icons.water_drop_rounded,
  5: Icons.soap_rounded,
  6: Icons.air_rounded,
  7: Icons.grain_rounded,
  8: Icons.air_rounded,
};

// ── Avatar palette (same as PatientListScreen) ─────────────────────
const _avatarPalette = [
  (bg: Color(0xFFE0F5F1), fg: Color(0xFF2BB5A0)),
  (bg: Color(0xFFEDE9FE), fg: Color(0xFF6B46C1)),
  (bg: Color(0xFFFEF3C7), fg: Color(0xFF975A16)),
  (bg: Color(0xFFDBEAFE), fg: Color(0xFF1E40AF)),
  (bg: Color(0xFFFEE2E2), fg: Color(0xFFC53030)),
  (bg: Color(0xFFDCFCE7), fg: Color(0xFF276749)),
  
];

// ════════════════════════════════════════════════════════════════════
//  BREAKPOINTS
// ════════════════════════════════════════════════════════════════════
const _kTabletBreak  = 650.0;
const _kDesktopBreak = 1050.0;

// ════════════════════════════════════════════════════════════════════
//  SCREEN
// ════════════════════════════════════════════════════════════════════
class DoctorPrescriptionDetailScreen extends ConsumerStatefulWidget {
  final int     appointmentId;
  final int     patientId;
  final String  patientName;
  final String? patientAge;
  final String? patientGender;
  final int?    queueNumber;

  /// Optional ordered list of visits (newest first) to enable up/down
  /// navigation between prescriptions. [initialIndex] is the opened one.
  final List<({int appointmentId, int? queueNumber})>? visits;
  final int initialIndex;

  const DoctorPrescriptionDetailScreen({
    super.key,
    required this.appointmentId,
    required this.patientId,
    required this.patientName,
    this.patientAge,
    this.patientGender,
    this.queueNumber,
    this.visits,
    this.initialIndex = 0,
  });

  @override
  ConsumerState<DoctorPrescriptionDetailScreen> createState() =>
      _DoctorPrescriptionDetailScreenState();
}

class _DoctorPrescriptionDetailScreenState
    extends ConsumerState<DoctorPrescriptionDetailScreen>
    with SingleTickerProviderStateMixin {
  PatientPrescription? _rx;
  bool    _loading = true;
  String? _error;
  late int _index = widget.initialIndex;

  // Visits for up/down navigation: passed by the caller, or (when null)
  // loaded here = this patient's completed visits, newest first.
  late List<({int appointmentId, int? queueNumber})>? _visits = widget.visits;

  // Dentist's visit table; stays empty (and hidden) for other doctors' patients.
  List<Map<String, dynamic>> _dentalRows = [];

  Future<void> _loadDentalRows(int userType) async {
    try {
      final rows = await loadPatientVisits(ref,
          doctorId: ref.read(doctorLoginViewModelProvider).doctorId ?? 0, patientId: widget.patientId, userType: userType);
      if (mounted) setState(() => _dentalRows = rows);
    } catch (_) {}
  }

  /// The history as of the opened visit: this visit and the ones before it (newest first).
  /// Opening visit 2 of 4 shows 1 and 2, visit 3 shows 1, 2 and 3.
  List<Map<String, dynamic>> _visitsUpTo(PatientPrescription rx) {
    final id = int.tryParse('${rx.prescriptionId}');
    final rows = id == null
        ? _dentalRows
        : [for (final v in _dentalRows) if ((int.tryParse('${v['prescription_id']}') ?? 0) <= id) v];
    // The visit list did not load (offline, or the server has no patientVisits yet): at least show this visit.
    if (rows.isEmpty && splitClinicalNotes(rx.clinicalNotes ?? '').isDental) {
      return [
        {
          'prescription_id': rx.prescriptionId,
          'prescription_date': rx.prescriptionDate.toIso8601String(),
          'clinical_notes': rx.clinicalNotes,
          'follow_up_date': rx.followUpDate?.toIso8601String(),
          'amount': null,
        },
      ];
    }
    return rows;
  }

  /// Tapping a row of the visit table opens that visit's full prescription.
  void _openVisit(Map<String, dynamic> v) {
    final id = (v['appointment_id'] as num?)?.toInt();
    if (id == null || id == _appointmentId) return; // already showing it
    Navigator.push(context, MaterialPageRoute(builder: (_) => DoctorPrescriptionDetailScreen(
      appointmentId: id,
      patientId:     widget.patientId,
      patientName:   widget.patientName,
      patientAge:    widget.patientAge,
      patientGender: widget.patientGender,
    )));
  }

  bool get _hasNav => (_visits?.length ?? 0) > 1;
  bool get _canGoUp => _hasNav && _index > 0;
  bool get _canGoDown => _hasNav && _index < _visits!.length - 1;
  int get _appointmentId =>
      _hasNav ? _visits![_index].appointmentId : widget.appointmentId;
  int? get _queueNumber =>
      _hasNav ? _visits![_index].queueNumber : widget.queueNumber;

  int _dir = 1; // +1 = moving down (older), -1 = moving up (newer)

  void _go(int delta) {
    _dir = delta;
    setState(() { _index += delta; _loading = true; _error = null; });
    _fetchDetails();
  }

  // appointmentId -> this doctor's running patient number (1, 2, 3 ...
  // across all days, completed visits only, all clinics).
  Map<int, int> _doctorVisitNo = {};

  // History tab: this patient's completed visits with this doctor, newest first.
  List<AppointmentList> _history = const [];
  late final TabController _tabs = TabController(length: 2, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  /// History tap: walk the full history with the arrows, open that visit.
  void _openFromHistory(AppointmentList a) {
    final i = _history.indexOf(a);
    _tabs.animateTo(0);
    if (_appointmentId == a.appointmentId) return;
    _dir = 1;
    setState(() {
      _visits = [
        for (final h in _history)
          (appointmentId: h.appointmentId!, queueNumber: h.queueNumber),
      ];
      _index = i;
    });
    _fetchDetails();
  }

  Future<void> _loadDoctorVisitNumbers() async {
    try {
      final doctorId = ref.read(doctorLoginViewModelProvider).doctorId ?? 0;
      if (doctorId == 0) return;
      final all = await ref
          .read(appointmentUsecaseProvider)
          .fetchPatientAppointments(doctorId); // no clinicId → all clinics
      final done = all.where((a) =>
          a.appointmentId != null &&
          (a.status?.toLowerCase().trim() ?? '') == 'completed').toList()
        ..sort((a, b) {
          final da = DateTime.tryParse(a.appointmentDate ?? '');
          final db = DateTime.tryParse(b.appointmentDate ?? '');
          final c = (da != null && db != null) ? da.compareTo(db) : 0;
          return c != 0 ? c : a.appointmentId!.compareTo(b.appointmentId!);
        });
      if (!mounted) return;

      // This patient's completed visits, newest first; same date keeps the
      // list's own order so the arrows match the Completed tab.
      final indexed = <(int, AppointmentList)>[
        for (var k = 0; k < all.length; k++)
          if (all[k].appointmentId != null &&
              all[k].patientId == widget.patientId &&
              (all[k].status?.toLowerCase().trim() ?? '') == 'completed')
            (k, all[k]),
      ];
      indexed.sort((x, y) {
        final dx = DateTime.tryParse(x.$2.appointmentDate ?? '');
        final dy = DateTime.tryParse(y.$2.appointmentDate ?? '');
        final c = (dx != null && dy != null) ? dy.compareTo(dx) : 0;
        return c != 0 ? c : x.$1.compareTo(y.$1);
      });
      final mine = [for (final e in indexed) e.$2];

      // Up/down arrows walk these visits if the caller gave no list.
      List<({int appointmentId, int? queueNumber})>? built;
      var builtIndex = 0;
      if (_visits == null) {
        final i = mine.indexWhere((a) => a.appointmentId == widget.appointmentId);
        if (mine.length > 1 && i >= 0) {
          built = [
            for (final a in mine)
              (appointmentId: a.appointmentId!, queueNumber: a.queueNumber),
          ];
          builtIndex = i;
        }
      }

      setState(() {
        _history = mine;
        _doctorVisitNo = {
          for (var i = 0; i < done.length; i++) done[i].appointmentId!: i + 1,
        };
        if (built != null) {
          _visits = built;
          _index = builtIndex;
        }
      });
    } catch (_) {
      // Number just won't show; screen still works.
    }
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      _fetchDetails();
      _loadDoctorVisitNumbers();
    });
  }

  Future<void> _fetchDetails() async {
    setState(() { _loading = true; _error = null; });
    try {
      await ref
          .read(prescriptionViewModelProvider.notifier)
          .appointmentWisePrescription(_appointmentId,
              doctorId: ref.read(doctorLoginViewModelProvider).doctorId);
      if (!mounted) return;
      final rxState = ref.read(prescriptionViewModelProvider);
      final details = rxState.appointmentWisePrescriptions;
      if (details != null && details.isNotEmpty) {
        setState(() {
          _rx = PatientPrescription.fromFlatList(
            details,
            fallbackPatientId:   widget.patientId,
            fallbackPatientName: widget.patientName,
          );
          _loading = false;
        });
        if (_dentalRows.isEmpty) _loadDentalRows(_rx!.userType == 2 ? 2 : 1);
      } else {
        setState(() { _error = rxState.error ?? 'No prescription data found'; _loading = false; });
      }
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  String _fmtDate(DateTime d) {
    const mo = ['', 'Jan','Feb','Mar','Apr','May','Jun',
                     'Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${d.day} ${mo[d.month]} ${d.year}';
  }

  String _initials(String name) {
    final p = name.trim().split(RegExp(r'\s+'));
    if (p.isEmpty) return '?';
    return p.length == 1 ? p[0][0].toUpperCase()
        : '${p[0][0]}${p[1][0]}'.toUpperCase();
  }

  double get _width => MediaQuery.of(context).size.width;
  bool get _isDesktop => _width >= _kDesktopBreak;
  bool get _isTablet  => _width >= _kTabletBreak;

  // ── Build ─────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: kBg,
    body: Column(children: [
      _buildHeader(),
      Material(
        color: Colors.white,
        child: TabBar(
          controller: _tabs,
          labelColor: kPrimaryDark,
          unselectedLabelColor: kTextSecondary,
          indicatorColor: kPrimary,
          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          tabs: [
            const Tab(text: 'Prescription'),
            Tab(text: _history.isEmpty ? 'History' : 'History (${_history.length})'),
          ],
        ),
      ),
      Expanded(
        child: TabBarView(controller: _tabs, children: [
          _prescriptionTab(),
          PatientVisitHistoryList(visits: _history, onSelect: _openFromHistory),
        ]),
      ),
    ]),
  );

  Widget _prescriptionTab() => Column(children: [
      if (_hasNav) _visitBar(),
      Expanded(
        child: ClipRect(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            layoutBuilder: (current, previous) => Stack(
              children: [...previous, if (current != null) current],
            ),
            transitionBuilder: (child, anim) {
              final incoming = child.key == ValueKey(_index);
              final begin = Offset(0, incoming ? _dir.toDouble() : -_dir.toDouble());
              return SlideTransition(
                position: Tween(begin: begin, end: Offset.zero).animate(anim),
                child: child,
              );
            },
            child: KeyedSubtree(key: ValueKey(_index), child: _buildBody()),
          ),
        ),
      ),
    ]);

  // // ── Header — PatientListScreen style ─────────────────────────────
  // Widget _buildHeader() => Container(
  //   decoration: const BoxDecoration(
  //     color: Colors.white,
  //     border: Border(bottom: BorderSide(color: kBorder, width: 1)),
  //   ),
  //   child: SafeArea(
  //     bottom: false,
  //     child: Padding(
  //       padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
  //       child: Row(children: [
  //         GestureDetector(
  //           onTap: () => Navigator.pop(context),
  //           child: Container(
  //             width: 34, height: 34,
  //             decoration: BoxDecoration(
  //               color: kBg,
  //               borderRadius: BorderRadius.circular(10),
  //               border: Border.all(color: kBorder),
  //             ),
  //             child: const Icon(Icons.arrow_back_ios_new_rounded,
  //                 color: kTextPrimary, size: 15),
  //           ),
  //         ),
  //         const SizedBox(width: 10),
  //         Container(
  //           width: 34, height: 34,
  //           decoration: BoxDecoration(
  //             color: kPrimaryLight,
  //             borderRadius: BorderRadius.circular(10),
  //             border: Border.all(color: kPrimary.withValues(alpha: 0.2)),
  //           ),
  //           child: const Icon(Icons.description_outlined, color: kPrimary, size: 16),
  //         ),
  //         const SizedBox(width: 8),
  //         const Expanded(
  //           child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
  //             Text('Prescription Details',
  //                 style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700,
  //                     color: kTextPrimary)),
  //             SizedBox(height: 1),
  //             Text('View consultation summary',
  //                 style: TextStyle(fontSize: 11, color: kTextSecondary)),
  //           ]),
  //         ),
  //         // Completed badge
  //         Container(
  //           padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
  //           decoration: BoxDecoration(color: kGreenLight, borderRadius: BorderRadius.circular(8)),
  //           child: Row(mainAxisSize: MainAxisSize.min, children: [
  //             Container(width: 6, height: 6,
  //                 decoration: const BoxDecoration(color: kSuccess, shape: BoxShape.circle)),
  //             const SizedBox(width: 4),
  //             const Text('Completed', style: TextStyle(
  //                 fontSize: 10, fontWeight: FontWeight.w700, color: kGreenDark)),
  //           ]),
  //         ),
  //       ]),
  //     ),
  //   ),
  // );
Widget _buildHeader() => Container(
  decoration: const BoxDecoration(
    color: Colors.white,
    border: Border(bottom: BorderSide(color: kBorder, width: 1)),
  ),
  child: SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(children: [
        GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(
            width: 34, height: 34,
            decoration: BoxDecoration(
              color: kBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: kBorder),
            ),
            child: const Icon(Icons.arrow_back_ios_new_rounded,
                color: kTextPrimary, size: 15),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(widget.patientName.trim().split(RegExp(r's+')).first,
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: kTextPrimary)),
        ),
        // ── Print button ─────────────────────────────────────────
        if (_rx != null)
          GestureDetector(
       onTap: () => Navigator.push(
  context,
  MaterialPageRoute(
    builder: (_) => PatientPrescriptionPdfScreen(
      prescription: _rx!,
      appointmentId: _appointmentId,
    ),
  ),
),
            child: Container(
              width: 34, height: 34,
              decoration: BoxDecoration(
                color: kPrimaryLight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kPrimary.withValues(alpha: 0.2)),
              ),
              child: const Icon(Icons.print_rounded, color: kPrimary, size: 16),
            ),
          ),
        if (_rx != null) ..._whatsAppButton(),
      ]),
    ),
  ),
);
  // ── WhatsApp: doctor sends prescription or follow-up, reception only
  // the follow-up. The server picks the patient's number.
  List<Widget> _whatsAppButton() {
    final isDoctor = ref.read(tokenProvider).roleId != 3;
    final kinds = [
      if (isDoctor) ('prescription', 'Send prescription'),
      if (_rx!.followUpDate != null) ('followup', 'Send follow-up reminder'),
    ];
    if (kinds.isEmpty) return const [];
    return [
      const SizedBox(width: 8),
      PopupMenuButton<String>(
        tooltip: 'Send on WhatsApp',
        onSelected: _sendWhatsApp,
        itemBuilder: (_) => [
          for (final k in kinds) PopupMenuItem(value: k.$1, child: Text(k.$2)),
        ],
        child: Container(
          width: 34, height: 34,
          decoration: BoxDecoration(
            color: kGreenLight,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: kSuccess.withValues(alpha: 0.3)),
          ),
          child: const Icon(Icons.chat_rounded, color: kGreenDark, size: 16),
        ),
      ),
    ];
  }

  Future<void> _sendWhatsApp(String kind) async {
    final messenger = ScaffoldMessenger.of(context);
    final err = await ref
        .read(prescriptionViewModelProvider.notifier)
        .sendWhatsApp(_appointmentId, kind);
    messenger.showSnackBar(SnackBar(
      content: Text(err ?? 'Sent to ${widget.patientName} on WhatsApp'),
      backgroundColor: err == null ? kGreenDark : null,
    ));
  }

  // ── Visit navigation bar (below header) ───────────────────────────
  Widget _visitBar() => Container(
    color: Colors.white,
    padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
    decoration: null,
    child: Row(children: [
      Expanded(
        child: Text(
          'Visit ${_index + 1} of ${_visits!.length}',
          style: const TextStyle(
              fontSize: 12, fontWeight: FontWeight.w600, color: kTextSecondary),
        ),
      ),
      IconButton(
        tooltip: 'Newer visit',
        onPressed: _canGoUp ? () => _go(-1) : null,
        icon: const Icon(Icons.arrow_upward_rounded),
        color: kPrimary,
        disabledColor: kTextMuted.withValues(alpha: 0.5),
        iconSize: 22,
        visualDensity: VisualDensity.compact,
      ),
      IconButton(
        tooltip: 'Older visit',
        onPressed: _canGoDown ? () => _go(1) : null,
        icon: const Icon(Icons.arrow_downward_rounded),
        color: kPrimary,
        disabledColor: kTextMuted.withValues(alpha: 0.5),
        iconSize: 22,
        visualDensity: VisualDensity.compact,
      ),
    ]),
  );

  // ── Body ──────────────────────────────────────────────────────────
  Widget _buildBody() {
    if (_loading) {
      // Patient banner, visit card, clinical notes, medicines.
      return const SkeletonBlocks(heights: [84, 64, 120, 180]);
    }

    if (_error != null) return _buildError();

    final rx = _rx!;
    return _isDesktop ? _buildDesktop(rx) : _buildMobile(rx);
  }

  Widget _buildError() => Center(
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 60, height: 60,
        decoration: const BoxDecoration(color: kRedLight, shape: BoxShape.circle),
        child: const Icon(Icons.wifi_off_rounded, color: kError, size: 26),
      ),
      const SizedBox(height: 12),
      const Text('Failed to load prescription',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: kTextPrimary)),
      const SizedBox(height: 4),
      Text(_error!, style: const TextStyle(fontSize: 12, color: kTextSecondary),
          textAlign: TextAlign.center),
      const SizedBox(height: 16),
      ElevatedButton.icon(
        onPressed: _fetchDetails,
        icon: const Icon(Icons.refresh_rounded, size: 15),
        label: const Text('Retry', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        style: ElevatedButton.styleFrom(
          backgroundColor: kPrimary, foregroundColor: Colors.white, elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 11),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    ]),
  );

  // ── Mobile / Tablet — single column ──────────────────────────────
  Widget _buildMobile(PatientPrescription rx) {
    final hp = _isTablet ? 20.0 : 14.0;
    return RefreshIndicator(
      color: kPrimary,
      onRefresh: () => Future.wait([_fetchDetails(), _loadDoctorVisitNumbers()]),
      child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(hp, 14, hp, 30),
      children: [
        _patientBanner(rx),
        _gap(10),
        _appointmentCard(rx),
        _gap(10),
        // dentist: what was done today, the whole plan, the money, medicines; the case sheet and visit list come after, folded
        if (_dentalRx(rx)) ...[..._todayAndPlan(rx), _payment(rx), _gap(10), _medicinesCard(rx), _gap(10), ..._externalAndAdvice(rx)]
        else ...[
        if (_hasClinical(rx)) ...[_clinicalCard(rx), _gap(10)],
        _medicinesCard(rx),
        _gap(10),
        _payment(rx),
        ],
        if (_dentalRx(rx)) ...[_gap(10), if (_hasClinical(rx)) ...[_clinicalCard(rx), _gap(10)]],
        DentalVisitTable(rows: _visitsUpTo(rx), initiallyOpen: !_dentalRx(rx), onOpen: _openVisit),
        if (rx.followUpDate != null) ...[_gap(10), _followUpCard(rx.followUpDate!)],
        if (kAiReportsEnabled) ...[_gap(10), _reportsTile(rx)],
        _gap(10),
        _consentCard(rx),
        if (rx.investigation?.isNotEmpty == true && !_dentalRx(rx)) ...[
          _gap(10),
          _sectionHeader('Investigation'),
          _gap(8),
          _adviceCard(rx.investigation!),
        ],
        _gap(10),
        PatientPhotosGallery(key: ValueKey(_appointmentId), patientId: widget.patientId, asOf: rx.prescriptionDate),
        if (rx.advice?.isNotEmpty == true && !_dentalRx(rx)) ...[
          _gap(10),
          _sectionHeader('Advice'),
          _gap(8),
          _adviceCard(rx.advice!),
        ],
      ],
    ),
    );
  }

  // ── Desktop — 2-column ───────────────────────────────────────────
  Widget _buildDesktop(PatientPrescription rx) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // Left column — patient info + appointment + clinical
      SizedBox(
        width: 320,
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(right: BorderSide(color: kBorder)),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
            children: [
              _patientBanner(rx),
              _gap(10),
              _appointmentCard(rx),
              _gap(10),
              if (_hasClinical(rx)) ...[_clinicalCard(rx), _gap(10)],
              DentalVisitTable(rows: _visitsUpTo(rx), initiallyOpen: !_dentalRx(rx), onOpen: _openVisit),
              if (_dentalRx(rx)) ...[_gap(10), ..._externalAndAdvice(rx)],
              if (rx.followUpDate != null) ...[_gap(10), _followUpCard(rx.followUpDate!)],
              if (kAiReportsEnabled) ...[_gap(10), _reportsTile(rx)],
        _gap(10),
        _consentCard(rx),
              if (rx.investigation?.isNotEmpty == true && !_dentalRx(rx)) ...[
                _gap(10),
                _sectionHeader('Investigation'),
                _gap(8),
                _adviceCard(rx.investigation!),
              ],
              _gap(10),
              PatientPhotosGallery(key: ValueKey(_appointmentId), patientId: widget.patientId, asOf: rx.prescriptionDate),
              if (rx.advice?.isNotEmpty == true && !_dentalRx(rx)) ...[
                _gap(10),
                _sectionHeader('Advice'),
                _gap(8),
                _adviceCard(rx.advice!),
              ],
            ],
          ),
        ),
      ),
      // Right column — medicines
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
          children: [
            if (_dentalRx(rx)) ..._todayAndPlan(rx), // wide column: the plan table needs the room
            _payment(rx),
            _gap(10),
            _medicinesCard(rx),
          ],
        ),
      ),
    ],
  );

  bool _hasClinical(PatientPrescription rx) =>
      (rx.symptoms?.isNotEmpty == true) ||
      (rx.diagnosis?.isNotEmpty == true) ||
      (rx.clinicalNotes?.isNotEmpty == true);

  // ── Patient banner ────────────────────────────────────────────────
  Widget _patientBanner(PatientPrescription rx) {
    final av = _avatarPalette[widget.patientId % _avatarPalette.length];
    final meta = [
      if (widget.patientAge != null)    widget.patientAge!,
      if (widget.patientGender != null) widget.patientGender!,
      if (_queueNumber != null)   'Queue #$_queueNumber',
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kPrimaryLighter,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kPrimaryLight),
      ),
      child: Row(children: [
        Container(
          width: 44, height: 44,
          decoration: BoxDecoration(color: av.bg, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Text(_initials(rx.patientName), style: TextStyle(
              fontSize: 14, fontWeight: FontWeight.w800, color: av.fg)),
        ),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(rx.patientName, style: const TextStyle(
              fontSize: 13, fontWeight: FontWeight.w700, color: kTextPrimary),
              overflow: TextOverflow.ellipsis),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(meta, style: const TextStyle(fontSize: 11, color: kTextSecondary)),
          ],
        ])),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: kGreenLight, borderRadius: BorderRadius.circular(7)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 5, height: 5,
                decoration: const BoxDecoration(color: kSuccess, shape: BoxShape.circle)),
            const SizedBox(width: 4),
            const Text('Done', style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w700, color: kGreenDark)),
          ]),
        ),
      ]),
    );
  }

  // ── Appointment info card ─────────────────────────────────────────
  Widget _appointmentCard(PatientPrescription rx) => _card(
    child: Column(children: [
      if (_doctorVisitNo[_appointmentId] != null) ...[
        _infoRow('Appointment','#${_doctorVisitNo[_appointmentId]}'),
        _divider(),
      ],
      _infoRow('Date', _fmtDate(rx.prescriptionDate)),
    ]),
  );

  // ── Symptoms / Diagnosis card ─────────────────────────────────────
  Widget _clinicalCard(PatientPrescription rx) {
    // Dentist's patient: "Chief complaint" + case sheet. Read from this visit's own notes, so it
    // does not depend on the visit list loading.
    final dental = splitClinicalNotes(rx.clinicalNotes ?? '').isDental || hasDentalVisits(_dentalRows);
    return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (dental)
        InkWell(
          onTap: () => setState(() => _caseOpen = !_caseOpen),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(child: _sectionHeader('Case sheet · findings & history')),
              Icon(_caseOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: kTextSecondary),
            ]),
          ),
        )
      else
        _sectionHeader('Symptoms & Diagnosis'),
      const SizedBox(height: 8),
      if (!dental || _caseOpen) _card(child: Column(children: [
        if (rx.symptoms?.isNotEmpty == true) ...[
          _infoRow(dental ? 'Chief complaint' : 'Symptoms', rx.symptoms!),
          if (rx.diagnosis?.isNotEmpty == true || rx.clinicalNotes?.isNotEmpty == true) _divider(),
        ],
        if (rx.diagnosis?.isNotEmpty == true) ...[
          _infoRow('Diagnosis', rx.diagnosis!),
          if (rx.clinicalNotes?.isNotEmpty == true) _divider(),
        ],
        if (rx.clinicalNotes?.isNotEmpty == true && !dental)
          _infoRow('Clinical Notes', rx.clinicalNotes!),
        if (dental) ..._dentalVisitRows(rx),
      ])),
    ],
    );
  }

  /// Dentist: only the case sheet here, one labelled row each. The visit's work, tooth, length,
  /// amount and paid are in the Visit details table, not repeated in this card.
  static const _caseSheetLabels = ['Findings', 'Medical history', 'Dental history', 'Skin history'];
  bool _caseOpen = false;

  Widget _payment(PatientPrescription rx) => PaymentSummary(key: ValueKey(_appointmentId), appointmentId: _appointmentId,
      total: noteField(rx.clinicalNotes, 'Total amount'), plan: noteField(rx.clinicalNotes, 'Treatment plan'),
      onSaved: () { _fetchDetails(); _loadDentalRows(rx.userType == 2 ? 2 : 1); });

  /// Dentist: "Done today" (only what was worked on in this visit), then the whole treatment plan.
  List<Widget> _todayAndPlan(PatientPrescription rx) {
    final plan = noteField(rx.clinicalNotes, 'Treatment plan');
    final rows = planRows(plan);
    final today = rows?.where((r) => r.$7 || (num.tryParse(r.$6) ?? 0) > 0).toList() ?? const <PlanRow>[];
    final work = noteField(rx.clinicalNotes, 'Work details');
    Widget box(String title, Widget child) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: kBorder)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .5, color: kPrimary)),
              const SizedBox(height: 8),
              child,
            ]),
          ),
        );
    return [
      if (today.isNotEmpty)
        box('DONE TODAY', Column(children: [
          for (final r in today)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 34, child: Text(r.$1, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800))),
                Expanded(child: Text(r.$2, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
                Text(r.$3, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: r.$3 == 'Done' ? const Color(0xFF0F7B6C) : const Color(0xFFB54708))),
                if ((num.tryParse(r.$6) ?? 0) > 0) Text('  ·  ₹${planMoney(num.parse(r.$6))} received', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              ]),
            ),
        ]))
      else if (work.isNotEmpty)
        box('DONE TODAY', Text(work, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
      if (plan.isNotEmpty)
        box('TREATMENT PLAN', planRowsView(plan, table: _isTablet) ?? Text(plan, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
    ];
  }

  /// Dentist: Findings, Medical history, Dental history and Treatment plan, one card each, one bullet per item.
  bool _dentalRx(PatientPrescription rx) => splitClinicalNotes(rx.clinicalNotes ?? '').isDental || hasDentalVisits(_dentalRows);

  /// Dentist: External findings (tests / scans advised) and the advice to the patient, next to the medicines.
  List<Widget> _externalAndAdvice(PatientPrescription rx) => !_dentalRx(rx) ? const [] : [
        if (rx.investigation?.isNotEmpty == true) ...[_sectionHeader('External findings'), _gap(8), _adviceCard(rx.investigation!), _gap(10)],
        if (rx.advice?.isNotEmpty == true) ...[_sectionHeader('Advice to patient'), _gap(8), _adviceCard(rx.advice!), _gap(10)],
      ];

  List<Widget> _dentalVisitRows(PatientPrescription rx) {
    final vals = <String, String>{};
    for (final l in (rx.clinicalNotes ?? '').split('\n')) {
      final i = l.indexOf(':');
      if (i < 1) continue;
      final label = l.substring(0, i).trim();
      final value = l.substring(i + 1).trim();
      if (value.isNotEmpty && _caseSheetLabels.contains(label)) vals[label] = value;
    }
    return [
      for (final label in _caseSheetLabels)
        if (vals[label] != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFF7FAFC), borderRadius: BorderRadius.circular(10), border: Border.all(color: kBorder)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .5, color: kPrimary)),
                const SizedBox(height: 6),
                if (label == 'Treatment plan' && planRowsView(vals[label]!) != null)
                  planRowsView(vals[label]!, table: _isTablet)!
                else
                for (final it in noteItems(vals[label]!))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('•  ', style: TextStyle(fontSize: 13, color: kTextSecondary)),
                      Expanded(child: Text(it, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kTextPrimary))),
                    ]),
                  ),
              ]),
            ),
          ),
    ];
  }

  // ── Follow-up card ────────────────────────────────────────────────
  Widget _followUpCard(DateTime date) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: kBorder),
    ),
    clipBehavior: Clip.antiAlias,
    child: IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(width: 4,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF4DD9C8), Color(0xFF2BB5A0)],
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(children: [
              Container(
                width: 34, height: 34,
                decoration: BoxDecoration(
                  color: kPrimaryLight, borderRadius: BorderRadius.circular(9)),
                child: const Icon(Icons.event_rounded, color: kPrimary, size: 16),
              ),
              const SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('Follow-up Date', style: TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w500, color: kTextSecondary)),
                const SizedBox(height: 2),
                Text(
                    date.hour == 0 && date.minute == 0 // date only
                        ? _fmtDate(date)
                        : '${_fmtDate(date)}  ·  ${TimeOfDay.fromDateTime(date).format(context)}',
                    style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w700, color: kTextPrimary)),
              ]),
            ]),
          ),
        ),
      ]),
    ),
  );

  // ── Advice card ───────────────────────────────────────────────────
  Widget _adviceCard(String advice) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: kBorder),
    ),
    clipBehavior: Clip.antiAlias,
    child: IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(width: 4,
          decoration: BoxDecoration(color: kSuccess),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(advice, style: const TextStyle(
                fontSize: 13, color: kTextPrimary, height: 1.5)),
          ),
        ),
      ]),
    ),
  );

  // ── Medicines card — table layout matching PatientPrescriptionViewScreen ──
  Widget _medicinesCard(PatientPrescription rx) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: kBorder),
      boxShadow: [
        BoxShadow(color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12, offset: const Offset(0, 4)),
      ],
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        child: _sectionHeader('Medicines', badge: '${rx.medicines.length}'),
      ),
      LayoutBuilder(builder: (ctx, c) {
        final w  = c.maxWidth - 24;
        final c1 = w * 0.28, c2 = w * 0.30, c3 = w * 0.24, c4 = w * 0.18;
        return Column(children: [
          Container(
            color: const Color(0xFFF7F8FA),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(children: [
              SizedBox(width: c1, child: _colHead('MEDICINE')),
              SizedBox(width: c2, child: _colHead2('FREQ/DOSE')),
              SizedBox(width: c3, child: _colHead2('TIMING')),
              SizedBox(width: c4, child: _colHead2('DURATION')),
            ]),
          ),
          const Divider(height: 1, color: kBorder),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: rx.medicines.length,
            separatorBuilder: (_, __) =>
                const Divider(height: 1, color: kBorder, indent: 12),
            itemBuilder: (_, i) {
              final m   = rx.medicines[i];
              final col = _typeColor[m.medicineTypeId] ?? kTextMuted;
              final lbl = _typeLabel[m.medicineTypeId] ?? m.mediTypeName ?? 'Med';
              final ic  = _typeIcon[m.medicineTypeId] ?? Icons.medication_rounded;
              return _medRow(m, col, lbl, ic, c1, c2, c3, c4);
            },
          ),
        ]);
      }),
      const SizedBox(height: 6),
    ]),
  );

  Widget _colHead(String text) => Text(text,
      style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700,
          color: kTextMuted, letterSpacing: 0.3),
      maxLines: 1, overflow: TextOverflow.ellipsis);

  Widget _colHead2(String text) => Text(text,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700,
          color: kTextMuted, letterSpacing: 0.3),
      maxLines: 1, overflow: TextOverflow.ellipsis);

  List<String> _splitSlots(String? raw) {
    final parts = (raw ?? '').split('-').map((p) => p.trim()).toList();
    while (parts.length < 3) {
      parts.add('-');
    }
    return parts.take(3).map((p) => p.isEmpty ? '-' : p).toList();
  }

  Widget _medRow(PrescriptionMedicineItem med, Color color, String typeLabel,
      IconData typeIcon, double c1, double c2, double c3, double c4) {
    final dose = _splitSlots(med.doseDisplay);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        SizedBox(width: c1,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              med.medicineName?.isNotEmpty == true
                  ? med.medicineName! : 'Med #${med.medicineId ?? '-'}',
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: kTextPrimary),
            ),
            if (med.extraInfo?.isNotEmpty == true) ...[
              const SizedBox(height: 2),
              Text(med.extraInfo!,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: color)),
            ],
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(typeIcon, color: color, size: 9),
                const SizedBox(width: 3),
                Flexible(child: Text(typeLabel,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 9, fontWeight: FontWeight.w700, color: color))),
              ]),
            ),
          ]),
        ),
        SizedBox(width: c2,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F8FA),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: kBorder),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: const [
                    Expanded(child: _SlotHead('M')),
                    Expanded(child: _SlotHead('A')),
                    Expanded(child: _SlotHead('N')),
                  ]),
              const SizedBox(height: 3),
              const Divider(height: 1, thickness: 0.8, color: kBorder),
              const SizedBox(height: 3),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                Expanded(child: _SlotVal(dose[0])),
                Expanded(child: _SlotVal(dose[1])),
                Expanded(child: _SlotVal(dose[2])),
              ]),
            ]),
          ),
        ),
        SizedBox(width: c3,
          child: Text(med.timing ?? '-',
              textAlign: TextAlign.center, maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, color: kTextPrimary)),
        ),
        SizedBox(width: c4,
          child: Text(med.duration ?? '-',
              textAlign: TextAlign.center, maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: kTextPrimary)),
        ),
      ]),
    );
  }

  Widget _card({required Widget child}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: kBorder),
      boxShadow: const [BoxShadow(color: Color(0x07000000),
          blurRadius: 6, offset: Offset(0, 2))],
    ),
    child: child,
  );

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: kTextSecondary)),
        const SizedBox(width: 12),
        Flexible(child: Text(value, textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                color: kTextPrimary))),
      ],
    ),
  );

  Widget _divider() => const Divider(height: 1, color: kBorder);

  // Consent for this visit: print/share the form, then upload the signed paper.
  Widget _consentCard(PatientPrescription rx) {
    final me = ref.watch(doctorLoginViewModelProvider);
    final doctor = me.phoneCheckResult.valueOrNull;
    final visit = _appointmentId;
    // the dentist's notes are "Label: value" lines; the amount stays off the consent
    final notes = splitClinicalNotes(rx.clinicalNotes ?? '');
    final sheet = {for (final (l, v) in notes.caseSheet) l: v};
    return ConsentFormCard(
      key: ValueKey('consent$visit'),
      appointmentId: visit,
      openForm: () => ConsentFormScreen(
        doctorId: me.doctorId ?? 0,
        specialization: doctor == null || doctor.isEmpty ? null : doctor.first.specialization,
        patientName: widget.patientName,
        patientAge: widget.patientAge,
        patientGender: widget.patientGender,
        visitId: '${widget.patientId}_$visit',
        appointmentId: visit,
        caseInfo: {
          'Symptoms': rx.symptoms ?? '',
          'Diagnosis': rx.diagnosis ?? '',
          'Medical history': sheet['Medical history'] ?? '',
          'Findings': sheet['Findings'] ?? '',
          'Tests': rx.investigation ?? '',
          'Treatment': [sheet['Treatment plan'] ?? '', notes.visitValue('Work details'), notes.other].where((s) => s.isNotEmpty).join(', '),
          'Tooth no': notes.visitValue('Tooth no'),
          'Working length': notes.visitValue('Working length'),
        },
      ),
    );
  }

  // Reports attached to this prescription (AI summaries); key = prescription so
  // up/down visit navigation reloads it.
  Widget _reportsTile(PatientPrescription rx) => PrescriptionReportsTile(
        key: ValueKey(rx.prescriptionId),
        prescriptionId: rx.prescriptionId,
        patientId: rx.patientId,
        userType: rx.userType,
        patientName: rx.patientName,
        isPatient: false,
      );

  // ── Section header — matches PatientListScreen _SectionHeader ─────
  Widget _sectionHeader(String title, {String? badge}) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Row(children: [
        Container(width: 3, height: 14,
            decoration: BoxDecoration(color: kPrimary, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 7),
        Text(title, style: const TextStyle(
            fontSize: 13, fontWeight: FontWeight.w700, color: kTextPrimary)),
      ]),
      if (badge != null)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: kPrimaryLighter, borderRadius: BorderRadius.circular(20),
            border: Border.all(color: kPrimaryLight),
          ),
          child: Text(badge, style: const TextStyle(
              fontSize: 11, fontWeight: FontWeight.w700, color: kPrimaryDark)),
        ),
    ],
  );

  Widget _gap(double h) => SizedBox(height: h);
}

class _SlotHead extends StatelessWidget {
  final String text; const _SlotHead(this.text);
  @override Widget build(BuildContext context) => Text(text,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: kTextMuted));
}

class _SlotVal extends StatelessWidget {
  final String text; const _SlotVal(this.text);
  @override Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown, alignment: Alignment.center,
        child: Text(text, textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 12, fontWeight: FontWeight.w700, color: kTextPrimary)));
}