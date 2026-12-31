import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

/// One tooth's finding: FDI tooth number, condition, surfaces (M O D B P/L) and a note.
class ToothFinding {
  String condition, surfaces, note;
  ToothFinding(this.condition, {this.surfaces = '', this.note = ''});
}

/// Dentist findings of one patient (backend: GET/PUT doctor/insert/dentalFindings/:patient_id).
/// Tooth 'ALL' is the whole-mouth row, saved as comma-joined conditions.
class DentalFindings {
  static const conditions = ['Caries', 'Deep caries', 'Fractured', 'Missing', 'Mobility', 'Periapical lesion', 'Old filling', 'Impacted'];
  static const surfaceOptions = ['M', 'O', 'D', 'B', 'P/L'];
  static const mouthOptions = ['Calculus', 'Gingivitis', 'Stains', 'Bleeding gums', 'Bad breath'];
  /// Suggested procedure shown under a recorded finding as "+ Add to plan".
  static const planFor = {
    'Caries': 'Composite filling', 'Deep caries': 'Root canal treatment', 'Fractured': 'Composite build-up',
    'Missing': 'Implant / Bridge', 'Mobility': 'Splinting', 'Periapical lesion': 'Root canal treatment',
    'Old filling': 'Re-filling', 'Impacted': 'Extraction',
  };

  final Map<String, ToothFinding> teeth = {};
  final Set<String> mouth = {};

  bool get isEmpty => teeth.isEmpty && mouth.isEmpty;

  void fromRows(List rows) {
    teeth.clear();
    mouth.clear();
    for (final r in rows) {
      final m = Map<String, dynamic>.from(r as Map);
      final cond = '${m['condition'] ?? ''}';
      if (m['tooth'] == 'ALL') {
        mouth.addAll(cond.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty));
      } else {
        teeth['${m['tooth']}'] = ToothFinding(cond, surfaces: '${m['surfaces'] ?? ''}', note: '${m['note'] ?? ''}');
      }
    }
  }

  List<Map<String, String>> toRows() => [
        for (final e in teeth.entries) {'tooth': e.key, 'condition': e.value.condition, 'surfaces': e.value.surfaces, 'note': e.value.note},
        if (mouth.isNotEmpty) {'tooth': 'ALL', 'condition': mouth.join(', ')},
      ];

  /// One line for clinical_notes: "26 Deep caries (O,D) – note; 27 Missing. Whole mouth: Calculus".
  String toNotes() {
    final keys = teeth.keys.toList()..sort();
    final parts = [
      for (final k in keys)
        '$k ${teeth[k]!.condition}${teeth[k]!.surfaces.isEmpty ? '' : ' (${teeth[k]!.surfaces})'}${teeth[k]!.note.trim().isEmpty ? '' : ' – ${teeth[k]!.note.trim()}'}',
    ];
    return [parts.join('; '), if (mouth.isNotEmpty) 'Whole mouth: ${mouth.join(', ')}'].where((s) => s.isNotEmpty).join('. ');
  }

  static Future<DentalFindings?> load(Dio dio, int patientId, int userType) async {
    final r = await dio.get('doctor/insert/dentalFindings/$patientId', queryParameters: {'user_type': userType});
    final rows = r.data['findings'] as List? ?? const [];
    return rows.isEmpty ? null : (DentalFindings()..fromRows(rows));
  }

  Future<void> save(Dio dio, int patientId, int userType) =>
      dio.put('doctor/insert/dentalFindings/$patientId', data: {'user_type': userType, 'findings': toRows()});
}

const _teal = Color(0xFF0F7B6C);
const _red = Color(0xFFD32F2F);
const _orange = Color(0xFFD84315);
const _grey = Color(0xFF8A94A6);
const _blue = Color(0xFF3B6FD4);

/// FDI rows as drawn on the chart: patient's right (left side of the screen) then patient's left.
const _upperRight = ['18', '17', '16', '15', '14', '13', '12', '11'];
const _upperLeft = ['21', '22', '23', '24', '25', '26', '27', '28'];
const _lowerRight = ['48', '47', '46', '45', '44', '43', '42', '41'];
const _lowerLeft = ['31', '32', '33', '34', '35', '36', '37', '38'];

