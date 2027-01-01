import 'package:qless/core/clinical_notes.dart';
import 'dart:async';

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qless/core/drug_safety.dart';
import 'package:qless/core/feature_flags.dart';
import 'package:qless/core/navigation/navigator_key.dart';
import 'package:qless/core/network/dio_provider.dart' show dioProvider;
import 'package:qless/presentation/doctor/widgets/dental_visit_table.dart';
import 'package:qless/core/specializations.dart';
import 'package:qless/data/api/api_service.dart';
import 'package:qless/domain/models/available_slots.dart' show MonthSlotData;
import 'package:qless/domain/models/appointment_list.dart';
import 'package:qless/domain/models/appointment_request_model.dart';
import 'package:qless/domain/models/appointment_response_model.dart';
import 'package:qless/domain/models/clinic_stock.dart';
import 'package:qless/domain/models/medicine.dart';
import 'package:qless/domain/models/prescription.dart';
import 'package:qless/presentation/doctor/providers/doctor_repository_provider.dart';
import 'package:qless/presentation/doctor/providers/doctor_usecase_provider.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';
import 'package:qless/presentation/doctor/screens/doctor_prescription_history.dart';
import 'package:qless/presentation/doctor/screens/add_medicine_page.dart';
import 'package:qless/presentation/doctor/screens/consent_form_card.dart';
import 'package:qless/presentation/doctor/screens/consent_form_screen.dart';
import 'package:qless/presentation/shared/providers/connectivity_notifier.dart';
import 'package:qless/data/api/reports_api.dart' show MedicalReport, reportsApiProvider;
import 'package:qless/presentation/shared/reports/report_screens.dart' show ReportCaptureScreen, ReportDetailScreen;
import 'package:qless/presentation/shared/widgets/resize_handle.dart';
import 'package:qless/presentation/patient/screens/patient_prescription_list.dart' show PatientPrescription;
import 'package:qless/presentation/patient/screens/print_prescription_screen.dart' show PatientPrescriptionPdfScreen;
import 'package:qless/presentation/doctor/widgets/patient_photos_section.dart';
import 'package:qless/presentation/doctor/widgets/dental_history_card.dart';
import 'package:qless/presentation/doctor/widgets/dental_findings_card.dart';
import 'package:qless/presentation/doctor/widgets/derm_findings_card.dart';
import 'package:qless/presentation/doctor/widgets/derm_procedures_card.dart';
import 'package:qless/presentation/doctor/widgets/derm_photos_card.dart';
import 'package:qless/presentation/doctor/widgets/derm_investigation_card.dart';
import 'package:qless/presentation/doctor/widgets/skin_history_card.dart';
import 'package:qless/presentation/doctor/widgets/dental_investigation_card.dart';
import 'package:qless/presentation/doctor/widgets/treatment_plan_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'prescription_med_demos.dart';

// ════════════════════════════════════════════════════════════════════
//  DESIGN TOKENS — aligned with PatientListScreen
// ════════════════════════════════════════════════════════════════════
const kPrimary        = Color(0xFF26C6B0);
const kPrimaryDark    = Color(0xFF2BB5A0);
const kPrimaryLight   = Color(0xFFD9F5F1);
const kPrimaryLighter = Color(0xFFF2FCFA);
const _kGradFrom      = Color(0xFF4DD9C8);
const _kGradTo        = Color(0xFF2BB5A0);

const kTextPrimary   = Color(0xFF2D3748);
const kTextSecondary = Color(0xFF718096);
const kTextMuted     = Color(0xFFA0AEC0);

const kBorder  = Color(0xFFEDF2F7);
const kDivider = Color(0xFFE5E7EB);
const kBg      = Color(0xFFF7F8FA);
const kCardBg  = Colors.white;

const kSuccess     = Color(0xFF68D391);
const kGreenLight  = Color(0xFFDCFCE7);
const kGreenDark   = Color(0xFF276749);

const kError    = Color(0xFFFC8181);
const kRedLight = Color(0xFFFEE2E2);
const kRedDark  = Color(0xFFC53030);

const kAmberLight = Color(0xFFFEF3C7);
const kAmberDark  = Color(0xFF975A16);
const kWarning    = Color(0xFFF6AD55);

const kPurple      = Color(0xFF9F7AEA);
const kPurpleLight = Color(0xFFEDE9FE);
const kPurpleDark  = Color(0xFF6B46C1);

// ════════════════════════════════════════════════════════════════════
//  DEFAULT SYMPTOMS LIST
// ════════════════════════════════════════════════════════════════════
const List<String> kDefaultSymptoms = [
  'Fever', 'Cough', 'Cold', 'Headache', 'Body ache', 'Sore throat',
  'Vomiting', 'Nausea', 'Diarrhea', 'Constipation', 'Abdominal pain',
  'Chest pain', 'Breathlessness', 'Fatigue', 'Weakness', 'Dizziness',
  'Loss of appetite', 'Joint pain', 'Back pain', 'Skin rash', 'Itching',
  'Burning urination', 'Weight loss', 'Weight gain', 'Anxiety',
  'Insomnia', 'Ear pain', 'Eye redness', 'Runny nose', 'Sneezing',
];

const kInfo      = Color(0xFF3B82F6);
const kInfoLight = Color(0xFFDBEAFE);
const kInfoDark  = Color(0xFF1E40AF);

// ════════════════════════════════════════════════════════════════════
//  BREAKPOINTS
// ════════════════════════════════════════════════════════════════════
const _kTabletBreak  = 650.0;
const _kDesktopBreak = 1050.0;

// ════════════════════════════════════════════════════════════════════
//  MEDICINE TYPE
// ════════════════════════════════════════════════════════════════════
// Explicit ids = Medicine_Type.medicine_type_id (ids 10-12 are unused on purpose: do not renumber).
// Types 13-23 reuse the tablet / lotions form + DB columns (see `base`); Orals items use tablet.
enum MedicineType {
  tablet(1), syrups(2), drops(3), injections(4), lotions(5), inhalers(6), sprays(7), powders(8), consumables(9),
  serums(13), sunscreen(14), faceWash(15), shampoo(16), soaps(17), lipBalm(18), hairColour(19),
  moisturiser(20), nightCream(21), hairCare(22), dermaRange(23);

  const MedicineType(this.typeId);
  final int typeId;
}

extension MedTypeX on MedicineType {
  /// Form + DB columns this type reuses, so no backend/column change is needed.
  MedicineType get base => switch (this) {
        MedicineType.serums ||
        MedicineType.sunscreen || MedicineType.faceWash || MedicineType.shampoo ||
        MedicineType.soaps || MedicineType.lipBalm || MedicineType.hairColour ||
        MedicineType.moisturiser || MedicineType.nightCream ||
        MedicineType.hairCare || MedicineType.dermaRange =>
          MedicineType.lotions,
        _ => this,
      };

  String get label => const {

    MedicineType.serums: 'Serums',
    MedicineType.sunscreen: 'Sunscreen', MedicineType.faceWash: 'Face Wash',
    MedicineType.shampoo: 'Shampoo', MedicineType.soaps: 'Soaps',
    MedicineType.lipBalm: 'Lip Balm', MedicineType.hairColour: 'Hair Colour',
    MedicineType.moisturiser: 'Moisturiser',
    MedicineType.nightCream: 'Night Cream', MedicineType.hairCare: 'Hair Care',
    MedicineType.dermaRange: 'Derma Range',
    MedicineType.tablet:    'Tablet',
    MedicineType.syrups:     'Syrups',
      MedicineType.drops:     'Drops',
    MedicineType.injections: 'Injections',
    MedicineType.lotions:    'Lotions',
     MedicineType.inhalers:  'Inhalers',
    MedicineType.sprays:     'Sprays',
    MedicineType.powders:   'Powders',
    MedicineType.consumables: 'Consumables',
   

  }[this]!;

  IconData get icon => const {

    MedicineType.serums: Icons.colorize_rounded,
    MedicineType.sunscreen: Icons.wb_sunny_rounded, MedicineType.faceWash: Icons.face_rounded,
    MedicineType.shampoo: Icons.shower_rounded, MedicineType.soaps: Icons.soap_rounded,
    MedicineType.lipBalm: Icons.brush_rounded, MedicineType.hairColour: Icons.palette_rounded,
    MedicineType.moisturiser: Icons.water_drop_outlined,
    MedicineType.nightCream: Icons.bedtime_rounded, MedicineType.hairCare: Icons.content_cut_rounded,
    MedicineType.dermaRange: Icons.healing_rounded,
    MedicineType.tablet:    Icons.medication_rounded,
    MedicineType.syrups:     Icons.local_drink_rounded,
      MedicineType.drops:     Icons.water_drop_rounded,
    MedicineType.injections: Icons.vaccines_rounded,
  
    MedicineType.lotions:    Icons.soap_rounded,
     MedicineType.inhalers:  Icons.air_rounded,
    MedicineType.sprays:     Icons.air_rounded,
    MedicineType.powders:   Icons.grain_rounded,
    MedicineType.consumables: Icons.medical_services_rounded,
   
  }[this]!;

  Color get color => const {

    MedicineType.serums: Color(0xFFF59E0B),
    MedicineType.sunscreen: Color(0xFFEAB308), MedicineType.faceWash: Color(0xFF38BDF8),
    MedicineType.shampoo: Color(0xFF6366F1), MedicineType.soaps: Color(0xFF84CC16),
    MedicineType.lipBalm: Color(0xFFF43F5E), MedicineType.hairColour: Color(0xFF8B5CF6),
    MedicineType.moisturiser: Color(0xFF0EA5E9),
    MedicineType.nightCream: Color(0xFF475569), MedicineType.hairCare: Color(0xFF7C3AED),
    MedicineType.dermaRange: Color(0xFFEF4444),
    MedicineType.tablet:    Color(0xFF26C6B0),
    MedicineType.syrups:     Color(0xFF9F7AEA),
        MedicineType.drops:     Color(0xFF3B82F6),
    MedicineType.injections: Color(0xFF06B6D4),

    MedicineType.lotions:    Color(0xFF68D391),
        MedicineType.inhalers:  Color(0xFF1E40AF),
    MedicineType.sprays:     Color(0xFFF6AD55),
    MedicineType.powders:   Color(0xFF4DD9C8),
    MedicineType.consumables: Color(0xFF718096),

  }[this]!;

  Color get colorLight => const {

    MedicineType.serums: Color(0xFFFEF3C7),
    MedicineType.sunscreen: Color(0xFFFEF9C3), MedicineType.faceWash: Color(0xFFE0F2FE),
    MedicineType.shampoo: Color(0xFFE0E7FF), MedicineType.soaps: Color(0xFFECFCCB),
    MedicineType.lipBalm: Color(0xFFFFE4E6), MedicineType.hairColour: Color(0xFFEDE9FE),
    MedicineType.moisturiser: Color(0xFFE0F2FE),
    MedicineType.nightCream: Color(0xFFE2E8F0), MedicineType.hairCare: Color(0xFFEDE9FE),
    MedicineType.dermaRange: Color(0xFFFEE2E2),
    MedicineType.tablet:    Color(0xFFD9F5F1),
    MedicineType.syrups:     Color(0xFFEDE9FE),
     MedicineType.drops:     Color(0xFFDBEAFE),
    MedicineType.injections: Color(0xFFCFFAFE),
   
    MedicineType.lotions:    Color(0xFFDCFCE7),
        MedicineType.inhalers:  Color(0xFFEBF8FF),
    MedicineType.sprays:     Color(0xFFFEF3C7),
    MedicineType.powders:   Color(0xFFE0F2F1),
    MedicineType.consumables: Color(0xFFEDF2F7),

  }[this]!;

  Color get colorDark => const {

    MedicineType.serums: Color(0xFFB45309),
    MedicineType.sunscreen: Color(0xFFA16207), MedicineType.faceWash: Color(0xFF0369A1),
    MedicineType.shampoo: Color(0xFF4338CA), MedicineType.soaps: Color(0xFF4D7C0F),
    MedicineType.lipBalm: Color(0xFFBE123C), MedicineType.hairColour: Color(0xFF6D28D9),
    MedicineType.moisturiser: Color(0xFF0369A1),
    MedicineType.nightCream: Color(0xFF334155), MedicineType.hairCare: Color(0xFF5B21B6),
    MedicineType.dermaRange: Color(0xFFB91C1C),
    MedicineType.tablet:    Color(0xFF2BB5A0),
    MedicineType.syrups:     Color(0xFF6B46C1),
        MedicineType.drops:     Color(0xFF1E40AF),
    MedicineType.injections: Color(0xFF0E7490),

    MedicineType.lotions:    Color(0xFF276749),
      MedicineType.inhalers:  Color(0xFF2D3748),
    MedicineType.sprays:     Color(0xFF975A16),
    MedicineType.powders:   Color(0xFF1A5643),
    MedicineType.consumables: Color(0xFF2D3748),
  
  }[this]!;

}

// ════════════════════════════════════════════════════════════════════
//  PICKER OPTIONS
// ════════════════════════════════════════════════════════════════════
const _kDosageOpts = {
  'tablet':    ['0', '¼', '½', '¾', '1', '1½', '2', '3'],
  'syrups':     ['0', '2.5ml', '5ml', '7.5ml', '10ml', '15ml', '20ml'],
  'drops':     ['0', '1', '2', '3', '4', '5', '6'],
  'injections': ['0', '0.5', '1', '2', '4', '5', '10'],
  
  'lotions':    ['0', 'Apply', 'Thin layer', 'Thick layer'],
  'inhalers':  ['0', '1 puff', '2 puffs', '3 puffs', '4 puffs', '5 puffs'],
  'sprays':     ['0', '1 puff', '2 puffs', '3 puffs', '4 puffs'],
    'powders':   ['0', '½ tsp', '1 tsp', '1½ tsp', '2 tsp', '1 sachet', '2 sachets'],
  
};

// ════════════════════════════════════════════════════════════════════
//  MedicineEntry
// ════════════════════════════════════════════════════════════════════
class MedicineEntry {
    final GlobalKey cardKey = GlobalKey();
  bool hasError = false;
  MedicineType type;
  int?    medicineId;
  String? selectedName;
  String  searchText;
  String  dosage;
  String  frequency;
  String  duration;
  String  timing;
  String  injRoute;
  String  dropsApplication;
  String  lotionApplyArea;
  String  sprayUsage;
   String powderForm;
  String inhalerType;
  String inhalerTechnique;
  // Clinic stock: 'clinic' takes qtyGiven out of the clinic's stock,
  // 'outside' is bought at a medical shop.
  String source = 'outside';
  bool   administered = false; // injection given here (even if bought outside)
  String qtyGiven = '';
  String unitPrice = '';
  bool   qtyAuto = true;       // follow dosage × days until the doctor types a qty

  bool get fromClinic => source == 'clinic';

  /// Units to hand over: tablets = dose per day × days; anything else 1
  /// (a bottle, a vial, a tube). Empty when the days aren't known yet.
  String suggestedQty() {
    if (type != MedicineType.tablet) return '1';
    double slot(String s) {
      var v = 0.0;
      for (final f in const {'½': 0.5, '¼': 0.25, '¾': 0.75}.entries) {
        if (s.contains(f.key)) { v += f.value; s = s.replaceAll(f.key, ''); }
      }
      return v + (double.tryParse(s.trim()) ?? 0);
    }
    final perDay = dosage.split('-').fold<double>(0, (a, s) => a + slot(s));
    final n = int.tryParse(RegExp(r'\d+').firstMatch(duration)?.group(0) ?? '');
    if (n == null || perDay == 0) return '';
    final d = duration.toLowerCase();
    final days = d.contains('week') ? n * 7 : d.contains('month') ? n * 30 : n;
    final total = (perDay * days).ceil();
    return '$total';
  }

  MedicineEntry()
      : type             = MedicineType.tablet,
        medicineId       = null,
        selectedName     = null,
        searchText       = '',
        dosage           = '1-0-1',
        frequency        = '1-0-1',
        duration         = '',
        timing           = 'After Food',
        injRoute         = 'IV',
        dropsApplication = 'Eyes',
        lotionApplyArea  = '',
        sprayUsage       = 'Nasal',
        powderForm       = 'Loose Powder',    // NEW
        inhalerType      = 'MDI',              // NEW
        inhalerTechnique = 'Shake & Inhale';   // NEW

  PrescriptionMedicineModel toApiModel() => PrescriptionMedicineModel(
    medicineId:       medicineId,
    medicineTypeId:   type.typeId,
    frequency:        type.base == MedicineType.consumables || frequency.isEmpty ? null : frequency,
    duration:         duration.isEmpty  ? null : duration,
    timing:           type.base == MedicineType.lotions || type.base == MedicineType.consumables
                          ? null : (timing.isEmpty ? null : timing),
    source:               source,
    administeredAtClinic: type.base == MedicineType.injections && administered,
    qtyGiven:             fromClinic ? double.tryParse(qtyGiven) : null,
    unitPrice:            fromClinic ? double.tryParse(unitPrice) : null,
    tabletDosage:     type.base == MedicineType.tablet    ? (dosage.isEmpty ? null : dosage) : null,
    syrupDosageMl:    type.base == MedicineType.syrups     ? (dosage.isEmpty ? null : dosage) : null,
    injDosage:        type.base == MedicineType.injections ? (dosage.isEmpty ? null : dosage) : null,
    injRoute:         type.base == MedicineType.injections ? (injRoute.isEmpty ? null : injRoute) : null,
    dropsCount:       type.base == MedicineType.drops     ? (dosage.isEmpty ? null : dosage) : null,
    dropsApplication: type.base == MedicineType.drops     ? (dropsApplication.isEmpty ? null : dropsApplication) : null,
    lotionApplyArea:  type.base == MedicineType.lotions    ? (lotionApplyArea.isEmpty ? null : lotionApplyArea) : null,
    sprayPuffs:       type.base == MedicineType.sprays     ? (dosage.isEmpty ? null : dosage) : null,
    sprayUsage:       type.base == MedicineType.sprays     ? (sprayUsage.isEmpty ? null : sprayUsage) : null,
    lotionUsage:      type.base == MedicineType.lotions    ? (dosage.isEmpty ? null : dosage) : null,
 
   powderDosage: type.base == MedicineType.powders ? (dosage.isEmpty ? null : dosage) : null,
  powderForm:   type.base == MedicineType.powders ? (powderForm.isEmpty ? null : powderForm) : null,
  // Inhalers
  inhalerPuffs:     type.base == MedicineType.inhalers ? (dosage.isEmpty ? null : dosage) : null,
  inhalerType:      type.base == MedicineType.inhalers ? (inhalerType.isEmpty ? null : inhalerType) : null,
  inhalerTechnique: type.base == MedicineType.inhalers ? (inhalerTechnique.isEmpty ? null : inhalerTechnique) : null,
 
  );
}

// ════════════════════════════════════════════════════════════════════
//  SlotPickerField
// ════════════════════════════════════════════════════════════════════
class SlotPickerField extends StatefulWidget {
  final String label;
  final String subLabel;
  final String typeKey;
  final Color  accentColor;
  final String initialValue;
  final Map<String, List<String>> optsMap;
  final ValueChanged<String> onChanged;

  const SlotPickerField({
    super.key,
    required this.label,
    required this.subLabel,
    required this.typeKey,
    required this.accentColor,
    required this.initialValue,
    required this.optsMap,
    required this.onChanged,
  });

  @override
  State<SlotPickerField> createState() => _SlotPickerFieldState();
}

class _SlotPickerFieldState extends State<SlotPickerField> {
  bool _open = false;
  late List<String> _committed;

  List<String> get _opts => widget.optsMap[widget.typeKey] ?? widget.optsMap['tablet']!;

  @override
  void initState() { super.initState(); _committed = _parse(widget.initialValue); }

  @override
  void didUpdateWidget(SlotPickerField old) {
    super.didUpdateWidget(old);
    if (old.typeKey != widget.typeKey || old.initialValue != widget.initialValue) {
      setState(() => _committed = _parse(widget.initialValue));
    }
  }

