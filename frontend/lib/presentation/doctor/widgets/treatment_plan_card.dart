import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:qless/presentation/doctor/widgets/dental_findings_card.dart' show DentalFindings;

/// One procedure of the treatment plan.
class PlanItem {
  String tooth, surfaces, procedure, status, notes;
  int visitsTotal, visitsDone;
  num fee, discount;
  /// Received so far for this procedure (saved), of which [paidToday] came in during this visit (not saved on its own).
  num paid, paidToday = 0;
  /// Added or edited in this visit (not saved): these are the visit's "Work details".
  bool touched = false;
  PlanItem(this.tooth, this.procedure, {this.surfaces = '', this.visitsTotal = 1, this.visitsDone = 0, this.fee = 0, this.discount = 0, this.paid = 0, this.status = 'Planned', this.notes = ''});

  num get net => fee - discount;
  num get due => net - paid;

  /// "Visit 1 of 3 · O · After RCT" under the procedure name.
  String get detail => [
        if (status == 'Ongoing' && visitsTotal > 1) 'Visit $visitsDone of $visitsTotal',
        if (surfaces.isNotEmpty) surfaces.replaceAll(',', ', '),
        if (notes.trim().isNotEmpty) notes.trim(),
      ].join(' · ');

  Map<String, dynamic> toJson() => {
        'tooth': tooth, 'surfaces': surfaces, 'procedure': procedure, 'visits_total': visitsTotal, 'visits_done': visitsDone,
        'fee': fee, 'discount': discount, 'paid': paid, 'status': status, 'notes': notes,
      };

  factory PlanItem.fromJson(Map<String, dynamic> j) => PlanItem(
        '${j['tooth']}', '${j['procedure']}',
        surfaces: '${j['surfaces'] ?? ''}', notes: '${j['notes'] ?? ''}', status: '${j['status'] ?? 'Planned'}',
        visitsTotal: (j['visits_total'] as num?)?.toInt() ?? 1, visitsDone: (j['visits_done'] as num?)?.toInt() ?? 0,
        fee: (j['fee'] as num?) ?? 0, discount: (j['discount'] as num?) ?? 0, paid: (j['paid'] as num?) ?? 0,
      );
}

/// The running case's plan (backend: GET/PUT doctor/insert/treatmentPlan/:patient_id).
class TreatmentPlan {
  /// Default fee and number of visits per procedure. shortcut: fixed list in the app, not per clinic;
  /// move to a clinic procedure table when doctors ask to keep their own fees.
  static const procedures = <String, (int fee, int visits)>{
    'Scaling & polishing': (1000, 1), 'Root canal treatment': (4000, 3), 'Crown (PFM)': (3500, 2), 'Crown (Zirconia)': (7000, 2),
    'Composite filling': (1000, 1), 'Composite build-up': (1200, 1), 'Re-filling': (1000, 1), 'Extraction': (500, 1),
    'Surgical extraction': (2500, 1), 'Implant / Bridge': (25000, 3), 'Splinting': (1500, 1), 'Denture': (8000, 3),
    'Pulpectomy': (1500, 2), 'Fluoride application': (500, 1), 'Teeth whitening': (5000, 1),
  };

  final List<PlanItem> items = [];

  bool get isEmpty => items.isEmpty;
  num get estimate => items.fold<num>(0, (s, i) => s + i.net);
  num get paid => items.fold<num>(0, (s, i) => s + i.paid);
  /// "26 Root canal treatment, All Scaling & polishing": what was worked on in this visit.
  String get workToday => items.where((i) => i.touched).map((i) => '${i.tooth == 'All' ? '' : '${i.tooth} '}${i.procedure}').join(', ');
  /// The teeth worked on in this visit, "26, 36" (whole-mouth rows have no tooth).
  String get teethToday => (items.where((i) => i.touched && i.tooth != 'All').map((i) => i.tooth).toSet().toList()..sort()).join(', ');
  /// What was received in this visit: it becomes the visit's payment.
  num get paidToday => items.fold<num>(0, (s, i) => s + i.paidToday);

  PlanItem add(String tooth, String procedure, {String surfaces = ''}) {
    final d = procedures[procedure];
    final item = PlanItem(tooth, procedure, surfaces: surfaces, fee: d?.$1 ?? 0, visitsTotal: d?.$2 ?? 1)..touched = true;
    items.add(item);
    return item;
  }

