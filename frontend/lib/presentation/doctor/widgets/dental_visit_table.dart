import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qless/core/network/dio_provider.dart' show dioProvider;
import 'package:qless/presentation/doctor/providers/doctor_repository_provider.dart' show offlineQueueStoreProvider;
import 'package:intl/intl.dart';
import 'package:qless/presentation/doctor/widgets/dental_history_card.dart' show noteItems;
import 'package:qless/presentation/doctor/widgets/plan_rows_view.dart';
import 'package:qless/core/clinical_notes.dart' show planRows;

/// This doctor's past visits of one patient, newest first, each with its payment
/// (backend: GET doctor/insert/patientVisits/:patient_id).
Future<List<Map<String, dynamic>>> fetchPatientVisits(Dio dio, int patientId, int userType) async {
  final r = await dio.get('doctor/insert/patientVisits/$patientId', queryParameters: {'user_type': userType});
  return [for (final v in (r.data['visits'] as List? ?? [])) Map<String, dynamic>.from(v as Map)];
}

/// Online: fetches the visits and keeps a copy on the phone. Offline (or on a network error): the last
/// copy, so the case sheet and Visit history still show. A visit written offline and not yet synced is
/// not in it until it syncs. Empty when nothing was ever cached.
Future<List<Map<String, dynamic>>> loadPatientVisits(WidgetRef ref,
    {required int doctorId, required int patientId, required int userType}) async {
  final store = ref.read(offlineQueueStoreProvider);
  final key = 'dentalVisits:$doctorId:$patientId:$userType';
  try {
    final dio = ref.read(dioProvider).value;
    if (dio == null) throw Exception('offline');
    final rows = await fetchPatientVisits(dio, patientId, userType);
    try { await store.cacheJson(key, rows); } catch (_) {}
    return rows;
  } catch (_) {
    final cached = await store.getCachedJson(key);
    if (cached is List) return [for (final v in cached) Map<String, dynamic>.from(v as Map)];
    return [];
  }
}

/// Value of a "Label: value" line in the saved clinical notes ('' when absent).
String noteField(dynamic notes, String label) {
  final lines = '${notes ?? ''}'.split('\n');
  for (final name in [label, if (_dermAlias[label] != null) _dermAlias[label]!]) {
    for (final l in lines) {
      if (l.startsWith('$name:')) return l.substring(name.length + 1).trim();
    }
  }
  return '';
}

/// A dermatologist's lines read like the dentist's, so the same history / PDF / visit table layouts show them.
const _dermAlias = {'Findings': 'Skin findings', 'Treatment plan': 'Procedures', 'Medical history': 'Past medical history'};

const _dentalLabels = ['Medical history', 'Dental history', 'Findings', 'Treatment plan', 'Work details', 'Tooth no', 'Working length'];

/// True when any visit carries dental case-sheet / visit lines — so other doctors never see the table.
bool hasDentalVisits(List<Map<String, dynamic>> rows) =>
    rows.any((v) => _dentalLabels.any((l) => noteField(v['clinical_notes'], l).isNotEmpty));

String _money(num x) => x % 1 == 0 ? x.toInt().toString() : x.toStringAsFixed(2);

/// Amount − Paid for a visit row; '' when no total amount was entered. Never negative.
String dueOf(String total, num paid) {
  final a = double.tryParse(total.trim());
  if (a == null) return '';
  final d = a - paid;
  return _money(d < 0 ? 0 : d);
}

/// Amount, Paid, Due of one visit: Amount is the "Total amount" note, Paid the recorded payment.
/// Other doctors' older visits have no total, only one payment marked paid or pending.
List<String> _money3(Map<String, dynamic> v, {required bool general}) {
  final total = noteField(v['clinical_notes'], 'Total amount');
  final amount = v['amount'] as num?;
  final pending = v['payment_status'] == 'pending';
  if (general && total.isEmpty) {
    return amount == null
        ? const ['', '', '']
        : [_money(amount), _money(pending ? 0 : amount), _money(pending ? amount : 0)];
  }
  final paid = amount == null || pending ? 0 : amount;
  // A visit that saved the plan with its per-procedure paid: Amount = the plan, Paid = received in this visit,
  // Due = what is still unpaid on the whole plan at that visit (not plan − this visit's payment).
  final plan = noteField(v['clinical_notes'], 'Treatment plan');
  final rows = !general && plan.contains(' paid ') ? planRows(plan) : null;
  if (rows != null) {
    final planTotal = rows.fold<num>(0, (s, r) => s + (num.tryParse(r.$4) ?? 0)), planPaid = rows.fold<num>(0, (s, r) => s + (num.tryParse(r.$5) ?? 0));
    return [_money(planTotal), amount == null ? '' : _money(paid), _money(planTotal - planPaid < 0 ? 0 : planTotal - planPaid)];
  }
  return [total, amount == null ? '' : _money(paid), dueOf(total, paid)];
}