  List<String> _parse(String v) {
    final parts = v.split('-');
    if (parts.length >= 3) return [parts[0], parts[1], parts[2]];
    final o   = _opts;
    final def = o.length > 1 ? o[1] : o[0];
    return [def, '0', def];
  }

  String get _display => _committed.join(' – ');

  void _onSet(List<String> vals) {
    setState(() { _committed = List.from(vals); _open = false; });
    widget.onChanged(vals.join('-'));
  }

  @override
  Widget build(BuildContext context) {
    final ac = widget.accentColor;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text(widget.label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: kTextSecondary, letterSpacing: 0.1)),
        const SizedBox(width: 4),
        Text('(${widget.subLabel})', style: const TextStyle(fontSize: 10, color: kTextMuted)),
      ]),
      const SizedBox(height: 5),
      GestureDetector(
        onTap: () => setState(() => _open = !_open),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: kBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _open ? ac : kBorder, width: _open ? 1.5 : 1.0),
          ),
          child: Row(children: [
       Expanded(child: Text(_display, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: kTextPrimary))),
            Icon(_open ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, color: kTextMuted, size: 18),
          ]),
        ),
      ),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: _open
            ? _InlineDrumPanel(
                key: ValueKey('${widget.typeKey}_${widget.label}'),
                opts: _opts, draft: List.from(_committed),
                accentColor: ac, onSet: _onSet,
                onDismiss: () => setState(() => _open = false),
              )
            : const SizedBox.shrink(),
      ),
    ]);
  }
}

// ════════════════════════════════════════════════════════════════════
//  _InlineDrumPanel
// ════════════════════════════════════════════════════════════════════
class _InlineDrumPanel extends StatefulWidget {
  final List<String> opts;
  final List<String> draft;
  final Color accentColor;
  final ValueChanged<List<String>> onSet;
  final VoidCallback onDismiss;

  const _InlineDrumPanel({
    super.key,
    required this.opts, required this.draft,
    required this.accentColor, required this.onSet, required this.onDismiss,
  });

  @override
  State<_InlineDrumPanel> createState() => _InlineDrumPanelState();
}

class _InlineDrumPanelState extends State<_InlineDrumPanel> {
  late List<String> _sel;

  @override
  void initState() { super.initState(); _sel = List.from(widget.draft); }

  @override
  Widget build(BuildContext context) {
    final ac = widget.accentColor;
    return Container(
      margin: const EdgeInsets.only(top: 5),
      decoration: BoxDecoration(
        color: kCardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ac.withValues(alpha: 0.22)),
        boxShadow: [BoxShadow(color: ac.withValues(alpha: 0.07), blurRadius: 14, offset: const Offset(0, 4))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: ac.withValues(alpha: 0.07),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
          ),
          child: Row(children: [
            Icon(Icons.tune_rounded, color: ac, size: 13),
            const SizedBox(width: 5),
            Text('Select per slot', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: ac)),
            const Spacer(),
            GestureDetector(onTap: widget.onDismiss,
                child: const Icon(Icons.close_rounded, color: kTextMuted, size: 15)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(children: [
            _slotLbl('Morning'), const SizedBox(width: 16),
            _slotLbl('Afternoon'), const SizedBox(width: 16),
            _slotLbl('Night'),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(child: _DrumPicker(opts: widget.opts, selected: _sel[0], accentColor: ac,
                onChanged: (v) => setState(() => _sel[0] = v))),
            Text('–', style: TextStyle(fontSize: 18, color: kTextMuted)),
            Expanded(child: _DrumPicker(opts: widget.opts, selected: _sel[1], accentColor: ac,
                onChanged: (v) => setState(() => _sel[1] = v))),
            Text('–', style: TextStyle(fontSize: 18, color: kTextMuted)),
            Expanded(child: _DrumPicker(opts: widget.opts, selected: _sel[2], accentColor: ac,
                onChanged: (v) => setState(() => _sel[2] = v))),
          ]),
        ),
        const Divider(height: 1, color: kBorder),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => widget.onSet(_sel),
              style: ElevatedButton.styleFrom(
                backgroundColor: ac, foregroundColor: Colors.white, elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Set', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ]),
    );
  }
Widget _slotLbl(String t) => Expanded(child: Text(t, textAlign: TextAlign.center,
   style: const TextStyle(fontSize: 13, color: Colors.black, fontWeight: FontWeight.w800)));
}

// ════════════════════════════════════════════════════════════════════
//  _DrumPicker
// ════════════════════════════════════════════════════════════════════
class _DrumPicker extends StatefulWidget {
  final List<String> opts;
  final String selected;
  final Color accentColor;
  final ValueChanged<String> onChanged;

  const _DrumPicker({required this.opts, required this.selected,
      required this.accentColor, required this.onChanged});

  @override
  State<_DrumPicker> createState() => _DrumPickerState();
}

class _DrumPickerState extends State<_DrumPicker> {
  late FixedExtentScrollController _ctrl;

  @override
  void initState() {
    super.initState();
    final idx = widget.opts.indexOf(widget.selected);
    _ctrl = FixedExtentScrollController(initialItem: idx < 0 ? 0 : idx);
  }

  @override
  void didUpdateWidget(_DrumPicker old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      final idx = widget.opts.indexOf(widget.selected);
      if (idx >= 0) {
        _ctrl.animateToItem(idx,
          duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    }
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final ac = widget.accentColor;
    return SizedBox(
      height: 110,
      child: Stack(alignment: Alignment.center, children: [
        Container(height: 36, margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(color: ac.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(7))),
        Positioned(top: 0, left: 0, right: 0, height: 37,
          child: IgnorePointer(child: Container(decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [kCardBg, kCardBg.withValues(alpha: 0)]),
          ))),
        ),
        Positioned(bottom: 0, left: 0, right: 0, height: 37,
          child: IgnorePointer(child: Container(decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter,
                colors: [kCardBg, kCardBg.withValues(alpha: 0)]),
          ))),
        ),
        ListWheelScrollView.useDelegate(
          controller: _ctrl, itemExtent: 37, diameterRatio: 1.8,
          physics: const FixedExtentScrollPhysics(),
          onSelectedItemChanged: (i) => widget.onChanged(widget.opts[i]),
          childDelegate: ListWheelChildBuilderDelegate(
            childCount: widget.opts.length,
            builder: (_, i) {
              final isSel = widget.opts[i] == widget.selected;
              return Center(child: Text(widget.opts[i], style: TextStyle(
                fontSize: isSel ? 18 : 13,
                fontWeight: isSel ? FontWeight.w700 : FontWeight.w400,
               color: isSel ? Colors.black : Colors.black54,
              )));
            },
          ),
        ),
      ]),
    );
  }
}

// ════════════════════════════════════════════════════════════════════
//  _CompleteDropdown — split action button
// ════════════════════════════════════════════════════════════════════
/// How the doctor finishes a patient, picked in the popup above the button.
enum _Finish { print, whatsapp, done }

class _CompleteDropdown extends StatefulWidget {
  final ValueChanged<_Finish> onNext;
  final ValueChanged<_Finish> onBack;
  /// Form check before the popup opens (shows its own error); false = stop.
  final bool Function() canFinish;
  const _CompleteDropdown({required this.onNext, required this.onBack, required this.canFinish});

  @override
  State<_CompleteDropdown> createState() => _CompleteDropdownState();
}

class _CompleteDropdownState extends State<_CompleteDropdown> {
  int _selected = 0;

  static const _options = [
    (icon: Icons.arrow_forward_rounded, label: 'Complete & Next'),
    (icon: Icons.arrow_back_rounded,    label: 'Complete & Back'),
  ];

  ValueChanged<_Finish> get _action => _selected == 0 ? widget.onNext : widget.onBack;

  /// Small popup just above the button: Print · WhatsApp · Done.
  Future<void> _askFinish(BuildContext buttonContext) async {
    if (!widget.canFinish()) return;
    final box = buttonContext.findRenderObject() as RenderBox;
    final overlay = Overlay.of(buttonContext).context.findRenderObject() as RenderBox;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    const menuHeight = 64.0;
    final choice = await showMenu<_Finish>(
      context: buttonContext,
      position: RelativeRect.fromLTRB(
        topLeft.dx, topLeft.dy - menuHeight - 8,
        overlay.size.width - topLeft.dx - box.size.width, overlay.size.height - topLeft.dy + 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: Colors.white,
      items: [_FinishRow(height: menuHeight)],
    );
    if (choice != null) _action(choice);
  }

  @override
  Widget build(BuildContext context) {
    final opt = _options[_selected];
    // Stretches to the bar's height so both halves line up with Skip & Next.
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: Builder(builder: (buttonContext) => ElevatedButton(
          onPressed: () => _askFinish(buttonContext),
          style: ElevatedButton.styleFrom(
            backgroundColor: kPrimary, foregroundColor: Colors.white, elevation: 0,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.only(
              topLeft: Radius.circular(10), bottomLeft: Radius.circular(10),
            )),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(opt.label, maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              const SizedBox(width: 6),
              Icon(opt.icon, size: 16),
            ]),
          ),
        )),
      ),
      Container(width: 1, color: Colors.white.withValues(alpha: 0.3)),
      PopupMenuButton<int>(
        onSelected: (v) => setState(() => _selected = v),
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        color: Colors.white,
        offset: const Offset(0, -110),
        itemBuilder: (_) => [
          _menuItem(0, Icons.arrow_forward_rounded, 'Complete & Next'),
          _menuItem(1, Icons.arrow_back_rounded,    'Complete & Back'),
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: const BoxDecoration(
            color: kPrimary,
            borderRadius: BorderRadius.only(
              topRight: Radius.circular(10), bottomRight: Radius.circular(10),
            ),
          ),
          child: const Icon(Icons.keyboard_arrow_up_rounded, color: Colors.white, size: 18),
        ),
      ),
    ]);
  }

  PopupMenuItem<int> _menuItem(int value, IconData icon, String label) {
    final isActive = _selected == value;
    return PopupMenuItem<int>(
      value: value,
      child: Row(children: [
        Icon(icon, size: 15, color: isActive ? kPrimary : kTextMuted),
        const SizedBox(width: 8),
        Text(label, style: TextStyle(
          fontSize: 13, fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
          color: isActive ? kPrimary : kTextPrimary,
        )),
        if (isActive) ...[
          const Spacer(),
          const Icon(Icons.check_rounded, size: 13, color: kPrimary),
        ],
      ]),
    );
  }
}

class _FinishRow extends PopupMenuEntry<_Finish> {
  @override
  final double height;
  const _FinishRow({required this.height});

  @override
  bool represents(_Finish? value) => false;

  @override
  State<_FinishRow> createState() => _FinishRowState();
}

class _FinishRowState extends State<_FinishRow> {
  Widget _btn(_Finish value, IconData icon, String label, Color color) => Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.pop(context, value),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 3),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => SizedBox(
        height: widget.height,
        width: 240,
        child: Row(children: [
          _btn(_Finish.print, Icons.print_rounded, 'Print', kPrimary),
          _btn(_Finish.whatsapp, Icons.chat_rounded, 'WhatsApp', kGreenDark),
          _btn(_Finish.done, Icons.check_circle_rounded, 'Done', kTextPrimary),
        ]),
      );
}

// ════════════════════════════════════════════════════════════════════
//  PrescriptionScreen
// ════════════════════════════════════════════════════════════════════
class PrescriptionScreen extends ConsumerStatefulWidget {
  final int     patientId;
  final int     doctorId;
  final int     userTypeId;
  final int     appointmentId;
  final String  patientName;
  final String? patientAge;
  final String? patientGender;
  final int?    queueNumber;
  final String  patientStatus;
  final String? symptoms;
  final String? clinicId;
  /// The session this patient belongs to. A doctor can have multiple queue
  /// sessions running the same day (e.g. two slot blocks), each with its own
  /// token numbering starting at 1 — without this, "Complete & Next" picks
  /// the lowest token number across ALL sessions and can jump back to the
  /// first patient of a different, unrelated session.
  final int?    queueId;

  const PrescriptionScreen({
    super.key,
    required this.patientId,
    required this.doctorId,
    required this.userTypeId,
    required this.appointmentId,
    required this.patientName,
    this.patientAge,
    this.patientGender,
    this.queueNumber,
    this.patientStatus = 'booked',
    this.symptoms,
    this.clinicId,
    this.queueId,
  });

  @override
  ConsumerState<PrescriptionScreen> createState() => _PrescriptionScreenState();
}

class _PrescriptionScreenState extends ConsumerState<PrescriptionScreen> with WidgetsBindingObserver {
  // Pane sizes, dragged by the user (desktop side columns, tablet left share).
  double _leftW = 300, _rightW = 260, _split = 4 / 9;
  final _sympCtrl = TextEditingController();
  final _diagCtrl = TextEditingController();
  final _clinCtrl = TextEditingController();
  // Dental case sheet (Dentist only). Saved as readable text in clinical_notes,
  // so no backend change; shortcut: not re-editable as structured fields, upgrade to a JSON column if needed.
  static const _medConditions = ['Hypertension', 'Diabetes', 'Asthma', 'Bleeding disorder', 'Pregnancy'];
  final _medChecked = <String>{};
  final _medHistCtrl = TextEditingController(); // saved "other" entries, comma-joined
  final _medAddCtrl = TextEditingController();  // the entry being typed

  final _dentHistCtrl = TextEditingController();
  // Structured medical + dental history, one copy per doctor and patient (dental_case_sheet).
  final _history = DentalHistory();
  String? _historyFrom; // set when the history was copied from an earlier visit
  final _findings = DentalFindings();
  final _invData = DentalInvestigation();

  /// Investigation: the dentist's X-ray / blood-test picker (written into [_invCtrl] as text), others keep the text box.
  /// Tablet / window: a dentist's Investigation starts folded under its title.
  Widget _investigationFold() => _isDentist
      ? _foldBox('inv', 'External findings', _invCtrl.text.trim(), _investigationSection(bare: true))
      : _isDerm
          // folded; the tests ticked here and the hair-fall tests in Findings are the same list
          ? _foldBox('inv', 'External findings', _derm.tests.join(', '), DermInvestigationCard(
              data: _derm,
              reports: _visitReports,
              onOpenReport: _viewReport,
              onDeleteReport: _deleteReport,
              onUpload: _scanReport,
              onChanged: () => setState(() => _invCtrl.text = _derm.tests.join(', ')),
            ))
          : _investigationSection();

  Widget _investigationSection({bool bare = false}) {
    if (!_isDentist) return _textSection('Investigation', _invCtrl, 'Tests advised — e.g. CBC, X-ray chest…');
    return DentalInvestigationCard(
      bare: bare,
      data: _invData,
      conditions: _history.conditionSet,
      reportCount: _visitReportIds.length,
      reports: _visitReports,
      onOpenReport: _viewReport,
      onDeleteReport: _deleteReport,
      onUpload: _scanReport,
      onChanged: () => setState(() => _invCtrl.text = _invData.toText()),
    );
  }

  void _openVisit(int appointmentId) => Navigator.push(context, MaterialPageRoute(builder: (_) => DoctorPrescriptionDetailScreen(
        appointmentId: appointmentId,
        patientId:     widget.patientId,
        patientName:   widget.patientName,
        patientAge:    widget.patientAge,
        patientGender: widget.patientGender,
      )));

  /// Latest 3 visits for "In QLess records": date, work done and what was paid.
  List<PastVisit> _pastVisits() => [
        for (final v in _visitRows.take(3))
          PastVisit(
            () { final t = DateTime.tryParse('${v['prescription_date'] ?? ''}'); return t == null ? '' : DateFormat('d MMM\nyyyy').format(t.toLocal()); }(),
            [noteField(v['clinical_notes'], 'Work details'), noteField(v['clinical_notes'], 'Treatment plan'), RegExp(r'Diagnosis: ([^(.]+)').firstMatch(noteField(v['clinical_notes'], 'Skin findings'))?[1]?.trim() ?? ''].firstWhere((t) => t.isNotEmpty, orElse: () => 'Visit').split('\n').first,
            v['amount'] == null ? '' : '₹${(v['amount'] as num).round()} ${v['payment_status'] == 'pending' ? 'due' : 'paid'}',
            appointmentId: (v['appointment_id'] as num?)?.toInt(),
            sections: {
              for (final l in const ['Findings', 'Medical history', 'Dental history', 'Treatment plan'])
                if (noteField(v['clinical_notes'], l).isNotEmpty) l: noteField(v['clinical_notes'], l),
            },
          ),
      ];

  final _plan = TreatmentPlan();

  /// "+ Add to plan" on a finding: one procedure on that tooth, never twice.
  void _addToPlan(String tooth, String procedure) {
    if (_plan.items.any((i) => i.tooth == tooth && i.procedure == procedure)) return;
    setState(() => _plan.add(tooth, procedure, surfaces: _findings.teeth[tooth]?.condition == 'Missing' ? '' : (_findings.teeth[tooth]?.surfaces ?? '')));
    _showSnack('Added to treatment plan: $tooth $procedure');
  }

  Widget _treatmentPlanSection({bool compact = false}) => TreatmentPlanCard(
        compact: compact,
        tableView: compact, // tablet / window (the compact one) gets the table
        plan: _plan, findings: _findings,
        completed: _treatmentDone,
        onCompleted: (v) => setState(() => _treatmentDone = v),
        onChanged: () => setState(_syncPlan),
        payMode: _payMode, onPayMode: (v) => setState(() => _payMode = v),
      );

  /// The plan drives the visit's text and its Amount (the plan's estimate), so the visit table and PDF still show Amount / Paid / Due.
  void _syncPlan() {
    _planCtrl.text = _plan.toText();
    _workCtrl.text = _plan.workToday; // the visit table's Work details and Tooth no come from what was worked on today
    _toothCtrl.text = _plan.teethToday;
    // dermatologist: the consultation fee is taken in full with the visit, on top of the procedures
    final consult = _isDerm && !_plan.isEmpty ? (num.tryParse(_consultCtrl.text.trim()) ?? 0) : 0;
    if (!_plan.isEmpty) _totalCtrl.text = (_plan.estimate + consult).round().toString();
    final today = _plan.paidToday + consult;
    _paidCtrl.text = today > 0 ? today.toString() : ''; // what was entered on the procedures becomes this visit's payment
  }

  String get _planText => _plan.isEmpty ? _planCtrl.text.trim() : _plan.toText();


  Future<void> _loadHistory() async {
    if (widget.patientId <= 0) return;
    try {
      final dio = ref.read(dioProvider).value;
      if (dio == null) return;
      final h = await DentalHistory.load(dio, widget.patientId, widget.userTypeId);
      final f = await DentalFindings.load(dio, widget.patientId, widget.userTypeId);
      final p = await TreatmentPlan.load(dio, widget.patientId, widget.userTypeId);
      if (!mounted) return;
      setState(() {
        if (h != null) {
          _history.fromJson(h.toJson());
          _historyFrom = h.savedAt == null ? 'earlier visit' : DateFormat('d MMM yyyy').format(h.savedAt!);
          if (_isDerm && h.skinFindings.isNotEmpty) { // last visit's Findings chart comes back, editable
            _derm.fromJson(h.skinFindings);
            _dermFindVer++; // rebuild the card so its text box shows the loaded note
            if (_derm.diagnosis.isNotEmpty) _diagCtrl.text = _derm.diagnosis.join(', ');
          }
        }
        if (f != null) _findings.fromRows(f.toRows());
        if (p != null) { _plan.items..clear()..addAll(p.items); _syncPlan(); }
      });
    } catch (_) {} // offline or first visit: the form starts empty
  }

