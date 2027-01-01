import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:qless/presentation/doctor/widgets/plan_rows_view.dart';

/// Dentist case sheet: medical + dental history. One copy per doctor and patient, copied forward to every visit
/// (backend: GET/PUT doctor/insert/dentalCase/:patient_id).
class DentalHistory {
  static const conditions = ['Hypertension', 'Diabetes', 'Asthma', 'Thyroid', 'Heart disease', 'Bleeding disorder', 'Epilepsy', 'Kidney disease', 'Hepatitis / HIV'];
  static const noneKnown = 'None known';
  static const allergyOptions = [noneKnown, 'Penicillin', 'Sulfa drugs', 'Painkillers (NSAIDs)', 'Local anaesthetic', 'Latex'];
  static const habitOptions = ['Smoking', 'Gutkha / tobacco', 'Alcohol', 'Teeth grinding'];
  static const lastVisitOptions = ['< 6 months', '6–12 months', '> 1 year', 'Never'];
  static const pastTreatmentOptions = ['Scaling', 'Filling', 'Root canal', 'Extraction', 'Crown / Bridge', 'Braces', 'Implant', 'Denture'];
  static const problemOptions = ['Sensitivity', 'Bleeding gums', 'Bad breath', 'Pain on chewing', 'Jaw clicking'];
  static const _serious = {'Diabetes', 'Hypertension', 'Heart disease', 'Bleeding disorder', 'Epilepsy', 'Hepatitis / HIV'};

  final Set<String> conditionSet = {}, allergies = {}, habits = {}, pastTreatment = {}, problems = {};
  final List<String> medicines = [];
  final Map<String, String> pastDetails = {}; // treatment -> "Tooth 36", "Tooth 27 · 2024"
  bool healthy = false; // "Nil – healthy": the doctor asked and there is nothing to record
  /// "Controlled? / Since" for each ticked chronic condition (see [withDetails]): controlled is Yes / No / Not sure.
  final Map<String, ({String controlled, String since})> details = {};
  static const withDetails = ['Hypertension', 'Diabetes', 'Asthma', 'Thyroid', 'Heart disease', 'Epilepsy', 'Kidney disease'];
  String controlledOf(String c) => details[c]?.controlled ?? '';
  String sinceOf(String c) => details[c]?.since ?? '';
  void setDetail(String c, {String? controlled, String? since}) =>
      details[c] = (controlled: controlled ?? controlledOf(c), since: since ?? sinceOf(c));
  /// Dermatologist's skin history; saved with the dental part of the same case sheet (no backend change).
  final Set<String> skinPast = {}, skinFamily = {}, skinAtopy = {}, skinLife = {};
  String skinNotes = '', skinSteroid = '', skinSteroidNote = '', skinPeriods = '', skinPregnant = ''; // steroid: Yes / No / Not sure; pregnant: No / Yes / Breastfeeding
  Map<String, dynamic> skinFindings = {}; // the dermatologist's Findings chart, carried to the next visit (see DermFindings.toJson)
  String get skinText => [
        if (skinPast.isNotEmpty) 'Past: ${skinPast.join('/')}',
        if (skinFamily.isNotEmpty) 'Family: ${skinFamily.join('/')}',
        if (skinAtopy.isNotEmpty) 'Allergy tendency: ${skinAtopy.join('/')}',
        if (skinLife.isNotEmpty) skinLife.join('/'),
        if (skinSteroid.isNotEmpty) 'Steroid cream: $skinSteroid${skinSteroidNote.trim().isEmpty ? '' : ' (${skinSteroidNote.trim()})'}',
        if (skinPeriods.isNotEmpty) 'Periods ${skinPeriods.toLowerCase()}',
        if (skinPregnant == 'Yes' || skinPregnant == 'Breastfeeding') skinPregnant == 'Yes' ? 'Pregnant' : 'Breastfeeding',
        if (skinNotes.trim().isNotEmpty) skinNotes.trim(),
      ].join(', ');
  String lastVisit = '', brushing = '', notes = '';
  bool floss = false, mouthwash = false;
  DateTime? savedAt; // when the doctor last saved it (set on load), shown as "Copied from last visit (date)"

