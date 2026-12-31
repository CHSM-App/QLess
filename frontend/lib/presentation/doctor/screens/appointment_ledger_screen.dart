// Appointment ledger (part of the stock ledger library: shares its period presets and
// PDF/Excel export). Counts per status for the period, then day by day; tap a day
// to see each appointment.
part of 'stock_ledger_screen.dart';

final _apptProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, (String, DateTimeRange)>((ref, k) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/appointmentLedger',
      queryParameters: {'clinic_id': k.$1, 'from': _iso(k.$2.start), 'to': _iso(k.$2.end)});
  return ((res.data as Map)['appointments'] as List? ?? const []).cast<Map<String, dynamic>>();
});

// The database holds both "CancleD" and "cancelled"; rescheduled / in-progress are still open.
String _apptStatus(Map<String, dynamic> m) {
  final s = '${m['status']}'.toLowerCase();
  if (s.startsWith('cancel')) return 'Cancelled';
  if (s == 'completed') return 'Completed';
  if (s == 'skipped') return 'Skipped';
  return 'Booked';
}

Color _apptColor(String s) => switch (s) {
      'Completed' => _green,
      'Cancelled' => _red,
      'Skipped' => const Color(0xFF975A16),
      _ => _text,
    };

// slot booking: 10:45 – 11:00; token booking: Token 3 and, once the visit has started, its start – end time
String _apptWhen(Map<String, dynamic> m) {
  final s = '${m['time'] ?? ''}', e = '${m['end_time'] ?? ''}';
  final span = s.isEmpty || s == 'null' ? '' : (e.isEmpty || e == 'null' ? s : '$s – $e');
  return m['booking_type'] == 1 ? ['Token ${m['queue_number']}', if (span.isNotEmpty) span].join(' · ') : span;
}

String _meds(Map<String, dynamic> m) => '${m['medicines'] ?? ''}'.trim();
num _fee(Map<String, dynamic> m) => num.tryParse('${m['amount']}') ?? 0;
num _paidAmt(Map<String, dynamic> m) => m['payment_status'] == 'paid' ? _fee(m) : 0;
const _apptStatuses = ['Booked', 'Completed', 'Cancelled', 'Skipped'];

class AppointmentLedgerScreen extends ConsumerStatefulWidget {
  const AppointmentLedgerScreen({super.key});
  @override
  ConsumerState<AppointmentLedgerScreen> createState() => _ApptLedgerState();
}

class _ApptLedgerState extends ConsumerState<AppointmentLedgerScreen> {
  _Preset _preset = _Preset.thisMonth;
  DateTimeRange _range = _rangeFor(_Preset.thisMonth)!;
  bool? _asTable;
  bool _searching = false;
  String _search = '';
  String _filter = 'All';
  List<List<String>> _expRows = const [];
  List<String> _expFoot = const [];
  static const _head = ['Date', 'Patient', 'Token / Time', 'Status', 'Fee', 'Paid', 'Medicines'];

  String get _label => _range.start == _range.end
      ? _day.format(_range.start)
      : '${_day.format(_range.start)} – ${_day.format(_range.end)}';

  Future<void> _custom() async {
    final r = await pickDateRange(
        context: context, firstDate: DateTime(2020), lastDate: DateTime.now(), initialDateRange: _range);
    if (r != null) setState(() { _preset = _Preset.custom; _range = r; });
  }