  Future<void> _saveHistory() async {
    if (!_isDentist && !_isDerm) return;
    try {
      final dio = ref.read(dioProvider).value;
      if (dio == null) return;
      if (_isDerm) { // medical history and procedure packages carry over between visits
        _history.skinFindings = _treatmentDone ? {} : _derm.toJson(); // a closed case starts the next one with a clean chart
        await _history.save(dio, widget.patientId, widget.userTypeId); // saved even when empty, so removed findings stay removed
        await _plan.save(dio, widget.patientId, widget.userTypeId, completed: _treatmentDone);
        return;
      }
      if (!_history.isEmpty) await _history.save(dio, widget.patientId, widget.userTypeId);
      // saved even when empty: removing a finding must stick. A closed case starts the next one with a clean chart;
      // its findings stay in this visit's notes (Visit history).
      await (_treatmentDone ? DentalFindings() : _findings).save(dio, widget.patientId, widget.userTypeId);
      await _plan.save(dio, widget.patientId, widget.userTypeId, completed: _treatmentDone);
    } catch (_) {} // the visit is already saved; history is sent again on the next visit
  }
  final _findingsCtrl = TextEditingController();
  final _planCtrl = TextEditingController();
  final _toothCtrl = TextEditingController();
  final _workCtrl = TextEditingController();
  final _lengthCtrl = TextEditingController();
  final _advCtrl  = TextEditingController();
  final _invCtrl  = TextEditingController();
  final _sympKey  = GlobalKey();
  bool _symptomsError = false;
  bool _showSymptomSuggestions = false;
  final List<String> _symptomChips = [];
  DateTime? _followDate;
  TimeOfDay? _followTime; // optional; cancelling the time picker keeps date only

  /// Chips + any text still being typed, joined as "a, b, c".
  String get _symptomsText => [
        ..._symptomChips,
        if (_sympCtrl.text.trim().isNotEmpty) _sympCtrl.text.trim(),
      ].join(', ');

