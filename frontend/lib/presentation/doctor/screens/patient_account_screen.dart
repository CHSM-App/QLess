// Patient account ledger (part of the stock ledger library so it shares its grid,
// period presets and PDF/Excel export). One row per patient: Opening (due before the
// period) / Billed / Paid / Closing (due now); tap a patient for the statement.
// Money comes from appointment_payments: one amount + paid/pending per visit.
part of 'stock_ledger_screen.dart';

final _accountProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, (String, DateTime?)>((ref, k) async {
  final (clinicId, to) = k;
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/patientAccount', queryParameters: {if (to != null) 'to': _iso(to), if (clinicId.isNotEmpty) 'clinic_id': clinicId});
  return ((res.data as Map)['payments'] as List? ?? const []).cast<Map<String, dynamic>>();
});

class _Acct {
  String name;
  String mobile = '';
  final String patientId, userType;
  num open = 0, billed = 0, paid = 0;
  final rows = <Map<String, dynamic>>[]; // this period, oldest first
  final visits = <Map<String, dynamic>>[]; // every visit up to the period end, oldest first
  _Acct(this.name, this.patientId, this.userType);
  num get close => open + billed - paid;
}

num _amt(Map<String, dynamic> m) => num.tryParse('${m['amount']}') ?? 0;
bool _isPaid(Map<String, dynamic> m) => m['status'] == 'paid';
bool _noFee(Map<String, dynamic> m) => m['status'] == null; // visit with no payment recorded
String _dmy(Object? iso) => _day.format(DateTime.parse('$iso'));
// which visit of the day: its token or its time (two visits on one date look the same otherwise)
String _when(Map<String, dynamic> m) =>
    m['booking_type'] == 1 && m['queue_number'] != null ? 'Token ${m['queue_number']}' : '${m['time'] ?? ''}';