  bool hasTooth(String tooth) => items.any((i) => i.tooth == tooth);

  /// One line for clinical_notes: "26 Root canal treatment (Ongoing) 4000; All Scaling & polishing (Done) 800".
  String toText() => items.map((i) => '${i.tooth} ${i.procedure} (${i.status}) ${i.net}${i.paid > 0 ? ' paid ${i.paid}' : ''}${i.paidToday > 0 ? ' today ${i.paidToday}' : ''}${i.touched ? ' worked' : ''}').join('; ');

  static Future<TreatmentPlan?> load(Dio dio, int patientId, int userType) async {
    final r = await dio.get('doctor/insert/treatmentPlan/$patientId', queryParameters: {'user_type': userType});
    final rows = r.data['items'] as List? ?? const [];
    if (rows.isEmpty) return null;
    return TreatmentPlan()..items.addAll([for (final j in rows) PlanItem.fromJson(Map<String, dynamic>.from(j as Map))]);
  }

  Future<void> save(Dio dio, int patientId, int userType, {required bool completed}) => dio.put(
        'doctor/insert/treatmentPlan/$patientId',
        data: {'user_type': userType, 'completed': completed, 'items': [for (final i in items) i.toJson()]},
      );
}

const _teal = Color(0xFF0F7B6C);
String _money(num n) => '${n < 0 ? '-' : ''}${_indian(n.round().abs().toString())}';