  void _commitSymptomText() {
    final parts = _sympCtrl.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty);
    for (final p in parts) {
      if (!_symptomChips.any((c) => c.toLowerCase() == p.toLowerCase())) _symptomChips.add(p);
    }
    _sympCtrl.clear();
  }
  final List<MedicineEntry> _meds = [];
  int _lastDoctorId = 0;
  late final ProviderSubscription<int?> _doctorIdSub;
  bool _isSubmitting = false;
  List<AppointmentList> _previousVisitsCache = const [];

  // @override
  // void initState() {
  //   super.initState();
  //   _doctorIdSub = ref.listenManual<int?>(
  //     doctorLoginViewModelProvider.select((s) => s.doctorId),
  //     (_, next) => _maybeFetchMedicines(next ?? 0),
  //   );
  //   WidgetsBinding.instance.addPostFrameCallback((_) {
  //     if (mounted) _maybeFetchMedicines(widget.doctorId);
  //   });
  // }

  @override
  void initState() {
    super.initState();
    Future.wait([loadPaneSize('rx_left_width'), loadPaneSize('rx_right_width'), loadPaneSize('rx_tablet_split')])
        .then((v) {
      if (mounted) setState(() { _leftW = v[0] ?? _leftW; _rightW = v[1] ?? _rightW; _split = v[2] ?? _split; });
    });
    if (widget.symptoms != null && widget.symptoms!.trim().isNotEmpty) {
      _sympCtrl.text = widget.symptoms!.trim();
      _commitSymptomText();
    }
 
    _doctorIdSub = ref.listenManual<int?>(
      doctorLoginViewModelProvider.select((s) => s.doctorId),
      (_, next) => _maybeFetchMedicines(next ?? 0),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeFetchMedicines(widget.doctorId);
    });
    // Fresh balances: the Medicines tab may hold an older copy of the stock.
    Future.microtask(() => ref.invalidate(clinicStockProvider(widget.clinicId)));
    _fetchPreviousVisits();
    _fetchPrevCaseSheet();
    _loadHistory();
    FocusManager.instance.addListener(_onFocusChanged);
    loadMedLayout().then((changed) { if (changed && mounted) setState(() {}); });
    WidgetsBinding.instance.addObserver(this);
  }

  // Dentist repeat visit: latest saved case sheet (first lines of clinical_notes) by this doctor.
  // shortcut: parsed from text and read-only; offline or API failure = treated as a first visit. Move to a
  // case_sheet column if the doctor needs to edit it.
  String? _prevCaseSheet;
  static const _caseLabels = ['Chief complaint:', 'Medical history:', 'Dental history:', 'Findings:'];

  // This doctor's past visits of the patient (newest first, with payment) — one call
  // feeds both the read-only case sheet and the Visit history table.
  List<Map<String, dynamic>> _visitRows = [];
  bool _visitsLoaded = false;
  bool get _newPatient => _visitsLoaded && _visitRows.isEmpty; // no earlier visit with this doctor: Findings opens by default

  Future<void> _fetchPrevCaseSheet() async {
    try {
      final rows = await loadPatientVisits(ref,
          doctorId: widget.doctorId, patientId: widget.patientId, userType: widget.userTypeId);
      // Newest first, so the first visit that carries a case sheet is the latest one.
      // A completed treatment starts a new case: its sheet and plan are not carried over.
      final current = currentCase(rows);
      String? sheet;
      for (final v in current) {
        final lines = ('${v['clinical_notes'] ?? ''}').split('\n').where((l) => _caseLabels.any(l.startsWith)).toList();
        if (lines.isNotEmpty) { sheet = lines.join('\n'); break; }
      }
      if (mounted) {
        setState(() {
          _visitRows = rows;
          _visitsLoaded = true;
          _prevCaseSheet = sheet;
          // Start from the last written plan; the doctor changes it for this visit. Never over typed text.
          final plan = current.map((v) => noteField(v['clinical_notes'], 'Treatment plan')).firstWhere((t) => t.isNotEmpty, orElse: () => '');
          if (_planCtrl.text.isEmpty && plan.isNotEmpty) {
            _planCtrl.text = plan;
          }
          // Medical history (diabetes, BP…) stays true in a new case too.
          if (sheet == null && _medChecked.isEmpty && _medHistCtrl.text.isEmpty) {
            _fillMedicalHistory(rows.map((v) => noteField(v['clinical_notes'], 'Medical history')).firstWhere((t) => t.isNotEmpty, orElse: () => ''));
          }
        });
      }
    } catch (_) {}
  }

  // Today's visit has its own card (all fields optional). Paid saves as a 'paid' cash payment, the date feeds follow-up.
  final _paidCtrl = TextEditingController();
  final _consultCtrl = TextEditingController(); // dermatologist: consultation fee next to the procedures
  String _payMode = 'cash'; // how Paid was paid (cash / upi / card / other)
  final _totalCtrl = TextEditingController(); // total charge of the work; Paid is what was paid today

  /// Past visits only; today's payment is in the treatment plan card.
  Widget _visitHistoryTable() => DentalVisitTable(
        rows: _visitRows,
        allVisits: true, // a past visit with only a date still gets its row
        general: !_isDentist,
        expandable: _isDentist,
        onOpen: (v) => _openVisit((v['appointment_id'] as num).toInt()),
      );

  // Doctor-wide, ALL-clinic history — deliberately bypasses the shared
  // appointmentViewModelProvider list, which is scoped to whichever single
  // clinic the doctor is currently active in. A patient's past visits with
  // this doctor may have happened at a different clinic, so this hits the
  // usecase directly with clinicId omitted instead of mutating the shared
  // provider's "current clinic" state.
  Future<void> _fetchPreviousVisits() async {
    try {
      List<AppointmentList> all;
      try {
        all = await ref.read(appointmentUsecaseProvider)
            .fetchPatientAppointments(widget.doctorId);
      } catch (_) {
        // Offline — fall back to visits already in the local cache (current
        // clinic, last 30 days) so the doctor still sees recent history.
        all = await ref.read(offlineQueueStoreProvider)
            .getCachedAppointments(widget.doctorId);
      }
      for (final a in all) {
        if (a.patientId == widget.patientId && (a.mobile ?? '').trim().length >= 10) {
          _patientMobile = a.mobile!.trim();
          break;
        }
      }
      if (!mounted) return;
      final visits = all.where((a) =>
          a.patientId == widget.patientId && (a.userType ?? 1) == widget.userTypeId &&
          a.appointmentId != widget.appointmentId &&
          (a.status?.toLowerCase().trim() ?? '') == 'completed').toList();
      visits.sort((a, b) {
        final da = DateTime.tryParse(a.appointmentDate ?? '');
        final db = DateTime.tryParse(b.appointmentDate ?? '');
        if (da == null || db == null) return 0;
        return db.compareTo(da);
      });
      setState(() => _previousVisitsCache = visits);
    } catch (_) {
      // Leave _previousVisitsCache as-is — the header history icon just won't show/refresh.
    }
  }

  void _openPreviousHistory(List<AppointmentList> visits) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => _PreviousHistoryPage(
      patientName: widget.patientName,
      visits: visits,
      onSelect: (a) => Navigator.push(context, MaterialPageRoute(builder: (_) => DoctorPrescriptionDetailScreen(
        appointmentId: a.appointmentId ?? 0,
        patientId:     widget.patientId,
        patientName:   widget.patientName,
        patientAge:    widget.patientAge,
        patientGender: widget.patientGender,
        queueNumber:   a.queueNumber,
        visits: [
          for (final v in visits)
            (appointmentId: v.appointmentId ?? 0, queueNumber: v.queueNumber),
        ],
        initialIndex: visits.indexOf(a).clamp(0, visits.length - 1),
      ))),
    )));
  }
 
  @override
  void dispose() {
    _sympCtrl.dispose(); _diagCtrl.dispose();
    _clinCtrl.dispose(); _advCtrl.dispose(); _invCtrl.dispose();
    _medHistCtrl.dispose(); _medAddCtrl.dispose(); _dentHistCtrl.dispose(); _findingsCtrl.dispose(); _planCtrl.dispose();
    _toothCtrl.dispose(); _workCtrl.dispose(); _lengthCtrl.dispose(); _paidCtrl.dispose(); _totalCtrl.dispose(); _consultCtrl.dispose();
    _doctorIdSub.close();
    FocusManager.instance.removeListener(_onFocusChanged);
    WidgetsBinding.instance.removeObserver(this);
    _kbTimer?.cancel();
    super.dispose();
  }

  // ── Keep the focused text box visible while the keyboard is up ──
  // One focus listener covers every field on the page. The scroll waits for
  // the keyboard to stop animating (didChangeMetrics fires every frame of
  // it); scrolling earlier gets clamped because the list hasn't shrunk yet.
  // It moves the page only as far as needed — a box already in view stays put.
  Timer? _kbTimer;

  double get _listPadBottom => 110;

  void _onFocusChanged() {
    final kbOpen = View.of(context).viewInsets.bottom > 0;
    // Keyboard already up (moving between fields): scroll now. Otherwise
    // didChangeMetrics re-arms this every frame until the keyboard settles.
    _scheduleScroll(Duration(milliseconds: kbOpen ? 50 : 700));
  }

  @override
  void didChangeMetrics() => _scheduleScroll(const Duration(milliseconds: 150));

  void _scheduleScroll(Duration delay) {
    _kbTimer?.cancel();
    _kbTimer = Timer(delay, _scrollFocusedFieldUp);
  }

  void _scrollFocusedFieldUp() {
    if (!mounted) return;
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null || !ctx.mounted || ctx.findAncestorWidgetOfExactType<EditableText>() == null) return;
    if (ModalRoute.of(ctx) != ModalRoute.of(context)) return; // e.g. a bottom sheet
    if (View.of(context).viewInsets.bottom == 0) return;      // keyboard closed
    // Only the vertical page list: Scrollable.ensureVisible would also slide
    // sideways scrollers (the medicine table) and cut the field off.
    var s = Scrollable.maybeOf(ctx);
    while (s != null && s.position.axis != Axis.vertical) {
      s = Scrollable.maybeOf(s.context);
    }
    final field = ctx.findRenderObject();
    final list = s?.context.findRenderObject();
    if (s == null || field is! RenderBox || list is! RenderBox) return;
    // Measured against the page list itself: position.ensureVisible() measures
    // against the field's NEAREST viewport — the table's sideways scroller —
    // and applied that horizontal offset to the page, throwing the field down.
    final pos = s.position;
    final top = field.localToGlobal(Offset.zero, ancestor: list).dy;
    final bottom = top + field.size.height;
    const margin = 16.0;
    // Smallest move that shows the whole box; none if it is already in view.
    final double delta = top < margin
        ? top - margin
        : bottom > pos.viewportDimension - margin
            ? bottom - (pos.viewportDimension - margin)
            : 0;
    if (delta == 0) return;
    final target = (pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    pos.animateTo(target, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }
  void _addMed() {
  setState(() => _meds.insert(0, MedicineEntry()));
}
  // Earlier visits' medicines (id|type|name|frequency|duration|timing, ';'-separated) with Running/Finished and a one-tap re-add.
  void _showPrevMeds() {
    final visits = [for (final v in _visitRows) if ('${v['med_lines'] ?? ''}'.isNotEmpty) v];
    showDialog<void>(context: context, builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 560),
        child: StatefulBuilder(builder: (ctx, setD) => Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 6, 0),
            child: Row(children: [
              const Expanded(child: Text('Previous medicines', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
              IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
            ]),
          ),
          Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            for (final v in visits) ...[
              Builder(builder: (_) {
                final d = DateTime.tryParse('${v['prescription_date']}')?.toLocal();
                return Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Text(d == null ? '' : DateFormat('d MMM yyyy').format(d),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: kTextMuted)),
                );
              }),
              for (final line in '${v['med_lines']}'.split(';')) Builder(builder: (_) {
                final p = line.split('|');
                if (p.length < 6) return const SizedBox.shrink();
                final n = int.tryParse(RegExp(r'\d+').firstMatch(p[4])?.group(0) ?? '');
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                  decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE2E8F0)), borderRadius: BorderRadius.circular(10)),
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p[2], style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                      Text([p[3], if (p[4].isNotEmpty) '${p[4]}${n != null && p[4].trim() == '$n' ? ' days' : ''}', p[5]].where((s) => s.isNotEmpty).join(' · '),
                          style: const TextStyle(fontSize: 12, color: kTextMuted)),
                    ])),
                    TextButton(
                      onPressed: () {
                        final t = int.tryParse(p[1]) ?? 1;
                        final e = MedicineEntry()
                          ..type = MedicineType.values.firstWhere((m) => m.typeId == t, orElse: () => MedicineType.tablet)
                          ..medicineId = int.tryParse(p[0])
                          ..selectedName = p[2]
                          ..dosage = p[3].isEmpty ? '1-0-1' : p[3]
                          ..frequency = p[3].isEmpty ? '1-0-1' : p[3]
                          ..duration = p[4]
                          ..timing = p[5].toLowerCase().contains('before') ? 'Before Food' : 'After Food';
                        setState(() => _meds.insert(0, e));
                        Navigator.pop(ctx);
                      },
                      child: const Text('Continue'),
                    ),
                  ]),
                );
              }),
            ],
          ])),
        ])),
      ),
    ));
  }
  // void _addMed() => setState(() => _meds.add(MedicineEntry()));
  void _delMed(int i) => setState(() => _meds.removeAt(i));

  void _maybeFetchMedicines(int doctorId) {
    if (doctorId == 0 || doctorId == _lastDoctorId) return;
    _lastDoctorId = doctorId;
    ref.read(doctorLoginViewModelProvider.notifier).fetchAllMedicines(doctorId);
  }

  /// [preset] skips the calendar (the 3 / 7 days chips); everything after the date is the same.
  Future<void> _pickDate({DateTime? preset}) async {
    final d = preset ?? await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 7)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
            colorScheme: const ColorScheme.light(primary: kPrimary)),
        child: child!,
      ),
    );
    if (d == null || !mounted) return;
    // Date only; a time comes from the free slots shown for that day.
    setState(() { _followDate = d; _followTime = null; });
    await _loadNextSlots();
    if (!mounted) return;
    await _askSlot();
    if (mounted && _nextClosedMsg != null) {
      final off = _nextDayOff;
      final change = await showDialog<bool>(
        context: context,
        barrierDismissible: !off,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          icon: const Icon(Icons.event_busy_rounded, color: Colors.orange, size: 36),
          title: Text(DateFormat('EEEE, d MMM yyyy').format(_followDate!), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          content: Text(off ? '$_nextClosedMsg\n\nPlease choose another date.' : '$_nextClosedMsg\n\nFollow-up date saved.',
              textAlign: TextAlign.center),
          actions: [
            Row(children: [
              if (!off) ...[
                Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Change date'))),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, off),
                  style: ElevatedButton.styleFrom(backgroundColor: kPrimaryDark, foregroundColor: Colors.white),
                  child: Text(off ? 'Choose another date' : 'OK'),
                ),
              ),
            ]),
          ],
        ),
      );
      if (!mounted) return;
      // A closed day is never kept: clear it, then reopen the picker.
      if (off) setState(() { _followDate = null; _followTime = null; _nextFree = []; _nextPick = null; _bookNext = false; _nextQueue = false; });
      if (change == true) await _pickDate();
    }
    if (mounted && _nextQueue && _nextPick == null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          icon: const Icon(Icons.event_available_rounded, color: kPrimary, size: 36),
          title: Text(DateFormat('EEEE, d MMM yyyy').format(_followDate!), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          content: Text(
            _nextFree.isEmpty
                ? 'This is a queue day. No time slot is needed: the patient joins the queue on this date.\n\nFollow-up date saved.'
                : 'This day also runs a queue. The patient can join it on the day without a booked time.',
            textAlign: TextAlign.center,
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(backgroundColor: kPrimaryDark, foregroundColor: Colors.white),
            child: const Text('OK'),
          )],
        ),
      );
    }
  }

  /// Dentist: after the date, offers that day's free slots (only when there are any), grouped by
  /// session. A time is only selected; "Book" confirms it (booked on save). "Save date only" keeps
  /// a plain follow-up date.
  Future<void> _askSlot() async {
    final date = _followDate;
    if (date == null || _nextFree.isEmpty) return;
    // Grouped by the time of each slot (not by session: one session can span the whole day).
    final byPart = <String, List<({int slotId, int mins})>>{};
    for (final f in [..._nextFree]..sort((a, b) => a.mins.compareTo(b.mins))) {
      final part = f.mins < 12 * 60 ? 'Morning' : (f.mins < 17 * 60 ? 'Afternoon' : 'Evening');
      (byPart[part] ??= []).add(f);
    }
    ({int slotId, int mins})? sel;
    final pick = await showDialog<({int slotId, int mins})>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 40, height: 40,
                  decoration: BoxDecoration(color: kPrimaryLight, borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.event_available_rounded, color: kPrimary),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Next appointment', style: TextStyle(fontSize: 12, color: kTextMuted, fontWeight: FontWeight.w600)),
                  Text(DateFormat('EEEE, d MMM yyyy').format(date),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: kTextPrimary)),
                ])),
              ]),
              const SizedBox(height: 14),
              const Divider(height: 1, color: kBorder),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final e in byPart.entries) ...[
                      Text(e.key,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kTextSecondary),
                      ),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final f in e.value)
                          GestureDetector(
                            onTap: () => setD(() => sel = f),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: sel == f ? kPrimaryDark : Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: sel == f ? kPrimaryDark : kBorder),
                              ),
                              child: Text(_fmtTimeOfDay(f.mins),
                                  style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600,
                                    color: sel == f ? Colors.white : kTextPrimary,
                                  )),
                            ),
                          ),
                      ]),
                      const SizedBox(height: 16),
                    ],
                  ]),
                ),
              ),
              const Divider(height: 1, color: kBorder),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Save date only'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: sel == null ? null : () => Navigator.pop(ctx, sel),
                    style: ElevatedButton.styleFrom(backgroundColor: kPrimaryDark, foregroundColor: Colors.white),
                    child: Text(sel == null ? 'Select a time' : 'Book ${_fmtTimeOfDay(sel!.mins)}'),
                  ),
                ),
              ]),
            ]),
          ),
        ),
      )),
    );
    if (!mounted) return;
    setState(() {
      _bookNext = pick != null;
      _nextPick = pick;
      _followTime = pick == null ? null : TimeOfDay(hour: pick.mins ~/ 60, minute: pick.mins % 60);
    });
  }

  // ── Optional: also book the next appointment (Dentist) ───────────────
  // Later days only have time-slot sessions (queues are today-only), so the doctor picks a free time.
  // Booked on save through walkInBook; today is excluded (the server may auto-start a same-day booking).
  bool _bookNext = false;
  List<({int slotId, int mins})> _nextFree = [];
  bool _nextQueue = false; // the chosen day also has a queue session
  String? _nextClosedMsg; // set only when the schedule loaded and the day has no queue and no free slot
  bool _nextDayOff = false; // that day is not a working day: the date is not accepted
  ({int slotId, int mins})? _nextPick;
  String? _patientMobile; // walkInBook needs it; read from this patient's appointments

  static int? _mins(String? t) {
    if (t == null || t.isEmpty) return null;
    final dt = DateTime.tryParse(t);
    if (dt != null) return dt.hour * 60 + dt.minute;
    final p = t.split(':');
    final h = int.tryParse(p[0]);
    return h == null ? null : h * 60 + (p.length > 1 ? (int.tryParse(p[1]) ?? 0) : 0);
  }

  static String _hhmm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  Future<void> _loadNextSlots() async {
    final date = _followDate;
    if (date == null) return;
    setState(() { _nextFree = []; _nextPick = null; _bookNext = false; _nextQueue = false; _nextClosedMsg = null; _nextDayOff = false; });
    var queue = false, dayOff = false;
    String? closedMsg;
    var free = <({int slotId, int mins})>[];
    try {
      if (DateUtils.dateOnly(date).isAfter(DateUtils.dateOnly(DateTime.now()))) {
        // Online: the live schedule and the taken slots. Offline: the schedule already cached on the phone
        // and no taken-slot info (the server refuses a taken slot when the queued booking syncs).
        final dio = ref.read(dioProvider).value;
        final api = dio == null ? null : ApiService(dio);
        var schedule = ref.read(doctorSettingsViewModelProvider).doctorSchedule;
        var booked = <MonthSlotData>[];
        if (api != null) {
          try {
            schedule = await api.getDoctorSchedule(widget.doctorId, clinicId: widget.clinicId);
            if (widget.clinicId != null) booked = await api.getBookedSlots(widget.doctorId, widget.clinicId!);
          } catch (_) {/* keep the cached schedule */}
        }
        if (schedule == null) throw Exception('no schedule');
        final dayName = const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][date.weekday - 1];
        final ds = DateFormat('yyyy-MM-dd').format(date);
        final taken = {for (final b in booked) if (b.bookingDate?.startsWith(ds) == true) _mins(b.startTime)};
        for (final d in schedule.schedule ?? []) {
          if (d.day != dayName || (d.isEnabled ?? 0) != 1) continue;
          for (final s in d.slots ?? []) {
            final mode = s.bookingMode ?? 0;
            if (mode == 1 || mode == 3) queue = true;
            final int step = (s.slotDuration ?? 0).toInt();
            final st = _mins(s.startTime), en = _mins(s.endTime);
            if (!(mode == 2 || mode == 3) || step <= 0 || st == null || en == null || s.slotId == null) continue;
            for (var m = st; m < en; m += step) {
              if (!taken.contains(m)) free.add((slotId: s.slotId!, mins: m));
            }
          }
        }
        if (!queue && free.isEmpty) {
          final open = (schedule.schedule ?? []).any((d) => d.day == dayName && (d.isEnabled ?? 0) == 1);
          dayOff = !open;
          closedMsg = open ? 'All appointment slots are booked on this day.' : 'The clinic is closed on this day.';
        }
      }
    } catch (_) {
      free = []; closedMsg = null; dayOff = false; // offline / failed: the date stays a plain follow-up date
    }
    if (mounted && _followDate == date) setState(() { _nextFree = free; _nextQueue = queue; _nextClosedMsg = closedMsg; _nextDayOff = dayOff; });
  }

  Future<void> _bookNextAppointment() async {
    final date = _followDate;
    if (!_bookNext || date == null) return;
    final pick = _nextPick;
    if (pick == null) { _showSnack('Next appointment not booked: select a time.', isError: true); return; }
    final mobile = _patientMobile;
    if (mobile == null) { _showSnack('Next appointment not booked: patient mobile not found.', isError: true); return; }
    try {
      // Same booking path as a walk-in: sent now when online, queued and synced later when offline.
      final resp = await ref.read(receptionistLoginViewModelProvider.notifier).walkInBook({
        'name': widget.patientName,
        'mobile_no': mobile,
        'doctor_id': widget.doctorId,
        'appointment_date': DateFormat('yyyy-MM-dd').format(date),
        'slot_id': pick.slotId,
        'start_time': '${_hhmm(pick.mins)}:00',
        'user_type': widget.userTypeId,
        'patient_id': widget.patientId,
        if (widget.clinicId != null) 'clinic_id': widget.clinicId,
      }, isOnline: ref.read(connectivityNotifierProvider).isOnline);
      if (resp.success != true) {
        _showSnack('Next appointment not booked: ${resp.message ?? 'try from the home screen'}', isError: true);
      }
    } catch (e) {
      _showSnack('Next appointment not booked: ${e.toString().replaceFirst('Exception: ', '')}', isError: true);
    }
  }

  String _fmtTimeOfDay(int m) => TimeOfDay(hour: m ~/ 60, minute: m % 60).format(context);

  String? _validate() {
    _commitSymptomText();
    final symptomsEmpty = _symptomChips.isEmpty && !_isDentist && !_isDerm; // a dentist's visit is described by findings and plan, no chief complaint
    MedicineEntry? badMed;
    for (final m in _meds) {
      m.hasError = m.selectedName == null || m.medicineId == null;
      badMed ??= m.hasError ? m : null;
    }
    _symptomsError = symptomsEmpty;

    // Given from clinic stock needs a quantity (and a clinic to take it from)
    final badQty = symptomsEmpty || badMed != null ? null : _meds.where((m) => m.fromClinic &&
        (widget.clinicId == null || !((double.tryParse(m.qtyGiven) ?? 0) > 0))).firstOrNull;
    if (badQty != null) {
      badQty.hasError = true;
      _foldOpen.add('med'); // the Medicines card may be folded: open it so the error is seen
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = badQty.cardKey.currentContext;
        if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250), alignment: 0.2);
      });
      return widget.clinicId == null
          ? 'Clinic not known for this visit — choose Medical shop for Medicine ${_meds.indexOf(badQty) + 1}'
          : 'Enter quantity given for Medicine ${_meds.indexOf(badQty) + 1}';
    }

    if (!symptomsEmpty && badMed == null) return null;

    if (badMed != null) _foldOpen.add('med');
    setState(() {});
    final key = symptomsEmpty ? _sympKey : badMed!.cardKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = key.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250), alignment: 0.2);
      }
    });

    return symptomsEmpty
        ? (_isDentist ? 'Please enter chief complaint' : 'Please enter symptoms')
        : 'Please select medicine name for Medicine ${_meds.indexOf(badMed!) + 1}';
  }

  String _todayApi() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  String? _ageString(String? dob) {
    if (dob == null || dob.trim().isEmpty) return null;
    final dt = DateTime.tryParse(dob.trim());
    if (dt == null) return null;
    final now = DateTime.now();
    int age = now.year - dt.year;
    if (now.month < dt.month || (now.month == dt.month && now.day < dt.day)) age--;
    return '$age y';
  }

  String? _followUpStr() {
    if (_followDate == null) return null;
    return '${_followDate!.year}-${_followDate!.month.toString().padLeft(2, '0')}-${_followDate!.day.toString().padLeft(2, '0')}';
  }

  PrescriptionModel _buildPrescription() => PrescriptionModel(
    patientId:     widget.patientId,
    doctorId:      widget.doctorId,
    symptoms:      _symptomsText.isEmpty && _isDerm ? _diagCtrl.text.trim() : _symptomsText,
    diagnosis:     _diagCtrl.text.trim(),
    clinicalNotes: _caseSheetText(),
    paidAmount:    double.tryParse(_paidCtrl.text.trim()),
    paymentMode:   _payMode,
    userType:      widget.userTypeId,
    appointmentId: widget.appointmentId,
    followUpDate:  _followUpStr(),
    followUpTime:  _followDate == null || _followTime == null ? null
        : '${_followTime!.hour.toString().padLeft(2, '0')}:${_followTime!.minute.toString().padLeft(2, '0')}',
    advice:        _advCtrl.text.trim().isEmpty ? null : _advCtrl.text.trim(),
    investigation: _invCtrl.text.trim().isEmpty ? null : _invCtrl.text.trim(),
    medicines:     _meds.map((e) => e.toApiModel()).toList(),
    clinicId:      widget.clinicId,
  );

  Future<AppointmentResponseModel?> _completeQueueAction() async {
    try {
      final isOnline = ref.read(connectivityNotifierProvider).isOnline;
      final isSkipped = widget.patientStatus.toLowerCase().trim() == 'skipped';
      final AppointmentResponseModel result;
      if (isSkipped) {
        result = await ref.read(appointmentViewModelProvider.notifier)
            .endSession(AppointmentRequestModel(
              doctorId:      widget.doctorId,
              appointmentId: widget.appointmentId,
              patientId:     widget.patientId,
              clinicId:      widget.clinicId,
            ), isOnline: isOnline);
      } else {
        result = await ref.read(appointmentViewModelProvider.notifier)
            .queueNext(AppointmentRequestModel(
              operation:       'QUEUE_NEXT',
              doctorId:        widget.doctorId,
              appointmentId:   widget.appointmentId,
              patientId:       widget.patientId,
              appointmentDate: _todayApi(),
              clinicId:        widget.clinicId,
              queueId:         widget.queueId,
            ), isOnline: isOnline);
      }
      if (result.success == true) return result;
      // Show user-friendly message — never expose raw SQL errors
      final raw = result.message ?? '';
      final friendly = (raw.contains('PRIMARY KEY') || raw.contains('duplicate key') || raw.contains('Violation'))
          ? 'Prescription saved. Queue could not advance — please refresh the home screen.'
          : raw.isNotEmpty ? raw : 'Queue action failed';
      _showSnack(friendly, isError: true);
      return null;
    } catch (e) {
      _showSnack('Prescription saved. Queue could not advance — please refresh.', isError: true);
      return null;
    }
  }

  Future<void> _handleNextPatient() async {
    debugPrint('[RxDebug] _handleNextPatient: start');
    final result = await _completeQueueAction();
    debugPrint('[RxDebug] _handleNextPatient: _completeQueueAction returned '
        'success=${result?.success} message=${result?.message}');
    // Deliberately NOT gated on `mounted` from here on — `State.mounted`
    // stays true while this widget is merely deactivated (e.g. a Navigator
    // transition already under way), so it can't be trusted to skip
    // navigation. All Navigator calls below go through the app-root
    // `navigatorKey` instead of `Navigator.of(context)`, so they work even
    // if this screen's own context is no longer attached to the tree.
    if (result == null) {
      debugPrint('[RxDebug] _handleNextPatient: result null, popping');
      // queueNext failed but prescription was already saved — navigate back
      // so the user isn't stuck on the prescription screen.
      await Future.delayed(const Duration(milliseconds: 600));
      navigatorKey.currentState?.pop();
      return;
    }

    // API explicitly says no more queue patients — go back to patient list
    final msg = result.message?.trim() ?? '';
    if (msg.toLowerCase().contains('no patient left')) {
      debugPrint('[RxDebug] _handleNextPatient: "no patient left", popping');
      _showSnack(msg, isError: false);
      await Future.delayed(const Duration(milliseconds: 300));
      navigatorKey.currentState?.pop();
      return;
    }

    final nextToken = result.data?.isNotEmpty == true ? result.data!.first.nextToken : null;

    debugPrint('[RxDebug] _handleNextPatient: fetching patient appointments…');
    await ref.read(appointmentViewModelProvider.notifier).fetchPatientAppointments(
        widget.doctorId,
        isOnline: ref.read(connectivityNotifierProvider).isOnline,
        clinicId: widget.clinicId);
    debugPrint('[RxDebug] _handleNextPatient: fetch done');

    final all = ref.read(appointmentViewModelProvider).patientAppointmentsList
        .maybeWhen(data: (l) => l, orElse: () => const <AppointmentList>[]);
    debugPrint('[RxDebug] _handleNextPatient: fetched ${all.length} appointments: '
        '${all.map((a) => '(id=${a.appointmentId},status=${a.status},queueId=${a.queueId},queueNum=${a.queueNumber})').join(', ')}');
    debugPrint('[RxDebug] _handleNextPatient: widget.appointmentId=${widget.appointmentId} widget.queueId=${widget.queueId}');

    final next = _pickNextAppointment(all, preferredQueue: nextToken);
    debugPrint('[RxDebug] _handleNextPatient: picked next = '
        '${next == null ? 'NULL' : '(id=${next.appointmentId}, patient=${next.patientName}, status=${next.status})'}');
    if (next == null) {
      _showSnack('No next patient found', isError: true);
      navigatorKey.currentState?.pop();
      return;
    }

    _showSnack('Prescription saved. Opening next patient…', isError: false);
    await Future.delayed(const Duration(milliseconds: 300));

    debugPrint('[RxDebug] _handleNextPatient: pushReplacement -> appointmentId=${next.appointmentId}');
    navigatorKey.currentState?.pushReplacement(MaterialPageRoute(builder: (_) => PrescriptionScreen(
      patientId:     next.patientId     ?? 0,
      doctorId:      next.doctorId      ?? widget.doctorId,
      userTypeId:    next.userType      ?? widget.userTypeId,
      appointmentId: next.appointmentId ?? 0,
      patientName:   next.patientName   ?? 'Patient',
      patientAge:    _ageString(next.dob),
      patientGender: next.gender,
      queueNumber:   next.queueNumber,
      patientStatus: next.status ?? 'booked',
      symptoms:      next.symptoms,
      clinicId:      widget.clinicId,
      queueId:       next.queueId ?? widget.queueId,
    )));
  }

  // Slot patients must never be auto-opened as the "next" queue patient
  bool _isSlotAppointment(AppointmentList a) =>
      a.bookingType == 2 ||
      (a.bookingType == null && a.startTime != null && a.endTime != null);

  AppointmentList? _pickNextAppointment(List<AppointmentList> list, {int? preferredQueue}) {
    // Scope to this patient's own session when we know it — a doctor can run
    // multiple queue sessions the same day, each with its own token numbering
    // starting at 1, so an unscoped pick can jump to a different session's
    // first patient instead of this session's real next one.
    final sameSession = widget.queueId == null
        ? list
        : list.where((a) => a.queueId == widget.queueId).toList();
    final inProgress = sameSession.where((a) {
      final s = a.status?.toLowerCase().trim() ?? '';
      return s == 'in_progress' && a.appointmentId != widget.appointmentId
          && _isToday(_parseDate(a.appointmentDate))
          && !_isSlotAppointment(a);
    }).toList();
    if (inProgress.isNotEmpty) {
      inProgress.sort((a, b) => _sortKey(a).compareTo(_sortKey(b)));
      return inProgress.first;
    }
    final candidates = sameSession.where((a) {
      final s = a.status?.toLowerCase().trim() ?? '';
      return s == 'booked' && _isToday(_parseDate(a.appointmentDate))
          && a.appointmentId != widget.appointmentId
          && !_isSlotAppointment(a);
    }).toList();
    if (preferredQueue != null) {
      final match = candidates.where((a) => a.queueNumber == preferredQueue).toList();
      if (match.isNotEmpty) return match.first;
    }
    candidates.sort((a, b) => _sortKey(a).compareTo(_sortKey(b)));
    return candidates.isEmpty ? null : candidates.first;
  }

  int _sortKey(AppointmentList a) {
    if (a.queueNumber != null) return a.queueNumber!;
    final dt = a.startTime == null ? null : DateTime.tryParse(a.startTime!);
    if (dt != null) return 100000 + dt.hour * 60 + dt.minute;
    return 200000;
  }

  DateTime? _parseDate(String? s) => s == null ? null : DateTime.tryParse(s.trim());

  bool _isToday(DateTime? d) {
    if (d == null) return false;
    final n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  bool get _pregnantNow => const {'Yes', 'Breastfeeding'}.contains(_history.skinPregnant);

  /// Medicines that clash with a recorded allergy or pregnancy: the doctor must confirm before saving.
  Future<bool> _confirmDrugWarnings() async {
    final bad = [
      for (final m in _meds)
        if (drugWarning(m.selectedName, allergies: _history.allergies, pregnant: _pregnantNow) case final w?) '${m.selectedName}: $w',
    ];
    if (bad.isEmpty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: Color(0xFFC62828), size: 36),
        title: const Text('Check before saving'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final b in bad) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('• $b', style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Go back')),
          FilledButton(onPressed: () => Navigator.pop(c, true), style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC62828)), child: const Text('Prescribe anyway')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _completePrescription(_Finish finish) async {
    debugPrint('[RxDebug] _completePrescription: tapped, _isSubmitting=$_isSubmitting');
    if (_isSubmitting) { debugPrint('[RxDebug] _completePrescription: blocked, already submitting'); return; }
    final error = _validate();
    if (error != null) { debugPrint('[RxDebug] _completePrescription: validation failed: $error'); _showSnack(error, isError: true); return; }
    if (!await _confirmDrugWarnings()) return;
    setState(() => _isSubmitting = true);
    try {
      final photoErr = await _uploadPhotos();
      if (photoErr != null) _showSnack("$photoErr Prescription will still be saved.", isError: true);
      debugPrint('[RxDebug] _completePrescription: calling insertPrescription…');
      await ref.read(prescriptionViewModelProvider.notifier).insertPrescription(_buildPrescription());
      debugPrint('[RxDebug] _completePrescription: insertPrescription returned, mounted=$mounted');
      if (!mounted) { debugPrint('[RxDebug] _completePrescription: unmounted, abort'); return; }
      final state = ref.read(prescriptionViewModelProvider);
      debugPrint('[RxDebug] _completePrescription: state.error=${state.error}');
      if (state.error != null) { _showSnack(state.error!, isError: true); return; }
      await _linkReports();
      await _saveHistory();
      await _savePayment();
      await _bookNextAppointment();
      await _afterSave(finish);
      if (!mounted) return;
      await _handleNextPatient();
      debugPrint('[RxDebug] _completePrescription: _handleNextPatient returned');
    } finally {
      debugPrint('[RxDebug] _completePrescription: finally, mounted=$mounted');
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _completeAndBack(_Finish finish) async {
    debugPrint('[RxDebug] _completeAndBack: tapped, _isSubmitting=$_isSubmitting');
    if (_isSubmitting) { debugPrint('[RxDebug] _completeAndBack: blocked, already submitting'); return; }
    final error = _validate();
    if (error != null) { debugPrint('[RxDebug] _completeAndBack: validation failed: $error'); _showSnack(error, isError: true); return; }
    if (!await _confirmDrugWarnings()) return;
    setState(() => _isSubmitting = true);
    try {
      final photoErr = await _uploadPhotos();
      if (photoErr != null) _showSnack("$photoErr Prescription will still be saved.", isError: true);
      debugPrint('[RxDebug] _completeAndBack: calling insertPrescription…');
      await ref.read(prescriptionViewModelProvider.notifier).insertPrescription(_buildPrescription());
      debugPrint('[RxDebug] _completeAndBack: insertPrescription returned, mounted=$mounted');
      if (!mounted) { debugPrint('[RxDebug] _completeAndBack: unmounted, abort'); return; }
      final state = ref.read(prescriptionViewModelProvider);
      debugPrint('[RxDebug] _completeAndBack: state.error=${state.error}');
      if (state.error != null) { _showSnack(state.error!, isError: true); return; }
      await _linkReports();
      await _saveHistory();
      await _savePayment();
      await _bookNextAppointment();
      await _afterSave(finish);
      if (!mounted) return;
      // Fire-and-forget online — don't let endSession block or unmount the
      // widget before pop. Offline it is a quick local write: wait for it, so
      // the home refresh after pop already sees the patient completed.
      final isOnline = ref.read(connectivityNotifierProvider).isOnline;
      final ending = ref.read(appointmentViewModelProvider.notifier).endSession(
        AppointmentRequestModel(
          doctorId:      widget.doctorId,
          appointmentId: widget.appointmentId,
          patientId:     widget.patientId,
          clinicId:      widget.clinicId,
        ),
        isOnline: isOnline,
      ).catchError((_) => AppointmentResponseModel(success: false));
      if (!isOnline) await ending;
      _showSnack('Prescription saved', isError: false);
      await Future.delayed(const Duration(milliseconds: 300));
      debugPrint('[RxDebug] _completeAndBack: about to pop');
      // Uses navigatorKey, not Navigator.of(context) — `mounted` alone can't
      // be trusted to gate this (see _showSnack).
      navigatorKey.currentState?.pop();
    } finally {
      debugPrint('[RxDebug] _completeAndBack: finally, mounted=$mounted');
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// Print / WhatsApp after the prescription is saved; Done does nothing.
  /// Both need the server, so offline they only say where to do it later.
  // Reports scanned during this visit. The prescription has no id yet, so they are tied to it
  // right after it is saved (_linkReports).
  final List<int> _visitReportIds = [];
  List<MedicalReport> _visitReports = []; // the same reports in full, listed in the External findings card

  Future<void> _refreshVisitReports() async {
    try {
      final all = await ref.read(reportsApiProvider).forPatient(widget.patientId, widget.userTypeId);
      final mine = all.where((r) => _visitReportIds.contains(r.id)).toList();
      if (mounted) setState(() { _visitReports = mine; _visitReportIds..clear()..addAll(mine.map((r) => r.id)); }); // a deleted one drops out
    } catch (_) {}
  }

  Future<void> _deleteReport(MedicalReport r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this report?'),
        content: const Text('The report pages and its summary will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(reportsApiProvider).delete(r.id);
      _visitReportIds.remove(r.id);
      await _refreshVisitReports();
    } catch (_) {
      _showSnack('Could not delete the report. Try again.', isError: true);
    }
  }

  /// External findings: "View" opens the report pages straight away (close with X). The AI summary is one tap away, never forced.
  Future<void> _viewReport(MedicalReport r) async {
    if (r.files.isEmpty || r.files.contains('pdf')) { await _openReport(r); return; } // a PDF opens in the reader from the detail screen
    final api = ref.read(reportsApiProvider);
    final pages = [for (var n = 0; n < r.files.length; n++) api.file(r.id, n)];
    final summary = await showDialog<bool>(
      context: context,
      builder: (c) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: SafeArea(child: Column(children: [
          Row(children: [
            IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close, color: Colors.white)),
            Expanded(child: Text(r.reportType.isEmpty ? 'Report' : r.reportType, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700))),
            TextButton.icon(
              onPressed: () => Navigator.pop(c, true),
              icon: const Icon(Icons.auto_awesome, size: 18, color: Colors.white),
              label: Text(r.hasSummary ? 'AI summary' : 'Create AI summary', style: const TextStyle(color: Colors.white)),
            ),
          ]),
          Expanded(child: PageView.builder(
            itemCount: pages.length,
            itemBuilder: (_, n) => FutureBuilder<List<int>>(
              future: pages[n],
              builder: (_, snap) => snap.hasData
                  ? InteractiveViewer(maxScale: 5, child: Center(child: Image.memory(Uint8List.fromList(snap.data!))))
                  : Center(child: snap.hasError ? const Text('Could not load the report', style: TextStyle(color: Colors.white70)) : const CircularProgressIndicator(color: Colors.white)),
            ),
          )),
          if (pages.length > 1) const Padding(padding: EdgeInsets.only(bottom: 10), child: Text('Swipe for the next page', style: TextStyle(color: Colors.white54, fontSize: 12))),
        ])),
      ),
    );
    if (summary == true && mounted) await _openReport(r);
  }

  Future<void> _openReport(MedicalReport r) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ReportDetailScreen(report: r, isPatient: false)));
    _refreshVisitReports();
  }

  Future<Set<int>> _patientReportIds() async {
    final list = await ref.read(reportsApiProvider).forPatient(widget.patientId, widget.userTypeId);
    return {for (final r in list) r.id};
  }

  Future<void> _scanReport() async {
    Set<int> before = {};
    try { before = await _patientReportIds(); } catch (_) {}
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(
        builder: (_) => ReportCaptureScreen(
              isPatient: false,
              patientId: widget.patientId,
              userType: widget.userTypeId,
              patientName: widget.patientName,
            )));
    try {
      final added = (await _patientReportIds()).difference(before);
      if (mounted) setState(() => _visitReportIds.addAll(added));
      await _refreshVisitReports();
    } catch (_) {}
  }

  Future<void> _linkReports() async {
    if (_visitReportIds.isEmpty) return;
    try {
      final r = await ref.read(dioProvider).value?.get('doctor/users/appointmentWisePrescription/${widget.appointmentId}');
      final rxId = (r?.data as List?)?.map((e) => e['prescription_id']).whereType<int>().firstOrNull;
      if (rxId == null) return; // saved offline: no id yet
      for (final id in _visitReportIds) {
        await ref.read(reportsApiProvider).assign(id,
            patientId: widget.patientId, userType: widget.userTypeId, prescriptionId: rxId);
      }
      _visitReportIds.clear();
    } catch (_) {
      _showSnack('Prescription saved, but the scanned report could not be attached to it.', isError: true);
    }
  }

  Future<void> _afterSave(_Finish finish) async {
    if (finish == _Finish.done) return;
    if (!ref.read(connectivityNotifierProvider).isOnline) {
      _showSnack(finish == _Finish.print
          ? "Offline — print it later from the patient's history"
          : "Offline — send it later from the patient's history", isError: true);
      return;
    }
    final rxVm = ref.read(prescriptionViewModelProvider.notifier);
    if (finish == _Finish.whatsapp) {
      final err = await rxVm.sendWhatsApp(widget.appointmentId, 'prescription');
      _showSnack(err ?? 'Prescription sent to ${widget.patientName} on WhatsApp', isError: err != null);
      return;
    }
    await rxVm.appointmentWisePrescription(widget.appointmentId, doctorId: widget.doctorId);
    final rows = ref.read(prescriptionViewModelProvider).appointmentWisePrescriptions;
    if (rows == null || rows.isEmpty) {
      _showSnack('Could not load the prescription to print', isError: true);
      return;
    }
    final rx = PatientPrescription.fromFlatList(rows,
        fallbackPatientId: widget.patientId, fallbackPatientName: widget.patientName);
    // Moves on to the next patient once the print screen is closed.
    await navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => PatientPrescriptionPdfScreen(prescription: rx, appointmentId: widget.appointmentId)));
  }

  Future<void> _onSkip() async {
    try {
      final isOnline = ref.read(connectivityNotifierProvider).isOnline;
      final skipRes = await ref.read(appointmentViewModelProvider.notifier).queueSkip(
        AppointmentRequestModel(doctorId: widget.doctorId,
            appointmentId: widget.appointmentId, patientId: widget.patientId,
            isNext: 1, queueId: widget.queueId), isOnline: isOnline);
      if (!mounted) return;

      // SP rejected the skip (queue not started, invalid state, …) —
      // surface the real reason instead of navigating to a "next" patient.
      if (skipRes.success != true) {
        _showSnack(skipRes.message ?? 'Skip failed', isError: true);
        return;
      }

      // Last patient in queue — go back immediately, same as "No Patient Left"
      final skipMsg = skipRes.message?.trim() ?? '';
      if (skipMsg.toLowerCase().contains('last patient')) {
        _showSnack(skipMsg, isError: false);
        await Future.delayed(const Duration(milliseconds: 300));
        navigatorKey.currentState?.pop();
        return;
      }

      await ref.read(appointmentViewModelProvider.notifier).fetchPatientAppointments(
          widget.doctorId, isOnline: isOnline, clinicId: widget.clinicId);
      if (!mounted) return;
      final all = ref.read(appointmentViewModelProvider).patientAppointmentsList
          .maybeWhen(data: (l) => l, orElse: () => <AppointmentList>[]);
      final next = _pickNextAppointment(all);
      if (next == null) {
        _showSnack(skipRes.message ?? 'Patient skipped', isError: false);
        await Future.delayed(const Duration(milliseconds: 300));
        navigatorKey.currentState?.pop();
        return;
      }
      navigatorKey.currentState?.pushReplacement(MaterialPageRoute(builder: (_) => PrescriptionScreen(
        patientId:     next.patientId     ?? 0,
        doctorId:      next.doctorId      ?? widget.doctorId,
        userTypeId:    next.userType      ?? widget.userTypeId,
        appointmentId: next.appointmentId ?? 0,
        patientName:   next.patientName   ?? 'Patient',
        patientAge:    _ageString(next.dob),
        patientGender: next.gender,
        queueNumber:   next.queueNumber,
        patientStatus: next.status ?? 'booked',
        symptoms:      next.symptoms,
        clinicId:      widget.clinicId,
        queueId:       next.queueId ?? widget.queueId,
      )));
    } catch (e) { _showSnack('Skip failed: $e', isError: true); }
  }

  // `State.mounted` can still read true while this widget is deactivated
  // (mid-removal from the tree, e.g. a Navigator transition already in
  // flight) — in that window `ScaffoldMessenger.of(context)` throws
  // "Looking up a deactivated widget's ancestor is unsafe", which used to
  // abort _handleNextPatient/_completeAndBack BEFORE they reached the
  // Navigator call that actually opens the next patient / pops back. Use the
  // app-root ScaffoldMessenger key instead of a context lookup so this can
  // never throw on a deactivated context, and callers can rely on it.
  void _showSnack(String msg, {bool isError = false}) {
    try {
      rootScaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
        content: Row(children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
            color: Colors.white, size: 14,
          ),
          const SizedBox(width: 7),
          Expanded(child: Text(msg, style: const TextStyle(fontSize: 13, color: Colors.white))),
        ]),
        backgroundColor: isError ? kError : kPrimary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 16),
        duration: const Duration(seconds: 2),
      ));
    } catch (e) {
      debugPrint('[RxDebug] _showSnack failed: $e');
    }
  }

  double get _width => MediaQuery.of(context).size.width;
  bool get _isDesktop => _width >= _kDesktopBreak;
  bool get _isTablet  => _width >= _kTabletBreak;

  // @override
  // Widget build(BuildContext context) {
  //   final state       = ref.watch(prescriptionViewModelProvider);
  //   final doctorState = ref.watch(doctorLoginViewModelProvider);
  //   // valueOrNull (not .value): on an AsyncError, Riverpod's `.value` RETHROWS
  //   // the error during build — offline that crashed the whole screen. We want
  //   // a graceful empty catalog instead.
  //   final medicines   = doctorState.medicines?.valueOrNull ?? const <Medicine>[];

  //   return Stack(children: [
  //     Scaffold(
  //       backgroundColor: kBg,
  //       body: Column(children: [
  //         _buildHeader(),
  //         Expanded(
  //           child: _isDesktop
  //               ? _desktopBody(medicines)
  //               : _mobileBody(medicines),
  //         ),
  //       ]),
  //     ),
  //     if (state.isLoading)
  //       Container(
  //         color: Colors.black.withValues(alpha: 0.28),
  //         child: const Center(child: CircularProgressIndicator(color: kPrimary, strokeWidth: 2.5)),
  //       ),
  //   ]);
  // }

  @override