List<_Acct> _accts(List<Map<String, dynamic>> pays, DateTimeRange? r) {
  final from = r == null ? null : _iso(r.start);
  final by = <String, _Acct>{};
  for (final m in pays.reversed) {
    final a = by.putIfAbsent('${m['user_type']}-${m['patient_id']}', () => _Acct('${m['patient_name'] ?? 'Patient'}', '${m['patient_id']}', '${m['user_type']}'));
    if (a.mobile.isEmpty && m['mobile'] != null) a.mobile = '${m['mobile']}';
    a.visits.add(m);
    if (from != null && '${m['date']}'.compareTo(from) < 0) {
      if (!_isPaid(m)) a.open += _amt(m);
    } else {
      a.billed += _amt(m);
      if (_isPaid(m)) a.paid += _amt(m);
      a.rows.add(m);
    }
  }
  final list = by.values.where((a) => a.open != 0 || a.rows.isNotEmpty).toList();
  // two different patients with the same name: tell them apart by mobile number
  final same = <String, int>{for (final a in list) a.name: 0};
  for (final a in list) {
    same[a.name] = same[a.name]! + 1;
  }
  for (final a in list) {
    if (same[a.name]! > 1 && a.mobile.isNotEmpty) a.name = '${a.name} · ${a.mobile}';
  }
  return list
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

class PatientAccountScreen extends ConsumerStatefulWidget {
  const PatientAccountScreen({super.key});
  @override
  ConsumerState<PatientAccountScreen> createState() => _PatientAccountState();
}

class _PatientAccountState extends ConsumerState<PatientAccountScreen> {
  _Preset _preset = _Preset.thisMonth;
  DateTimeRange? _range = _rangeFor(_Preset.thisMonth);
  bool? _asTable;
  bool _searching = false;
  String _search = '';
  String _f = 'all'; // all | due | settled
  List<List<String>> _expRows = const [];
  List<String> _expFoot = const [];
  static const _expHead = ['Patient', 'Opening', 'Billed', 'Paid', 'Closing'];

  String get _label => _range == null
      ? 'All dates'
      : _range!.start == _range!.end
          ? _day.format(_range!.start)
          : '${_day.format(_range!.start)} – ${_day.format(_range!.end)}';

  Future<void> _custom() async {
    final r = await pickDateRange(
        context: context, firstDate: DateTime(2020), lastDate: DateTime.now(), initialDateRange: _range);
    if (r != null) setState(() { _preset = _Preset.custom; _range = r; });
  }

  @override
  Widget build(BuildContext context) {
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    final table = _asTable ?? true;
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: _searchTitle(ref, _searching, 'Patient account', 'Search patient', (v) => setState(() => _search = v)),
        actions: [
          _viewBtn(table, (v) => setState(() => _asTable = v)),
          _downloadMenu('Patient account $_label', () => _expHead, () => _expRows, () => _expFoot),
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
                  items: [for (final p in _Preset.values) DropdownMenuItem(value: p, child: Text(p.label))],
                  onChanged: (p) {
                    if (p == null) return;
                    if (p == _Preset.custom) { _custom(); return; }
                    setState(() { _preset = p; _range = _rangeFor(p); });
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
            _toggleIcons(table, (v) => setState(() => _asTable = v), showView: false, groups: [
              _FGroup('Show', const [('all', 'All'), ('due', 'Has due'), ('settled', 'Settled')], () => _f, (v) => setState(() => _f = v)),
            ]),
          ]),
        ),
        Expanded(
          child: ref.watch(_accountProvider((clinicId, _range?.end))).when(
                loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
                error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
                    child: Text('Could not load: ${errorMessage(e)}', textAlign: TextAlign.center))),
                data: (pays) => _list(_accts(pays, _range), table),
              ),
        ),
      ])),
    );
  }

  Widget _list(List<_Acct> all, bool table) {
    final q = _search.toLowerCase();
    final list = all.where((a) => a.name.toLowerCase().contains(q) &&
        (_f == 'all' || (_f == 'due' ? a.close > 0 : a.close <= 0))).toList();
    num sum(num Function(_Acct) g) => list.fold<num>(0, (a, x) => a + g(x));
    _expRows = [for (final a in list) [a.name, _fmt(a.open), _fmt(a.billed), _fmt(a.paid), _fmt(a.close)]];
    _expFoot = ['Total', _fmt(sum((a) => a.open)), _fmt(sum((a) => a.billed)),
        _fmt(sum((a) => a.paid)), _fmt(sum((a) => a.close))];
    if (list.isEmpty) return const Center(child: Text('No patient accounts for these dates', style: TextStyle(color: _sub)));
    void open(_Acct a) => Navigator.push(context,
        MaterialPageRoute(builder: (_) => _PatientStatement(a, _label)));
    final boxes = Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Row(children: [
        _statBox('Billed', _fmt(sum((a) => a.billed)), _text),
        const SizedBox(width: 8),
        _statBox('Paid', _fmt(sum((a) => a.paid)), _green),
        const SizedBox(width: 8),
        _statBox('Due', _fmt(sum((a) => a.close)), _red),
      ]),
    );
    return Column(children: [
      boxes,
      Expanded(
        child: table
            ? _Grid(
                head: _expHead,
                rows: _expRows,
                footer: _expFoot,
                onTap: (i) => open(list[i]),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (_, i) {
                  final a = list[i];
                  Widget cell(String t, num v, [Color? c]) => Expanded(
                        child: Column(children: [
                          Text(t, style: const TextStyle(fontSize: 10.5, color: _sub)),
                          const SizedBox(height: 2),
                          Text(_fmt(v), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c ?? _text)),
                        ]),
                      );
                  return Card(
                    margin: EdgeInsets.zero,
                    child: InkWell(
                      onTap: () => open(a),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(a.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _text)),
                          const SizedBox(height: 8),
                          Row(children: [
                            cell('Opening', a.open),
                            cell('Billed', a.billed),
                            cell('Paid', a.paid, _green),
                            cell('Closing', a.close, a.close > 0 ? _red : null),
                          ]),
                        ]),
                      ),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}

Widget _statBox(String t, String v, Color c, {bool money = true}) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFEDF2F7))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(t.toUpperCase(), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: .6, color: _sub))),
          const SizedBox(height: 2),
          FittedBox(fit: BoxFit.scaleDown, child: Text(money ? (v.startsWith('-') ? '-₹${_group(v.substring(1))}' : '₹${_group(v)}') : v, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c))),
        ]),
      ),
    );

Widget _downloadMenu(String title, List<String> Function() head, List<List<String>> Function() rows,
        List<String> Function() foot) =>
    Builder(
      builder: (context) => PopupMenuButton<bool>(
        tooltip: 'Download',
        icon: const Icon(Icons.file_download_outlined),
        onSelected: (pdf) => rows().isEmpty ? null : _export(context, pdf, title, head(), rows(), foot()),
        itemBuilder: (_) => const [
          PopupMenuItem(value: true, child: ListTile(dense: true, contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.picture_as_pdf_outlined), title: Text('PDF'))),
          PopupMenuItem(value: false, child: ListTile(dense: true, contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.table_chart_outlined), title: Text('Excel'))),
        ],
      ),
    );

// Medicines this doctor gave one patient, grouped by visit (appointment).
final _patientMedsProvider = FutureProvider.autoDispose
    .family<Map<String, List<Map<String, dynamic>>>, (String, String, String)>((ref, k) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/patientAccount/medicines',
      queryParameters: {'patient_id': k.$1, 'user_type': k.$2, if (k.$3.isNotEmpty) 'clinic_id': k.$3});
  final by = <String, List<Map<String, dynamic>>>{};
  for (final m in ((res.data as Map)['medicines'] as List? ?? const []).cast<Map<String, dynamic>>()) {
    (by['${m['appointment_id']}'] ??= []).add(m);
  }
  return by;
});

