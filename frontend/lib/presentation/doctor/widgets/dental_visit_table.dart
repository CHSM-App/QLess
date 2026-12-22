import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qless/core/network/dio_provider.dart' show dioProvider;
import 'package:qless/presentation/doctor/providers/doctor_repository_provider.dart' show offlineQueueStoreProvider;
import 'package:intl/intl.dart';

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
  for (final l in '${notes ?? ''}'.split('\n')) {
    if (l.startsWith('$label:')) return l.substring(label.length + 1).trim();
  }
  return '';
}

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
  return [total, amount == null ? '' : _money(paid), dueOf(total, paid)];
}

String _fmtDate(dynamic iso) {
  final d = DateTime.tryParse('${iso ?? ''}');
  return d == null ? '' : DateFormat('d MMM yy').format(d.toLocal());
}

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
  const DentalVisitTable({super.key, required this.rows, this.initiallyOpen = false, this.onOpen, this.allVisits = false,
      this.general = false});

  @override
  State<DentalVisitTable> createState() => _DentalVisitTableState();
}

class _DentalVisitTableState extends State<DentalVisitTable> {
  final _scroll = ScrollController();
  late bool _open = widget.initiallyOpen;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.allVisits ? widget.rows.isEmpty : !hasDentalVisits(widget.rows)) return const SizedBox.shrink();
    const head = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .3);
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
          onToggle: () => setState(() => _open = !_open),
        ),
        Scrollbar(
          controller: _scroll,
          thumbVisibility: true, // always visible so the doctor can see the table scrolls sideways
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(bottom: 12), // room for the scrollbar
            child: DataTable(
              headingRowHeight: 30, dataRowMinHeight: 44, dataRowMaxHeight: 48, columnSpacing: 12, horizontalMargin: 4,
              dividerThickness: .6, showCheckboxColumn: false, // rows are tappable, no select boxes
              dataTextStyle: const TextStyle(fontSize: 12.5, color: Color(0xFF2D3748)),
              columns: [
                for (final c in widget.general
                    ? const ['Date', 'Symptoms', 'Diagnosis', 'Medicines', 'Amount', 'Paid', 'Due', 'Next appointment']
                    : const ['Date', 'Work details', 'Tooth no', 'Working length', 'Amount', 'Paid', 'Due', 'Next appointment'])
                  DataColumn(label: Text(c, style: head)),
              ],
              rows: [
                // Folded: the latest two past visits; "View all" shows the rest.
                for (final v in (_open ? widget.rows : widget.rows.take(2)))
                  DataRow(
                    onSelectChanged: widget.onOpen == null || v['appointment_id'] == null ? null : (_) => widget.onOpen!(v),
                    cells: [
                    DataCell(Text(_fmtDate(v['prescription_date']))),
                    if (widget.general)
                      for (final k in const ['symptoms', 'diagnosis', 'medicines'])
                        DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160),
                            child: Text('${v[k] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis)))
                    else ...[
                      DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 150),
                          child: Text(noteField(v['clinical_notes'], 'Work details')))),
                      DataCell(Text(noteField(v['clinical_notes'], 'Tooth no'))),
                      DataCell(Text(noteField(v['clinical_notes'], 'Working length'))),
                    ],
                    for (final x in _money3(v, general: widget.general)) DataCell(Text(x)), // Amount, Paid, Due
                    DataCell(Text([_fmtDate(v['follow_up_date']), '${v['follow_up_time'] ?? ''}']
                        .where((s) => s.isNotEmpty).join(' '))),
                  ]),
              ],
            ),
          ),
        ),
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
  const _FoldHeader({required this.title, required this.count, required this.open, required this.onToggle});

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: Text(title,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .5)),
        ),
        if (count > 2) // two visits are already shown, nothing more to expand
          TextButton.icon(
            onPressed: onToggle,
            icon: Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
            label: Text(open ? 'Hide' : 'View all ($count)'),
          ),
      ]);
}