Widget build(BuildContext context) {
  final state       = ref.watch(prescriptionViewModelProvider);
  final doctorState = ref.watch(doctorLoginViewModelProvider);
  final medicines   = doctorState.medicines?.valueOrNull ?? const <Medicine>[];

  return Stack(children: [
    Scaffold(
      backgroundColor: kBg,
      resizeToAvoidBottomInset: true,
      body: GestureDetector(                          // ← हे add करा
        onTap: () => FocusScope.of(context).unfocus(), // ← keyboard dismiss
        child: Column(children: [
          _buildHeader(),
          Expanded(
            child: _isDesktop
                ? _desktopBody(medicines)
                : _mobileBody(medicines),
          ),
        ]),
      ),
    ),
    if (state.isLoading)
      Container(
        color: Colors.black.withValues(alpha: 0.28),
        child: const Center(child: CircularProgressIndicator(color: kPrimary, strokeWidth: 2.5)),
      ),
  ]);
}

  // ── Header — matches PatientListScreen header exactly ────────────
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
          // Back button
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              width: 34, height: 34,
              decoration: BoxDecoration(
                color: kBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kBorder),
              ),
              child: const Icon(Icons.arrow_back_ios_new_rounded, color: kTextPrimary, size: 15),
            ),
          ),
          const SizedBox(width: 12),
          // Who this prescription is for: patient name + queue number.
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.patientName, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: kTextPrimary)),
              const SizedBox(height: 1),
              Text(
                  [
                    widget.queueNumber != null ? 'Queue #${widget.queueNumber}' : 'Walk-in',
                    if (widget.patientAge != null) widget.patientAge!,
                    if (widget.patientGender != null) widget.patientGender!,
                  ].join(' · '),
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: kPrimaryDark)),
            ]),
          ),
          // Previous visits with this doctor — only when there are some; badge = count.
          if (_previousVisitsCache.isNotEmpty) ...[
            const SizedBox(width: 10),
            Tooltip(
              message: 'Previous history',
              child: GestureDetector(
                onTap: () => _openPreviousHistory(_previousVisitsCache),
                child: Stack(clipBehavior: Clip.none, children: [
                  Container(
                    width: 34, height: 34,
                    decoration: BoxDecoration(
                      color: kPurpleLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.history_rounded, color: kPurpleDark, size: 18),
                  ),
                  Positioned(
                    top: -5, right: -5,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 16),
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: kPurpleDark,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Text('${_previousVisitsCache.length}', textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ]),
      ),
    ),
  );

  Future<String>? _aiSummary; // kept while the screen is open: each request costs AI tokens

  Future<String> _fetchAiSummary() async {
    final dio = ref.read(dioProvider).value;
    if (dio == null || !ref.read(connectivityNotifierProvider).isOnline) {
      throw 'AI summary needs internet.';
    }
    try {
      final r = await dio.post('doctor/insert/patientSummary/${widget.patientId}',
          queryParameters: {'user_type': widget.userTypeId});
      return '${r.data['visits']} visit(s). AI can make mistakes; check the history.\n\n${r.data['summary']}'
          '${r.data['left'] == null ? '' : '\n\nAI tokens left: ${r.data['left']}'}';
    } on DioException catch (e) {
      final data = e.response?.data;
      throw data is Map && data['message'] != null ? '${data['message']}' : 'Could not make the summary.';
    }
  }

  bool _aiOpen = false, _aiFailed = false;

  /// Opens or folds the summary card. Asks the server only the first time, or after a failure.
  void _toggleAiSummary() => setState(() {
        _aiOpen = !_aiOpen;
        if (_aiOpen && (_aiSummary == null || _aiFailed)) {
          _aiFailed = false;
          _aiSummary = _fetchAiSummary()..catchError((Object _) { _aiFailed = true; return ''; });
        }
      });

  /// Inline, not a popup, so it can be read while writing.
  Widget _aiSummaryCard() => _card(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextButton.icon(
          onPressed: _toggleAiSummary,
          style: TextButton.styleFrom(backgroundColor: kPurpleLight, foregroundColor: kPurpleDark),
          icon: const Icon(Icons.auto_awesome_rounded, size: 16),
          label: Row(mainAxisSize: MainAxisSize.min, children: [
            const Text('AI summary'),
            const SizedBox(width: 6),
            Icon(_aiOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
          ]),
        ),
        if (_aiOpen) ...[
          _gap(10),
          FutureBuilder<String>(
            future: _aiSummary,
            builder: (_, snap) => snap.connectionState != ConnectionState.done
                ? const SizedBox(height: 60, child: Center(child: CircularProgressIndicator(color: kPrimary, strokeWidth: 2.5)))
                : SelectableText(snap.hasError ? '${snap.error}' : snap.data!,
                    style: const TextStyle(fontSize: 13, color: kTextPrimary, height: 1.4)),
          ),
        ],
      ]));

  final _photosKey = GlobalKey<PatientPhotosSectionState>();
  final _dermPhotosKey = GlobalKey<DermPhotosCardState>();
  final _dermProcKey = GlobalKey<DermProceduresCardState>();

  // Dentist: the amount is a cell of the visit table instead.
  // Consent sits last: diagnosis and treatment are filled by then. Print, get it signed, upload here.
  Widget _consentCard() {
    final specialization = _specialization;
    return ConsentFormCard(
      appointmentId: widget.appointmentId,
      openForm: () => ConsentFormScreen(
                    doctorId: widget.doctorId, specialization: specialization, patientName: widget.patientName, visitId: '${widget.patientId}_${widget.appointmentId}', appointmentId: widget.appointmentId, patientAge: widget.patientAge, patientGender: widget.patientGender, clinicId: widget.clinicId,
                    caseInfo: {
                      'Symptoms': _symptomsText,
                      'Diagnosis': _diagCtrl.text.trim(),
                      'Medical history': _history.toNotes().$1,
                      'Findings': _findings.isEmpty ? _findingsCtrl.text.trim() : _findings.toNotes(),
                      'Tests': _invCtrl.text.trim(),
                      'Treatment': [_planText, _workCtrl.text.trim()].where((s) => s.isNotEmpty).join(', '),
                      'Tooth no': _toothCtrl.text.trim(),
                      'Working length': _lengthCtrl.text.trim(),
                    }),
    );
  }

  // Dentist: Amount / Paid are in Today's visit instead.
  Widget _payModeField() => DropdownButtonFormField<String>(
        initialValue: _payMode,
        isDense: true,
        decoration: const InputDecoration(labelText: 'Payment mode', isDense: true, border: OutlineInputBorder()),
        items: const [
          DropdownMenuItem(value: 'cash', child: Text('Cash')),
          DropdownMenuItem(value: 'upi', child: Text('UPI')),
          DropdownMenuItem(value: 'card', child: Text('Card')),
          DropdownMenuItem(value: 'other', child: Text('Other')),
        ],
        onChanged: (v) => setState(() => _payMode = v ?? 'cash'),
      );

  Widget _paymentSection() {
    // dentist and dermatologist: Amount / Paid come from the procedures (a dermatologist with no procedure still enters them here)
    if (_isDentist) return const SizedBox.shrink();
    if (_isDerm && !_plan.isEmpty) {
      // the procedures carry Amount / Paid; the consultation fee is added on top of them
      return _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _secLabel('Consultation fee (optional)'), _gap(10),
        Row(children: [
          Expanded(child: TextField(
            controller: _consultCtrl, keyboardType: TextInputType.number,
            onChanged: (_) => setState(_syncPlan),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            decoration: _ideco('₹').copyWith(labelText: 'Received', floatingLabelBehavior: FloatingLabelBehavior.always),
          )),
          const SizedBox(width: 10),
          Expanded(child: _payModeField()),
        ]),
      ]));
    }
    const money = TextInputType.numberWithOptions(decimal: true);
    Widget field(TextEditingController c, String label) => TextField(textCapitalization: TextCapitalization.sentences, 
          controller: c, keyboardType: money,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          decoration: _ideco('₹').copyWith(labelText: label, floatingLabelBehavior: FloatingLabelBehavior.always),
        );
    final due = dueOf(_totalCtrl.text, double.tryParse(_paidCtrl.text.trim()) ?? 0);
    return _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _secLabel('Payment (optional)'), _gap(14),
      Row(children: [
        Expanded(child: field(_totalCtrl, 'Amount')),
        const SizedBox(width: 10),
        Expanded(child: field(_paidCtrl, 'Paid')),
      ]),
      _gap(10),
      _payModeField(),
      _gap(8),
      Text('Due: ${due.isEmpty ? '—' : '₹$due'}',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kTextSecondary)),
    ]));
  }

  // Optional: saved only when an amount was entered. A failure only warns, the
  // prescription is still saved.
  Future<void> _savePayment() async {
    // Paid travels with the prescription (paidAmount), which is all that offline can do. Online it is also
    // saved directly: the server upserts, so twice is harmless, and it still works against a server that
    // does not know paid_amount yet.
    final amount = double.tryParse(_paidCtrl.text.trim());
    if (amount == null || amount <= 0 || !ref.read(connectivityNotifierProvider).isOnline) return;
    try {
      await ref.read(dioProvider).value?.post('doctor/insert/appointmentPayment', data: {
        'appointment_id': widget.appointmentId, 'amount': amount, 'mode': _payMode, 'status': 'paid',
      });
    } catch (_) {}
  }

  Widget _photosSection() {
    final doctors = ref.watch(doctorLoginViewModelProvider).phoneCheckResult.valueOrNull;
    final spec = doctors == null || doctors.isEmpty ? null : doctors.first.specialization;
    // shortcut: hidden while specialization is unknown (not loaded), shown once it matches.
    if (!kPhotoSpecializations.contains(spec) || spec == 'Dentist' || spec == 'Dermatology') return const SizedBox.shrink(); // dentists use the findings chart and reports instead; a dermatologist has the angle photos under Findings
    return PatientPhotosSection(
      key: _photosKey,
      patientId: widget.patientId,
      userType: widget.userTypeId,
      appointmentId: widget.appointmentId,
    );
  }

  // Uploads picked photos before the prescription is saved, so a failed
  // upload stops the save and the doctor can retry. Null = ok / nothing picked.
  Future<String?> _uploadPhotos() async {
    final s = _photosKey.currentState;
    debugPrint('[RxDebug] photos: section mounted=${s != null}');
    if (s != null) return s.uploadPending();
    return await _dermPhotosKey.currentState?.uploadPending() ?? await _dermProcKey.currentState?.uploadPending();
  }

  // ── Desktop — 3-column ───────────────────────────────────────────
  Widget _desktopBody(List<Medicine> medicines) => LayoutBuilder(builder: (context, box) {
    // The medicines column always keeps at least 420 (its table scrolls sideways).
    const minL = 260.0, minR = 220.0;
    final free = box.maxWidth - 420 - 2 * ResizeHandle.width;
    final left = _leftW.clamp(minL, (free - minR).clamp(minL, double.infinity));
    final right = _rightW.clamp(minR, (free - left).clamp(minR, double.infinity));
    return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // Left: Patient info + text fields
      SizedBox(
        width: left,
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(right: BorderSide(color: kBorder)),
          ),
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 14, 16, _listPadBottom),
            children: [
              _historyAndAi(),
              if (!_isDentist && !_isDerm) ...[_symptomsSection(), _gap(10)], // dentist: shown inside _dentalSection, with the case sheet
              _dentalSection(),
              if (!_isDentist && !_isDerm) ...[
                _textSection('Diagnosis', _diagCtrl, 'Enter diagnosis…'), _gap(10),
              ],
              if (!_isDerm) ...[_investigationFold(), _gap(10)],
              _photosSection(),
              // _gap(10),
              // _textSection('Clinical Notes', _clinCtrl, 'Optional clinical notes…'),
            ],
          ),
        ),
      ),
      ResizeHandle(
        onStart: () => _leftW = left,
        onDrag: (dx) => setState(() =>
            _leftW = (_leftW + dx).clamp(minL, (free - right).clamp(minL, double.infinity))),
        onEnd: () => savePaneSize('rx_left_width', _leftW),
        onReset: () { setState(() => _leftW = 300); savePaneSize('rx_left_width', 300); },
      ),
      // Center: Medicines
      Expanded(
        child: Stack(children: [
          ListView(
            padding: EdgeInsets.fromLTRB(16, 14, 16, _listPadBottom),
            children: [
              _planInMedColumn(),
              _dermProcedures(), if (_isDerm) ...[_gap(10), _investigationFold()], _medicinesHeader(), _gap(10), // dermatologist: Procedures, External findings, then Medicines
              ..._medSection(medicines), 
            ],
          ),
          _bottomBar(),
        ]),
      ),
      ResizeHandle(
        onStart: () => _rightW = right,
        onDrag: (dx) => setState(() =>
            _rightW = (_rightW - dx).clamp(minR, (free - left).clamp(minR, double.infinity))),
        onEnd: () => savePaneSize('rx_right_width', _rightW),
        onReset: () { setState(() => _rightW = 260); savePaneSize('rx_right_width', 260); },
      ),
      // Right: Follow-up & advice
      SizedBox(
        width: right,
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(left: BorderSide(color: kBorder)),
          ),
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 14, 16, _listPadBottom),
            children: [_followUpCard(), _gap(10), _paymentSection(), _gap(10), if (kAiReportsEnabled) ...[_scanReportCard(), _gap(10)], _consentCard()],
          ),
        ),
      ),
    ],
    );
  });

  // ── Tablet — 2-column ────────────────────────────────────────────
  Widget _mobileBody(List<Medicine> medicines) {
    if (_isTablet) {
      return Stack(children: [
        LayoutBuilder(builder: (context, box) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: box.maxWidth * _split.clamp(0.3, 0.65),
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 14, 10, _listPadBottom),
              children: [
                _historyAndAi(),
                if (!_isDentist && !_isDerm) ...[_symptomsSection(), _gap(10)], // dentist: shown inside _dentalSection, with the case sheet
                _dentalSection(),
                if (!_isDentist && !_isDerm) ...[
                  _textSection('Diagnosis', _diagCtrl, 'Enter diagnosis…'), _gap(10),
                ],
                if (!_isDerm) ...[_investigationFold(), _gap(10)],
                _photosSection(), _gap(10),
                // _textSection('Clinical Notes', _clinCtrl, 'Optional clinical notes…'), _gap(10),
                _followUpCard(), _gap(10), _paymentSection(), _gap(10), if (kAiReportsEnabled) ...[_scanReportCard(), _gap(10)], _consentCard(),
              ],
            ),
          ),
          ResizeHandle(
            onStart: () => _split = _split.clamp(0.3, 0.65),
            onDrag: (dx) => setState(() => _split = (_split + dx / box.maxWidth).clamp(0.3, 0.65)),
            onEnd: () => savePaneSize('rx_tablet_split', _split),
            onReset: () { setState(() => _split = 4 / 9); savePaneSize('rx_tablet_split', 4 / 9); },
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(10, 14, 16, _listPadBottom),
              children: [
                _planInMedColumn(),
                _dermProcedures(), if (_isDerm) ...[_gap(10), _investigationFold()], _medicinesHeader(), _gap(10), // dermatologist: Procedures, External findings, then Medicines
                ..._medSection(medicines), 
              ],
            ),
          ),
        ])),
        _bottomBar(),
      ]);
    }
    // Mobile — single column. A dentist gets two screens: 1 history + findings, 2 plan, tests, medicines, advice.
    final first = !_twoPages || _page == 0, second = !_twoPages || _page == 1;
    return Stack(children: [
      ListView(
        key: ValueKey(_page), // back to the top on the other screen
        padding: EdgeInsets.fromLTRB(14, 14, 14, _listPadBottom),
        children: [
          if (first) _historyAndAi(),
          if (!_isDentist && !_isDerm) ...[_symptomsSection(), _gap(10)], // dentist: shown inside _dentalSection, with the case sheet
          if (first) _dentalSection(),
          if (_isDentist && second) _planInMedColumn(compact: false), // the card version of the plan, folded
          if (!_isDentist && !_isDerm) ...[
            _textSection('Diagnosis', _diagCtrl, 'Enter diagnosis…'), _gap(12),
          ],
          if (_isDentist) ...[
            if (second) ...[
            _foldBox('inv', 'External findings', _invCtrl.text.trim(), _investigationSection(bare: true)),
            _photosSection(),
            _foldBox('med', 'Medicines', _meds.isEmpty ? '' : '${_meds.length} added', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_medicinesHeader(), _gap(10), ..._medSection(medicines)])),
            ],
          ] else if (!_isDerm || second) ...[
          if (!_isDerm) ...[_investigationFold(), _gap(12)],
          _photosSection(), _gap(12),
          // _textSection('Clinical Notes', _clinCtrl, 'Optional clinical notes…'), _gap(12),
          _dermProcedures(), if (_isDerm) ...[_gap(10), _investigationFold()], _medicinesHeader(), _gap(10), // dermatologist: Procedures, External findings, then Medicines
          ..._medSection(medicines), 
          ],
          if (second) ...[
          _gap(_isDentist ? 2 : 12),
          _followUpCard(), _gap(_isDentist ? 8 : 12), _paymentSection(), _gap(12), if (kAiReportsEnabled) ...[_scanReportCard(), _gap(12)], _consentCard(),
          ],
        ],
      ),
      first && _twoPages ? _pageBar() : _bottomBar(),
    ]);
  }

  /// Phone, dentist and dermatologist: screen 0 = Visit history, Findings, Medical + Dental history; screen 1 = the rest, with Complete & Next.
  int _page = 0;
  // The other screen is built fresh, so photos picked here would be lost: upload them before leaving.
  Future<void> _goPage(int p) async {
    if (_isDerm) {
      final err = await _dermPhotosKey.currentState?.uploadPending() ?? await _dermProcKey.currentState?.uploadPending();
      if (err != null) { _showSnack(err, isError: true); return; }
    }
    if (mounted) setState(() => _page = p);
  }

  bool get _twoPages => (_isDentist || _isDerm) && !_isTablet;

  Widget _pageBar() {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return const SizedBox.shrink();
    return Positioned(
      bottom: 0, left: 0, right: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(14, 10, 14, MediaQuery.of(context).padding.bottom + 10),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: kBorder)),
            boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 16, offset: Offset(0, -3))]),
        child: SizedBox(
          height: 48,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              flex: 2,
              child: OutlinedButton(
                onPressed: _isSubmitting ? null : _onSkip,
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: kAmberLight, width: 1.5), backgroundColor: kAmberLight,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.skip_next_rounded, size: 16, color: kAmberDark),
                  SizedBox(width: 4),
                  Text('Skip & Next', maxLines: 1, style: TextStyle(color: kAmberDark, fontWeight: FontWeight.w700, fontSize: 13)),
                ])),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: FilledButton(
                onPressed: () => _goPage(1),
                style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Next: Treatment plan  →', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _textSection(String label, TextEditingController ctrl, String hint,
          {bool hasError = false, Key? key}) =>
      KeyedSubtree(key: key, child: _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _secLabel(label), _gap(8),
        TextField(textCapitalization: TextCapitalization.sentences, 
          controller: ctrl, maxLines: 3,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF1A1D2E)),
          decoration: _ideco(hint, hasError: hasError),
        ),
        if (hasError) ...[
          _gap(4),
          const Text('This field is required', style: TextStyle(fontSize: 11, color: kError, fontWeight: FontWeight.w600)),
        ],
      ])));

  String? get _specialization {
    final d = ref.watch(doctorLoginViewModelProvider).phoneCheckResult.valueOrNull;
    return d == null || d.isEmpty ? null : d.first.specialization;
  }

  bool get _isDentist => _specialization == 'Dentist';
  bool get _isDerm => _specialization == 'Dermatology';
  final _derm = DermFindings();

  /// Dentist's repeat visit: the first visit's case sheet exists, so only the visit row
  /// (tooth, work, length, amount, next appointment) is filled; chief complaint is not asked.
  bool get _dentistRepeat => _isDentist && _prevCaseSheet != null;

  // Known condition names become ticks, the rest "Other".
  void _fillMedicalHistory(String saved) {
    final med = saved.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    _medChecked..clear()..addAll(med.where(_medConditions.contains));
    _medHistCtrl.text = med.where((s) => !_medConditions.contains(s)).join(', ');
  }

  /// Case sheet as plain text (Dentist only); other doctors keep the old clinical-notes value.
  String? _caseSheetText() {
    final parts = <String>[];
    if (_isDentist) {
      void add(String label, String v) { if (v.trim().isNotEmpty) parts.add('$label: ${v.trim()}'); }
      // the case sheet lines go on every visit now, written from the structured history and findings
      add('Chief complaint', _symptomsText);
      final (med, den) = _history.toNotes();
      add('Medical history', med);
      add('Dental history', den);
      add('Findings', _findings.isEmpty ? _findingsCtrl.text : _findings.toNotes());
      add('Treatment plan', _planText); // every visit
      add('Work details', _workCtrl.text);
      add('Tooth no', _toothCtrl.text);
      add('Working length', _lengthCtrl.text);
      if (_treatmentDone) add('Treatment completed', 'Yes');
    }
    // own label (not "Findings") so the dental case-sheet layouts do not pick it up
    // "Past medical history", not "Medical history": that label belongs to the dental case sheet layouts
    if (_isDerm && _history.toNotes().$1.isNotEmpty) parts.add('Past medical history: ${_history.toNotes().$1}');
    if (_isDerm && _history.skinText.isNotEmpty) parts.add('Skin history: ${_history.skinText}');
    if (_isDerm && !_derm.isEmpty) parts.add('Skin findings: ${_derm.toNotes()}');
    if (_isDerm && !_plan.isEmpty) parts.add('Procedures: ${_plan.toText()}');
    if (_isDerm && _workCtrl.text.trim().isNotEmpty) parts.add('Work details: ${_workCtrl.text.trim()}'); // the visit table's Work details column
    if (_isDerm && _treatmentDone) parts.add('Treatment completed: Yes');
    if (_totalCtrl.text.trim().isNotEmpty) parts.add('Total amount: ${_totalCtrl.text.trim()}'); // every doctor
    final old = _clinCtrl.text.trim();
    if (old.isNotEmpty) parts.add(old);
    return parts.isEmpty ? null : parts.join('\n');
  }

  // Treatment plan is written at every visit; the rest of the case sheet is once (or via Edit).

  bool _treatmentDone = false; // ticked: the next visit starts a new case

  /// Scan a lab report (AI summary) for this patient: a compact button on the right, in the page
  /// flow so it never covers a field. The count = reports scanned this visit (tied to the
  /// prescription when it is saved).
  Widget _scanReportCard() {
    final n = _visitReportIds.length;
    return Material(
      color: const Color(0xFFFFF3E0),
      borderRadius: BorderRadius.circular(12),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: const Icon(Icons.document_scanner_outlined, color: Color(0xFFE65100)),
        title: const Text('Scan Report (AI summary)',
            style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF2D3748))),
        subtitle: Text(n > 0 ? '$n added this visit — tap to add more' : 'Tap to scan a lab report'),
        trailing: const Icon(Icons.chevron_right),
        onTap: _scanReport,
      ),
    );
  }

  /// Top of the screen: past visits, then the AI summary.
  Widget _historyAndAi() => _historyAndAiBody();

  Widget _historyAndAiBody() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _visitHistoryTable(), // carries its own bottom margin; nothing when there are no past visits
        if (kAiReportsEnabled && _previousVisitsCache.isNotEmpty) ...[
          _aiSummaryCard(),
          _gap(10),
        ],
      ]);

  /// Tablet / window: Findings, history and the plan one under the other (the phone goes page by page instead).
  Widget _dentalSection() {
    if (_isDerm) {
      return Column(children: [
        DermFindingsCard(key: ValueKey(_dermFindVer), open: _dermFindOpen, onToggle: () => setState(() => _dermFindFlip = !_dermFindOpen), data: _derm, onChanged: () {
          _diagCtrl.text = _derm.diagnosis.join(', '); // also empties it after "New problem"
          _invCtrl.text = _derm.tests.join(', '); // ticked tests (also from External findings) are the prescription's investigation
          setState(() {});
        }), _gap(10),
        Visibility(visible: _dermFindOpen, maintainState: true, child: Column(children: [
          DermPhotosCard(key: _dermPhotosKey, patientId: widget.patientId, userType: widget.userTypeId, appointmentId: widget.appointmentId, findings: _derm), _gap(10),
        ])), // photos open and close with Findings; kept mounted so picked photos are not lost
        DentalHistoryCard(showDental: false, conditions: const [...DentalHistory.conditions, 'PCOS'], data: _history, fromLastVisit: _historyFrom, onChanged: () => setState(() {})), _gap(10), // medical history only
        SkinHistoryCard(data: _history, visits: _pastVisits(), onOpenVisit: (v) => _openVisit(v.appointmentId!), showWomen: '${widget.patientGender}'.toLowerCase().startsWith('f'), onChanged: () => setState(() {})), _gap(10),
      ]);
    }
    if (!_isDentist) return const SizedBox.shrink();
    return Column(children: [
      DentalFindingsCard(key: ValueKey(_newPatient), initiallyOpen: _isTablet || _newPatient, data: _findings, onChanged: () => setState(() {}), onAddToPlan: _addToPlan), _gap(10), // visit history + AI summary are above (_historyAndAi)
      DentalHistoryCard(data: _history, fromLastVisit: _historyFrom, visits: _pastVisits(), onOpenVisit: (v) => _openVisit(v.appointmentId!), onChanged: () => setState(() {})), _gap(10),
    ]);
  }

  /// The dentist's Treatment plan, folded to start with: tablet / window above the Medicines in their column (a table), phone in the flow (cards).
  Widget _planInMedColumn({bool compact = true}) => !_isDentist ? const SizedBox.shrink() : Column(children: [
        _foldBox('plan', 'Treatment plan', _plan.isEmpty ? '' : '${_plan.items.length} procedures · ₹${_plan.estimate}', _treatmentPlanSection(compact: compact)),
        _gap(6),
      ]);

  int _dermFindVer = 0; // bumped when the saved chart is loaded
  bool? _dermFindFlip; // null = default (open on tablet, folded on phone)
  bool get _dermFindOpen => _dermFindFlip ?? (_isTablet || _newPatient);

  final _foldOpen = <String>{}; // cards the doctor flipped (see _foldBox)

  /// A card that folds away under its title (one line of what is in it while folded). Stays mounted, so nothing is lost.
  Widget _foldBox(String id, String title, String summary, Widget child) {
    // _foldOpen = cards the doctor flipped; the plan starts open on a tablet / window, the rest folded
    final open = _foldOpen.contains(id) != ((id == 'plan' || id == 'dproc') && _isTablet);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE2E8F0))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => open ? _foldOpen.remove(id) : _foldOpen.add(id)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                if (!open && summary.isNotEmpty) Text(summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Color(0xFF718096))),
              ])),
              Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: const Color(0xFF718096)),
            ]),
          ),
        ),
        Visibility(visible: open, maintainState: true, child: Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 8), child: child)),
      ]),
    );
  }

  void _addSymptom(String symptom) {
    setState(() {
      if (!_symptomChips.any((c) => c.toLowerCase() == symptom.toLowerCase())) {
        _symptomChips.add(symptom);
      }
      _sympCtrl.clear();
      _symptomsError = false;
      _showSymptomSuggestions = true; // keep dropdown open to add the next one
    });
  }

  void _onSymptomChanged(String v) {
    if (v.contains(',')) { // not on space: "BP low, pulse rate 72" is typed as whole sentences
      setState(() {
        _commitSymptomText();
        _symptomsError = false;
        _showSymptomSuggestions = true;
      });
      return;
    }
    setState(() => _showSymptomSuggestions = true);
  }

  Widget _symptomsSection() {
    final query = _sympCtrl.text.trim();
    final available = kDefaultSymptoms
        .where((s) => !_symptomChips.any((c) => c.toLowerCase() == s.toLowerCase()));
    final filtered = (query.isEmpty
            ? available
            : available.where((s) => s.toLowerCase().contains(query.toLowerCase())))
        .toList();
    final showDropdown = _showSymptomSuggestions;
    final canAddCustom = query.isNotEmpty &&
        !_symptomChips.any((c) => c.toLowerCase() == query.toLowerCase()) &&
        !kDefaultSymptoms.any((s) => s.toLowerCase() == query.toLowerCase());

    return TapRegion(
      onTapOutside: (_) {
        if (_showSymptomSuggestions || _sympCtrl.text.trim().isNotEmpty) {
          setState(() {
            _commitSymptomText();
            if (_symptomChips.isNotEmpty) _symptomsError = false;
            _showSymptomSuggestions = false;
          });
        }
      },
      child: KeyedSubtree(key: _sympKey, child: _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _secLabel(_isDentist ? (_dentistRepeat ? 'Chief complaint' : 'Chief complaint *') : 'Symptoms *'), _gap(8),
        // One box: pills + typing area together
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _showSymptomSuggestions = true),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: kBg, borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _symptomsError ? kError : (_showSymptomSuggestions ? kPrimary : kBorder),
                width: _showSymptomSuggestions ? 1.5 : 1),
            ),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final s in _symptomChips)
                Chip(
                  label: Text(s, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.black)),
                  backgroundColor: kPrimary.withValues(alpha: 0.08),
                  side: BorderSide(color: kPrimary.withValues(alpha: 0.3)),
                  visualDensity: VisualDensity.compact,
                  deleteIcon: const Icon(Icons.close_rounded, size: 14, color: Colors.black),
                  onDeleted: () => setState(() => _symptomChips.remove(s)),
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 140, maxWidth: 260),
                child: IntrinsicWidth(
                  child: TextField(textCapitalization: TextCapitalization.sentences, 
                    controller: _sympCtrl, maxLines: 1,
                    onTap: () => setState(() => _showSymptomSuggestions = true),
                    onChanged: _onSymptomChanged,
                    onSubmitted: (_) => setState(() { _commitSymptomText(); _symptomsError = false; }),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF1A1D2E)),
                    decoration: InputDecoration(
                      isDense: true, border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      hintText: _symptomChips.isEmpty ? (_isDentist ? 'Enter chief complaint…' : 'Enter patient symptoms…') : 'Add another…',
                      hintStyle: const TextStyle(fontSize: 12, color: kTextMuted),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
        if (_symptomsError) ...[
          _gap(4),
          const Text('This field is required', style: TextStyle(fontSize: 11, color: kError, fontWeight: FontWeight.w600)),
        ],
        if (showDropdown) ...[
          _gap(6),
          if (filtered.isNotEmpty || canAddCustom)
            Container(
              constraints: const BoxConstraints(maxHeight: 220),
              decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kBorder),
                boxShadow: const [BoxShadow(color: Color(0x10000000), blurRadius: 8, offset: Offset(0, 3))],
              ),
              child: ListView.separated(
                shrinkWrap: true, padding: EdgeInsets.zero,
                itemCount: filtered.length + (canAddCustom ? 1 : 0),
                separatorBuilder: (_, __) => const Divider(height: 1, color: kBorder, indent: 12, endIndent: 12),
                itemBuilder: (_, i) {
                  if (canAddCustom && i == 0) {
                    return InkWell(
                      onTap: () => _addSymptom(query),
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Row(children: [
                          const Icon(Icons.add_circle_outline_rounded, color: kPrimary, size: 15),
                          const SizedBox(width: 9),
                          Expanded(child: Text('Add "$query"',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kPrimary),
                              overflow: TextOverflow.ellipsis)),
                        ]),
                      ),
                    );
                  }
                  final s = filtered[i - (canAddCustom ? 1 : 0)];
                  return InkWell(
                    onTap: () => _addSymptom(s),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(children: [
                        const Icon(Icons.sick_outlined, color: kPrimary, size: 13),
                        const SizedBox(width: 9),
                        Expanded(child: Text(s,
                            style: const TextStyle(fontSize: 12, color: kTextPrimary),
                            overflow: TextOverflow.ellipsis)),
                      ]),
                    ),
                  );
                },
              ),
            )
          else
            Padding(padding: const EdgeInsets.only(top: 5), child: Row(children: [
              const Icon(Icons.info_outline_rounded, size: 12, color: kTextMuted),
              const SizedBox(width: 5),
              Expanded(child: Text('No matching symptom — you can type your own',
                  style: const TextStyle(fontSize: 11, color: kTextMuted))),
            ])),
        ],
      ]))),
    );
  }

  // DEMO: layout switcher — see prescription_med_demos.dart
  List<Widget> _medSection(List<Medicine> medicines) {
    if (medLayoutDemo == 0) return [..._buildMedCards(medicines), if (_meds.isEmpty) _emptyMeds()];
    final stock = ref.watch(clinicStockProvider(widget.clinicId)).valueOrNull ?? const <int, ClinicStockItem>{};
    void changed() => setState(() {});
    return [switch (medLayoutDemo) {
      1 => MedTableDemo(meds: _meds, medicines: medicines, stock: stock, changed: changed),
      2 => MedChipsDemo(meds: _meds, medicines: medicines, stock: stock, changed: changed),
      _ => MedWizardDemo(meds: _meds, medicines: medicines, stock: stock, changed: changed),
    }];
  }

  Widget _medicinesHeader() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    MedLayoutSwitcher(onChanged: (i) => setState(() => saveMedLayout(i))),
    const SizedBox(height: 8),
    _medicinesHeaderRow(),
  ]);

  Widget _medicinesHeaderRow() => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      _secLabel('Medicines', bare: true),
      if (_visitRows.any((v) => '${v['med_lines'] ?? ''}'.isNotEmpty))
        TextButton.icon(
          onPressed: _showPrevMeds,
          icon: const Icon(Icons.history_rounded, size: 16),
          label: const Text('Previous medicines', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ),
      if (medLayoutDemo == 0) GestureDetector(
        onTap: _addMed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [_kGradFrom, _kGradTo],
                begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.add_rounded, color: Colors.white, size: 15),
            SizedBox(width: 5),
            Text('Add Medicine', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
    ],
  );