// When this patient came to the doctor: count, first / last visit, and for each
// visit the fee and the medicines that were given.
class _VisitHistory extends ConsumerWidget {
  final _Acct a;
  const _VisitHistory(this.a);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = a.visits;
    if (v.isEmpty) return const SizedBox.shrink();
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    final meds = ref.watch(_patientMedsProvider((a.patientId, a.userType, clinicId))).valueOrNull ?? const {};
    final last = _dmy(v.last['date']);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Card(
        margin: EdgeInsets.zero,
        child: Theme(
          data: ThemeData(dividerColor: Colors.transparent),
          child: ExpansionTile(
            dense: true,
            tilePadding: const EdgeInsets.symmetric(horizontal: 14),
            leading: const Icon(Icons.event_note_outlined, size: 20, color: _primary),
            title: Text('${v.length} ${v.length == 1 ? 'visit' : 'visits'} · last on $last',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _text)),
            subtitle: v.length > 1
                ? Text('First visit ${_dmy(v.first['date'])}', style: const TextStyle(fontSize: 12, color: _sub))
                : null,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView(shrinkWrap: true, children: [
                  for (final m in v.reversed) _visitTile(m, meds['${m['appointment_id']}'] ?? const []),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _visitTile(Map<String, dynamic> m, List<Map<String, dynamic>> ms) {
    final dx = ms.isEmpty ? '' : '${ms.first['diagnosis'] ?? ''}'.trim();
    String med(Map<String, dynamic> x) => [
          '${x['medicine_name']}',
          if ('${x['frequency'] ?? ''}'.isNotEmpty) '${x['frequency']}',
          if ('${x['duration'] ?? ''}'.isNotEmpty) '${x['duration']} days',
        ].join(' · ');
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      title: Text(_dmy(m['date']), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      subtitle: ms.isEmpty
          ? null
          : Text([if (dx.isNotEmpty) dx, ...ms.map(med)].join('\n'), style: const TextStyle(fontSize: 12)),
      trailing: Text(_noFee(m) ? 'No fee recorded' : '${_fmt(_amt(m))} · ${_isPaid(m) ? 'Paid' : 'Due'}',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600,
              color: _noFee(m) ? _sub : (_isPaid(m) ? _green : _red))),
    );
  }
}

// One visit in full, in a small dialog in the middle: the appointment, the payment and the prescription.
void _showVisitDialog(BuildContext context,
    {required Map<String, dynamic> m, required List<Map<String, dynamic>> ms, required String patientName,
    required int patientId, required bool paid, required bool noFee}) {
  Widget line(String k, String v) => v.trim().isEmpty || v == 'null'
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 92, child: Text(k, style: const TextStyle(fontSize: 12.5, color: _sub))),
            Expanded(child: Text(v, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: _text))),
          ]),
        );
  String med(Map<String, dynamic> x) => [
        '${x['medicine_name']}',
        if ('${x['frequency'] ?? ''}'.isNotEmpty) '${x['frequency']}',
        if ('${x['duration'] ?? ''}'.isNotEmpty) '${x['duration']} days',
        if (x['qty_given'] != null) 'qty ${x['qty_given']}',
      ].join(' · ');
  final first = ms.isEmpty ? const <String, dynamic>{} : ms.first;
  final paidAt = DateTime.tryParse('${m['paid_at'] ?? ''}');
  final nav = Navigator.of(context);
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('VISIT', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _sub, letterSpacing: .6)),
            const SizedBox(height: 4),
            Text(_dmy(m['date']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _text)),
            const SizedBox(height: 2),
            Text(patientName, style: const TextStyle(fontSize: 13.5, color: _sub)),
            const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider(height: 1, color: kTblLine)),
            line('Appointment', ['#${m['appointment_id']}', _when(m)].where((x) => x.isNotEmpty).join(' · ')),
            line('Visit status', '${m['visit_status'] ?? m['status'] ?? ''}'),
            line('Symptoms', '${m['symptoms'] ?? ''}'),
            line('Fee', noFee ? 'No fee recorded' : '₹${_group(_fmt(_amt(m)))}'),
            line('Payment', noFee ? '' : paid ? 'Paid · ${'${m['mode'] ?? ''}'.toUpperCase()}' : 'Due'),
            line('Paid on', paidAt == null ? '' : DateFormat('d MMM y, h:mm a').format(paidAt)),
            if (ms.isNotEmpty) ...[
              const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Divider(height: 1, color: kTblLine)),
              const Text('PRESCRIPTION', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _sub, letterSpacing: .6)),
              line('Diagnosis', '${first['diagnosis'] ?? ''}'),
              line('Medicines', ms.map(med).join('\n')),
              line('Advice', '${first['advice'] ?? ''}'),
              line('Notes', '${first['clinical_notes'] ?? ''}'),
              line('Follow-up', first['follow_up'] == null ? '' : _dmy(first['follow_up'])),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: _primary, side: const BorderSide(color: _primary), minimumSize: const Size(0, 42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('View prescription', style: TextStyle(fontWeight: FontWeight.w700)),
                  onPressed: () {
                    Navigator.pop(ctx);
                    nav.push(MaterialPageRoute(builder: (_) => DoctorPrescriptionDetailScreen(
                          appointmentId: (m['appointment_id'] as num).toInt(),
                          patientId: patientId,
                          patientName: patientName,
                        )));
                  },
                ),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: _primary, foregroundColor: Colors.white, minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
}