/// "10500" → "10,500"; "1250000" → "12,50,000".
String _indian(String digits) {
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final parts = <String>[];
  while (rest.length > 2) { parts.insert(0, rest.substring(rest.length - 2)); rest = rest.substring(0, rest.length - 2); }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

class TreatmentPlanCard extends StatefulWidget {
  final TreatmentPlan plan;
  final DentalFindings findings;
  final bool completed;
  final ValueChanged<bool> onCompleted;
  final VoidCallback onChanged;
  /// How today's payment was made; asked next to "Paid today" in the procedure sheet.
  final String payMode; // cash / upi / card / other
  final ValueChanged<String> onPayMode;
  /// Inside a box that already has the title: no title or outer box of its own, tighter rows.
  final bool compact;
  /// Tablet / window: the plan as a spreadsheet-like table (# Tooth Surface Procedure Visits Fee Disc Net Status Notes).
  final bool tableView;
  const TreatmentPlanCard({super.key, required this.plan, required this.findings, required this.completed, required this.onCompleted, required this.onChanged,
      required this.payMode, required this.onPayMode, this.compact = false, this.tableView = false});

  @override
  State<TreatmentPlanCard> createState() => _TreatmentPlanCardState();
}

class _TreatmentPlanCardState extends State<TreatmentPlanCard> {
  TreatmentPlan get plan => widget.plan;
  final _tableScroll = ScrollController();

  @override
  void dispose() {
    _tableScroll.dispose();
    super.dispose();
  }

  void _change(VoidCallback f) { setState(f); widget.onChanged(); }

  BoxDecoration get _box => BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE2E8F0)));

  Widget _tile(String label, String value, Color color) => Expanded(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: widget.compact ? 6 : 10),
          decoration: _box,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .4)),
            SizedBox(height: widget.compact ? 2 : 4),
            FittedBox(fit: BoxFit.scaleDown, child: Text('₹$value', style: TextStyle(fontSize: widget.compact ? 16 : 20, fontWeight: FontWeight.w800, color: color))),
          ]),
        ),
      );

  Widget _status(String s) {
    final (bg, fg) = switch (s) {
      'Ongoing' => (const Color(0xFFFFEFE2), const Color(0xFFB54708)),
      'Done' => (const Color(0xFFE3F5F1), _teal),
      _ => (const Color(0xFFEDF0F4), const Color(0xFF4A5568)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Text(s, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)),
    );
  }

  /// Table view: one row per procedure; a tap on a row opens its editor, the last empty row adds one.
  /// shortcut: cells are edited in the same sheet as the phone, not inline; add inline cell editing if doctors ask.
  Widget _table(List<PlanItem> items, num estimate, num paid) {
    const cols = <(String, double, int)>[
      ('#', 26, 0), ('TOOTH', 48, 0), ('SURFACE', 62, 0), ('PROCEDURE', 130, 3), ('VISITS', 50, 0), ('FEE ₹', 58, 0),
      ('DISC ₹', 52, 0), ('NET ₹', 58, 0), ('PAID ₹', 54, 0), ('DUE ₹', 54, 0), ('STATUS', 78, 0), ('NOTES', 90, 2),
    ];
    Widget cell(int i, Widget child) => cols[i].$3 > 0 ? Expanded(flex: cols[i].$3, child: child) : SizedBox(width: cols[i].$2, child: child);
    Widget t(String s, {bool bold = false, Color? color, TextAlign? align}) => Text(s, textAlign: align, maxLines: 2, overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: color ?? const Color(0xFF2D3748)));
    const line = BorderSide(color: Color(0xFFE2E8F0));
    final totalFee = items.fold<num>(0, (s, i) => s + i.fee), totalDisc = items.fold<num>(0, (s, i) => s + i.discount);
    final minW = cols.fold<double>(24, (s, c) => s + c.$2);
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth < minW ? minW : box.maxWidth;
      final table = SizedBox(
        width: w,
        child: Container(
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE2E8F0))),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            Container(
              color: const Color(0xFFF7FAFC),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(children: [for (var i = 0; i < cols.length; i++) cell(i, Text(cols[i].$1, style: _head))]),
            ),
            for (final (n, it) in items.indexed)
              InkWell(
                onTap: () => _edit(it),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: const BoxDecoration(border: Border(top: line)),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    cell(0, t('${n + 1}')),
                    cell(1, t(it.tooth, bold: true)),
                    cell(2, t(it.surfaces.replaceAll(',', ', '))),
                    cell(3, t(it.procedure, bold: true)),
                    cell(4, t('${it.visitsDone} / ${it.visitsTotal}')),
                    cell(5, t(_money(it.fee), align: TextAlign.right)),
                    cell(6, t(_money(it.discount), align: TextAlign.right)),
                    cell(7, t(_money(it.net), bold: true, align: TextAlign.right)),
                    cell(8, t(_money(it.paid), align: TextAlign.right, color: it.paid > 0 ? _teal : null)),
                    cell(9, t(_money(it.due), bold: it.due > 0, align: TextAlign.right, color: it.due > 0 ? const Color(0xFFB42318) : null)),
                    cell(10, Align(alignment: Alignment.centerLeft, child: _status(it.status))),
                    cell(11, t(it.notes)),
                  ]),
                ),
              ),
            InkWell(
              onTap: () => _edit(null),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: const BoxDecoration(border: Border(top: line)),
                child: Row(children: [
                  cell(0, const Text('+', style: TextStyle(color: _teal, fontWeight: FontWeight.w800))),
                  cell(1, t('Tooth', color: const Color(0xFFA0AEC0))),
                  cell(2, const SizedBox()),
                  cell(3, t('Type procedure…', color: const Color(0xFFA0AEC0))),
                  for (var i = 4; i < cols.length; i++) cell(i, const SizedBox()),
                ]),
              ),
            ),
            Container(
              color: const Color(0xFFF7FAFC),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: null,
              child: Row(children: [
                cell(0, const SizedBox()), cell(1, t('Total', bold: true)), cell(2, const SizedBox()), cell(3, const SizedBox()), cell(4, const SizedBox()),
                cell(5, t(_money(totalFee), bold: true, align: TextAlign.right)),
                cell(6, t(_money(totalDisc), bold: true, align: TextAlign.right)),
                cell(7, t(_money(estimate), bold: true, align: TextAlign.right)),
                cell(8, t(_money(paid), bold: true, align: TextAlign.right, color: _teal)),
                cell(9, t(_money(estimate - paid), bold: true, align: TextAlign.right, color: estimate - paid > 0 ? const Color(0xFFB42318) : null)),
                cell(10, const SizedBox()), cell(11, const SizedBox()),
              ]),
            ),
          ]),
        ),
      );
      if (w == box.maxWidth) return table;
      return Scrollbar(
        controller: _tableScroll,
        thumbVisibility: true, // always visible, so it is clear the table scrolls sideways
        child: SingleChildScrollView(
          controller: _tableScroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 14), // room for the bar
          child: table,
        ),
      );
    });
  }

  /// Closing a plan that still has procedures not done asks first.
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

  Future<void> _edit(PlanItem? existing) async {
    final result = await showModalBottomSheet<_EditResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _EditSheet(item: existing, payMode: widget.payMode, onPayMode: widget.onPayMode),
    );
    if (result == null) return;
    _change(() {
      if (result.delete) { plan.items.remove(existing); return; }
      if (existing == null) { plan.items.add(result.item!); } else { plan.items[plan.items.indexOf(existing)] = result.item!; }
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = plan.items;
    final estimate = plan.estimate;
    final paid = plan.paid;
    final balance = estimate - paid;
    final suggestions = [
      for (final e in (widget.findings.teeth.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
        if (!plan.hasTooth(e.key) && DentalFindings.planFor[e.value.condition] != null) e,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        _tile('ESTIMATE', _money(estimate), const Color(0xFF1A1D2E)),
        const SizedBox(width: 8),
        _tile('PAID', _money(paid), _teal),
        const SizedBox(width: 8),
        _tile('BALANCE', _money(balance), balance > 0 ? const Color(0xFFB42318) : const Color(0xFF1A1D2E)),
      ]),
      if (items.any((i) => i.touched)) // edited in this visit, nothing is stored until the visit is completed
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: const Color(0xFFFFF4E0), borderRadius: BorderRadius.circular(10)),
          child: const Row(children: [
            Icon(Icons.info_outline_rounded, size: 18, color: Color(0xFFB54708)),
            SizedBox(width: 8),
            Expanded(child: Text('Not saved yet. Plan and payment are saved when you press Complete & Next.', style: TextStyle(fontSize: 12.5, color: Color(0xFF7A3E00), fontWeight: FontWeight.w600))),
          ]),
        ),
      const SizedBox(height: 10),
      Container(
        padding: widget.compact ? EdgeInsets.zero : const EdgeInsets.all(14),
        decoration: widget.compact ? null : _box,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!widget.compact) ...[
          Row(children: [
            const Expanded(child: Text('Treatment plan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
            Text('${items.length} procedure${items.length == 1 ? '' : 's'}', style: const TextStyle(fontSize: 12, color: Color(0xFF718096))),
          ]),
          const SizedBox(height: 10),
          ],
          if (widget.tableView)
            _table(items, estimate, paid)
          else if (items.isNotEmpty)
            Container(
              decoration: BoxDecoration(color: const Color(0xFFF7FAFC), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE2E8F0))),
              child: Column(children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(children: [
                    SizedBox(width: 48, child: Text('TOOTH', style: _head)),
                    Expanded(child: Text('PROCEDURE', style: _head)),
                    Text('₹', style: _head),
                    SizedBox(width: 90, child: Text('STATUS', style: _head, textAlign: TextAlign.right)),
                  ]),
                ),
                for (final i in items) ...[
                  const Divider(height: 1),
                  InkWell(
                    onTap: () => _edit(i),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(12, widget.compact ? 6 : 10, 12, widget.compact ? 6 : 10),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 48, child: Text(i.tooth, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(i.procedure, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                          if (i.detail.isNotEmpty) Text(i.detail, style: const TextStyle(fontSize: 11.5, color: Color(0xFF718096))),
                          if (i.paid > 0)
                            Text('Paid ₹${_money(i.paid)}${i.due > 0 ? ' · Due ₹${_money(i.due)}' : ''}',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: i.due > 0 ? const Color(0xFFB42318) : _teal)),
                        ])),
                        Padding(padding: const EdgeInsets.only(left: 6, right: 8), child: Text(_money(i.net), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14))),
                        SizedBox(width: 82, child: Align(alignment: Alignment.topRight, child: _status(i.status))),
                      ]),
                    ),
                  ),
                ],
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Row(children: [
                    const Expanded(child: Text('Total', style: TextStyle(fontWeight: FontWeight.w800))),
                    Text(_money(estimate), style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(width: 90),
                  ]),
                ),
              ]),
            ),
          if (!widget.tableView) ...[
          SizedBox(height: widget.compact ? 8 : 12),
          InkWell(
            onTap: () => _edit(null),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: widget.compact ? 40 : 48, alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: _teal, style: BorderStyle.solid, width: 1.2), color: const Color(0xFFF4FAF9)),
              child: const Text('+ Add procedure', style: TextStyle(color: _teal, fontWeight: FontWeight.w700, fontSize: 15)),
            ),
          ),
          ],
          if (!widget.compact) ...[
          const SizedBox(height: 10),
          const Text('Tap a row to edit fee, visits, status or discount. Fees fill in from the procedure list.', style: TextStyle(fontSize: 12, color: Color(0xFF718096))),
          ],
        ]),
      ),
      if (suggestions.isNotEmpty) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _box,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Suggested from findings', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            for (final e in suggestions)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFF7FAFC), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE2E8F0))),
                child: Row(children: [
                  Container(
                    width: 40, height: 32, alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0xFFEDF0F4), borderRadius: BorderRadius.circular(7)),
                    child: Text(e.key, style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.value.condition, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(DentalFindings.planFor[e.value.condition]!, style: const TextStyle(fontSize: 12, color: Color(0xFF718096))),
                  ])),
                  FilledButton(
                    onPressed: () => _change(() => plan.add(e.key, DentalFindings.planFor[e.value.condition]!, surfaces: e.value.condition == 'Missing' ? '' : e.value.surfaces)),
                    style: FilledButton.styleFrom(backgroundColor: _teal, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                    child: const Text('Add'),
                  ),
                ]),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 10),
      Container(
        decoration: _box,
        child: CheckboxListTile(
          value: widget.completed,
          onChanged: (v) => _tickCompleted(v ?? false),
          activeColor: _teal,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Close this plan – all treatment is finished', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
          subtitle: const Text('Tick only when every procedure is done. The next visit starts with an empty plan; this one stays in the records.', style: TextStyle(fontSize: 12)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    ]);
  }
}