  bool get isEmpty => healthy == false && toJson().values.every((s) => s is String ? s.isEmpty : s is bool ? !s : s is Map ? s.isEmpty : (s as Iterable).isEmpty);

  /// Allergies that are real (not the "None known" tick).
  Iterable<String> get realAllergies => allergies.where((a) => a != noneKnown);

  /// Alert shown on top, e.g. "Diabetes · Allergic to Penicillin".
  String get alert => [
        ...conditionSet.where(_serious.contains),
        if (realAllergies.isNotEmpty) 'Allergic to ${realAllergies.join(', ')}',
        if (skinPregnant == 'Yes') 'Pregnant' else if (skinPregnant == 'Breastfeeding') 'Breastfeeding',
      ].join(' · ');

  Map<String, dynamic> toJson() => {
        'healthy': healthy, 'conditions': conditionSet.toList(), 'allergies': allergies.toList(), 'habits': habits.toList(),
        'medicines': medicines,
        'details': {for (final c in conditionSet.where(details.containsKey)) c: {'controlled': details[c]!.controlled, 'since': details[c]!.since}},
        'last_visit': lastVisit, 'past_treatment': pastTreatment.toList(), 'past_details': pastDetails,
        'problems': problems.toList(), 'brushing': brushing, 'floss': floss, 'mouthwash': mouthwash, 'notes': notes,
        'skin_past': skinPast.toList(), 'skin_family': skinFamily.toList(), 'skin_atopy': skinAtopy.toList(), 'skin_life': skinLife.toList(),
        'skin_steroid': skinSteroid, 'skin_steroid_note': skinSteroidNote, 'skin_periods': skinPeriods, 'skin_pregnant': skinPregnant, 'skin_notes': skinNotes, 'skin_findings': skinFindings,
      };