Color _colorFor(String condition) {
  switch (condition) {
    case 'Caries':
    case 'Deep caries':
    case 'Periapical lesion':
      return _red;
    case 'Fractured':
      return _orange;
    case 'Missing':
      return _grey;
    default:
      return _blue;
  }
}

class DentalFindingsCard extends StatefulWidget {
  final DentalFindings data;
  final VoidCallback onChanged;
  /// "+ Add to plan: X" on a recorded finding.
  final void Function(String tooth, String procedure) onAddToPlan;
  /// Open when it first shows (tablet / window); the phone starts folded.
  final bool initiallyOpen;
  const DentalFindingsCard({super.key, required this.data, required this.onChanged, required this.onAddToPlan, this.initiallyOpen = false});

  @override
  State<DentalFindingsCard> createState() => _DentalFindingsCardState();
}

class _DentalFindingsCardState extends State<DentalFindingsCard> {
  bool _upper = true;
  String? _tooth;
  String _condition = '';
  final Set<String> _surfaces = {};
  final _note = TextEditingController();

  DentalFindings get d => widget.data;

  @override
  void dispose() { _note.dispose(); super.dispose(); }

  void _select(String tooth) {
    final f = d.teeth[tooth];
    setState(() {
      _tooth = tooth;
      _condition = f?.condition ?? '';
      _surfaces..clear()..addAll((f?.surfaces ?? '').split(',').where((s) => s.isNotEmpty));
      _note.text = f?.note ?? '';
    });
  }

  void _save() {
    final t = _tooth;
    if (t == null || _condition.isEmpty) return;
    final order = DentalFindings.surfaceOptions;
    final surf = (_condition == 'Missing' ? <String>[] : order.where(_surfaces.contains).toList()).join(',');
    d.teeth[t] = ToothFinding(_condition, surfaces: surf, note: _note.text.trim());
    widget.onChanged();
    setState(() => _tooth = null);
  }

  void _remove() {
    d.teeth.remove(_tooth);
    widget.onChanged();
    setState(() => _tooth = null);
  }

  Future<void> _other() async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Other condition'),
        content: TextField(controller: c, autofocus: true, maxLength: 60, decoration: const InputDecoration(hintText: 'e.g. Abscess')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    c.dispose();
    if (v != null && v.isNotEmpty && mounted) setState(() => _condition = v);
  }