const _head = TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .4);

class _EditResult {
  final PlanItem? item;
  final bool delete;
  const _EditResult(this.item, {this.delete = false});
}

/// Add / edit one procedure.
class _EditSheet extends StatefulWidget {
  final PlanItem? item;
  final String payMode;
  final ValueChanged<String> onPayMode;
  const _EditSheet({this.item, required this.payMode, required this.onPayMode});

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late final _tooth = TextEditingController(text: widget.item?.tooth ?? '');
  late final _proc = TextEditingController(text: widget.item?.procedure ?? '');
  late final _fee = TextEditingController(text: widget.item == null ? '' : '${widget.item!.fee}');
  late final _disc = TextEditingController(text: widget.item == null || widget.item!.discount == 0 ? '' : '${widget.item!.discount}');
  late final _notes = TextEditingController(text: widget.item?.notes ?? '');
  late String _mode = widget.payMode;
  late final _today = TextEditingController(text: (widget.item?.paidToday ?? 0) > 0 ? '${widget.item!.paidToday}' : '');
  late final Set<String> _surf = {...?widget.item?.surfaces.split(',').where((s) => s.isNotEmpty)};
  late String _status = widget.item?.status ?? 'Planned';
  late int _total = widget.item?.visitsTotal ?? 1;
  late int _done = widget.item?.visitsDone ?? 0;
  String? _error;