List<Widget> _buildMedCards(List<Medicine> medicines) {
  final stock = ref.watch(clinicStockProvider(widget.clinicId)).valueOrNull ?? const <int, ClinicStockItem>{};
  return List.generate(_meds.length, (i) =>
    Padding(
      key: _meds[i].cardKey,
      padding: const EdgeInsets.only(bottom: 12),
      child: _MedCard(
        index: _meds.length - i,  // ← i+1 ऐवजी हे
        entry: _meds[i], medicines: medicines, stock: stock,
        onDelete: () => _delMed(i),
        rebuild: () => setState(() {}),
        onMedicineAdded: (m) => _onNewMedicineAdded(_meds[i], m),
        allergies: _history.allergies.toList(), pregnant: _pregnantNow, quickAreas: _isDerm,
      ),
    ),
  );
}

  Future<void> _onNewMedicineAdded(MedicineEntry entry, Medicine created) async {
    await ref.read(doctorLoginViewModelProvider.notifier)
        .fetchAllMedicines(widget.doctorId);
    if (!mounted) return;

    final refreshed = ref.read(doctorLoginViewModelProvider).medicines?.valueOrNull
        ?? const <Medicine>[];
    final createdName = (created.medicineName ?? '').trim().toLowerCase();
    final match = refreshed.where((m) =>
        (m.medicineName ?? '').trim().toLowerCase() == createdName &&
        m.medTypeId == created.medTypeId,
    ).toList();
    final saved = match.isNotEmpty ? match.last : created;

    final newType = MedicineType.values.firstWhere(
      (t) => t.typeId == (saved.medTypeId ?? 1),
      orElse: () => MedicineType.tablet,
    );
    setState(() {
      entry.type         = newType;
      entry.medicineId   = saved.medicineId;
      entry.selectedName = saved.medicineName ?? '';
      entry.searchText   = '';
    });
  }
  Widget _emptyMeds() => _card(child: Center(child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 22),
    child: Column(children: [
      Container(
        width: 48, height: 48,
        decoration: BoxDecoration(color: kPrimaryLight, shape: BoxShape.circle),
        child: const Icon(Icons.medication_outlined, color: kPrimary, size: 22),
      ),
      const SizedBox(height: 8),
      const Text('No medicines added yet', style: TextStyle(color: kTextSecondary, fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 3),
      const Text('Tap "+ Add Medicine" above', style: TextStyle(color: kTextMuted, fontSize: 11)),
    ]),
  )));

  Widget _followUpCard() => _isDentist || _isDerm ? _dentistAdviceCard() : _generalFollowUpCard();

  Widget _dermProcedures() => !_isDerm ? const SizedBox.shrink() : _foldBox('dproc', 'Procedures', _plan.isEmpty ? '' : '${_plan.items.length} procedure${_plan.items.length == 1 ? '' : 's'} · ₹${_plan.estimate}',
        Padding(padding: const EdgeInsets.only(bottom: 2),
        child: DermProceduresCard(key: _dermProcKey, followDate: _followDate, onPickFollow: _pickDate,appointmentId: widget.appointmentId, plan: _plan, onChanged: () => setState(_syncPlan), patientId: widget.patientId, userType: widget.userTypeId, hasPendingPhotos: () => _dermPhotosKey.currentState?.hasPending ?? false, diagnosis: _derm.diagnosis, completed: _treatmentDone, onCompleted: (v) => setState(() => _treatmentDone = v))),
      );

  static const _dentalAdvice = ['Warm salt-water rinse', 'Avoid hot food 24 h', 'Soft brush', "Don't chew on that side"];
  static const _dermAdvice = ['Sunscreen daily', "Don't pick or squeeze", 'No scrub 48 h after peel', 'Oil-free moisturiser'];
  List<String> get _adviceOptions => _isDerm ? _dermAdvice : _dentalAdvice;
  final Set<String> _adviceChips = {};

  /// Dentist: advice chips (written into [_advCtrl]), next visit in 3 / 7 days or a picked date, then Preview / WhatsApp.
  Widget _dentistAdviceCard() {
    DateTime day(int n) { final t = DateTime.now().add(Duration(days: n)); return DateTime(t.year, t.month, t.day); }
    bool isIn(int n) => _followDate != null && DateUtils.isSameDay(_followDate, day(n));
    // dentist: next visit in 3 / 7 days; dermatologist: follow-up in 2 / 4 weeks
    final (shortDays, longDays) = _isDerm ? (14, 28) : (3, 7);
    final picked = _followDate != null && !isIn(shortDays) && !isIn(longDays);
    const teal = Color(0xFF0F7B6C);
    Widget pill(String t, bool on, VoidCallback tap) => GestureDetector(
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: on ? const Color(0xFFE3F5F1) : Colors.white, borderRadius: BorderRadius.circular(20),
              border: Border.all(color: on ? teal : const Color(0xFFE2E8F0)),
            ),
            child: Text(on ? '✓ $t' : t, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? teal : const Color(0xFF2D3748))),
          ),
        );
    return _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_isDerm ? 'Advice & follow-up' : 'Advice to patient', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), _gap(12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final a in _adviceOptions)
          pill(a, _adviceChips.contains(a), () => setState(() {
            _adviceChips.contains(a) ? _adviceChips.remove(a) : _adviceChips.add(a);
            _advCtrl.text = _adviceOptions.where(_adviceChips.contains).join(', ');
          })),
      ]), _gap(14),
      Text(_isDerm ? 'FOLLOW-UP' : 'NEXT VISIT', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .4)), _gap(8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        pill(_isDerm ? '2 wk' : '3 days', isIn(shortDays), () => _pickDate(preset: day(shortDays))),
        pill(_isDerm ? '4 wk' : '7 days', isIn(longDays), () => _pickDate(preset: day(longDays))),
        pill(picked ? DateFormat('d MMM').format(_followDate!) : 'Pick date', picked, _pickDate),
      ]),
    ]));
  }

  Widget _generalFollowUpCard() => _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _secLabel(_isDentist ? 'Advice & next visit' : 'Follow-up & Advice'), _gap(12),
    GestureDetector(
      onTap: _pickDate,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(color: kBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: kBorder)),
        child: Row(children: [
          Container(
            width: 28, height: 28,
            decoration: BoxDecoration(color: kPrimaryLight, borderRadius: BorderRadius.circular(7)),
            child: const Icon(Icons.event_rounded, color: kPrimary, size: 15),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(
            _followDate == null
                ? (_isDentist ? 'Select next appointment' : 'Select follow-up date & time')
                : '${_followDate!.day.toString().padLeft(2, '0')}/${_followDate!.month.toString().padLeft(2, '0')}/${_followDate!.year}'
                  '${_followTime == null ? '' : '  ·  ${_followTime!.format(context)}'}',
            style: TextStyle(
              fontSize: 13,
              color: _followDate == null ? kTextMuted : kTextPrimary,
              fontWeight: _followDate == null ? FontWeight.w400 : FontWeight.w600,
            ),
          )),
          const Icon(Icons.arrow_drop_down_rounded, color: kTextMuted, size: 20),
        ]),
      ),
    ),
    _gap(10),
    TextField(textCapitalization: TextCapitalization.sentences, 
      controller: _advCtrl, maxLines: 3,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF1A1D2E)),
      decoration: _ideco('Advice / instructions for patient…'),
    ),
  ]));

  // ── Bottom Action Bar ────────────────────────────────────────────

  Widget _bottomBar() {
    // Out of the way while typing — on a phone it ate a third of the space
    // left above the keyboard. "Done" on the keyboard brings it back.
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return const SizedBox.shrink();
    final isLoading = ref.watch(prescriptionViewModelProvider).isLoading || _isSubmitting;
    return Positioned(
      bottom: 0, left: 0, right: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(14, 10, 14, MediaQuery.of(context).padding.bottom + 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: kBorder)),
          boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 16, offset: Offset(0, -3))],
        ),
        // Fixed height + stretch: both buttons always the same height, labels on one line.
        child: SizedBox(
          height: 48,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_twoPages) ...[ // second screen: back to the history, no Skip any more
            OutlinedButton(
              onPressed: isLoading ? null : () => _goPage(0),
              style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), padding: const EdgeInsets.symmetric(horizontal: 12)),
              child: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 10),
          ] else ...[
          Expanded(
            flex: 2,
            child: OutlinedButton(
              onPressed: isLoading ? null : _onSkip,
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: kAmberLight, width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                backgroundColor: kAmberLight,
              ),
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.skip_next_rounded, size: 16, color: kAmberDark),
                  SizedBox(width: 4),
                  Text('Skip & Next', maxLines: 1,
                      style: TextStyle(color: kAmberDark, fontWeight: FontWeight.w700, fontSize: 13)),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 10),
          ],
          Expanded(
            flex: 3,
            child: isLoading
                ? Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [_kGradFrom, _kGradTo],
                          begin: Alignment.topLeft, end: Alignment.bottomRight),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: const SizedBox(height: 18, width: 18,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                  )
                : _CompleteDropdown(
                    onNext: _completePrescription,
                    onBack: _completeAndBack,
                    canFinish: () {
                      final error = _validate();
                      if (error != null) _showSnack(error, isError: true);
                      return error == null;
                    },
                  ),
          ),
        ]),
        ),
      ),
    );
  }

  // ── Shared helpers ───────────────────────────────────────────────
  Widget _card({required Widget child}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: kBorder),
      boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2))],
    ),
    child: child,
  );

  Widget _gap(double h) => SizedBox(height: h);

  Widget _secLabel(String t, {bool bare = false}) => Row(children: [
    Container(width: 3, height: 14, decoration: BoxDecoration(color: kPrimary, borderRadius: BorderRadius.circular(2))),
    const SizedBox(width: 7),
    Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kTextPrimary, letterSpacing: -0.2)),
  ]);

  InputDecoration _ideco(String hint, {bool hasError = false}) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(fontSize: 12, color: kTextMuted),
    filled: true, fillColor: kBg,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    border:        OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: hasError ? kError : kBorder)),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: hasError ? kError : kBorder)),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: hasError ? kError : kPrimary, width: 1.5)),
  );
}