  @override
  Widget build(BuildContext context) {
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    final key = (clinicId, _range);
    _clinicId = clinicId;
    final table = _asTable ?? true;
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: _searchTitle(ref, _searching, 'Appointment ledger', 'Search patient', (v) => setState(() => _search = v)),
        actions: [
          _viewBtn(table, (v) => setState(() => _asTable = v)),
          _downloadMenu('Appointments $_label', () => _head, () => _expRows, () => _expFoot),
        ],
      ),
      body: _wide(Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(children: [
            _periodPill(DropdownButtonHideUnderline(
                child: DropdownButton<_Preset>(
                  value: _preset,
                  isDense: true,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF1A202C)),
                  icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                  items: [for (final p in _Preset.values) if (p != _Preset.all)
                    DropdownMenuItem(value: p, child: Text(p.label))],
                  onChanged: (p) {
                    if (p == null) return;
                    if (p == _Preset.custom) { _custom(); return; }
                    setState(() { _preset = p; _range = _rangeFor(p)!; });
                  },
                ),
              )),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: _custom,
                child: Text(_label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B))),
              ),
            ),
            const SizedBox(width: 8),
            _toggleIcons(true, (_) {}, showView: false, groups: [
              _FGroup('Status', [for (final s in ['All', ..._apptStatuses]) (s, s)], () => _filter, (v) => setState(() => _filter = v)),
            ]),
          ]),
        ),
        Expanded(
          child: ref.watch(_apptProvider(key)).when(
                loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
                error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
                    child: Text('Could not load: ${errorMessage(e)}', textAlign: TextAlign.center))),
                data: (all) => _body(all, table),
              ),
        ),
      ])),
    );
  }

  String _clinicId = '';

  // One appointment in full: the visit, the payment and the prescription (and a button to open it).
  Future<void> _openVisit(Map<String, dynamic> m) async {
    final pid = (m['patient_id'] as num).toInt();
    final byVisit = await ref
        .read(_patientMedsProvider(('$pid', '${m['user_type']}', _clinicId)).future)
        .catchError((_) => <String, List<Map<String, dynamic>>>{});
    if (!mounted) return;
    _showVisitDialog(context,
        m: {...m, 'mode': m['payment_mode']},
        ms: byVisit['${m['appointment_id']}'] ?? const [],
        patientName: '${m['patient_name'] ?? 'Patient'}',
        patientId: pid,
        paid: m['payment_status'] == 'paid',
        noFee: m['payment_status'] == null);
  }

  Widget _body(List<Map<String, dynamic>> all, bool table) {
    final q = _search.toLowerCase();
    final rows = all.where((m) =>
        (_filter == 'All' || _apptStatus(m) == _filter) &&
        '${m['patient_name'] ?? ''}'.toLowerCase().contains(q)).toList();
    final days = <String, List<Map<String, dynamic>>>{};
    final count = {for (final s in _apptStatuses) s: 0};
    for (final m in all) {
      count[_apptStatus(m)] = count[_apptStatus(m)]! + 1;
    }
    for (final m in rows) {
      (days['${m['date']}'] ??= []).add(m);
    }
    num sumFee(List<Map<String, dynamic>> l) => l.fold<num>(0, (a, m) => a + _fee(m));
    num sumPaid(List<Map<String, dynamic>> l) => l.fold<num>(0, (a, m) => a + _paidAmt(m));
    String money(num v) => v == 0 ? '' : _fmt(v);

    _expRows = [
      for (final m in rows)
        [_dmy(m['date']), '${m['patient_name'] ?? ''}', _apptWhen(m), _apptStatus(m),
          money(_fee(m)), money(_paidAmt(m)), _meds(m)],
    ];
    _expFoot = ['Total', '${rows.length}', '', '', _fmt(sumFee(rows)), _fmt(sumPaid(rows)), ''];

    final head = Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Row(children: [
          _statBox('Total', '${all.length}', _text, money: false),
          for (final s in _apptStatuses) ...[
            const SizedBox(width: 8),
            _statBox(s, '${count[s]}', _apptColor(s), money: false),
          ],
        ]),
      ),
    ]);
    if (rows.isEmpty) {
      return Column(children: [head, const Expanded(child: Center(child: Text('No appointments for these dates',
          style: TextStyle(color: _sub))))]);
    }
    final keys = days.keys.toList()..sort((a, b) => b.compareTo(a)); // newest day first

    if (table) {
      final tRows = <List<String>>[];
      final tMap = <Map<String, dynamic>?>[]; // the appointment behind each row, for the detail dialog
      final dayRows = <int>{};
      for (final k in keys) {
        final l = days[k]!;
        dayRows.add(tRows.length);
        tRows.add([_dmy(k), '', '', '${l.length} appt${l.length == 1 ? '' : 's'}', money(sumFee(l)), money(sumPaid(l)), '']);
        tMap.add(null);
        for (final m in l) {
          tRows.add(['', '${m['patient_name'] ?? ''}', _apptWhen(m), _apptStatus(m),
            money(_fee(m)), money(_paidAmt(m)), _meds(m)]);
          tMap.add(m);
        }
      }
      return Column(children: [
        head,
        Expanded(
          child: _Grid(
            money: false,
            head: _head,
            rows: tRows,
            dayRows: dayRows,
            footer: _expFoot,
            leftCols: const {0, 1, 2, 3, 6},
            onTap: (i) => tMap[i] == null ? null : _openVisit(tMap[i]!),
          ),
        ),
      ]);
    }

    return Column(children: [
      head,
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
          for (final k in keys)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ExpansionTile(
                shape: const Border(),
                title: Text(DateFormat('EEE, d MMM yyyy').format(DateTime.parse(k)),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _text)),
                subtitle: Text(
                    [
                      '${days[k]!.length} appointment${days[k]!.length == 1 ? '' : 's'}',
                      for (final s in _apptStatuses)
                        if (days[k]!.any((m) => _apptStatus(m) == s))
                          '$s ${days[k]!.where((m) => _apptStatus(m) == s).length}',
                    ].join(' · '),
                    style: const TextStyle(fontSize: 12, color: _sub)),
                children: [
                  for (final m in days[k]!)
                    ListTile(
                      dense: true,
                      onTap: () => _openVisit(m),
                      title: Text('${m['patient_name'] ?? 'Patient'}'),
                      subtitle: Text([
                        _apptWhen(m),
                        if (_fee(m) > 0) 'Fee ${_fmt(_fee(m))} ${m['payment_status'] == 'paid' ? '(paid)' : '(pending)'}',
                      ].join(' · ') + (_meds(m).isEmpty ? '' : '\nMedicines: ${_meds(m)}')),
                      trailing: Text(_apptStatus(m),
                          style: TextStyle(fontWeight: FontWeight.w700, color: _apptColor(_apptStatus(m)))),
                    ),
                ],
              ),
            ),
        ]),
      ),
    ]);
  }
}
