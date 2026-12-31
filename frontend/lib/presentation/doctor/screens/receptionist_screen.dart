import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/core/storage/token_storage.dart';
import 'package:qless/domain/models/doctor_details.dart';
import 'package:qless/domain/models/receptionist_model.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';
import 'package:qless/presentation/shared/widgets/skeleton.dart';

// ── Colour tokens ─────────────────────────────────────────────────────────────
const _kPrimary       = Color(0xFF26C6B0);
const _kPrimaryLight  = Color(0xFFD9F5F1);
const _kTextPrimary   = Color(0xFF2D3748);
const _kTextSecondary = Color(0xFF718096);
const _kTextMuted     = Color(0xFFA0AEC0);
const _kBorder        = Color(0xFFEDF2F7);
const _kError         = Color(0xFFFC8181);
const _kRedLight      = Color(0xFFFEE2E2);
const _kSuccess       = Color(0xFF68D391);
const _kGreenLight    = Color(0xFFDCFCE7);
const _kHairline      = Color(0xFFE8EEF1);
const _kCardBg        = Color(0xFFF7F8FA);
const LinearGradient _kGradient = LinearGradient(
  colors: [Color(0xFF4DD9C8), Color(0xFF2BB5A0)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

BoxDecoration _cardDec() => BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _kHairline),
    );

// ── Helpers ───────────────────────────────────────────────────────────────────
const _genderMap = {'Male': 1, 'Female': 2, 'Other': 3};
const _genderRev = {1: 'Male', 2: 'Female', 3: 'Other'};

String? _parseClinicId(String? value) {
  final cleaned = value?.trim();
  if (cleaned == null || cleaned.isEmpty ||
      cleaned.toLowerCase() == 'null' || cleaned == '0') {
    return null;
  }
  return cleaned;
}

String _initials(String? name) {
  if (name == null || name.trim().isEmpty) return '?';
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.length == 1) return parts[0][0].toUpperCase();
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}

// ════════════════════════════════════════════════════════════════════
//  LIST PAGE
// ════════════════════════════════════════════════════════════════════
class ReceptionistPage extends ConsumerStatefulWidget {
  const ReceptionistPage({super.key});

  @override
  ConsumerState<ReceptionistPage> createState() => _ReceptionistPageState();
}