// ════════════════════════════════════════════════════════════════════
//  _MedCard
// ════════════════════════════════════════════════════════════════════
class _MedCard extends StatefulWidget {
  final int index;
  final MedicineEntry entry;
  final List<Medicine> medicines;
  final Map<int, ClinicStockItem> stock;
  final VoidCallback onDelete;
  final VoidCallback rebuild;
  final ValueChanged<Medicine> onMedicineAdded;
  final List<String> allergies; // recorded allergies: a clashing medicine gets a red warning
  final bool pregnant;
  final bool quickAreas; // dermatologist: Face / Scalp / Body chips under Apply Area

  const _MedCard({
    required this.index, required this.entry, required this.medicines,
    required this.stock, required this.onDelete, required this.rebuild,
    required this.onMedicineAdded, this.allergies = const [], this.pregnant = false, this.quickAreas = false,
  });

  @override
  State<_MedCard> createState() => _MedCardState();
}

class _MedCardState extends State<_MedCard> {
  MedicineEntry get e => widget.entry;
  late TextEditingController _durCtrl;
  late TextEditingController _areaCtrl;
  late TextEditingController _qtyCtrl;
  late TextEditingController _priceCtrl;
  bool _showSuggestions = false;

  @override
  void initState() { super.initState(); _initControllers(); }

  void _initControllers() {
    _durCtrl   = TextEditingController(text: e.duration);
    _areaCtrl  = TextEditingController(text: e.lotionApplyArea);
    _qtyCtrl   = TextEditingController(text: e.qtyGiven);
    _priceCtrl = TextEditingController(text: e.unitPrice);
  }

  void _disposeControllers() {
    _durCtrl.dispose(); _areaCtrl.dispose(); _qtyCtrl.dispose(); _priceCtrl.dispose();
  }

  // Keep the suggested quantity in step with dosage / duration until the
  // doctor types their own.
  void _autoQty() {
    if (!e.fromClinic || !e.qtyAuto) return;
    e.qtyGiven = e.suggestedQty();
    _qtyCtrl.text = e.qtyGiven;
  }

  void _onDuration(String v) { e.duration = v; setState(_autoQty); }

  void _setSource(String source) => setState(() {
    e.source = source;
    e.hasError = false;
    if (e.fromClinic) {
      e.qtyAuto = true;
      _autoQty();
      final price = widget.stock[e.medicineId]?.salePrice;
      if (e.unitPrice.isEmpty && price != null) {
        e.unitPrice = _fmt(price);
        _priceCtrl.text = e.unitPrice;
      }
      if (e.type == MedicineType.injections) e.administered = true;
    }
  });

  static String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  String _freqFromDosage(String dosage) {
    final parts = dosage.split('-');
    if (parts.length < 3) return e.frequency;
    return parts.map((p) => p == '0' ? '0' : '1').join('-');
  }

  // void _onTypeChange(MedicineType t) {
  //   _disposeControllers();
  //   e.type = t;
  //   e.medicineId = null; e.selectedName = null; e.searchText = '';
  //   e.dosage = '1-0-1'; e.frequency = '1-0-1'; e.duration = '';
  //     e.powderForm       = 'Loose Powder';   // NEW
  // e.inhalerType      = 'MDI';            // NEW
  // e.inhalerTechnique = 'Shake & Inhale'; // NEW
  //   _initControllers();
  //   setState(() {});
  //   widget.rebuild();
  // }
void _onTypeChange(MedicineType t) {
  _disposeControllers();
  e.type = t;
  e.medicineId = null; e.selectedName = null; e.searchText = '';
  
  // ← Type-specific default dosage
  switch (t.base) {
    case MedicineType.powders:
      e.dosage = '½ tsp-0-½ tsp';
      e.frequency = '1-0-1';
      break;
    case MedicineType.inhalers:
    case MedicineType.sprays:
      e.dosage = '1 puff-0-1 puff';
      e.frequency = '1-0-1';
      break;
    case MedicineType.drops:
      e.dosage = '2-0-2';
      e.frequency = '1-0-1';
      break;
    case MedicineType.syrups:
      e.dosage = '5ml-0-5ml';
      e.frequency = '1-0-1';
      break;
    default:
      e.dosage = '1-0-1';
      e.frequency = '1-0-1';
  }
  
  e.duration = '';
  e.powderForm = 'Loose Powder';
  e.inhalerType = 'MDI';
  e.inhalerTechnique = 'Shake & Inhale';
  e.source = 'outside'; e.administered = false;
  e.qtyGiven = ''; e.unitPrice = ''; e.qtyAuto = true;
  _initControllers();
  setState(() {});
  widget.rebuild();
}
  @override
  void dispose() { _disposeControllers(); super.dispose(); }

  static const _timingOpts = ['After Food', 'Before Food', 'With Food', 'Empty Stomach', 'At Bedtime', 'As Directed'];
  static const _routeOpts  = ['IV', 'IM', 'SC', 'Intradermal'];
  static const _appOpts    = ['Eyes', 'Ears', 'Nose', 'Both Eyes', 'Both Ears'];
  static const _sprayUsage = ['Nasal', 'Oral (Inhaler)', 'Throat'];