  @override
  void dispose() { for (final c in [_tooth, _proc, _fee, _disc, _notes, _today]) { c.dispose(); } super.dispose(); }

  static final _toothRe = RegExp(r'^(1[1-8]|2[1-8]|3[1-8]|4[1-8]|All)$');

  void _pickProcedure(String name) {
    final d = TreatmentPlan.procedures[name];
    setState(() {
      _proc.text = name;
      if (d != null && (_fee.text.trim().isEmpty || widget.item == null)) { _fee.text = '${d.$1}'; _total = d.$2; if (_done > _total) _done = _total; }
    });
  }

  void _save() {
    final tooth = _tooth.text.trim().toLowerCase() == 'all' ? 'All' : _tooth.text.trim();
    final fee = num.tryParse(_fee.text.trim().isEmpty ? '0' : _fee.text.trim());
    final disc = num.tryParse(_disc.text.trim().isEmpty ? '0' : _disc.text.trim());
    final today = num.tryParse(_today.text.trim().isEmpty ? '0' : _today.text.trim());
    final before = (widget.item?.paid ?? 0) - (widget.item?.paidToday ?? 0); // paid in earlier visits
    String? err;
    if (!_toothRe.hasMatch(tooth)) { err = 'Tooth must be 11–48 or All'; }
    else if (_proc.text.trim().isEmpty) { err = 'Enter the procedure'; }
    else if (fee == null || fee < 0) { err = 'Enter a valid fee'; }
    else if (disc == null || disc < 0 || disc > fee) { err = 'Discount cannot be more than the fee'; }
    else if (today == null || today < 0) { err = 'Enter a valid amount for Paid today'; }
    else if (before + today > fee - disc) { err = 'Paid cannot be more than ₹${fee - disc} for this procedure'; }
    if (err != null) { setState(() => _error = err); return; }
    final order = DentalFindings.surfaceOptions;
    Navigator.pop(context, _EditResult(PlanItem(
      tooth, _proc.text.trim(),
      surfaces: order.where(_surf.contains).join(','), visitsTotal: _total, visitsDone: _status == 'Done' ? _total : _done,
      fee: fee!, discount: disc!, paid: before + today!, status: _status, notes: _notes.text.trim(),
    )..paidToday = today..touched = true));
  }