class _ReceptionistPageState extends ConsumerState<ReceptionistPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(_loadList);
  }

  String? get _clinicId {
    final doctorState = ref.read(doctorLoginViewModelProvider);
    final doctorClinicId = doctorState.clinicId;
    final receptionistClinicId =
        ref.read(receptionistLoginViewModelProvider).clinicId;
    final phoneCheckClinicId = doctorState.phoneCheckResult.maybeWhen(
      data: (list) => list.isNotEmpty ? list.first.clinicId : null,
      orElse: () => null,
    );
    return _parseClinicId(
      doctorClinicId ?? receptionistClinicId ?? phoneCheckClinicId,
    );
  }

  Future<void> _loadList() async {
    int? doctorId = ref.read(doctorLoginViewModelProvider).doctorId;
    if (doctorId == null) {
      // State may not yet be loaded — fall back to TokenStorage directly.
      final stored = await TokenStorage.getValue('doctor_id');
      doctorId = int.tryParse(stored ?? '');
    }
    if (doctorId == null) return;
    await ref
        .read(receptionistLoginViewModelProvider.notifier)
        .fetchReceptionistList(doctorId);
  }

  void _goAdd() async {
    final result = await Navigator.push<ReceptionistApiModel>(
      context,
      MaterialPageRoute(
        builder: (_) => AddReceptionistPage(clinicId: _clinicId),
      ),
    );
    if (result != null) _loadList();
  }

  void _goEdit(List<ReceptionistApiModel> list, int i) async {
    final result = await Navigator.push<ReceptionistApiModel>(
      context,
      MaterialPageRoute(
        builder: (_) => AddReceptionistPage(
          existing: list[i],
          clinicId: _clinicId,
        ),
      ),
    );
    if (result != null) _loadList();
  }

  String _dmy(DateTime d) => '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

  // "Mark as left", as in the hotel app: the last day worked, then they are removed and the last month is
  // paid pro rata.
  void _confirmDelete(List<ReceptionistApiModel> list, int i) {
    final r = list[i];
    var lastDay = DateTime.now();

    Future<void> markLeft() async {
      if (r.recepId == null) return;
      String? error;
      if (r.clinicId != null && r.clinicId!.isNotEmpty) {
        try {
          final dio = await ref.read(dioProvider.future);
          await dio.post('doctor/payroll/left', data: {
            'clinic_id': r.clinicId, 'recep_id': r.recepId,
            'date': '${lastDay.year}-${lastDay.month.toString().padLeft(2, '0')}-${lastDay.day.toString().padLeft(2, '0')}',
          });
        } catch (e) {
          error = 'Could not mark as left: $e';
        }
      } else {
        await ref.read(receptionistLoginViewModelProvider.notifier).deleteReceptionist(r.recepId!);
        error = ref.read(receptionistLoginViewModelProvider).error;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error ?? '${r.name ?? 'Receptionist'} marked as left.')));
      _loadList();
    }

    const ink = Color(0xFF16212E), muted = Color(0xFF78859A), label = Color(0xFF48566A), line = Color(0xFFDDE3EC);
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
        actionsPadding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
        title: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(color: const Color(0xFFFFF4D1), borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.warning_amber_rounded, color: ink),
          ),
          const SizedBox(width: 14),
          Expanded(child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Mark ${r.name ?? ''} as left',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ink)),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Pick their last day. Pay for that month is worked out from it.',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w400, color: muted)),
              ),
            ]),
          )),
        ]),
        content: StatefulBuilder(builder: (c, set) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Last day', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: label)),
          const SizedBox(height: 6),
          InkWell(
            onTap: () async {
              final d = await showDatePicker(context: c, initialDate: lastDay, firstDate: DateTime(2015), lastDate: DateTime.now());
              if (d != null) set(() => lastDay = d);
            },
            child: InputDecorator(
              decoration: InputDecoration(
                isDense: true, filled: true, fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: line)),
              ),
              child: Text(_dmy(lastDay)),
            ),
          ),
        ])),
        actions: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: label, side: const BorderSide(color: line),
                minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 22),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFFC107), foregroundColor: ink,
                minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 22),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            onPressed: () {
              Navigator.pop(dialogCtx);
              markLeft();
            },
            child: const Text('Save')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final receptionistList =
        ref.watch(receptionistLoginViewModelProvider).receptionistList;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        // ── Header ──────────────────────────────────────────────────────────
        Container(
          decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(bottom: BorderSide(color: Color(0xFFEDF2F7)))),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Row(children: [
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(color: _kPrimaryLight, borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: _kPrimary),
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Receptionists',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kTextPrimary)),
                    Text('Manage clinic staff access',
                        style: TextStyle(fontSize: 11, color: _kTextSecondary)),
                  ]),
                ),
                GestureDetector(
                  onTap: _goAdd,
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(gradient: _kGradient, borderRadius: BorderRadius.circular(10)),
                    alignment: Alignment.center,
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.add_rounded, size: 15, color: Colors.white),
                      SizedBox(width: 4),
                      Text('Add', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),

        // ── Body ────────────────────────────────────────────────────────────
        Expanded(
          child: receptionistList.when(
            loading: () => const SkeletonList(count: 4),
            error: (_, __) => _buildError(),
            data: (list) => list.isEmpty
                ? _buildEmpty()
                : RefreshIndicator(
                    color: _kPrimary,
                    onRefresh: _loadList,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 100),
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) => _buildCard(list, i),
                    ),
                  ),
          ),
        ),
      ]),
    );
  }

  Widget _buildEmpty() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 64, height: 64,
            decoration: BoxDecoration(color: _kPrimaryLight, borderRadius: BorderRadius.circular(20)),
            child: const Icon(Icons.people_outline_rounded, size: 30, color: _kPrimary),
          ),
          const SizedBox(height: 14),
          const Text('No Receptionists Added',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _kTextPrimary)),
          const SizedBox(height: 6),
          const Text('Tap "Add" to add your clinic receptionist.',
              style: TextStyle(fontSize: 12, color: _kTextSecondary)),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: _goAdd,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              decoration: BoxDecoration(gradient: _kGradient, borderRadius: BorderRadius.circular(12)),
              child: const Text('Add Receptionist',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
          ),
        ]),
      );

  Widget _buildError() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 64, height: 64,
            decoration: BoxDecoration(color: _kRedLight, borderRadius: BorderRadius.circular(20)),
            child: const Icon(Icons.error_outline_rounded, size: 30, color: _kError),
          ),
          const SizedBox(height: 14),
          const Text('Could Not Load Receptionists',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _kTextPrimary)),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: _loadList,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              decoration: BoxDecoration(gradient: _kGradient, borderRadius: BorderRadius.circular(12)),
              child: const Text('Try Again',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
          ),
        ]),
      );

  Widget _buildCard(List<ReceptionistApiModel> list, int i) {
    final r = list[i];
    final gender = _genderRev[r.genderId] ?? 'Other';
    final genderIcon = r.genderId == 1 ? Icons.male_rounded : Icons.female_rounded;
    final isActive = r.activeStatus == 1;

    return Container(
      decoration: _cardDec(),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(children: [
      Row(children: [
        // Avatar
        Container(
          width: 44, height: 44,
          decoration: const BoxDecoration(shape: BoxShape.circle, gradient: _kGradient),
          clipBehavior: Clip.antiAlias,
          child: Center(
            child: Text(_initials(r.name),
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
          ),
        ),
        const SizedBox(width: 12),

        // Name + contact + gender
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.name ?? '—',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _kTextPrimary)),
            const SizedBox(height: 3),
            Row(children: [
              const Icon(Icons.phone_outlined, size: 11, color: _kTextMuted),
              const SizedBox(width: 4),
              Text(r.mobileNo ?? '—', style: const TextStyle(fontSize: 11.5, color: _kTextSecondary)),
              const SizedBox(width: 10),
              Icon(genderIcon, size: 12, color: _kTextMuted),
              const SizedBox(width: 3),
              Text(gender, style: const TextStyle(fontSize: 11.5, color: _kTextSecondary)),
            ]),
          ]),
        ),

        // Active / Inactive badge
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: isActive ? _kGreenLight : _kRedLight,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(isActive ? 'Active' : 'Inactive',
              style: TextStyle(
                  fontSize: 9.5, fontWeight: FontWeight.w700,
                  color: isActive ? _kSuccess : _kError)),
        ),
        const SizedBox(width: 8),

        // Edit icon
        GestureDetector(
          onTap: () => _goEdit(list, i),
          child: Container(
            width: 30, height: 30,
            decoration: BoxDecoration(color: _kPrimaryLight, borderRadius: BorderRadius.circular(8)),
            child: const Icon(Icons.edit_outlined, size: 14, color: _kPrimary),
          ),
        ),
      ]),
      // Not a delete: asks the last day, then they leave the list and the last month is paid pro rata
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerRight,
        child: OutlinedButton.icon(
          onPressed: () => _confirmDelete(list, i),
          icon: const Icon(Icons.logout_rounded, size: 15),
          label: const Text('Mark as left', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF8A5A00),
            side: const BorderSide(color: Color(0xFFFFC107)),
            backgroundColor: const Color(0xFFFFF4D1),
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
      ]),
    );
  }
}