  @override
  Widget build(BuildContext context) {
    final tc = e.type.color;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: e.hasError ? kError : tc.withValues(alpha: 0.30), width: e.hasError ? 1.6 : 1.2),
        boxShadow: [BoxShadow(color: tc.withValues(alpha: 0.06), blurRadius: 10, offset: const Offset(0, 2))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _header(tc),
        if (drugWarning(e.selectedName ?? e.searchText, allergies: widget.allergies, pregnant: widget.pregnant) case final w?)
          Container(
            width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            color: const Color(0xFFFDE8E8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.warning_amber_rounded, size: 18, color: Color(0xFFC62828)),
              const SizedBox(width: 8),
              Expanded(child: Text(w, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFC62828)))),
            ]),
          ),
        Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 14), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [_body(), if (e.medicineId != null) _supplySection()],
        )),
      ]),
    );
  }

  Widget _header(Color tc) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: tc.withValues(alpha: 0.07),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
    ),
    child: Row(children: [
      Container(
        width: 28, height: 28,
        decoration: BoxDecoration(color: tc.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(7)),
        child: Icon(e.type.icon, color: tc, size: 14),
      ),
      const SizedBox(width: 9),
  Text('Medicine ${widget.index}',  
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kTextPrimary)),
      const Spacer(),
      GestureDetector(
        onTap: widget.onDelete,
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(color: kRedLight, borderRadius: BorderRadius.circular(7)),
          child: const Icon(Icons.delete_outline_rounded, color: kError, size: 16),
        ),
      ),
    ]),
  );

  Widget _body() {
    switch (e.type.base) {
      case MedicineType.tablet:    return _commonBody();
      case MedicineType.syrups:     return _commonBody();
          case MedicineType.drops:     return _dropsBody();
        case MedicineType.injections: return _injBody();
  
      case MedicineType.lotions:    return _lotionBody();
        case MedicineType.inhalers:  return _inhalersBody();
      case MedicineType.sprays:     return _sprayBody();
       case MedicineType.powders:   return _powdersBody();
      case MedicineType.consumables: return _nameSearch(); // syringe, IV set: just name + qty
      default: return _commonBody(); // unreachable: `base` never returns ids 10-19
    }
  }

  // ── Supply: clinic stock or medical shop ─────────────────────────
  Widget _supplySection() {
    final item = widget.stock[e.medicineId];
    final unit = item?.unit ?? '';
    final qty = double.tryParse(e.qtyGiven) ?? 0;
    final short = e.fromClinic && item != null && qty > item.balance;

    final (String badge, Color bg, Color fg) = item == null
        ? ('Not in clinic stock', kBg, kTextSecondary)
        : item.balance <= 0
            ? ('Out of stock', kRedLight, kRedDark)
            : item.isLow
                ? ('Low: ${_fmt(item.balance)} $unit', kAmberLight, kAmberDark)
                : ('In stock: ${_fmt(item.balance)} $unit', kGreenLight, kGreenDark);

    Widget choice(String value, String label, IconData icon) => Expanded(
      child: ChoiceChip(
        selected: e.source == value,
        onSelected: (_) => _setSource(value),
        avatar: Icon(icon, size: 15, color: e.source == value ? Colors.white : kTextSecondary),
        label: SizedBox(width: double.infinity, child: Text(label, overflow: TextOverflow.ellipsis)),
        labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
            color: e.source == value ? Colors.white : kTextPrimary),
        selectedColor: kPrimary,
        backgroundColor: kBg,
        showCheckmark: false,
        side: const BorderSide(color: kBorder),
      ),
    );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _gap(12),
      Row(children: [
        _lbl('Supply'),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
          child: Text(badge.trim(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: fg)),
        ),
      ]),
      _gap(6),
      Row(children: [
        choice('clinic', 'Clinic stock', Icons.inventory_2_outlined),
        const SizedBox(width: 8),
        choice('outside', 'Medical shop', Icons.storefront_outlined),
      ]),
      if (e.type == MedicineType.injections)
        CheckboxListTile(
          value: e.administered,
          onChanged: (v) => setState(() => e.administered = v ?? false),
          title: const Text('Given at clinic', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kTextPrimary)),
          subtitle: e.fromClinic ? null : const Text('Patient brought it from a medical shop',
              style: TextStyle(fontSize: 11, color: kTextMuted)),
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          activeColor: kPrimary,
        ),
      if (e.fromClinic) ...[
        _gap(10),
        _r2([
          _numField('Qty given${unit.isEmpty ? '' : ' ($unit)'}', _qtyCtrl, (v) {
            e.qtyGiven = v;
            e.qtyAuto = false;
            setState(() => e.hasError = false);
          }),
          _numField('Price per unit (₹)', _priceCtrl, (v) => e.unitPrice = v),
        ]),
        if (short) ...[
          _gap(5),
          Row(children: [
            const Icon(Icons.warning_amber_rounded, size: 13, color: kAmberDark),
            const SizedBox(width: 5),
            Expanded(child: Text('Only ${_fmt(item.balance)} in stock — stock will go negative',
                style: const TextStyle(fontSize: 11, color: kAmberDark))),
          ]),
        ],
      ],
    ]);
  }

  Widget _numField(String label, TextEditingController ctrl, ValueChanged<String> onChanged) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _lbl(label), _gap(5),
        TextField(
          controller: ctrl, onChanged: onChanged,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF1A1D2E)),
          decoration: _ideco('0'),
        ),
      ]);
  Widget _powdersBody() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
  _nameSearch(), _gap(10),
  _dropField('Form', e.powderForm, ['Loose Powder', 'Sachet', 'Dusting Powder', 'Oral Powder'],
      (v) => setState(() => e.powderForm = v!)),
  _gap(10),
  _dosagePicker(label: 'Dose per slot'), _gap(10),
  _r2([
    _txtField('Duration', 'e.g. 5 days', _durCtrl, onChanged: _onDuration),
    _dropField('Timing', e.timing, _timingOpts, (v) => setState(() => e.timing = v!)),
  ]),
]);

Widget _inhalersBody() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
  _nameSearch(), _gap(10),
  _r2([
    _dropField('Inhaler Type', e.inhalerType,
        ['MDI', 'DPI', 'Nebulizer', 'Soft Mist', 'BAI'],
        (v) => setState(() => e.inhalerType = v!)),
    _dropField('Usage', e.sprayUsage,
        ['Bronchodilator', 'Steroid', 'Combination', 'Rescue', 'Preventer'],
        (v) => setState(() => e.sprayUsage = v!)),
  ]),
  _gap(10),
  _dosagePicker(label: 'Puffs per slot'), _gap(10),
  _r2([
    _txtField('Duration', 'e.g. 30 days', _durCtrl, onChanged: _onDuration),
    _dropField('Timing', e.timing, _timingOpts, (v) => setState(() => e.timing = v!)),
  ]),
  _gap(10),
  _dropField('Device Technique', e.inhalerTechnique,
      ['Shake & Inhale', 'Slow Deep Breath', 'Breath-Actuated', 'Spacer Required'],
      (v) => setState(() => e.inhalerTechnique = v!)),
]);

  Widget _dosagePicker({String? label}) => SlotPickerField(
    key: ValueKey('dosage_${e.type.base.name}'),
    label: label ?? 'Dosage per slot',
    subLabel: 'Morning – Afternoon – Night',
    typeKey: e.type.base.name,
    accentColor: e.type.color,
    initialValue: e.dosage,
    optsMap: _kDosageOpts,
    onChanged: (val) => setState(() {
      e.dosage = val;
      e.frequency = _freqFromDosage(val);
      _autoQty();
    }),
  );

  Widget _commonBody() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _nameSearch(), _gap(10),
    _dosagePicker(), _gap(10),
    _r2([
      _txtField('Duration', 'e.g. 5 days', _durCtrl, onChanged: _onDuration),
      _dropField('Timing', e.timing, _timingOpts, (v) => setState(() => e.timing = v!)),
    ]),
  ]);

  Widget _injBody() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _nameSearch(), _gap(10),
    _dropField('Route', e.injRoute, _routeOpts, (v) => setState(() => e.injRoute = v!)),
    _gap(10), _dosagePicker(), _gap(10),
    _r2([
      _txtField('Duration', 'e.g. 3 days', _durCtrl, onChanged: _onDuration),
      _dropField('Timing', e.timing, _timingOpts, (v) => setState(() => e.timing = v!)),
    ]),
  ]);

  Widget _dropsBody() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _nameSearch(), _gap(10),
    _dropField('Application', e.dropsApplication, _appOpts, (v) => setState(() => e.dropsApplication = v!)),
    _gap(10), _dosagePicker(label: 'Drops per slot'), _gap(10),
    _r2([
      _txtField('Duration', 'e.g. 5 days', _durCtrl, onChanged: _onDuration),
      _dropField('Timing', e.timing, _timingOpts, (v) => setState(() => e.timing = v!)),
    ]),
  ]);

  Widget _lotionBody() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _nameSearch(), _gap(10),
    _txtField('Apply Area / Body Part', 'e.g. Scalp, Face', _areaCtrl, onChanged: (v) => e.lotionApplyArea = v),
    if (widget.quickAreas) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 8, runSpacing: 6, children: [
      for (final a in const ['Face', 'Scalp', 'Body', 'Hands', 'Feet', 'Lips', 'Nails'])
        ChoiceChip(
          label: Text(a, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          selected: _areaCtrl.text.split(',').map((x) => x.trim()).contains(a),
          visualDensity: VisualDensity.compact,
          onSelected: (_) => setState(() {
            final cur = _areaCtrl.text.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
            cur.contains(a) ? cur.remove(a) : cur.add(a);
            _areaCtrl.text = cur.join(', ');
            e.lotionApplyArea = _areaCtrl.text;
          }),
        ),
    ])),
    _gap(10), _dosagePicker(label: 'Application per slot'), _gap(10),
    _txtField('Duration', 'e.g. 7 days', _durCtrl, onChanged: _onDuration),
  ]);

  Widget _sprayBody() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _nameSearch(), _gap(10),
    _dropField('Usage', e.sprayUsage, _sprayUsage, (v) => setState(() => e.sprayUsage = v!)),
    _gap(10), _dosagePicker(label: 'Puffs per slot'), _gap(10),
    _r2([
      _txtField('Duration', 'e.g. 7 days', _durCtrl, onChanged: _onDuration),
      _dropField('Timing', e.timing, _timingOpts, (v) => setState(() => e.timing = v!)),
    ]),
  ]);

  void _onMedicineSelected(Medicine m) {
    final newType = MedicineType.values.firstWhere(
      (t) => t.typeId == (m.medTypeId ?? 1),
      orElse: () => MedicineType.tablet,
    );
    if (newType != e.type) {
      _onTypeChange(newType);
    }
    setState(() {
      e.selectedName    = m.medicineName ?? '';
      e.medicineId      = m.medicineId;
      e.searchText      = '';
      _showSuggestions  = false;
    });
    // In stock here → hand it over from the clinic by default
    final item = widget.stock[m.medicineId];
    e.unitPrice = ''; _priceCtrl.text = '';
    _setSource(item != null && item.balance > 0 ? 'clinic' : 'outside');
  }

  Widget _nameSearch() {
    final all = widget.medicines;
    final filtered = e.searchText.isEmpty
        ? (List<Medicine>.from(all)
            ..sort((a, b) => (a.medicineName ?? '').toLowerCase().compareTo((b.medicineName ?? '').toLowerCase())))
        : all.where((m) => (m.medicineName ?? '').toLowerCase().contains(e.searchText.toLowerCase())).toList();
    final showDropdown = _showSuggestions || e.searchText.isNotEmpty;

    return TapRegion(
      onTapOutside: (_) { if (_showSuggestions) setState(() => _showSuggestions = false); },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _lbl('Medicine Name'), _gap(5),
      if (e.selectedName != null)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: e.type.colorLight,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: e.type.color.withValues(alpha: 0.3)),
          ),
          child: Row(children: [
            Icon(e.type.icon, color: e.type.color, size: 15),
            const SizedBox(width: 8),
            Expanded(child: Text(e.selectedName!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kTextPrimary),
                overflow: TextOverflow.ellipsis)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: e.type.color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(5)),
              child: Text(e.type.label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: e.type.colorDark)),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () => setState(() { e.selectedName = null; e.medicineId = null; e.searchText = ''; }),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(color: kBorder, shape: BoxShape.circle),
                child: const Icon(Icons.close_rounded, size: 11, color: kTextSecondary),
              ),
            ),
          ]),
        )
      else ...[
        TextField(textCapitalization: TextCapitalization.words, 
          onTap: () => setState(() => _showSuggestions = true),
          onChanged: (v) => setState(() { e.searchText = v; _showSuggestions = true; }),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF1A1D2E)),
          decoration: _ideco('Search medicine name…').copyWith(
            prefixIcon: const Padding(padding: EdgeInsets.symmetric(horizontal: 11),
                child: Icon(Icons.search_rounded, color: kPrimary, size: 16)),
            prefixIconConstraints: const BoxConstraints(minWidth: 40),
          ),
        ),
        if (showDropdown) ...[
          _gap(4),
          if (filtered.isNotEmpty)
            Container(
              constraints: const BoxConstraints(maxHeight: 200),
              decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kBorder),
                boxShadow: const [BoxShadow(color: Color(0x10000000), blurRadius: 8, offset: Offset(0, 3))],
              ),
              child: ListView.separated(
                shrinkWrap: true, padding: EdgeInsets.zero,
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const Divider(height: 1, color: kBorder, indent: 12, endIndent: 12),
                itemBuilder: (_, i) {
                  final med = filtered[i];
                  final medType = MedicineType.values.firstWhere(
                    (t) => t.typeId == (med.medTypeId ?? 1),
                    orElse: () => MedicineType.tablet,
                  );
                  return InkWell(
                    onTap: () => _onMedicineSelected(med),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(children: [
                        Icon(medType.icon, color: medType.color, size: 13),
                        const SizedBox(width: 9),
                        Expanded(child: Text(med.medicineName ?? '',
                            style: const TextStyle(fontSize: 12, color: kTextPrimary),
                            overflow: TextOverflow.ellipsis)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: medType.colorLight, borderRadius: BorderRadius.circular(5)),
                          child: Text(medType.label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: medType.colorDark)),
                        ),
                      ]),
                    ),
                  );
                },
              ),
            )
          else
            Padding(padding: const EdgeInsets.only(top: 5), child: Row(children: [
              const Icon(Icons.info_outline_rounded, size: 12, color: kTextMuted),
              const SizedBox(width: 5),
              Expanded(child: Text(e.searchText.isEmpty
                      ? 'No medicines added yet'
                      : 'No medicine found for "${e.searchText}"',
                  style: const TextStyle(fontSize: 11, color: kTextMuted))),
            ])),
          _gap(6),
          InkWell(
            onTap: _openAddMedicinePopup,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: kPrimaryLight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kPrimary.withValues(alpha: 0.3)),
              ),
              child: const Row(children: [
                Icon(Icons.add_circle_outline_rounded, color: kPrimary, size: 15),
                SizedBox(width: 8),
                Text('Add New Medicine', style: TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w700, color: kPrimary)),
              ]),
            ),
          ),
        ],
      ],
    ]));
  }

  void _openAddMedicinePopup() {
    setState(() => _showSuggestions = false);
    final dialogNavigator = Navigator.of(context);
    showDialog(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480, maxHeight: 640),
          child: AddMedicinePage(
            onSaved: (created) {
              // Defer past AddMedicinePage's own _save() completion (it keeps
              // using `ref`/`context` right after this callback returns) so
              // popping the dialog here doesn't dispose it mid-call.
              Future.microtask(() {
                if (dialogNavigator.mounted) dialogNavigator.pop();
                if (mounted) widget.onMedicineAdded(created);
              });
            },
          ),
        ),
      ),
    );
  }

  Widget _txtField(String label, String hint, TextEditingController ctrl,
      {required ValueChanged<String> onChanged}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _lbl(label), _gap(5),
        TextField(textCapitalization: TextCapitalization.sentences, controller: ctrl, onChanged: onChanged,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF1A1D2E)),
          decoration: _ideco(hint)),
      ]);

  Widget _dropField(String label, String value, List<String> opts, ValueChanged<String?> cb) {
    final safe = opts.contains(value) ? value : opts.first;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _lbl(label), _gap(5),
      DropdownButtonFormField<String>(
        initialValue: safe, isExpanded: true,
        items: opts.map((o) => DropdownMenuItem(value: o,
            child: Text(o, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis))).toList(),
        onChanged: cb,
        decoration: _ideco('').copyWith(contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
        dropdownColor: Colors.white,
        icon: const Icon(Icons.keyboard_arrow_down_rounded, color: kTextMuted, size: 17),
      ),
    ]);
  }

  Widget _r2(List<Widget> ch) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Expanded(child: ch[0]), const SizedBox(width: 8), Expanded(child: ch[1]),
  ]);

  Widget _lbl(String t) => Text(t, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: kTextSecondary, letterSpacing: 0.1));

  Widget _gap(double h) => SizedBox(height: h);

  InputDecoration _ideco(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(fontSize: 12, color: kTextMuted),
    filled: true, fillColor: kBg,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    border:        OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: kBorder)),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: kBorder)),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: kPrimary, width: 1.5)),
  );
}

// ════════════════════════════════════════════════════════════════════
//  _PreviousHistorySheet — this patient's past visits with THIS doctor,
//  newest first. Tap a date to open that visit's prescription.
// ════════════════════════════════════════════════════════════════════
class _PreviousHistoryPage extends StatelessWidget {
  final String patientName;
  final List<AppointmentList> visits;
  final ValueChanged<AppointmentList> onSelect;

  const _PreviousHistoryPage({
    required this.patientName,
    required this.visits,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: Column(children: [
        Container(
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
                    child: const Icon(Icons.arrow_back_ios_new_rounded, color: kTextPrimary, size: 15),
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 34, height: 34,
                  decoration: BoxDecoration(
                    color: kPurpleLight,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kPurple.withValues(alpha: 0.2)),
                  ),
                  child: const Icon(Icons.history_rounded, color: kPurpleDark, size: 16),
                ),
                const SizedBox(width: 8),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Previous History', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: kTextPrimary)),
                  const SizedBox(height: 1),
                  Text(patientName, style: const TextStyle(fontSize: 11, color: kTextSecondary), overflow: TextOverflow.ellipsis),
                ])),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: kPurpleLight, borderRadius: BorderRadius.circular(20)),
                  child: Text('${visits.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: kPurpleDark)),
                ),
              ]),
            ),
          ),
        ),
        Expanded(
          child: PatientVisitHistoryList(visits: visits, onSelect: onSelect),
        ),
      ]),
    );
  }
}


/// One patient's past visits, newest first; tap opens that visit. Used by the
/// Previous History page and the History tab of the prescription details.
class PatientVisitHistoryList extends StatelessWidget {
  final List<AppointmentList> visits;
  final ValueChanged<AppointmentList> onSelect;

  const PatientVisitHistoryList({super.key, required this.visits, required this.onSelect});

  String _fmtDate(String? raw) {
    final d = DateTime.tryParse(raw ?? '');
    return d == null ? 'Unknown date' : DateFormat('EEEE, d MMMM yyyy').format(d);
  }

  @override
  Widget build(BuildContext context) {
    return visits.isEmpty
        ? const Center(child: Text('No previous visits', style: TextStyle(color: kTextMuted, fontSize: 13)))
        : ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            itemCount: visits.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final v = visits[i];
              return GestureDetector(
                onTap: () => onSelect(v),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kBorder),
                    boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2))],
                  ),
                  child: Row(children: [
                    Container(
                      width: 36, height: 36,
                      decoration: BoxDecoration(color: kPurpleLight, borderRadius: BorderRadius.circular(10)),
                      child: const Icon(Icons.event_note_rounded, color: kPurpleDark, size: 16),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_fmtDate(v.appointmentDate), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kTextPrimary)),
                      if (v.queueNumber != null) ...[
                        const SizedBox(height: 3),
                        Text('Queue #${v.queueNumber}', style: const TextStyle(fontSize: 11, color: kTextMuted)),
                      ],
                    ])),
                    const Icon(Icons.chevron_right_rounded, color: kTextMuted, size: 20),
                  ]),
                ),
              );
            },
          );
  }
}