// One patient: Opening → each visit's bill (and its payment) → Closing.
class _PatientStatement extends ConsumerStatefulWidget {
  final _Acct acct;
  final String label;
  const _PatientStatement(this.acct, this.label);
  @override
  ConsumerState<_PatientStatement> createState() => _PatientStatementState();
}

class _PatientStatementState extends ConsumerState<_PatientStatement> {
  bool? _asTable;

  void _visitDialog(Map<String, dynamic> m, List<Map<String, dynamic>> ms) => _showVisitDialog(context,
      m: m, ms: ms, patientName: widget.acct.name, patientId: int.tryParse(widget.acct.patientId) ?? 0, paid: _isPaid(m), noFee: _noFee(m));

  @override
  Widget build(BuildContext context) {
    final a = widget.acct;
    final table = _asTable ?? true;
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    final meds = ref.watch(_patientMedsProvider((a.patientId, a.userType, clinicId))).valueOrNull ?? const {};
    final rows = <List<String>>[['', 'Opening balance', '', '', _fmt(a.open)]];
    final rowVisit = <Map<String, dynamic>?>[null]; // the visit behind each row, for the detail dialog
    num bal = a.open;
    for (final m in a.rows) {
      bal += _amt(m);
      final w = _when(m).isEmpty ? '' : ' · ${_when(m)}';
      if (_noFee(m)) {
        rows.add([_dmy(m['date']), 'Visit (no fee recorded)$w', '', '', _fmt(bal)]);
        rowVisit.add(m);
        continue;
      }
      rows.add([_dmy(m['date']), 'Visit fee$w', _fmt(_amt(m)), '', _fmt(bal)]);
      rowVisit.add(m);
      if (_isPaid(m)) {
        bal -= _amt(m);
        rows.add([_dmy(m['date']), 'Payment (${m['mode']})$w', '', _fmt(_amt(m)), _fmt(bal)]);
        rowVisit.add(m);
      }
    }
    const head = ['Date', 'Details', 'Bill', 'Paid', 'Balance'];
    final foot = ['', 'Closing balance', _fmt(a.billed), _fmt(a.paid), _fmt(a.close)];
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: Text(a.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        actions: [_viewBtn(table, (v) => setState(() => _asTable = v)), _downloadMenu('${a.name} account ${widget.label}', () => head, () => rows, () => foot)],
      ),
      body: _wide(Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(children: [
            _statBox('Opening', _fmt(a.open), _text),
            const SizedBox(width: 8),
            _statBox('Billed', _fmt(a.billed), _text),
            const SizedBox(width: 8),
            _statBox('Paid', _fmt(a.paid), _green),
            const SizedBox(width: 8),
            _statBox('Closing', _fmt(a.close), a.close > 0 ? _red : _text),
          ]),
        ),
        _VisitHistory(a),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 12, 6),
          child: Row(children: [
            const Expanded(child: Text('Statement',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _text))),
          ]),
        ),
        Expanded(
          child: table
              ? _Grid(head: head, rows: rows, footer: foot, leftCols: const {0, 1},
                  onTap: (i) => rowVisit[i] == null ? null : _visitDialog(rowVisit[i]!, meds['${rowVisit[i]!['appointment_id']}'] ?? const []))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final r = rows[i];
                    final out = r[3].isNotEmpty; // payment row
                    final amount = out ? r[3] : r[2];
                    return Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        dense: true,
                        onTap: rowVisit[i] == null ? null : () => _visitDialog(rowVisit[i]!, meds['${rowVisit[i]!['appointment_id']}'] ?? const []),
                        title: Text(r[1], style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(r[0].isEmpty ? 'Before ${widget.label}' : r[0]),
                        trailing: Column(mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end, children: [
                          if (amount.isNotEmpty)
                            Text(out ? '- $amount' : '+ $amount',
                                style: TextStyle(fontWeight: FontWeight.w700, color: out ? _green : _red)),
                          Text('Bal ${r[4]}', style: const TextStyle(fontSize: 11, color: _sub)),
                        ]),
                      ),
                    );
                  },
                ),
        ),
      ])),
    );
  }
}