// ════════════════════════════════════════════════════════════════════
//  ADD / EDIT PAGE
// ════════════════════════════════════════════════════════════════════
class AddReceptionistPage extends ConsumerStatefulWidget {
  final ReceptionistApiModel? existing;
  final String? clinicId;

  const AddReceptionistPage({super.key, this.existing, this.clinicId});

  @override
  ConsumerState<AddReceptionistPage> createState() => _AddReceptionistPageState();
}

class _AddReceptionistPageState extends ConsumerState<AddReceptionistPage> {
  final _formKey     = GlobalKey<FormState>();
  final _nameCtrl    = TextEditingController();
  final _mobileCtrl  = TextEditingController();
  final _emailCtrl   = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _salaryCtrl  = TextEditingController();
  final _joinCtrl    = TextEditingController(); // 'Joined on', shown as dd-MM-yyyy
  String? _joinIso, _joinLoaded; // what is picked / what was saved before, as yyyy-MM-dd
  final Set<String> _clinics = {}; // clinics this person works in (asked only when the doctor has 2+)
  String _gender = 'Female';
  File?  _photo;
  bool   _saving = false;
  bool   _mobileChecking = false;
  bool?  _mobileExists;          // null=unchecked, true=exists, false=free
  Timer? _mobileDebounce;