  void fromJson(Map<String, dynamic> j) {
    List<String> l(String k) => [for (final e in (j[k] as List? ?? const [])) '$e'];
    healthy = j['healthy'] == true;
    conditionSet..clear()..addAll(l('conditions'));
    allergies..clear()..addAll(l('allergies'));
    habits..clear()..addAll(l('habits'));
    pastTreatment..clear()..addAll(l('past_treatment'));
    problems..clear()..addAll(l('problems'));
    medicines..clear()..addAll(l('medicines'));
    pastDetails..clear()..addAll({for (final e in ((j['past_details'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'});
    details.clear();
    for (final e in ((j['details'] as Map?) ?? const {}).entries) {
      final v = Map<String, dynamic>.from(e.value as Map);
      details['${e.key}'] = (controlled: '${v['controlled'] ?? ''}', since: '${v['since'] ?? ''}');
    }
    // saved before every condition had details: only Diabetes did
    if (!details.containsKey('Diabetes') && (j['controlled'] != null || j['diabetes_since'] != null)) {
      details['Diabetes'] = (controlled: '${j['controlled'] ?? ''}', since: '${j['diabetes_since'] ?? ''}');
    }
    skinPast..clear()..addAll(l('skin_past'));
    skinFamily..clear()..addAll(l('skin_family'));
    skinAtopy..clear()..addAll(l('skin_atopy'));
    skinLife..clear()..addAll(l('skin_life'));
    skinSteroid = '${j['skin_steroid'] ?? ''}';
    skinSteroidNote = '${j['skin_steroid_note'] ?? ''}';
    skinPeriods = '${j['skin_periods'] ?? ''}';
    skinPregnant = '${j['skin_pregnant'] ?? ''}';
    skinNotes = '${j['skin_notes'] ?? ''}';
    skinFindings = {...?(j['skin_findings'] as Map?)?.cast<String, dynamic>()};
    lastVisit = '${j['last_visit'] ?? ''}';
    brushing = '${j['brushing'] ?? ''}';
    notes = '${j['notes'] ?? ''}';
    floss = j['floss'] == true;
    mouthwash = j['mouthwash'] == true;
  }

  /// "Label: value" text, so the visit table, PDF and older screens keep reading clinical_notes as before.
  (String medical, String dental) toNotes() {
    final med = healthy
        ? 'Nil – healthy'
        : [
            ...conditionSet.map((c) => details.containsKey(c) && (controlledOf(c).isNotEmpty || sinceOf(c).isNotEmpty)
                ? '$c (${[if (controlledOf(c).isNotEmpty) controlledOf(c) == 'Yes' ? 'controlled' : controlledOf(c) == 'No' ? 'not controlled' : 'control not sure', if (sinceOf(c).isNotEmpty) 'since ${sinceOf(c)}'].join(', ')})'
                : c),
            if (realAllergies.isNotEmpty) 'Allergy: ${realAllergies.join('/')}',
            if (medicines.isNotEmpty) 'On ${medicines.join('/')}',
            ...habits,
          ].join(', ');
    final den = [
      if (lastVisit.isNotEmpty) 'Last visit $lastVisit',
      if (pastTreatment.isNotEmpty)
        'Past: ${pastTreatment.map((t) => pastDetails[t]?.trim().isNotEmpty == true ? '$t (${pastDetails[t]!.trim()})' : t).join('/')}',
      if (problems.isNotEmpty) 'Problems: ${problems.join('/')}',
      if (brushing.isNotEmpty) 'Brushing $brushing',
      if (notes.trim().isNotEmpty) notes.trim(),
    ].join(', ');
    return (med, den);
  }

  static Future<DentalHistory?> load(Dio dio, int patientId, int userType) async {
    final r = await dio.get('doctor/insert/dentalCase/$patientId', queryParameters: {'user_type': userType});
    final m = r.data['medical'], d = r.data['dental'];
    if (m == null && d == null) return null;
    return DentalHistory()
      ..fromJson({...?(m as Map?)?.cast<String, dynamic>(), ...?(d as Map?)?.cast<String, dynamic>()})
      ..savedAt = DateTime.tryParse('${r.data['updated_at'] ?? ''}')?.toLocal();
  }

  Future<void> save(Dio dio, int patientId, int userType) {
    final j = toJson();
    const medKeys = {'healthy', 'conditions', 'allergies', 'habits', 'medicines', 'details'};
    return dio.put('doctor/insert/dentalCase/$patientId', data: {
      'user_type': userType,
      'medical': {for (final e in j.entries) if (medKeys.contains(e.key)) e.key: e.value},
      'dental': {for (final e in j.entries) if (!medKeys.contains(e.key)) e.key: e.value},
    });
  }
}

/// A past visit in QLess, listed under "In QLess records".
class PastVisit {
  final String date, title, sub, status;
  final int? appointmentId; // "Open full visit" when set
  final Map<String, String> sections; // Findings / Medical history / ... of that visit, shown when its card is opened
  const PastVisit(this.date, this.title, this.sub, {this.status = 'Done', this.appointmentId, this.sections = const {}});
}

/// Splits a notes value into items at top-level , ; or ". " (commas inside brackets stay together).
List<String> noteItems(String v) {
  final out = <String>[];
  var depth = 0, from = 0;
  for (var i = 0; i < v.length; i++) {
    final c = v[i];
    if (c == '(') depth++;
    if (c == ')' && depth > 0) depth--;
    if (depth == 0 && (c == ',' || c == ';' || (c == '.' && i + 1 < v.length && v[i + 1] == ' '))) { out.add(v.substring(from, i)); from = i + 1; }
  }
  out.add(v.substring(from));
  return out.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
}

const _teal = Color(0xFF0F7B6C);
const _redText = Color(0xFFB42318);

/// The "Medical history" and "Dental history" cards of the dentist's case sheet.
/// [fromLastVisit] shows the "Copied from last visit" bar; [visits] fills "In QLess records".
class DentalHistoryCard extends StatefulWidget {
  final DentalHistory data;
  final String? fromLastVisit;
  final List<PastVisit> visits;
  final ValueChanged<PastVisit>? onOpenVisit;
  /// Medical and Dental history open when first shown (tablet / window); the phone starts folded.
  final bool initiallyOpen;
  final VoidCallback onChanged;
  /// False for a dermatologist: only the Medical history card.
  final bool showDental;
  final List<String> conditions;
  const DentalHistoryCard({super.key, required this.data, required this.onChanged, this.fromLastVisit, this.visits = const [], this.onOpenVisit, this.initiallyOpen = false, this.showDental = true, this.conditions = DentalHistory.conditions});

  @override
  State<DentalHistoryCard> createState() => _DentalHistoryCardState();
}

class _DentalHistoryCardState extends State<DentalHistoryCard> {
  final _medCtrl = TextEditingController();
  final Map<String, TextEditingController> _sinceCtrls = {};
  // Details saved in an earlier visit show as one line with Edit; a box the doctor just opened stays a form until Done.
  final Set<String> _seen = {}, _collapsed = {};
  late bool _medOpen = widget.initiallyOpen, _denOpen = widget.initiallyOpen; // tap a title to fold / open
  final Set<int> _openVisits = {}; // indexes of past-visit cards that are expanded
  late final _notesCtrl = TextEditingController(text: widget.data.notes);
  final Map<String, TextEditingController> _detailCtrls = {};
  bool _confirmed = false;

  DentalHistory get d => widget.data;
  void _change(VoidCallback f) { setState(f); widget.onChanged(); }

  @override
  void dispose() {
    _medCtrl.dispose(); _notesCtrl.dispose();
    for (final c in _sinceCtrls.values) { c.dispose(); }
    for (final c in _detailCtrls.values) { c.dispose(); }
    super.dispose();
  }

  Widget _card(Widget child, {Color? color, Color? border}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: color ?? Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: border ?? const Color(0xFFE2E8F0))),
        child: child,
      );

  Widget _label(String t) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Text(t, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .4)));

  Widget _pill(String t, bool on, VoidCallback tap, {bool danger = false}) {
    final c = danger ? _redText : _teal;
    return GestureDetector(
      onTap: tap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: on ? (danger ? const Color(0xFFFFE9E9) : const Color(0xFFE3F5F1)) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? c : const Color(0xFFE2E8F0)),
        ),
        child: Text(on ? '✓ $t' : t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? c : const Color(0xFF2D3748))),
      ),
    );
  }

  /// Options + anything custom already in [picked], then "+ Other".
  Widget _chips(List<String> options, Set<String> picked, {bool danger = false, void Function(String item, bool on)? onToggle, bool other = false}) {
    final all = [...options, ...picked.where((p) => !options.contains(p))];
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final o in all)
        _pill(o, picked.contains(o), () => _change(() { final on = !picked.contains(o); on ? picked.add(o) : picked.remove(o); onToggle?.call(o, on); }), danger: danger),
      if (other) _pill('+ Other', false, () => _askOther(picked, onToggle)),
    ]);
  }

  Future<void> _askOther(Set<String> into, void Function(String item, bool on)? onToggle) async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Other'),
        content: TextField(controller: c, autofocus: true, maxLength: 60, textCapitalization: TextCapitalization.sentences),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    c.dispose();
    if (v != null && v.isNotEmpty && mounted) _change(() { into.add(v); onToggle?.call(v, true); });
  }

  Widget _single(List<String> options, String value, ValueChanged<String> set) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in options) _pill(o, value == o, () => _change(() => set(value == o ? '' : o))),
      ]);

  void _addMedicine() {
    final v = _medCtrl.text.trim();
    if (v.isEmpty) return;
    if (!d.medicines.any((m) => m.toLowerCase() == v.toLowerCase())) _change(() => d.medicines.add(v));
    _medCtrl.clear();
  }

  InputDecoration _field(String hint) => InputDecoration(
      hintText: hint, isDense: true, filled: true, fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE2E8F0))));

  /// "Diabetes – details": Controlled? and Since, one box for each ticked chronic condition.
  Widget _conditionDetails(String c) {
    if (_collapsed.contains(c)) {
      final yesNo = d.controlledOf(c);
      final text = [if (yesNo.isNotEmpty) 'Controlled: $yesNo', if (d.sinceOf(c).isNotEmpty) 'Since ${d.sinceOf(c)}'].join(' · ');
      return Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        decoration: BoxDecoration(color: const Color(0xFFFFF1F0), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFF5C6C2))),
        child: Row(children: [
          Expanded(child: Text.rich(TextSpan(style: const TextStyle(fontSize: 13), children: [
            TextSpan(text: '$c – details   ', style: const TextStyle(fontWeight: FontWeight.w800, color: _redText)),
            TextSpan(text: text),
          ]))),
          TextButton(onPressed: () => setState(() => _collapsed.remove(c)), child: const Text('Edit')),
        ]),
      );
    }
    final canCollapse = d.controlledOf(c).isNotEmpty || d.sinceOf(c).isNotEmpty;
    return Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFFFF1F0), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFF5C6C2))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('$c – details', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _redText))),
            if (canCollapse) TextButton(onPressed: () => setState(() => _collapsed.add(c)), child: const Text('Done')),
          ]),
          const SizedBox(height: 4),
          Row(children: [
            const Text('Controlled?  ', style: TextStyle(fontSize: 13)),
            Expanded(child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final o in const ['Yes', 'No', 'Not sure'])
                _pill(o, d.controlledOf(c) == o, () => _change(() => d.setDetail(c, controlled: d.controlledOf(c) == o ? '' : o))),
            ])),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            const Text('Since  ', style: TextStyle(fontSize: 13)),
            Expanded(child: TextField(
              controller: _sinceCtrls.putIfAbsent(c, () => TextEditingController(text: d.sinceOf(c))),
              onChanged: (v) { d.setDetail(c, since: v); widget.onChanged(); },
              decoration: _field('e.g. 2 years'),
            )),
          ]),
        ]),
      );
  }

  Widget _medicinesBox() => Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: const Color(0xFFF7FAFC), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE2E8F0))),
        child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final m in d.medicines)
            Chip(
              label: Text(m), onDeleted: () => _change(() => d.medicines.remove(m)),
              visualDensity: VisualDensity.compact, backgroundColor: Colors.white, side: const BorderSide(color: Color(0xFFE2E8F0)),
              labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          SizedBox(
            width: 170,
            child: TextField(
              controller: _medCtrl, onSubmitted: (_) => _addMedicine(), textInputAction: TextInputAction.done,
              onEditingComplete: _addMedicine,
              decoration: const InputDecoration(hintText: 'Type medicine name…', isDense: true, border: InputBorder.none),
            ),
          ),
        ]),
      );

  Widget _qlessRecords() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label('IN QLESS RECORDS'),
        for (final (i, v) in widget.visits.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: const Color(0xFFF7FAFC),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: v.sections.isEmpty && (widget.onOpenVisit == null || v.appointmentId == null)
                    ? null
                    : v.sections.isEmpty ? () => widget.onOpenVisit!(v) : () => setState(() => _openVisits.contains(i) ? _openVisits.remove(i) : _openVisits.add(i)),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [
              SizedBox(width: 46, child: Text(v.date, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF4A5568)))),
              const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                if (v.sub.isNotEmpty) Text(v.sub, style: const TextStyle(fontSize: 12, color: Color(0xFF718096))),
              ])),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFFE3F5F1), borderRadius: BorderRadius.circular(12)),
                child: Text(v.status, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _teal)),
              ),
              if (v.sections.isNotEmpty || (v.appointmentId != null && widget.onOpenVisit != null))
                Padding(padding: const EdgeInsets.only(left: 4), child: Icon(v.sections.isEmpty ? Icons.chevron_right : _openVisits.contains(i) ? Icons.expand_less : Icons.expand_more, size: 20, color: const Color(0xFF718096))),
            ]),
            if (_openVisits.contains(i)) ..._visitDetails(v),
            ]),
                ),
              ),
            ),
          ),
      ]);

  /// What was recorded at that visit: one block per section, one bullet per item, then a link to the whole visit.
  List<Widget> _visitDetails(PastVisit v) => [
        const Divider(height: 18),
        for (final e in v.sections.entries) ...[
          Text(e.key.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .5, color: _teal)),
          const SizedBox(height: 4),
          if (e.key == 'Treatment plan' && planRowsView(e.value) != null)
            planRowsView(e.value)!
          else
          for (final it in noteItems(e.value))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1.5),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('•  ', style: TextStyle(fontSize: 13, color: Color(0xFF718096))),
                Expanded(child: Text(it, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
              ]),
            ),
          const SizedBox(height: 8),
        ],
        if (v.appointmentId != null && widget.onOpenVisit != null)
          Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => widget.onOpenVisit!(v), child: const Text('Open full visit ›'))),
      ];

  /// "Filling → Tooth 36": a small box under Past treatment for each ticked treatment that needs detail.
  Widget _pastDetails() {
    final picked = DentalHistory.pastTreatmentOptions.where(d.pastTreatment.contains).toList();
    if (picked.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: const Color(0xFFF7FAFC), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE2E8F0))),
      child: Column(children: [
        for (final t in picked)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(width: 90, child: Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
              Expanded(child: TextField(
                controller: _detailCtrls.putIfAbsent(t, () => TextEditingController(text: d.pastDetails[t] ?? '')),
                onChanged: (v) { d.pastDetails[t] = v; widget.onChanged(); },
                decoration: _field('Tooth no · year'),
              )),
            ]),
          ),
      ]),
    );
  }

  /// The history loads after the first build: a text box made earlier must show what was loaded.
  void _syncBoxes() {
    // a condition seen for the first time with saved details is shown as a line; one unticked is forgotten
    for (final c in DentalHistory.withDetails) {
      if (!d.conditionSet.contains(c)) { _seen.remove(c); _collapsed.remove(c); continue; }
      if (_seen.add(c) && (d.controlledOf(c).isNotEmpty || d.sinceOf(c).isNotEmpty)) _collapsed.add(c);
    }
    for (final e in _sinceCtrls.entries) {
      if (e.value.text != d.sinceOf(e.key)) e.value.text = d.sinceOf(e.key);
    }
    if (_notesCtrl.text != d.notes) _notesCtrl.text = d.notes;
    for (final e in _detailCtrls.entries) {
      final v = d.pastDetails[e.key] ?? '';
      if (e.value.text != v) e.value.text = v;
    }
  }

  /// Card title that folds the card; while folded, one line of what is recorded.
  Widget _foldTitle(String title, bool open, String summary, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            if (!open && summary.isNotEmpty) Text(summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Color(0xFF718096))),
          ])),
          Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: const Color(0xFF718096)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    _syncBoxes();
    final showCopied = widget.fromLastVisit != null && !_confirmed;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (d.alert.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: const Color(0xFFFFE9E9), borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            const Icon(Icons.warning_amber_rounded, color: _redText, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(d.alert, style: const TextStyle(fontWeight: FontWeight.w700, color: _redText, fontSize: 13))),
          ]),
        ),
      if (showCopied)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          decoration: BoxDecoration(color: const Color(0xFFE8F1FF), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFC9DDFB))),
          child: Row(children: [
            Expanded(child: Text('Copied from last visit (${widget.fromLastVisit}). Ask the patient if anything changed.', style: const TextStyle(fontSize: 12.5))),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () => setState(() => _confirmed = true),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2557D6)),
              child: const Text('No change'),
            ),
          ]),
        ),
      _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: _foldTitle('Medical history', _medOpen, d.toNotes().$1, () => setState(() => _medOpen = !_medOpen))),
          if (_medOpen) OutlinedButton(
            onPressed: () => _change(() {
              d.healthy = !d.healthy;
              if (d.healthy) { d.conditionSet.clear(); d.allergies..clear()..add(DentalHistory.noneKnown); d.medicines.clear(); d.details.clear(); for (final c in _sinceCtrls.values) { c.clear(); } }
            }),
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              backgroundColor: d.healthy ? const Color(0xFFE3F5F1) : null,
              side: BorderSide(color: d.healthy ? _teal : const Color(0xFFE2E8F0)),
            ),
            child: Text(d.healthy ? '✓ Nil – healthy' : 'Nil – healthy', style: TextStyle(color: d.healthy ? _teal : const Color(0xFF2D3748), fontWeight: FontWeight.w600)),
          ),
        ]),
        if (_medOpen) ...[
        _label('CONDITIONS'),
        _chips(widget.conditions, d.conditionSet, danger: true, other: true, onToggle: (_, on) { if (on) d.healthy = false; }),
        for (final c in DentalHistory.withDetails.where(d.conditionSet.contains)) _conditionDetails(c),
        _label('ALLERGIES'),
        _chips(DentalHistory.allergyOptions, d.allergies, danger: true, other: true, onToggle: (item, on) {
          // "None known" and a real allergy exclude each other.
          if (!on) return;
          if (item == DentalHistory.noneKnown) { d.allergies..clear()..add(item); } else { d.allergies.remove(DentalHistory.noneKnown); d.healthy = false; }
        }),
        _label('CURRENT MEDICINES'),
        _medicinesBox(),
        _label('HABITS'),
        _chips(DentalHistory.habitOptions, d.habits),
        ],
      ])),
      if (widget.showDental) ...[
      const SizedBox(height: 10),
      _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _foldTitle('Dental history', _denOpen, d.toNotes().$2, () => setState(() => _denOpen = !_denOpen)),
        if (_denOpen) ...[
        if (widget.visits.isNotEmpty) _qlessRecords(),
        _label('LAST DENTAL VISIT (OUTSIDE)'),
        _single(DentalHistory.lastVisitOptions, d.lastVisit, (v) => d.lastVisit = v),
        _label('PAST TREATMENT'),
        _chips(DentalHistory.pastTreatmentOptions, d.pastTreatment),
        _pastDetails(),
        _label('CURRENT PROBLEMS'),
        _chips(DentalHistory.problemOptions, d.problems),
        _label('ORAL HYGIENE'),
        Row(children: [
          const SizedBox(width: 60, child: Text('Brushing', style: TextStyle(fontSize: 13))),
          _single(const ['Once', 'Twice'], d.brushing, (v) => d.brushing = v),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          const SizedBox(width: 60, child: Text('Uses', style: TextStyle(fontSize: 13))),
          Wrap(spacing: 8, children: [
            _pill('Floss', d.floss, () => _change(() => d.floss = !d.floss)),
            _pill('Mouthwash', d.mouthwash, () => _change(() => d.mouthwash = !d.mouthwash)),
          ]),
        ]),
        _label('NOTES (OPTIONAL)'),
        TextField(controller: _notesCtrl, onChanged: (v) { d.notes = v; widget.onChanged(); }, decoration: _field('Anything else…')),
        ],
      ])),
      ],
    ]);
  }
}