  Widget _toothBox(String n) {
    final f = d.teeth[n];
    final selected = _tooth == n;
    final c = f == null ? null : _colorFor(f.condition);
    final missing = f?.condition == 'Missing';
    return Expanded(
      child: GestureDetector(
        onTap: () => _select(n),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2.5),
          height: 40,
          decoration: BoxDecoration(
            color: selected ? _teal : (c == null ? Colors.white : c.withValues(alpha: .1)),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: selected ? _teal : (c ?? const Color(0xFFE2E8F0)), width: selected || c != null ? 1.4 : 1),
          ),
          child: Stack(alignment: Alignment.center, children: [
            Text(n, style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.w700,
              color: selected ? Colors.white : (c ?? const Color(0xFF2D3748)),
              decoration: missing && !selected ? TextDecoration.lineThrough : null,
            )),
            if (f != null && !missing && !selected)
              Positioned(top: 3, right: 3, child: Container(width: 6, height: 6, decoration: BoxDecoration(color: c, shape: BoxShape.circle))),
          ]),
        ),
      ),
    );
  }

  Widget _row(String label, String range, List<String> teeth) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 6),
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .4))),
            Text(range, style: const TextStyle(fontSize: 11, color: Color(0xFF718096))),
          ]),
        ),
        Row(children: [for (final n in teeth) _toothBox(n)]),
      ]);

  Widget _legend(Color c, String t) => Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(fontSize: 11, color: Color(0xFF4A5568))),
        ]),
      );

  Widget _pill(String t, bool on, VoidCallback tap) => GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: on ? const Color(0xFFE3F5F1) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: on ? _teal : const Color(0xFFE2E8F0)),
          ),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? _teal : const Color(0xFF2D3748))),
        ),
      );

  Widget _caption(String t) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF718096))));

  Widget _editor() {
    final custom = _condition.isNotEmpty && !DentalFindings.conditions.contains(_condition);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFF4FAF9), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFD5EAE6))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Tooth $_tooth · condition', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in DentalFindings.conditions) _pill(c, _condition == c, () => setState(() => _condition = _condition == c ? '' : c)),
          if (custom) _pill(_condition, true, () => setState(() => _condition = '')),
          _pill('+ Other', false, _other),
        ]),
        if (_condition != 'Missing') ...[
          _caption('Surface'),
          Wrap(spacing: 8, children: [
            for (final s in DentalFindings.surfaceOptions)
              _pill(s, _surfaces.contains(s), () => setState(() => _surfaces.contains(s) ? _surfaces.remove(s) : _surfaces.add(s))),
          ]),
        ],
        _caption('Note (optional)'),
        TextField(
          controller: _note,
          maxLength: 500,
          decoration: InputDecoration(counterText: '', isDense: true, filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _condition.isEmpty ? null : _save,
            style: FilledButton.styleFrom(backgroundColor: _teal, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            child: Text('Save finding for $_tooth', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          ),
        ),
        if (d.teeth.containsKey(_tooth))
          Align(alignment: Alignment.center, child: TextButton(onPressed: _remove, child: Text('Remove finding', style: TextStyle(color: Colors.red.shade700)))),
      ]),
    );
  }

  late bool _open = widget.initiallyOpen; // tap "Findings" to fold / open the chart, records and whole mouth

  Widget _recordedRow(String tooth) {
    final f = d.teeth[tooth]!;
    final c = _colorFor(f.condition);
    final plan = DentalFindings.planFor[f.condition];
    return InkWell(
      onTap: () => _select(tooth),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 36, height: 30, alignment: Alignment.center,
            decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: BorderRadius.circular(7)),
            child: Text(tooth, style: TextStyle(fontWeight: FontWeight.w800, color: c)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${f.condition}${f.surfaces.isEmpty ? '' : ' · ${f.surfaces.replaceAll(',', ', ')}'}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            if (f.note.isNotEmpty) Text(f.note, style: const TextStyle(fontSize: 12, color: Color(0xFF718096))),
            if (plan != null)
              GestureDetector(
                onTap: () => widget.onAddToPlan(tooth, plan),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('+ Add to plan: $plan', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _teal)),
                ),
              ),
          ])),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recorded = (d.teeth.keys.toList()..sort());
    final chartBox = _box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Row(children: [
              const Text('Findings', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              if (!_open && recorded.isNotEmpty) ...[const Spacer(), Text('${recorded.length} recorded', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _teal))],
            ]),
          )),
          if (_open)
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [ButtonSegment(value: true, label: Text('Upper')), ButtonSegment(value: false, label: Text('Lower'))],
              selected: {_upper},
              onSelectionChanged: (s) => setState(() { _upper = s.first; _tooth = null; }),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _open = !_open),
            icon: Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: const Color(0xFF718096)),
          ),
        ]),
        if (_open) ...[
        _row('PATIENT RIGHT', _upper ? '18 → 11' : '48 → 41', _upper ? _upperRight : _lowerRight),
        _row('PATIENT LEFT', _upper ? '21 → 28' : '31 → 38', _upper ? _upperLeft : _lowerLeft),
        const SizedBox(height: 10),
        Wrap(children: [_legend(_red, 'Caries'), _legend(_orange, 'Fracture'), _legend(_grey, 'Missing'), _legend(_teal, 'Selected')]),
        if (_tooth != null) _editor(),
        ],
      ]));
    final recordedBox = _box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Recorded findings (${recorded.length})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      for (var i = 0; i < recorded.length; i++) ...[
        if (i > 0) const Divider(height: 1),
        _recordedRow(recorded[i]),
      ],
    ]));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Wide (tablet / window): the chart and its recorded findings side by side.
      LayoutBuilder(builder: (context, box) => !_open || recorded.isEmpty
          ? chartBox
          : box.maxWidth >= 640
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: chartBox), const SizedBox(width: 10), Expanded(flex: 2, child: recordedBox)])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [chartBox, const SizedBox(height: 10), recordedBox])),
      if (_open) ...[
      const SizedBox(height: 10),
      _box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Whole mouth', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in DentalFindings.mouthOptions)
            _pill(m, d.mouth.contains(m), () { setState(() => d.mouth.contains(m) ? d.mouth.remove(m) : d.mouth.add(m)); widget.onChanged(); }),
        ]),
      ])),
      ],
    ]);
  }

  Widget _box(Widget child) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE2E8F0))),
        child: child,
      );
}