  final _picker = ImagePicker();

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _nameCtrl.text    = e.name    ?? '';
      _mobileCtrl.text  = e.mobileNo ?? '';
      _emailCtrl.text   = e.email   ?? '';
      _addressCtrl.text = e.address ?? '';
      _gender           = _genderRev[e.genderId] ?? 'Female';
      _clinics.addAll(e.clinicIdList.isNotEmpty ? e.clinicIdList : [if (e.clinicId != null) e.clinicId!]);
      _loadSalary();
    } else if (widget.clinicId != null) {
      _clinics.add(widget.clinicId!); // the clinic chosen on Home is ticked first
    }
  }

  List<DoctorDetails> get _allClinics {
    final seen = <String>{};
    final list = ref.read(doctorLoginViewModelProvider).clinicsList?.maybeWhen(
          data: (l) => l, orElse: () => const <DoctorDetails>[]) ?? const <DoctorDetails>[];
    return [for (final c in list) if (c.clinicId != null && seen.add(c.clinicId!)) c];
  }

  // The staff list tells which clinic they are in; the payroll sheet holds the current salary.
  Future<Map<String, dynamic>?> _staffRow() async {
    final dio = await ref.read(dioProvider.future);
    final doctorId = ref.read(doctorLoginViewModelProvider).doctorId;
    final res = await dio.get('doctor/users/fetchReceptionistList/$doctorId');
    for (final r in (res.data as List)) {
      final m = Map<String, dynamic>.from(r as Map);
      if (m['mobile_no']?.toString() == _mobileCtrl.text.trim()) return m;
    }
    return null;
  }

  Future<void> _loadSalary() async {
    try {
      final row = await _staffRow();
      final ids = (row?['clinic_ids']?.toString() ?? '').split(',').where((x) => x.isNotEmpty);
      if (ids.isNotEmpty && mounted) setState(() { _clinics..clear()..addAll(ids); });
      final clinic = row?['clinic_id']?.toString();
      if (clinic == null || clinic.isEmpty) return;
      final dio = await ref.read(dioProvider.future);
      final n = DateTime.now();
      final res = await dio.get('doctor/payroll', queryParameters: {
        'clinic_id': clinic,
        'month': '${n.year}-${n.month.toString().padLeft(2, '0')}',
      });
      final mine = ((res.data as Map)['staff'] ?? (res.data as Map)['rows'] ?? []) as List;
      for (final r in mine) {
        if (r['recep_id'] == row!['recep_id']) {
          final v = num.tryParse('${r['monthly_salary']}') ?? 0;
          final j = r['joining_date']?.toString();
          if (mounted) {
            setState(() {
              if (v > 0) _salaryCtrl.text = v.toString().replaceFirst(RegExp(r'\.0+$'), '');
              if (j != null && j.length == 10) {
                _joinIso = _joinLoaded = j;
                _joinCtrl.text = '${j.substring(8)}-${j.substring(5, 7)}-${j.substring(0, 4)}';
              }
            });
          }
        }
      }
    } catch (_) {/* salary is optional; the form still works */}
  }

  Future<void> _pickJoined() async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_joinIso ?? '') ?? DateTime.now(),
      firstDate: DateTime(2015),
      lastDate: DateTime.now(),
    );
    if (d == null) return;
    setState(() {
      _joinIso = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      _joinCtrl.text = '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
    });
  }

  // Saves the salary after the receptionist exists. Returns a note to show when it could not be saved.
  Future<String?> _saveSalary() async {
    final text = _salaryCtrl.text.trim();
    final joinChanged = _joinIso != _joinLoaded;
    if (text.isEmpty && !joinChanged) return null;
    try {
      final row = await _staffRow();
      final clinic = row?['clinic_id']?.toString();
      if (row == null || clinic == null || clinic.isEmpty) {
        return 'Salary not saved: assign a clinic to this receptionist first, then set it again.';
      }
      final dio = await ref.read(dioProvider.future);
      await dio.put('doctor/payroll/salary', data: {
        'clinic_id': clinic, 'recep_id': row['recep_id'],
        if (text.isNotEmpty) 'monthly_salary': num.parse(text),
        if (joinChanged) 'joining_date': _joinIso ?? '',
      });
      return null;
    } catch (_) {
      return 'Receptionist saved, but the salary could not be saved. Set it in Ledgers → Staff salary.';
    }
  }

  @override
  void dispose() {
    _mobileDebounce?.cancel();
    _nameCtrl.dispose();
    _mobileCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _salaryCtrl.dispose();
    _joinCtrl.dispose();
    super.dispose();
  }


  // ── Mobile exist check ───────────────────────────────────────────────────
  String? _mobileExistMsg;

  void _checkMobile(String val) {
    _mobileDebounce?.cancel();
    if (_isEdit || val.length != 10) {
      if (_mobileExists != null || _mobileExistMsg != null) {
        setState(() { _mobileExists = null; _mobileExistMsg = null; });
      }
      return;
    }
    _mobileDebounce = Timer(const Duration(milliseconds: 800), () async {
      if (!mounted) return;
      setState(() { _mobileChecking = true; _mobileExists = null; _mobileExistMsg = null; });
      try {
        final results = await Future.wait([
          ref.read(receptionistLoginViewModelProvider.notifier).mobileExistReceptionist(val),
          ref.read(doctorLoginViewModelProvider.notifier).mobileExistDoctor(val),
        ]);
        if (!mounted) return;
        final recepExists  = results[0].isNotEmpty;
        final doctorExists = results[1].isNotEmpty;
        setState(() {
          _mobileChecking = false;
          _mobileExists   = recepExists || doctorExists;
          _mobileExistMsg = doctorExists
              ? 'Mobile number registered as Doctor'
              : recepExists
                  ? 'Mobile number already registered'
                  : null;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() { _mobileChecking = false; _mobileExists = null; _mobileExistMsg = null; });
      }
    });
  }

  // ── Photo picker ─────────────────────────────────────────────────────────
  void _pickPhoto() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Center(child: Container(width: 36, height: 4,
                decoration: BoxDecoration(color: _kBorder, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 14),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('Staff Photo',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _kTextPrimary)),
            ),
            const SizedBox(height: 4),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('Choose how to set the profile picture',
                  style: TextStyle(fontSize: 12, color: _kTextMuted)),
            ),
            const SizedBox(height: 14),
            _srcTile(ctx, Icons.camera_alt_outlined, _kPrimaryLight, _kPrimary,
                'Take a Photo', 'Use your camera', () async {
              Navigator.pop(ctx);
              final x = await _picker.pickImage(source: ImageSource.camera, imageQuality: 80);
              if (x != null && mounted) setState(() => _photo = File(x.path));
            }),
            const SizedBox(height: 8),
            _srcTile(ctx, Icons.photo_library_outlined, const Color(0xFFEDE9FE), const Color(0xFF9F7AEA),
                'Choose from Gallery', 'Pick from your photos', () async {
              Navigator.pop(ctx);
              final x = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
              if (x != null && mounted) setState(() => _photo = File(x.path));
            }),
            if (_photo != null) ...[
              const SizedBox(height: 8),
              _srcTile(ctx, Icons.delete_outline_rounded, _kRedLight, _kError,
                  'Remove Photo', 'Use initials instead', () {
                Navigator.pop(ctx);
                setState(() => _photo = null);
              }),
            ],
            const SizedBox(height: 4),
          ]),
        ),
      ),
    );
  }

  Widget _srcTile(BuildContext ctx, IconData icon, Color bg, Color fg,
      String label, String subtitle, VoidCallback onTap) =>
      InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: _kCardBg, borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _kBorder)),
          child: Row(children: [
            Container(width: 36, height: 36,
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: fg, size: 18)),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _kTextPrimary)),
              Text(subtitle, style: const TextStyle(fontSize: 11, color: _kTextMuted)),
            ]),
          ]),
        ),
      );

  // Which clinics this person works in. Not shown when the doctor has only one clinic.
  List<Widget> _clinicPicker() {
    final all = _allClinics;
    if (all.length < 2) return const [];
    return [
      const Align(
        alignment: Alignment.centerLeft,
        child: Text('Works in these clinics', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _kTextSecondary)),
      ),
      for (final c in all)
        CheckboxListTile(
          dense: true, contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
          value: _clinics.contains(c.clinicId),
          title: Text(c.clinicName ?? c.clinicId!, style: const TextStyle(fontSize: 13)),
          onChanged: (v) => setState(() => v == true ? _clinics.add(c.clinicId!) : _clinics.remove(c.clinicId)),
        ),
      const Padding(
        padding: EdgeInsets.fromLTRB(4, 0, 4, 0),
        child: Text('They will only see these clinics when they log in.', style: TextStyle(fontSize: 11, color: _kTextMuted)),
      ),
      const SizedBox(height: 12),
    ];
  }

  // ── Save ─────────────────────────────────────────────────────────────────
  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_isEdit && _mobileExists == true) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_mobileExistMsg ?? 'This mobile number is already registered.'),
        backgroundColor: _kError,
      ));
      return;
    }

    // Mobile exist check — only on add, not edit
    if (!_isEdit) {
      try {
        final exists = await ref
            .read(receptionistLoginViewModelProvider.notifier)
            .mobileExistReceptionist(_mobileCtrl.text.trim());
        if (!mounted) return;
        if (exists.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('This mobile number is already registered.'),
              backgroundColor: Color(0xFFFC8181),
            ),
          );
          return;
        }
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not verify mobile number. Please try again.'),
            backgroundColor: const Color(0xFFFC8181),
          ),
        );
        return;
      }
    }

    final multi = _allClinics.length > 1;
    if (multi && _clinics.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Select at least one clinic.'), backgroundColor: _kError));
      return;
    }
    setState(() => _saving = true);

    final doctorId = ref.read(doctorLoginViewModelProvider).doctorId;

    final model = ReceptionistApiModel(
      recepId:  widget.existing?.recepId,
      name:     _nameCtrl.text.trim(),
      mobileNo: _mobileCtrl.text.trim(),
      email:    _emailCtrl.text.trim(),
      address:  _addressCtrl.text.trim(),
      genderId: _genderMap[_gender] ?? 2,
      // New staff join the clinic chosen on Home (salary and stock are per clinic); an edit keeps their clinic.
      clinicId: _isEdit ? null : widget.clinicId,
      // sent only when there is a choice; with one clinic a new receptionist just gets it
      clinicIds: multi ? _clinics.join(',') : (_isEdit ? null : widget.clinicId),
      activeStatus: widget.existing?.activeStatus ?? 1,
      doctorId: doctorId,
    );

    try {
      await ref
          .read(receptionistLoginViewModelProvider.notifier)
          .addReceptionist(model, image: _photo);
      final error = ref.read(receptionistLoginViewModelProvider).error;
      if (!mounted) return;
      if (error == null) {
        final note = await _saveSalary();
        if (!mounted) return;
        if (note != null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
        }
        Navigator.pop(context, model);
      } else {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error)),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final initials = _nameCtrl.text.trim().isNotEmpty
        ? _initials(_nameCtrl.text.trim())
        : '?';

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        // Header
        Container(
          decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(bottom: BorderSide(color: Color(0xFFEDF2F7)))),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Row(children: [
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(color: _kPrimaryLight, borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: _kPrimary),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_isEdit ? 'Edit Receptionist' : 'Add Receptionist',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kTextPrimary)),
                    Text(_isEdit ? 'Update staff details' : 'Fill staff details below',
                        style: const TextStyle(fontSize: 11, color: _kTextSecondary)),
                  ]),
                ),
              ]),
            ),
          ),
        ),

        // Form
        Expanded(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 24, 14, 100),
              children: [
                // Photo
                Center(
                  child: GestureDetector(
                    onTap: _pickPhoto,
                    child: Stack(alignment: Alignment.bottomRight, children: [
                      Container(
                        width: 90, height: 90,
                        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: _kGradient),
                        clipBehavior: Clip.antiAlias,
                        child: _photo != null
                            ? Image.file(_photo!, fit: BoxFit.cover)
                            : Center(child: Text(initials,
                                style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800))),
                      ),
                      Container(
                        width: 26, height: 26,
                        decoration: BoxDecoration(
                            gradient: _kGradient, shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2)),
                        child: const Icon(Icons.camera_alt_rounded, size: 13, color: Colors.white),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 6),
                const Center(child: Text('Tap to add photo',
                    style: TextStyle(fontSize: 11, color: _kTextMuted))),
                const SizedBox(height: 24),

                // Personal Info
                _sectionLabel('Personal Info'),
                const SizedBox(height: 10),
                Container(
                  decoration: _cardDec(),
                  padding: const EdgeInsets.all(14),
                  child: Column(children: [
                    _field(ctrl: _nameCtrl, label: 'Full Name', hint: 'e.g. Priya Patil',
                        icon: Icons.person_outline_rounded, inputType: TextInputType.name,
                        textCap: TextCapitalization.words,
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'Name required' : null,
                        onChanged: (_) => setState(() {})),
                    const SizedBox(height: 12),
                    _field(ctrl: _mobileCtrl, label: 'Mobile Number', hint: '10-digit number',
                        icon: Icons.phone_outlined, inputType: TextInputType.phone,
                        formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                        onChanged: _checkMobile,
                        validator: (v) => (v == null || v.trim().length != 10) ? 'Valid 10-digit number required' : null),
                    if (!_isEdit) ...[
                      if (_mobileChecking)
                        const Padding(
                          padding: EdgeInsets.only(top: 6, left: 4),
                          child: Row(children: [
                            SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: _kTextMuted)),
                            SizedBox(width: 6),
                            Text('Checking…', style: TextStyle(fontSize: 11, color: _kTextMuted)),
                          ]),
                        ),
                      if (!_mobileChecking && _mobileExists == true)
                        Padding(
                          padding: const EdgeInsets.only(top: 6, left: 4),
                          child: Row(children: [
                            const Icon(Icons.cancel_rounded, size: 13, color: _kError),
                            const SizedBox(width: 5),
                            Text(_mobileExistMsg ?? 'Mobile number already registered',
                                style: const TextStyle(fontSize: 11, color: _kError, fontWeight: FontWeight.w600)),
                          ]),
                        ),
                      if (!_mobileChecking && _mobileExists == false)
                        const Padding(
                          padding: EdgeInsets.only(top: 6, left: 4),
                          child: Row(children: [
                            Icon(Icons.check_circle_rounded, size: 13, color: _kSuccess),
                            SizedBox(width: 5),
                            Text('Mobile number available', style: TextStyle(fontSize: 11, color: _kSuccess, fontWeight: FontWeight.w600)),
                          ]),
                        ),
                    ],
                    const SizedBox(height: 12),
                    _field(ctrl: _emailCtrl, label: 'Email Address (optional)', hint: 'staff@clinic.com',
                        icon: Icons.email_outlined, inputType: TextInputType.emailAddress,
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return null;
                          return RegExp(r'^[\w-.]+@([\w-]+\.)+[\w-]{2,}$').hasMatch(v.trim()) ? null : 'Invalid email';
                        }),
                  ]),
                ),

                const SizedBox(height: 16),

                // Other Details
                _sectionLabel('Other Details'),
                const SizedBox(height: 10),
                Container(
                  decoration: _cardDec(),
                  padding: const EdgeInsets.all(14),
                  child: Column(children: [
                    _field(ctrl: _addressCtrl, label: 'Address', hint: 'Street, City, District',
                        icon: Icons.location_on_outlined, inputType: TextInputType.streetAddress,
                        textCap: TextCapitalization.sentences, maxLines: 2),
                    const SizedBox(height: 12),
                    _field(ctrl: _salaryCtrl, label: 'Monthly salary (optional)', hint: 'e.g. 15000',
                        icon: Icons.currency_rupee_rounded, inputType: TextInputType.number,
                        formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)]),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(4, 6, 4, 0),
                      child: Text('One salary for this person, even if they work in more than one clinic. '
                          'Pay it once a month from Ledgers → Staff salary.',
                          style: TextStyle(fontSize: 11, color: _kTextMuted)),
                    ),
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: _pickJoined,
                      child: AbsorbPointer(
                        child: _field(ctrl: _joinCtrl, label: 'Joined on (optional)', hint: 'Pick the first day',
                            icon: Icons.event_outlined, readOnly: true),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(4, 6, 4, 0),
                      child: Text('Pay for the month they joined is worked out from this day. Leave empty if they joined long ago.',
                          style: TextStyle(fontSize: 11, color: _kTextMuted)),
                    ),
                    const SizedBox(height: 12),
                    ..._clinicPicker(),
                    DropdownButtonFormField<String>(
                      initialValue: _gender,
                      decoration: InputDecoration(
                        labelText: 'Gender',
                        prefixIcon: const Icon(Icons.wc_rounded, size: 17, color: _kTextMuted),
                        labelStyle: const TextStyle(fontSize: 12, color: _kTextSecondary),
                        filled: true, fillColor: _kCardBg,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kBorder)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kBorder)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kPrimary, width: 1.5)),
                      ),
                      style: const TextStyle(fontSize: 13, color: _kTextPrimary, fontWeight: FontWeight.w600),
                      dropdownColor: Colors.white,
                      items: ['Male', 'Female', 'Other']
                          .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                          .toList(),
                      onChanged: (v) { if (v != null) setState(() => _gender = v); },
                    ),
                  ]),
                ),

                const SizedBox(height: 28),

                // Save button
                SizedBox(
                  width: double.infinity, height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(width: 16, height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check_rounded, size: 16),
                    label: Text(_saving ? 'Saving…' : (_isEdit ? 'Update Receptionist' : 'Save Receptionist'),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _kPrimary, foregroundColor: Colors.white,
                      disabledBackgroundColor: _kPrimaryLight, elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _sectionLabel(String title) => Padding(
        padding: const EdgeInsets.only(left: 2),
        child: Row(children: [
          Container(width: 3, height: 12,
              decoration: BoxDecoration(gradient: _kGradient, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 7),
          Text(title, style: const TextStyle(
              fontSize: 11, fontWeight: FontWeight.w800, color: _kTextPrimary, letterSpacing: 0.3)),
        ]),
      );

  Widget _field({
    required TextEditingController ctrl,
    required String label,
    required String hint,
    required IconData icon,
    TextInputType inputType = TextInputType.text,
    TextCapitalization textCap = TextCapitalization.none,
    List<TextInputFormatter>? formatters,
    String? Function(String?)? validator,
    void Function(String)? onChanged,
    int maxLines = 1,
    bool readOnly = false,
  }) =>
      TextFormField(
        controller: ctrl,
        keyboardType: inputType,
        textCapitalization: textCap,
        inputFormatters: formatters,
        validator: validator,
        onChanged: onChanged,
        maxLines: maxLines,
        readOnly: readOnly,
        style: const TextStyle(fontSize: 14, color: Color(0xFF1A1D2E), fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          labelText: label, hintText: hint,
          prefixIcon: Icon(icon, size: 17, color: _kTextMuted),
          labelStyle: const TextStyle(fontSize: 12, color: _kTextSecondary),
          hintStyle: const TextStyle(fontSize: 12, color: _kTextMuted),
          filled: true, fillColor: _kCardBg,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kBorder)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kBorder)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kPrimary, width: 1.5)),
          errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kError)),
          focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kError, width: 1.5)),
        ),
      );
}