String _fmtDate(dynamic iso) {
  final d = DateTime.tryParse('${iso ?? ''}');
  return d == null ? '' : DateFormat('d MMM yy').format(d.toLocal());
}

// w = width of the column; flex > 0 = it also takes the spare width (text columns), 0 = fixed.
// Short columns stay fixed so the gaps stay even and the text columns grow with the screen.
typedef _Col = ({String title, double w, int flex});
const List<_Col> _dentalCols = [
  (title: 'Date', w: 84, flex: 0), (title: 'Work details', w: 130, flex: 1), (title: 'Tooth no', w: 70, flex: 0),
  (title: 'Working length', w: 112, flex: 0), (title: 'Amount', w: 66, flex: 0), (title: 'Paid', w: 56, flex: 0),
  (title: 'Due', w: 56, flex: 0), (title: 'Next appointment', w: 130, flex: 0),
];
const List<_Col> _dermCols = [
  (title: 'Date', w: 84, flex: 0), (title: 'Diagnosis', w: 120, flex: 1), (title: 'Procedure', w: 150, flex: 1),
  (title: 'Medicines', w: 150, flex: 1), (title: 'Amount', w: 66, flex: 0), (title: 'Paid', w: 56, flex: 0),
  (title: 'Due', w: 56, flex: 0), (title: 'Next appointment', w: 130, flex: 0),
];
const List<_Col> _generalCols = [
  (title: 'Date', w: 84, flex: 0), (title: 'Symptoms', w: 110, flex: 1), (title: 'Diagnosis', w: 110, flex: 1),
  (title: 'Medicines', w: 130, flex: 1), (title: 'Amount', w: 66, flex: 0), (title: 'Paid', w: 56, flex: 0),
  (title: 'Due', w: 56, flex: 0), (title: 'Next appointment', w: 130, flex: 0),
];

/// One "Visit history" table, one row per visit:
/// Date | Work details | Tooth no | Working length | Amount | Paid | Next appointment.
/// Renders nothing when the patient has no dental visits.
class DentalVisitTable extends StatefulWidget {
  final List<Map<String, dynamic>> rows;
  /// Folded: only the latest two visits show, the rest sit behind a "View all" button.
  final bool initiallyOpen;
  /// Tapping a past visit's row opens that visit (its full prescription).
  final void Function(Map<String, dynamic> visit)? onOpen;
  /// Show visits even without dental lines (the screen already knows the doctor is a dentist).
  final bool allVisits;
  /// Other doctors: symptoms, diagnosis and medicines instead of the tooth columns.
  final bool general;
  /// Tapping a row opens it in place: that visit's Findings, Medical history, Dental history and Treatment plan,
  /// with "Open full visit" (onOpen) at the end. A visit with none of them still opens via onOpen.
  final bool expandable;
  const DentalVisitTable({super.key, required this.rows, this.initiallyOpen = false, this.onOpen, this.allVisits = false,
      this.general = false, this.expandable = false});

  @override
  State<DentalVisitTable> createState() => _DentalVisitTableState();
}

class _DentalVisitTableState extends State<DentalVisitTable> {
  final _scroll = ScrollController();
  late bool _open = widget.initiallyOpen;
  final _expanded = <Object>{}; // visits whose details are showing

  static const _sheet = ['Findings', 'Medical history', 'Dental history', 'Skin history', 'Treatment plan'];
  Map<String, String> _sections(Map<String, dynamic> v) =>
      {for (final l in _sheet) if (noteField(v['clinical_notes'], l).isNotEmpty) l: noteField(v['clinical_notes'], l)};