  Widget _stepper(String label, int value, int min, int max, ValueChanged<int> set) => Row(children: [
        Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const Spacer(),
        IconButton(onPressed: value > min ? () => setState(() => set(value - 1)) : null, icon: const Icon(Icons.remove_circle_outline)),
        SizedBox(width: 24, child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800))),
        IconButton(onPressed: value < max ? () => setState(() => set(value + 1)) : null, icon: const Icon(Icons.add_circle_outline)),
      ]);

  Widget _pill(String t, bool on, VoidCallback tap) => GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: on ? const Color(0xFFE3F5F1) : Colors.white, borderRadius: BorderRadius.circular(20),
            border: Border.all(color: on ? _teal : const Color(0xFFE2E8F0)),
          ),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? _teal : const Color(0xFF2D3748))),
        ),
      );

  InputDecoration _dec(String label) => InputDecoration(labelText: label, isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)));

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.item == null ? 'Add procedure' : 'Edit procedure', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 90, child: TextField(controller: _tooth, decoration: _dec('Tooth / All'), keyboardType: TextInputType.text)),
              const SizedBox(width: 10),
              Expanded(child: Autocomplete<String>(
                optionsBuilder: (v) => TreatmentPlan.procedures.keys.where((k) => k.toLowerCase().contains(v.text.toLowerCase())),
                initialValue: TextEditingValue(text: _proc.text),
                onSelected: _pickProcedure,
                fieldViewBuilder: (c, ctrl, focus, _) {
                  ctrl.addListener(() => _proc.text = ctrl.text);
                  return TextField(controller: ctrl, focusNode: focus, decoration: _dec('Procedure'), textCapitalization: TextCapitalization.sentences);
                },
              )),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in DentalFindings.surfaceOptions) _pill(s, _surf.contains(s), () => setState(() => _surf.contains(s) ? _surf.remove(s) : _surf.add(s))),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextField(controller: _fee, decoration: _dec('Fee ₹'), keyboardType: TextInputType.number)),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _disc, decoration: _dec('Discount ₹'), keyboardType: TextInputType.number)),
            ]),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: TextField(
              controller: _today, keyboardType: TextInputType.number,
              decoration: _dec('Paid today ₹ (for this procedure)').copyWith(
                helperText: widget.item == null ? null : 'Paid before today: ₹${(widget.item!.paid - widget.item!.paidToday).round()}'),
            )),
            const SizedBox(width: 10),
            SizedBox(width: 120, child: DropdownButtonFormField<String>(
              initialValue: _mode, isExpanded: true, isDense: true,
              decoration: _dec('Mode'),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'upi', child: Text('UPI')),
                DropdownMenuItem(value: 'card', child: Text('Card')),
                DropdownMenuItem(value: 'other', child: Text('Other')),
              ],
              onChanged: (v) { setState(() => _mode = v ?? 'cash'); widget.onPayMode(_mode); },
            )),
            ]),
            _stepper('Visits needed', _total, 1, 20, (v) { _total = v; if (_done > v) _done = v; }),
            _stepper('Visits done', _done, 0, _total, (v) => _done = v),
            Wrap(spacing: 8, children: [for (final s in const ['Planned', 'Ongoing', 'Done']) _pill(s, _status == s, () => setState(() => _status = s))]),
            const SizedBox(height: 12),
            TextField(controller: _notes, decoration: _dec('Notes (optional)'), maxLength: 300),
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: Color(0xFFB42318)))),
            Row(children: [
              if (widget.item != null)
                TextButton(onPressed: () => Navigator.pop(context, const _EditResult(null, delete: true)), child: const Text('Delete', style: TextStyle(color: Color(0xFFB42318)))),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              const SizedBox(width: 8),
              FilledButton(onPressed: _save, style: FilledButton.styleFrom(backgroundColor: _teal), child: const Text('Save')),
            ]),
          ]),
        ),
      );
}