  Widget _details(Map<String, dynamic> v, Map<String, String> sec) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
        decoration: const BoxDecoration(color: Color(0xFFF7FAFC), border: Border(bottom: BorderSide(color: Color(0xFFEDF2F7)))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final e in sec.entries) ...[
            const SizedBox(height: 6),
            Text(e.key.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .5, color: Color(0xFF0F7B6C))),
            if (e.key == 'Treatment plan' && planRowsView(e.value) != null)
              planRowsView(e.value)!
            else
            for (final it in noteItems(e.value))
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('•  ', style: TextStyle(fontSize: 13, color: Color(0xFF718096))),
                  Expanded(child: Text(it, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                ]),
              ),
          ],
          if (widget.onOpen != null && v['appointment_id'] != null)
            Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => widget.onOpen!(v), child: const Text('Open full visit ›'))),
        ]),
      );

  /// A dermatologist's visits (skin findings / procedures, no tooth lines): Diagnosis and Procedure instead of the tooth columns.
  bool get _derm => !widget.general && widget.rows.any((v) => noteField(v['clinical_notes'], 'Skin findings').isNotEmpty || noteField(v['clinical_notes'], 'Procedures').isNotEmpty) &&
      !widget.rows.any((v) => noteField(v['clinical_notes'], 'Tooth no').isNotEmpty || noteField(v['clinical_notes'], 'Dental history').isNotEmpty);

  /// Text of column [i] for visit [v], in the order of _dentalCols / _dermCols / _generalCols.
  String _cellText(Map<String, dynamic> v, int i) {
    final money = _money3(v, general: widget.general);
    final next = [_fmtDate(v['follow_up_date']), '${v['follow_up_time'] ?? ''}'].where((s) => s.isNotEmpty).join(' ');
    final mid = _derm
        ? [
            RegExp(r'Diagnosis: ([^(.]+)').firstMatch(noteField(v['clinical_notes'], 'Skin findings'))?[1]?.trim() ?? '',
            (planRows(noteField(v['clinical_notes'], 'Procedures')) ?? []).map((r) => r.$2).join(', '),
            '${v['medicines'] ?? ''}',
          ]
        : widget.general
        ? [for (final k in const ['symptoms', 'diagnosis', 'medicines']) '${v[k] ?? ''}']
        : [for (final l in const ['Work details', 'Tooth no', 'Working length']) noteField(v['clinical_notes'], l)];
    return [_fmtDate(v['prescription_date']), ...mid, ...money, next][i];
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.allVisits ? widget.rows.isEmpty : !hasDentalVisits(widget.rows)) return const SizedBox.shrink();
    const head = TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF1A202C), letterSpacing: .3);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEDF2F7)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _FoldHeader(
          title: 'VISIT HISTORY',
          count: widget.rows.length,
          open: _open,
          always: widget.expandable,
          onToggle: () => setState(() => _open = !_open),
        ),
        if (!(widget.expandable && !_open)) LayoutBuilder(builder: (context, box) {
          // Fills the card; below the columns' total it scrolls sideways instead of squeezing them.
          final cols = widget.general ? _generalCols : _derm ? _dermCols : _dentalCols;
          final minW = cols.fold<double>(20, (s, c) => s + c.w); // + row padding
          final w = box.maxWidth < minW ? minW : box.maxWidth;
          final shown = _open ? widget.rows : widget.rows.take(2);
          Widget cell(int i, Widget child) => cols[i].flex > 0
              ? Expanded(flex: cols[i].flex, child: child)
              : SizedBox(width: cols[i].w, child: child);
          Widget txt(String s, {Color? color, FontWeight? weight}) => s.isEmpty
              ? const Text('–', style: TextStyle(fontSize: 12.5, color: Color(0xFFCBD5E0)))
              : Text(s, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: color ?? const Color(0xFF2D3748), fontWeight: weight));
          final table = SizedBox(
            width: w,
            child: Column(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                decoration: BoxDecoration(color: const Color(0xFFF7FAFC), borderRadius: BorderRadius.circular(8)),
                child: Row(children: [for (var i = 0; i < cols.length; i++) cell(i, Text(cols[i].title, style: head))]),
              ),
              for (final v in shown) ...[
                InkWell(
                  // a row opens that visit's prescription; only without onOpen does it expand in place
                  onTap: widget.onOpen != null && v['appointment_id'] != null
                      ? () => widget.onOpen!(v)
                      : widget.expandable && _sections(v).isNotEmpty
                          ? () => setState(() { final k = v['appointment_id'] ?? v; _expanded.contains(k) ? _expanded.remove(k) : _expanded.add(k); })
                          : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEDF2F7)))),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (var i = 0; i < cols.length; i++)
                        cell(i, () {
                          final t = _cellText(v, i);
                          // Money due is flagged so it stands out at a glance.
                          final due = cols[i].title == 'Due' && (double.tryParse(t) ?? 0) > 0;
                          return txt(t,
                              color: due ? const Color(0xFFC53030) : null,
                              weight: i == 0 || due ? FontWeight.w700 : null);
                        }()),
                    ]),
                  ),
                ),
                if (widget.expandable && _expanded.contains(v['appointment_id'] ?? v) && _sections(v).isNotEmpty) _details(v, _sections(v)),
              ],
            ]),
          );
          if (w == box.maxWidth) return table;
          return Scrollbar(
            controller: _scroll,
            thumbVisibility: true, // visible so the doctor can see the table scrolls sideways
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(bottom: 12), // room for the scrollbar
              child: table,
            ),
          );
        }),
      ]),
    );
  }
}

/// Card title with a View / Hide button that folds the past rows away.
class _FoldHeader extends StatelessWidget {
  final String title;
  final int count;
  final bool open;
  final VoidCallback onToggle;
  final bool always; // button even for 1-2 visits (the table starts folded)
  const _FoldHeader({required this.title, required this.count, required this.open, required this.onToggle, this.always = false});

  @override
  Widget build(BuildContext context) => InkWell(
      onTap: always ? onToggle : null,
      child: Row(children: [
        Expanded(
          child: Text(title,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .5)),
        ),
        if (always || count > 2) // otherwise the (up to) two visits are already shown
          TextButton.icon(
            onPressed: onToggle,
            icon: Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
            label: Text(open ? 'Hide' : 'View all ($count)'),
          ),
      ]));
}
