// Collection, expense, refund, profit & loss and vendor ledgers. Part of the stock
// ledger library so they share its period presets, grid and PDF/Excel export.
part of 'stock_ledger_screen.dart';

class _ReportKey {
  final String report, clinicId;
  final DateTimeRange range;
  const _ReportKey(this.report, this.clinicId, this.range);
  @override
  bool operator ==(Object o) => o is _ReportKey && o.report == report && o.clinicId == clinicId && o.range == range;
  @override
  int get hashCode => Object.hash(report, clinicId, range);
}

final _reportProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, _ReportKey>((ref, k) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/ledgerReports/${k.report}',
      queryParameters: {'clinic_id': k.clinicId, 'from': _iso(k.range.start), 'to': _iso(k.range.end)});
  return ((res.data as Map)['rows'] as List? ?? const []).cast<Map<String, dynamic>>();
});

// report: collection | expenses | refunds | profit
class LedgerReportScreen extends ConsumerStatefulWidget {
  final String report, title;
  const LedgerReportScreen({super.key, required this.report, required this.title});
  @override
  ConsumerState<LedgerReportScreen> createState() => _LedgerReportState();
}

class _LedgerReportState extends ConsumerState<LedgerReportScreen> {
  _Preset _preset = _Preset.thisMonth;
  DateTimeRange _range = _rangeFor(_Preset.thisMonth)!;
  bool? _asTable;
  bool _searching = false;
  String _q = '', _f = 'all', _cat = 'all', _st = 'all'; // search text; payment mode; expense category; bill status
  List<List<String>> _expRows = const [];
  List<String> _expFoot = const [];
  late final List<String> _head = widget.report == 'profit'
      ? ['Particulars', 'Amount']
      : ['Date', widget.report == 'expenses' ? 'Category' : 'Patient', 'Mode', 'Amount'];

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
    final key = _ReportKey(widget.report, clinicId, _range);
    final table = _asTable ?? true;
    // the categories of the entries on screen, for the filter dialog (built before the list is)
    final cats = widget.report == 'expenses'
        ? ({for (final m in ref.watch(_reportProvider(key)).valueOrNull ?? const <Map<String, dynamic>>[]) '${m['title']}'}.toList()..sort())
        : <String>[];
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: _searchTitle(ref, _searching, widget.title,
            widget.report == 'expenses' ? 'Search category, note' : 'Search patient', (v) => setState(() => _q = v)),
        actions: [
          if (widget.report != 'profit')
            _searchBtn(_searching, () => setState(() { _searching = !_searching; if (!_searching) _q = ''; })),
          if (widget.report != 'profit') _viewBtn(table, (v) => setState(() => _asTable = v)),
          _downloadMenu('${widget.title} $_label', () => _head, () => _expRows, () => _expFoot),
        ],
      ),
      floatingActionButton: widget.report == 'expenses'
          ? FloatingActionButton.extended(
              backgroundColor: _primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Add expense', style: TextStyle(fontWeight: FontWeight.w700)),
              onPressed: () async {
                await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ExpensesScreen(addNew: true)));
                ref.invalidate(_reportProvider); // the new expense shows in this ledger
              },
            )
          : null,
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
            Expanded(child: InkWell(onTap: _custom,
                child: Text(_label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B))))),
            if (widget.report != 'profit')
              _toggleIcons(table, (v) => setState(() => _asTable = v), showView: false, groups: [
                if (widget.report == 'expenses') ...[
                  _FGroup('Category', [('all', 'All'), for (final c in cats) (c, c)], () => cats.contains(_cat) ? _cat : 'all', (v) => setState(() => _cat = v)),
                  _FGroup('Status', const [('all', 'All'), ('paid', 'Paid'), ('partial', 'Partial'), ('pending', 'Pending')], () => _st, (v) => setState(() => _st = v)),
                ],
                _FGroup('Paid via', const [('all', 'All'), ('cash', 'Cash'), ('upi', 'UPI'), ('card', 'Card'), ('other', 'Other')],
                    () => _f, (v) => setState(() => _f = v)),
              ]),
          ]),
        ),
        Expanded(
          child: ref.watch(_reportProvider(key)).when(
                loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
                error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
                    child: Text('Could not load: ${errorMessage(e)}', textAlign: TextAlign.center))),
                data: (rows) => widget.report == 'profit' ? _profit(rows) : _list(rows, table),
              ),
        ),
      ])),
    );
  }

  Widget _list(List<Map<String, dynamic>> data, bool table) {
    num total = 0;
    final rows = <List<String>>[];
    final shown = <Map<String, dynamic>>[]; // the entry behind each row, for the detail dialog
    final q = _q.trim().toLowerCase();
    final cat = data.any((m) => '${m['title']}' == _cat) ? _cat : 'all';
    for (final m in data) {
      final a = _amt(m);
      final text = ['${m['title']}', '${m['detail']}', '${m['mode']}', '${m['date']}'].join(' ').toLowerCase();
      if ((_f != 'all' && '${m['mode'] ?? ''}'.toLowerCase() != _f) || (q.isNotEmpty && !text.contains(q))) continue;
      if (widget.report == 'expenses' && ((cat != 'all' && '${m['title']}' != cat) || (_st != 'all' && '${m['status']}' != _st))) continue;
      total += a;
      shown.add(m);
      final title = ['${m['title'] ?? ''}', if ('${m['detail'] ?? ''}'.isNotEmpty && '${m['detail']}' != 'null') '${m['detail']}']
          .where((s) => s.isNotEmpty).join(' · ');
      rows.add([_dmy(m['date']), title, '${m['mode'] ?? ''}'.toUpperCase(), _fmt(a)]);
    }
    _expRows = rows;
    _expFoot = ['', 'Total (${rows.length})', '', _fmt(total)];
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Row(children: [_statBox('Total', _fmt(total), widget.report == 'expenses' ? _red : _text),
            const SizedBox(width: 8), _statBox('Entries', '${rows.length}', _text, money: false)])),
      Expanded(
        child: rows.isEmpty
            ? Center(child: Text(data.isEmpty ? 'Nothing for these dates' : 'Nothing matches', style: const TextStyle(color: _sub)))
            : table
                ? _Grid(head: _head, rows: rows, footer: _expFoot, leftCols: const {0, 1, 2},
                    onTap: widget.report == 'expenses' ? (i) => _expenseDialog(shown[i]) : null)
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (_, i) => _lineCard(rows[i][1], [rows[i][0], rows[i][2]].where((x) => x.isNotEmpty).join(' · '),
                        rows[i][3], widget.report == 'expenses' ? _red : _green,
                        onTap: widget.report == 'expenses' ? () => _expenseDialog(shown[i]) : null),
                  ),
      ),
    ]);
  }

  String _rs(Object? v) => '₹${_group(_fmt(num.tryParse('$v') ?? 0))}';

  // One expense in full, in a small dialog in the middle.
  void _expenseDialog(Map<String, dynamic> m) {
    final total = num.tryParse('${m['amount']}') ?? 0, paid = num.tryParse('${m['amount_paid']}') ?? 0;
    Widget line(String k, String v) => v.isEmpty || v == 'null'
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 96, child: Text(k, style: const TextStyle(fontSize: 12.5, color: _sub))),
              Expanded(child: Text(v, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: _text))),
            ]),
          );
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('EXPENSE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _sub, letterSpacing: .6)),
              const SizedBox(height: 4),
              Text(_rs(total), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: _red)),
              const SizedBox(height: 4),
              Text('${m['bill_title'] ?? m['title']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _text)),
              const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider(height: 1, color: kTblLine)),
              line('Date', _dmy(m['date'])),
              line('Category', '${m['title']}'),
              line('Vendor', '${m['vendor_name'] ?? ''}'),
              line('Vendor phone', '${m['vendor_phone'] ?? ''}'),
              line('Note', '${m['note'] ?? ''}'),
              line('Paid via', '${m['mode'] ?? ''}'.toUpperCase()),
              line('Bill total', _rs(total)),
              line('Paid so far', _rs(paid)),
              line('Due', total - paid > 0.004 ? _rs(total - paid) : ''),
              line('Status', '${m['status'] ?? ''}'.toUpperCase()),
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

  Widget _profit(List<Map<String, dynamic>> data) {
    num sum(String k) => data.where((m) => m['kind'] == k).fold<num>(0, (s, m) => s + _amt(m));
    final inc = sum('income'), exp = sum('expense'), net = inc - exp - sum('interest') - sum('tax');
    final rows = <List<String>>[
      ['Income (fees collected)', ''],
      for (final m in data.where((m) => m['kind'] == 'income')) ['   ${'${m['label']}'.toUpperCase()}', _fmt(_amt(m))],
      ['Total income', _fmt(inc)],
      ['Expenses', ''],
      for (final m in data.where((m) => m['kind'] == 'expense')) ['   ${m['label']}', _fmt(_amt(m))],
      ['Total expenses', _fmt(exp)],
      // categories tagged in Expenses > Categories
      if (data.any((m) => m['kind'] == 'interest')) ...[
        ['Interest (loan EMI)', ''],
        for (final m in data.where((m) => m['kind'] == 'interest')) ['   ${m['label']}', _fmt(_amt(m))],
      ],
      if (data.any((m) => m['kind'] == 'tax')) ...[
        ['Income tax', ''],
        for (final m in data.where((m) => m['kind'] == 'tax')) ['   ${m['label']}', _fmt(_amt(m))],
      ],
    ];
    _expRows = rows;
    _expFoot = [net < 0 ? 'Net loss' : 'Net profit', _fmt(net)];
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Row(children: [_statBox('Income', _fmt(inc), _green), const SizedBox(width: 8),
            _statBox('Expenses', _fmt(exp), _red), const SizedBox(width: 8),
            _statBox(net < 0 ? 'Loss' : 'Profit', _fmt(net), net < 0 ? _red : _green)])),
      Expanded(child: data.isEmpty
          ? const Center(child: Text('Nothing for these dates', style: TextStyle(color: _sub)))
          : _Grid(head: _head, rows: rows, footer: _expFoot, leftCols: const {0})),
    ]);
  }
}

// ── Monthly income vs expense (a report: one line per month, last 12) ───
// shortcut: runs the P&L query once per month (12 calls) so the numbers always match Profit & loss; add one grouped query if it gets slow.
final _monthlyProvider = FutureProvider.autoDispose.family<List<({DateTime month, num income, num cost})>, String>((ref, clinicId) async {
  final dio = await ref.read(dioProvider.future);
  final now = DateTime.now();
  return Future.wait([
    for (var i = 11; i >= 0; i--)
      () async {
        final from = DateTime(now.year, now.month - i, 1);
        final to = i == 0 ? now : DateTime(now.year, now.month - i + 1, 0);
        final res = await dio.get('doctor/ledgerReports/profit',
            queryParameters: {'clinic_id': clinicId, 'from': _iso(from), 'to': _iso(to)});
        final rows = ((res.data as Map)['rows'] as List? ?? const []).cast<Map<String, dynamic>>();
        num sum(bool Function(Object?) k) => rows.where((m) => k(m['kind'])).fold<num>(0, (s, m) => s + _amt(m));
        return (month: from, income: sum((k) => k == 'income'), cost: sum((k) => k != 'income'));
      }(),
  ]);
});

class MonthlySummaryScreen extends ConsumerWidget {
  const MonthlySummaryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    const head = ['Month', 'Income', 'Expenses', 'Profit / Loss'];
    var rows = <List<String>>[];
    var foot = <String>[];
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: const Text('Monthly income vs expense', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _text)),
        actions: [
          _downloadMenu('Monthly income vs expense', () => head, () => rows, () => foot),
        ],
      ),
      body: _wide(ref.watch(_monthlyProvider(clinicId)).when(
        loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
        error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
            child: Text('Could not load: ${errorMessage(e)}', textAlign: TextAlign.center))),
        data: (months) {
          final inc = months.fold<num>(0, (s, m) => s + m.income), cost = months.fold<num>(0, (s, m) => s + m.cost);
          rows = [for (final m in months.reversed) [DateFormat('MMM yyyy').format(m.month), _fmt(m.income), _fmt(m.cost), _fmt(m.income - m.cost)]];
          foot = ['Last 12 months', _fmt(inc), _fmt(cost), _fmt(inc - cost)];
          return Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(children: [_statBox('Income', _fmt(inc), _green), const SizedBox(width: 8),
                  _statBox('Expenses', _fmt(cost), _red), const SizedBox(width: 8),
                  _statBox(inc < cost ? 'Loss' : 'Profit', _fmt(inc - cost), inc < cost ? _red : _green)])),
            Expanded(child: _Grid(head: head, rows: rows, footer: foot, leftCols: const {0})),
          ]);
        },
      )),
    );
  }
}

// ── Outstanding payments (a report: who owes most, how long) ────────────
// Same data as Patient account, but only patients with a due, biggest first, with the oldest unpaid visit.
class OutstandingScreen extends ConsumerWidget {
  const OutstandingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    const head = ['Patient', 'Unpaid visits', 'Oldest unpaid', 'Due'];
    var rows = <List<String>>[];
    var foot = <String>[];
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: const Text('Outstanding payments', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _text)),
        actions: [
          _downloadMenu('Outstanding payments ${_day.format(DateTime.now())}', () => head, () => rows, () => foot),
        ],
      ),
      body: _wide(ref.watch(_accountProvider((clinicId, null))).when(
        loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
        error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
            child: Text('Could not load: ${errorMessage(e)}', textAlign: TextAlign.center))),
        data: (pays) {
          final due = [for (final a in _accts(pays, null)) if (a.close > 0) a]..sort((a, b) => b.close.compareTo(a.close));
          // visits are oldest first; a visit with no fee (amount 0) is not a due
          String oldest(_Acct a) => '${a.visits.firstWhere((m) => !_isPaid(m) && _amt(m) > 0, orElse: () => a.visits.first)['date']}';
          int count(_Acct a) => a.visits.where((m) => !_isPaid(m) && _amt(m) > 0).length;
          final total = due.fold<num>(0, (s, a) => s + a.close);
          rows = [for (final a in due) [a.name, '${count(a)}', _dmy(oldest(a)), _fmt(a.close)]];
          foot = ['Total (${due.length} patients)', '${due.fold<int>(0, (s, a) => s + count(a))}', '', _fmt(total)];
          if (due.isEmpty) return const Center(child: Text('No outstanding payments', style: TextStyle(color: _sub)));
          return Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(children: [_statBox('Total due', _fmt(total), _red), const SizedBox(width: 8),
                  _statBox('Patients', '${due.length}', _text, money: false)])),
            Expanded(child: _Grid(head: head, rows: rows, footer: foot, leftCols: const {0})),
          ]);
        },
      )),
    );
  }
}

// ── Appointments summary (a report: counts per month, last 6) ───────────
// shortcut: one call for 6 months, capped at 5000 appointments by the backend; split per month if a clinic gets busier.
class AppointmentsSummaryScreen extends ConsumerWidget {
  const AppointmentsSummaryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    final now = DateTime.now();
    final range = DateTimeRange(start: DateTime(now.year, now.month - 5, 1), end: now);
    final key = (clinicId, range);
    const head = ['Month', 'Total', 'Completed', 'Cancelled', 'Skipped', 'Open'];
    var rows = <List<String>>[];
    var foot = <String>[];
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: const Text('Appointments summary', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _text)),
        actions: [
          _downloadMenu('Appointments summary', () => head, () => rows, () => foot),
        ],
      ),
      body: _wide(ref.watch(_apptProvider(key)).when(
        loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
        error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
            child: Text('Could not load: ${errorMessage(e)}', textAlign: TextAlign.center))),
        data: (appts) {
          // Booked (still open) / Completed / Cancelled / Skipped, per month
          final by = <String, Map<String, int>>{};
          for (final m in appts) {
            final c = by.putIfAbsent('${m['date']}'.substring(0, 7), () => {for (final s in _apptStatuses) s: 0});
            c[_apptStatus(m)] = c[_apptStatus(m)]! + 1;
          }
          final months = by.keys.toList()..sort((a, b) => b.compareTo(a));
          int tot(String s) => by.values.fold(0, (x, c) => x + c[s]!);
          String line(Map<String, int> c) => '${c.values.fold(0, (x, v) => x + v)}';
          rows = [for (final k in months) [DateFormat('MMM yyyy').format(DateTime.parse('$k-01')), line(by[k]!),
              '${by[k]!['Completed']}', '${by[k]!['Cancelled']}', '${by[k]!['Skipped']}', '${by[k]!['Booked']}']];
          foot = ['Last 6 months', '${appts.length}', '${tot('Completed')}', '${tot('Cancelled')}', '${tot('Skipped')}', '${tot('Booked')}'];
          if (appts.isEmpty) return const Center(child: Text('No appointments in the last 6 months', style: TextStyle(color: _sub)));
          return Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(children: [_statBox('Total', '${appts.length}', _text, money: false), const SizedBox(width: 8),
                  _statBox('Done', '${tot('Completed')}', _green, money: false), const SizedBox(width: 8),
                  _statBox('Cancelled', '${tot('Cancelled')}', _red, money: false)])),
            Expanded(child: _Grid(head: head, rows: rows, footer: foot, leftCols: const {0})),
          ]);
        },
      )),
    );
  }
}

// ── Vendor & supplier ──────────────────────────────────────────────────
final _vendorProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, clinicId) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/vendors', queryParameters: {'clinic_id': clinicId});
  return ((res.data as Map)['entries'] as List? ?? const []).cast<Map<String, dynamic>>();
});

class VendorLedgerScreen extends ConsumerStatefulWidget {
  const VendorLedgerScreen({super.key});
  @override
  ConsumerState<VendorLedgerScreen> createState() => _VendorLedgerState();
}

class _VendorLedgerState extends ConsumerState<VendorLedgerScreen> {
  String? _open; // vendor whose statement is shown
  bool? _asTable;
  bool _searching = false;
  String _f = 'all'; // summary: all | due | settled; statement: all | bill | payment
  final _search = TextEditingController();
  _Preset _preset = _Preset.thisMonth;
  DateTimeRange? _range = _rangeFor(_Preset.thisMonth); // null = all time
  List<String> _expHead = const [];
  List<List<String>> _expRows = const [];
  List<String> _expFoot = const [];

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

  // Before the period: opening; inside: this period; after it: ignored (the closing is as at its end).
  int _when(Map<String, dynamic> m) {
    final r = _range;
    if (r == null) return 0;
    final d = '${m['date']}';
    return d.compareTo(_iso(r.start)!) < 0 ? -1 : (d.compareTo(_iso(r.end)!) > 0 ? 1 : 0);
  }

  @override
  void dispose() { _search.dispose(); super.dispose(); }

  void _go(String? vendor) => setState(() { _open = vendor; _f = 'all'; _searching = false; _search.clear(); });

  Future<void> _add(String clinicId, List<String> vendors) async {
    final vendor = TextEditingController(text: _open ?? '');
    final amount = TextEditingController();
    final ref_ = TextEditingController();
    var kind = 'bill';
    var mode = 'cash'; // how a payment was made (shows in the cashbook)
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (c, set) => _hotelDialog(c,
          title: _title(_badge(Icons.local_shipping_outlined, _amberSoft, _ink), 'Add vendor entry'),
          confirm: 'Save', solid: _primary,
          body: Column(mainAxisSize: MainAxisSize.min, children: [
            _lab('Vendor name', Autocomplete<String>(
              initialValue: vendor.value,
              optionsBuilder: (v) => vendors.where((x) => x.toLowerCase().contains(v.text.toLowerCase())),
              onSelected: (v) => vendor.text = v,
              fieldViewBuilder: (_, ctl, focus, __) => TextField(textCapitalization: TextCapitalization.words,
                  controller: ctl, focusNode: focus, onChanged: (v) => vendor.text = v, decoration: _dec()),
            )),
            const SizedBox(height: 14),
            _lab('Amount', TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: _dec())),
            const SizedBox(height: 14),
            _lab('Bill / reference no. (optional)', TextField(textCapitalization: TextCapitalization.sentences,
                controller: ref_, decoration: _dec())),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(spacing: 8, children: [
                for (final (k, l) in const [('bill', 'Bill (we owe)'), ('payment', 'Payment (we paid)')])
                  ChoiceChip(label: Text(l), selected: kind == k, onSelected: (_) => set(() => kind = k)),
              ]),
            ),
            if (kind == 'payment') ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 8, children: [
                  for (final (k, l) in const [('cash', 'Cash'), ('upi', 'UPI'), ('card', 'Card'), ('bank', 'Bank')])
                    ChoiceChip(label: Text(l), selected: mode == k, onSelected: (_) => set(() => mode = k)),
                ]),
              ),
            ],
          ]),
        ),
      ),
    );
    final v = vendor.text.trim(), a = num.tryParse(amount.text.trim()), r = ref_.text.trim();
    vendor.dispose(); amount.dispose(); ref_.dispose();
    if (ok != true || !mounted) return;
    if (v.isEmpty || a == null || a <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Vendor name and amount are required')));
      return;
    }
    try {
      final dio = await ref.read(dioProvider.future);
      await dio.post('doctor/vendors', data: {
        'clinic_id': clinicId, 'vendor': v, 'kind': kind, 'amount': a,
        'entry_date': _iso(DateTime.now()), if (r.isNotEmpty) 'ref_no': r,
        if (kind == 'payment') 'payment_mode': mode,
      });
      ref.invalidate(_vendorProvider(clinicId));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: ${errorMessage(e)}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    final async = ref.watch(_vendorProvider(clinicId));
    final names = async.valueOrNull?.map((m) => '${m['vendor']}').toSet().toList() ?? <String>[];
    return PopScope(
      canPop: _open == null,
      onPopInvokedWithResult: (didPop, _) { if (!didPop) _go(null); },
      child: Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
          title: _searchTitle(ref, _searching, _open ?? 'Vendor & supplier',
              _open == null ? 'Search vendor' : 'Search bill no.', (_) => setState(() {}), controller: _search),
          leading: _open == null ? null : BackButton(onPressed: () => _go(null)),
          actions: [
            _searchBtn(_searching, () => setState(() { _searching = !_searching; if (!_searching) _search.clear(); })),
            _viewBtn(_asTable ?? true, (v) => setState(() => _asTable = v)),
            _downloadMenu('${_open ?? 'Vendor ledger'} $_label', () => _expHead, () => _expRows, () => _expFoot),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
            backgroundColor: _primary, foregroundColor: Colors.white,
            onPressed: () => _add(clinicId, names), icon: const Icon(Icons.add), label: const Text('Add entry')),
        body: _wide(async.when(
          loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
          error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
              child: Text('Could not load: ${errorMessage(e)}', textAlign: TextAlign.center))),
          data: (all) => all.isEmpty
              ? const Center(child: Text('No vendor entries yet. Tap Add entry.', style: TextStyle(color: _sub)))
              : Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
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
                      Expanded(child: InkWell(onTap: _custom,
                          child: Text(_label, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B))))),
                      _toggleIcons(_asTable ?? true, (v) => setState(() => _asTable = v), showView: false, groups: [
                        _FGroup('Show', _open == null
                            ? const [('all', 'All'), ('due', 'We owe'), ('settled', 'Settled')]
                            : const [('all', 'All'), ('bill', 'Bills'), ('payment', 'Payments')],
                            () => _f, (v) => setState(() => _f = v)),
                      ]),
                    ]),
                  ),
                  Expanded(child: _open == null ? _summary(all) : _statement(all.where((m) => m['vendor'] == _open).toList())),
                ]),
        )),
      ),
    );
  }

  Widget _summary(List<Map<String, dynamic>> all) {
    // Opening = owed before the period; closing = opening + billed - paid, as at its end.
    final open = <String, num>{}, bill = <String, num>{}, paid = <String, num>{};
    for (final m in all) {
      final w = _when(m);
      if (w > 0) continue;
      final v = '${m['vendor']}', isBill = m['kind'] == 'bill';
      if (w < 0) {
        open.update(v, (x) => x + (isBill ? _amt(m) : -_amt(m)), ifAbsent: () => isBill ? _amt(m) : -_amt(m));
      } else {
        (isBill ? bill : paid).update(v, (x) => x + _amt(m), ifAbsent: () => _amt(m));
      }
    }
    final q = _search.text.trim().toLowerCase();
    num dueOf(String v) => (open[v] ?? 0) + (bill[v] ?? 0) - (paid[v] ?? 0);
    final vendors = ({...open.keys, ...bill.keys, ...paid.keys}.toList()..sort()).where((v) =>
        v.toLowerCase().contains(q) &&
        (open[v] != 0 || bill.containsKey(v) || paid.containsKey(v)) &&
        (_f == 'all' || (_f == 'due' ? dueOf(v) > 0 : dueOf(v) <= 0))).toList();
    num tot(Map<String, num> m) => vendors.fold<num>(0, (s, v) => s + (m[v] ?? 0));
    final due = vendors.fold<num>(0, (s, v) => s + dueOf(v));
    final table = _asTable ?? true;
    final cells = [for (final v in vendors) [v, _fmt(open[v] ?? 0), _fmt(bill[v] ?? 0), _fmt(paid[v] ?? 0), _fmt(dueOf(v))]];
    _expHead = const ['Vendor', 'Opening', 'Billed', 'Paid', 'Closing'];
    _expRows = cells;
    _expFoot = ['Total', _fmt(tot(open)), _fmt(tot(bill)), _fmt(tot(paid)), _fmt(due)];
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Row(children: [
            _statBox('Opening', _fmt(tot(open)), _text), const SizedBox(width: 8),
            _statBox('Billed', _fmt(tot(bill)), _text), const SizedBox(width: 8),
            _statBox('Paid', _fmt(tot(paid)), _green), const SizedBox(width: 8),
            _statBox('Closing due', _fmt(due), due > 0 ? _red : _text)])),
      Expanded(
        child: vendors.isEmpty
            ? const Center(child: Text('Nothing for these dates', style: TextStyle(color: _sub)))
            : table
                ? _Grid(head: _expHead, rows: cells, footer: _expFoot,
                    leftCols: const {0}, onTap: (i) => _go(vendors[i]))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 80),
                    itemCount: vendors.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final v = vendors[i], d = dueOf(v);
                      return Card(
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          title: Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text('Opening ${_fmt(open[v] ?? 0)} · Billed ${_fmt(bill[v] ?? 0)} · Paid ${_fmt(paid[v] ?? 0)}'),
                          trailing: Text(_fmt(d), style: TextStyle(fontWeight: FontWeight.w700, color: d > 0 ? _red : _green)),
                          onTap: () => _go(v),
                        ),
                      );
                    },
                  ),
      ),
    ]);
  }

  Widget _statement(List<Map<String, dynamic>> rows) {
    num bal = 0;
    final q = _search.text.trim().toLowerCase();
    final cells = <List<String>>[];
    final shown = <Map<String, dynamic>>[]; // the entry behind each row, for the detail dialog
    for (final m in rows) {
      final w = _when(m);
      if (w > 0) continue;
      final isBill = m['kind'] == 'bill', a = _amt(m);
      bal += isBill ? a : -a; // the due always runs over every entry
      if (w < 0) continue; // before the period: it only builds the opening
      final ref = '${m['ref_no'] ?? ''}';
      final detail = isBill ? 'Bill${ref.isEmpty || ref == 'null' ? '' : ' $ref'}' : 'Payment';
      if ((_f != 'all' && _f != '${m['kind']}') || (q.isNotEmpty && !detail.toLowerCase().contains(q))) continue;
      cells.add([_dmy(m['date']), detail, isBill ? _fmt(a) : '', isBill ? '' : _fmt(a), _fmt(bal), _itemsText(m)]);
      shown.add(m);
    }
    // bal now = closing; the opening is the balance before the first row of the period
    num opening = 0;
    for (final m in rows) {
      if (_when(m) < 0) opening += m['kind'] == 'bill' ? _amt(m) : -_amt(m);
    }
    final all = [['', 'Opening due', '', '', _fmt(opening), ''], ...cells];
    _expHead = const ['Date', 'Details', 'Billed', 'Paid', 'Due', 'Medicines'];
    _expRows = all;
    _expFoot = ['', 'Closing due', '', '', _fmt(bal), ''];
    if (cells.isEmpty && opening == 0) {
      return const Center(child: Text('Nothing for these dates', style: TextStyle(color: _sub)));
    }
    if (!(_asTable ?? true)) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 80),
        itemCount: all.length,
        separatorBuilder: (_, __) => const SizedBox(height: 6),
        itemBuilder: (_, i) {
          final r = all[i], isBill = r[2].isNotEmpty;
          if (r[0].isEmpty) return _lineCard('Opening due', 'Before $_label', r[4], _text);
          return _lineCard(r[1], '${r[0]} · Due ${r[4]}${r[5].isEmpty ? '' : '\n${r[5]}'}', isBill ? '+ ${r[2]}' : '- ${r[3]}', isBill ? _red : _green,
              onTap: () => _vendorEntryDialog(shown[i - 1]));
        },
      );
    }
    return _Grid(head: _expHead, rows: all, footer: _expFoot, leftCols: const {0, 1, 5},
        onTap: (i) => i == 0 ? null : _vendorEntryDialog(shown[i - 1]));
  }

  List<Map<String, dynamic>> _items(Map<String, dynamic> m) {
    final s = m['items'];
    if (s is! String || s.isEmpty) return const [];
    try {
      return (jsonDecode(s) as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return const [];
    }
  }

  // Paracetamol x400, Cetirizine x130 : what came with this entry, in one line
  String _itemsText(Map<String, dynamic> m) =>
      _items(m).map((x) => '${x['name']} x${_fmt(num.tryParse('${x['qty']}') ?? 0)}').join(', ');

  // One bill or payment in full: the medicines with quantity, batch, expiry and rate.
  void _vendorEntryDialog(Map<String, dynamic> m) {
    final isBill = m['kind'] == 'bill';
    final items = _items(m);
    String rs(Object? v) => '₹${_group(_fmt(num.tryParse('$v') ?? 0))}';
    Widget line(String k, String v) => v.trim().isEmpty || v == 'null'
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 96, child: Text(k, style: const TextStyle(fontSize: 12.5, color: _sub))),
              Expanded(child: Text(v, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: _text))),
            ]),
          );
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(isBill ? 'BILL' : 'PAYMENT', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _sub, letterSpacing: .6)),
              const SizedBox(height: 4),
              Text(rs(m['amount']), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: isBill ? _red : _green)),
              const SizedBox(height: 4),
              Text('${m['vendor']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _text)),
              const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider(height: 1, color: kTblLine)),
              line('Date', _dmy(m['date'])),
              line('Invoice no', '${m['ref_no'] ?? ''}'),
              line('Paid via', isBill ? '' : '${m['payment_mode'] ?? ''}'.toUpperCase()),
              line('Note', '${m['note'] ?? ''}'),
              if (items.isNotEmpty) ...[
                const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Divider(height: 1, color: kTblLine)),
                const Text('MEDICINES', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _sub, letterSpacing: .6)),
                const SizedBox(height: 6),
                for (final x in items)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(10)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${x['name']}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _text)),
                      const SizedBox(height: 2),
                      Text([
                        'Qty ${_fmt(num.tryParse('${x['qty']}') ?? 0)}',
                        if ('${x['batch'] ?? ''}'.isNotEmpty && x['batch'] != null) 'Batch ${x['batch']}',
                        if (x['expiry'] != null) 'Exp ${DateFormat('d MMM y').format(DateTime.parse('${x['expiry']}'))}',
                        if (x['rate'] != null) '${rs(x['rate'])} each',
                      ].join(' · '), style: const TextStyle(fontSize: 12.5, color: _sub, height: 1.4)),
                    ]),
                  ),
              ],
              const SizedBox(height: 10),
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
}

// Staff ledger, laid out like the hotel app: All staff, Salary register, Advances & loans, Salary paid, Staff statement.
// Salary and advances are entered under Accounts → Staff salary & advance; the Pay / Advance / Recover buttons here open
// those same screens and dialogs, so nothing is booked twice.
class StaffLedgerScreen extends ConsumerStatefulWidget {
  const StaffLedgerScreen({super.key});
  @override
  ConsumerState<StaffLedgerScreen> createState() => _StaffLedgerState();
}

class _StaffLedgerState extends ConsumerState<StaffLedgerScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 5, vsync: this)..addListener(() { if (mounted) setState(() {}); });
  _Preset _preset = _Preset.all;
  late DateTimeRange _range = _allRange();
  final _search = TextEditingController();
  String _q = '', _fStaff = 'all', _fMonth = 'all', _st0 = 'all', _st1 = 'all', _st2 = 'all';
  String? _who; // recep_id shown in the Staff statement tab
  List<String> _head = const [];
  List<List<String>> _rows = const [];
  List<String> _foot = const [];
  // filter choices; filled in place when the data arrives, so the filter dialog always sees the latest
  final _staffOpts = <(String, String)>[('all', 'All staff')];
  final _monthOpts = <(String, String)>[('all', 'All months')];

  static DateTimeRange _allRange() {
    final n = DateTime.now();
    return DateTimeRange(start: DateTime(2020), end: DateTime(n.year, n.month, n.day));
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  String get _label => _preset == _Preset.all
      ? 'All time'
      : _range.start == _range.end ? _day.format(_range.start) : '${_day.format(_range.start)} – ${_day.format(_range.end)}';

  Future<void> _custom() async {
    final r = await pickDateRange(
        context: context, firstDate: DateTime(2020), lastDate: DateTime.now(), initialDateRange: _range);
    if (r != null) setState(() { _preset = _Preset.custom; _range = r; });
  }

  num _n(Map<String, dynamic> m, String k) => num.tryParse('${m[k]}') ?? 0;
  String _rs(num v) => '₹${_group(_fmt(v))}';
  String _month(Object? ym) {
    final p = '$ym'.split('-');
    const mn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return p.length < 2 ? '$ym' : '${mn[(int.tryParse(p[1]) ?? 1) - 1]} ${p[0]}';
  }
  bool _hit(Map<String, dynamic> m) => _q.isEmpty || '${m['title']}'.toLowerCase().contains(_q);
  bool _staffOk(Map<String, dynamic> m) => _fStaff == 'all' || '${m['recep_id']}' == _fStaff;
  num _r2(num v) => (v * 100).round() / 100;

  Future<void> _copyCsv() async {
    String c(String v) => '"${v.replaceAll('"', '""')}"';
    final lines = [_head, ..._rows, if (_foot.isNotEmpty) _foot];
    await Clipboard.setData(ClipboardData(text: lines.map((r) => r.map(c).join(',')).join('\n')));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
  }

  void _say(String t) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t))); }

  // Pay happens on the salary sheet of that month (the same Pay dialog as Accounts).
  Future<void> _openPayroll([String? month]) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PayrollScreen(initialMonth: month)));
    ref.invalidate(_reportProvider);
  }

  Future<void> _advanceFor(String cid, List<Map<String, dynamic>> data, int id) async {
    final staff = [for (final m in data) {'recep_id': m['recep_id'] as int, 'name': '${m['title']}'}];
    try {
      if (!await _giveAdvance(context, ref, cid, staff, id)) return;
      ref.invalidate(_reportProvider);
      _say('Advance recorded in Expenses');
    } catch (e) { _say(errorMessage(e)); }
  }

  Future<void> _recover(String cid, Map<String, dynamic> a) async {
    try {
      final done = await _settleAdvance(context, ref, cid, {'advance_id': a['advance_id'], 'date': a['date']}, '${a['title']}');
      if (done == null) return;
      ref.invalidate(_reportProvider);
      _say(done);
    } catch (e) { _say(errorMessage(e)); }
  }

  Widget _kpi(String label, String value, String sub, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: kTblLine)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _sub, letterSpacing: .3)),
            const SizedBox(height: 4),
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: c))),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: _sub)),
          ]),
        ),
      );

  // boxes, two to a line
  Widget _kpis(List<(String, String, String, Color)> k) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Column(children: [
          for (var i = 0; i < k.length; i += 2) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(children: [
              _kpi(k[i].$1, k[i].$2, k[i].$3, k[i].$4),
              const SizedBox(width: 8),
              if (i + 1 < k.length) _kpi(k[i + 1].$1, k[i + 1].$2, k[i + 1].$3, k[i + 1].$4) else const Expanded(child: SizedBox()),
            ]),
          ],
        ]),
      );

  Widget _table(List<String> head, List<List<String>> rows, List<String> foot, Set<int> left,
      {void Function(int)? onTap, Widget Function(int)? trailing, double trailingW = 96}) {
    _head = head; _rows = rows; _foot = foot;
    if (rows.isEmpty) return const Center(child: Text('Nothing in this period', style: TextStyle(color: _sub)));
    return _Grid(head: head, rows: rows, footer: foot, leftCols: left, onTap: onTap, trailing: trailing, trailingW: trailingW);
  }

  Widget _btn(String t, VoidCallback f, {bool main = false}) => SizedBox(
        height: 30,
        child: main
            ? FilledButton(onPressed: f, style: FilledButton.styleFrom(backgroundColor: _primary, padding: const EdgeInsets.symmetric(horizontal: 12)),
                child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)))
            : OutlinedButton(onPressed: f, style: OutlinedButton.styleFrom(foregroundColor: _text, side: const BorderSide(color: kTblLine), padding: const EdgeInsets.symmetric(horizontal: 12)),
                child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
      );

  Widget _async(String report, String cid, Widget Function(List<Map<String, dynamic>>) build, {DateTimeRange? range}) =>
      ref.watch(_reportProvider(_ReportKey(report, cid, range ?? _range))).when(
            loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
            error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
                child: Text('Could not load: ${errorMessage(e)}', textAlign: TextAlign.center))),
            data: build,
          );

  // the Status text of one person (same words as the hotel app)
  String _statusOf(num pay, num adv) => pay > 0.5 ? 'Salary to pay' : adv > 0.5 ? 'Advance to recover' : pay < -0.5 ? 'Paid extra' : 'Settled';

  // ---- All staff
  Widget _allStaff(String cid) => _async('staff', cid, (data) {
        // posted = net + the advance cut from it (what the hotel calls the salary sheet); to pay = posted - paid - cut
        num posted(Map<String, dynamic> m) => _n(m, 'salary') + _n(m, 'advance_recovered');
        num pay(Map<String, dynamic> m) => _r2(_n(m, 'salary') - _n(m, 'paid'));
        num adv(Map<String, dynamic> m) => _n(m, 'advance_owed');
        final reg = ref.watch(_reportProvider(_ReportKey('staff_register', cid, _range))).valueOrNull ?? const [];
        String? payMonth(int id) { // oldest month that still has salary to pay
          for (final r in reg) { if (r['recep_id'] == id && _n(r, 'net') - _n(r, 'paid') > 0.5) return '${r['month']}'; }
          return null;
        }
        final all = [...data]..sort((a, b) => pay(b).compareTo(pay(a)) != 0 ? pay(b).compareTo(pay(a)) : '${a['title']}'.compareTo('${b['title']}'));
        final list = [for (final m in all) if (_hit(m) && (_st0 == 'all' || _statusOf(pay(m), adv(m)) == _st0)) m];
        num sum(Iterable<Map<String, dynamic>> l, num Function(Map<String, dynamic>) f) => l.fold<num>(0, (s, m) => s + f(m));
        final nPay = data.where((m) => pay(m) > 0.5).length, nOwe = data.where((m) => adv(m) > 0.5).length;
        final foot = ['Grand total', _fmt(sum(list, posted)), _fmt(sum(list, (m) => _n(m, 'paid'))), _fmt(sum(list, pay)),
          _fmt(sum(list, (m) => _n(m, 'advance_given'))), _fmt(sum(list, (m) => _n(m, 'advance_recovered'))), _fmt(sum(list, adv)), '', ''];
        return Column(children: [
          _kpis([
            ('Salary to pay', _rs(sum(data, (m) => pay(m) > 0 ? pay(m) : 0)), '$nPay person${nPay == 1 ? '' : 's'} to be paid', const Color(0xFF9A6700)),
            ('Advance to recover', _rs(sum(data, adv)), '$nOwe person${nOwe == 1 ? '' : 's'} owe you', _text),
            ('Salary paid', _rs(sum(data, (m) => _n(m, 'paid'))), 'Total paid in period', _green),
            ('Salary posted', _rs(sum(data, posted)), '${data.length} staff member${data.length == 1 ? '' : 's'}', _text),
          ]),
          Expanded(
            child: _table(
              ['Staff', 'Salary posted', 'Paid', 'Salary to pay', 'Advance given', 'Advance recovered', 'Advance outstanding', 'Status', ''],
              [for (final m in list)
                ['${m['title']}', _fmt(posted(m)), _fmt(_n(m, 'paid')), _fmt(pay(m)), _fmt(_n(m, 'advance_given')),
                  _fmt(_n(m, 'advance_recovered')), _fmt(adv(m)), _statusOf(pay(m), adv(m)), '']],
              foot, const {0, 7, 8},
              onTap: (i) { setState(() => _who = '${list[i]['recep_id']}'); _tabs.animateTo(4); },
              trailingW: 150,
              trailing: (i) {
                final id = list[i]['recep_id'] as int;
                return Row(mainAxisSize: MainAxisSize.min, children: [
                  if (pay(list[i]) > 0.5) ...[_btn('Pay', () => _openPayroll(payMonth(id)), main: true), const SizedBox(width: 6)],
                  _btn('Advance', () => _advanceFor(cid, data, id)),
                ]);
              },
            ),
          ),
        ]);
      });

  // ---- Salary register
  Widget _register(String cid) => _async('staff_register', cid, (data) {
        num pend(Map<String, dynamic> m) => _r2(_n(m, 'net') - _n(m, 'paid'));
        String st(Map<String, dynamic> m) => pend(m) <= 0.5 ? 'Paid' : _n(m, 'paid') > 0 ? 'Part paid' : 'Unpaid';
        final l = [for (final m in data) if (_hit(m) && _staffOk(m) && (_fMonth == 'all' || m['month'] == _fMonth) && (_st1 == 'all' || st(m) == _st1)) m];
        num t(String k) => l.fold<num>(0, (s, m) => s + _n(m, k));
        final pendT = l.fold<num>(0, (s, m) => s + pend(m));
        final gross = t('base') + t('bonus');
        return Column(children: [
          _kpis([
            ('Gross salary', _rs(gross), '${l.length} salary sheet${l.length == 1 ? '' : 's'}', _text),
            ('Deductions + recovery', _rs(t('deductions') + t('advance_recovered')), 'Fines, leave cut, advance recovered', _text),
            ('Paid', _rs(t('paid')), 'Against these sheets', _green),
            ('Pending', _rs(pendT), pendT > 0.5 ? 'Still to pay' : 'All paid', pendT > 0.5 ? _red : _text),
          ]),
          Expanded(
            child: _table(
              ['Month', 'Staff', 'Gross salary', 'Deductions', 'Advance recovered', 'Net payable', 'Paid', 'Pending', 'Status', ''],
              [for (final m in l)
                [_month(m['month']), '${m['title']}', _fmt(_n(m, 'base') + _n(m, 'bonus')), _fmt(_n(m, 'deductions')), _fmt(_n(m, 'advance_recovered')),
                  _fmt(_n(m, 'net')), _fmt(_n(m, 'paid')), _fmt(pend(m)), st(m), '']],
              ['Total', '', _fmt(gross), _fmt(t('deductions')), _fmt(t('advance_recovered')), _fmt(t('net')), _fmt(t('paid')), _fmt(pendT), '', ''],
              const {0, 1, 8, 9},
              trailingW: 80,
              trailing: (i) => pend(l[i]) > 0.5 ? _btn('Pay', () => _openPayroll('${l[i]['month']}'), main: true) : const SizedBox.shrink(),
            ),
          ),
        ]);
      });

  // ---- Advances & loans
  Widget _advances(String cid) => _async('staff_advances', cid, (data) {
        num cleared(Map<String, dynamic> m) => _n(m, 'settled_amount') + _n(m, 'cut');
        num still(Map<String, dynamic> m) => _r2(_n(m, 'amount') - cleared(m));
        String st(Map<String, dynamic> m) => still(m) <= 0.5 ? 'Settled' : cleared(m) > 0.5 ? 'Part recovered' : 'Outstanding';
        final l = [for (final m in data) if (_hit(m) && _staffOk(m) && (_st2 == 'all' || st(m) == _st2)) m];
        num t(num Function(Map<String, dynamic>) f) => l.fold<num>(0, (s, m) => s + f(m));
        final owe = l.where((m) => still(m) > 0.5).map((m) => m['recep_id']).toSet().length;
        return Column(children: [
          _kpis([
            ('Advance given', _rs(t((m) => _n(m, 'amount'))), '${l.length} advance${l.length == 1 ? '' : 's'} in period', _text),
            ('Recovered / repaid', _rs(t(cleared)), 'Deducted from salary or paid back', _green),
            ('Still to recover', _rs(t(still)), t(still) > 0.5 ? '$owe person${owe == 1 ? '' : 's'} owe you' : 'Nothing outstanding', t(still) > 0.5 ? _red : _text),
          ]),
          Expanded(
            child: _table(
              ['Given on', 'Staff', 'Kind', 'Reason', 'Amount given', 'Recovered / repaid', 'Still to recover', 'Status', ''],
              [for (final m in l)
                [_dmy(m['date']), '${m['title']}', 'Cash advance', '${m['reason'] ?? ''}'.isEmpty ? '—' : '${m['reason']}', _fmt(_n(m, 'amount')),
                  _fmt(cleared(m)), _fmt(still(m)), st(m), '']],
              ['Total', '', '', '', _fmt(t((m) => _n(m, 'amount'))), _fmt(t(cleared)), _fmt(t(still)), '', ''],
              const {0, 1, 2, 3, 7, 8},
              trailingW: 100,
              trailing: (i) => still(l[i]) > 0.5 ? _btn('Recover', () => _recover(cid, l[i])) : const SizedBox.shrink(),
            ),
          ),
        ]);
      });

  // ---- Salary paid
  Widget _paid(String cid) => _async('staff_paid', cid, (data) {
        final l = [for (final m in data) if (_hit(m) && _staffOk(m) && (_fMonth == 'all' || m['month'] == _fMonth)) m];
        final total = l.fold<num>(0, (s, m) => s + _n(m, 'amount'));
        final cash = l.where((m) => '${m['mode']}'.toLowerCase() == 'cash').fold<num>(0, (s, m) => s + _n(m, 'amount'));
        return Column(children: [
          _kpis([
            ('Salary paid', _rs(total), '${l.length} payment${l.length == 1 ? '' : 's'} in period', _green),
            ('Paid in cash', _rs(cash), 'From cash', _text),
            ('Paid by bank / UPI', _rs(total - cash), 'UPI, card, other', _text),
            ('Staff paid', '${l.map((m) => m['recep_id']).toSet().length}', 'Different people', _text),
          ]),
          Expanded(
            child: _table(
              ['Paid on', 'Staff', 'For month', 'Paid from', 'Amount'],
              [for (final m in l) [_dmy(m['date']), '${m['title']}', _month(m['month']), '${m['mode'] ?? ''}'.toUpperCase(), _fmt(_n(m, 'amount'))]],
              ['Total', '', '', '', _fmt(total)], const {0, 1, 2, 3},
            ),
          ),
        ]);
      });

  // ---- Staff statement: one person, in date order, with the balance brought forward
  Widget _statement(String cid) {
    final all = DateTimeRange(start: DateTime(2020), end: _range.end); // earlier lines are needed for "brought forward"
    return _async('staff', cid, (people) => _async('staff_register', cid, (reg) =>
        _async('staff_paid', cid, (paid) => _async('staff_advances', cid, (adv) {
          if (people.isEmpty) return const Center(child: Text('No staff', style: TextStyle(color: _sub)));
          num payOf(Map<String, dynamic> m) => _n(m, 'salary') - _n(m, 'paid');
          final names = [...people]..sort((a, b) => payOf(b).compareTo(payOf(a)) != 0 ? payOf(b).compareTo(payOf(a)) : '${a['title']}'.compareTo('${b['title']}'));
          final id = names.any((p) => '${p['recep_id']}' == _who) ? _who! : '${names.first['recep_id']}';
          // date, month, text, posted, paid, given, recovered, effect on salary to pay, effect on advance balance
          final ls = <(String, String, String, num, num, num, num, num, num)>[];
          for (final m in reg) {
            if ('${m['recep_id']}' != id) continue;
            final cut = _n(m, 'advance_recovered'), gross = _n(m, 'net') + cut, d = '${m['month']}-01', mo = _month(m['month']);
            final basic = _n(m, 'base') > 0 ? 'Basic ${_rs(_n(m, 'base'))}${_n(m, 'bonus') > 0 ? ' + bonus ${_rs(_n(m, 'bonus'))}' : ''}${_n(m, 'deductions') > 0 ? ' − deductions ${_rs(_n(m, 'deductions'))}' : ''}' : '';
            ls.add((d, mo, 'Salary for $mo${basic.isEmpty ? '' : ' · $basic'}', gross, 0, 0, 0, gross, 0));
            if (cut > 0) ls.add((d, mo, 'Advance deducted from salary of $mo', 0, 0, 0, cut, -cut, -cut));
          }
          for (final m in paid) {
            if ('${m['recep_id']}' == id) ls.add(('${m['date']}', _month(m['month']), 'Salary paid for ${_month(m['month'])} · ${'${m['mode'] ?? ''}'.toUpperCase()}', 0, _n(m, 'amount'), 0, 0, -_n(m, 'amount'), 0));
          }
          for (final m in adv) {
            if ('${m['recep_id']}' != id) continue;
            final d = '${m['date']}', a = _n(m, 'amount');
            ls.add((d, _month(d.substring(0, 7)), 'Advance given${'${m['reason'] ?? ''}'.isEmpty ? '' : ' · ${m['reason']}'}', 0, 0, a, 0, 0, a));
            final s = _n(m, 'settled_amount');
            if (s > 0 && m['settled_date'] != null) {
              final sd = '${m['settled_date']}', off = '${m['settled_kind']}'.toUpperCase().contains('OFF');
              ls.add((sd, _month(sd.substring(0, 7)), off ? 'Advance written off' : 'Advance paid back by staff', 0, 0, 0, s, 0, -s));
            }
          }
          ls.sort((a, b) => a.$1.compareTo(b.$1));
          final from = '${_iso(_range.start)}';
          num pay = 0, ab = 0;
          for (final l in ls) { if (l.$1.compareTo(from) < 0) { pay += l.$8; ab += l.$9; } }
          final rows = <List<String>>[];
          if (pay != 0 || ab != 0) rows.add(['', '', 'Balance brought forward', '', '', '', '', _fmt(_r2(ab)), _fmt(_r2(pay))]);
          num tp = 0, tpd = 0, tg = 0, tr = 0;
          for (final l in ls) {
            if (l.$1.compareTo(from) < 0) continue;
            pay = _r2(pay + l.$8); ab = _r2(ab + l.$9); tp += l.$4; tpd += l.$5; tg += l.$6; tr += l.$7;
            rows.add([_dmy(l.$1), l.$2, l.$3, _fmt(l.$4), _fmt(l.$5), _fmt(l.$6), _fmt(l.$7), _fmt(ab), _fmt(pay)]);
          }
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: kTblLine)),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: id,
                    isExpanded: true,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _text),
                    items: [for (final p in names)
                      DropdownMenuItem(value: '${p['recep_id']}', child: Text('${p['title']}  ·  ${_statusOf(payOf(p), _n(p, 'advance_owed'))}'))],
                    onChanged: (v) => setState(() => _who = v),
                  ),
                ),
              ),
            ),
            _kpis([
              ('Salary to pay', _rs(pay), 'After all lines below', pay > 0.5 ? const Color(0xFF9A6700) : _text),
              ('Advance outstanding', _rs(ab), ab > 0.5 ? 'Owes you' : 'Nothing outstanding', ab > 0.5 ? _red : _text),
            ]),
            Expanded(
              child: _table(['Date', 'Month', 'Particulars', 'Salary posted', 'Paid', 'Advance given', 'Advance recovered', 'Advance balance', 'Salary to pay'], rows,
                  ['Total', '', '', _fmt(tp), _fmt(tpd), _fmt(tg), _fmt(tr), _fmt(ab), _fmt(pay)], const {0, 1, 2}),
            ),
          ]);
        }, range: all), range: all), range: all));
  }

  List<_FGroup> _groups() {
    final staff = _FGroup('Staff', _staffOpts, () => _fStaff, (v) => setState(() => _fStaff = v));
    final month = _FGroup('Month', _monthOpts, () => _fMonth, (v) => setState(() => _fMonth = v));
    switch (_tabs.index) {
      case 0:
        return [_FGroup('Status', const [('all', 'All'), ('Salary to pay', 'Salary to pay'), ('Advance to recover', 'Advance to recover'), ('Settled', 'Settled')], () => _st0, (v) => setState(() => _st0 = v))];
      case 1:
        return [staff, month, _FGroup('Status', const [('all', 'All'), ('Paid', 'Paid'), ('Part paid', 'Part paid'), ('Unpaid', 'Unpaid')], () => _st1, (v) => setState(() => _st1 = v))];
      case 2:
        return [staff, _FGroup('Status', const [('all', 'All'), ('Outstanding', 'Outstanding'), ('Part recovered', 'Part recovered'), ('Settled', 'Settled')], () => _st2, (v) => setState(() => _st2 = v))];
      case 3:
        return [staff, month];
      default:
        return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final cid = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    // fill the Staff / Month filter choices from the data (same list objects the filter dialog reads)
    final people = ref.watch(_reportProvider(_ReportKey('staff', cid, _range))).valueOrNull ?? const <Map<String, dynamic>>[];
    final reg = ref.watch(_reportProvider(_ReportKey('staff_register', cid, _range))).valueOrNull ?? const <Map<String, dynamic>>[];
    _staffOpts..clear()..add(('all', 'All staff'))..addAll([for (final p in people) ('${p['recep_id']}', '${p['title']}')]);
    _monthOpts..clear()..add(('all', 'All months'))..addAll([for (final m in {for (final r in reg) '${r['month']}'}) (m, _month(m))]);
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: const Text('Staff ledger', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _text)),
        actions: [
          _toggleIcons(true, (_) {}, showView: false, groups: _groups()),
          _downloadMenu('Staff ledger $_label', () => _head, () => _rows, () => _foot),
          const SizedBox(width: 6),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: _primary,
          unselectedLabelColor: _sub,
          indicatorColor: _primary,
          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          tabs: const [Tab(text: 'All staff'), Tab(text: 'Salary register'), Tab(text: 'Advances & loans'), Tab(text: 'Salary paid'), Tab(text: 'Staff statement')],
        ),
      ),
      body: _wide(Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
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
                  setState(() { _preset = p; _range = p == _Preset.all ? _allRange() : _rangeFor(p)!; _fMonth = 'all'; });
                },
              ),
            )),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 40,
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                  decoration: InputDecoration(
                    hintText: 'Search staff name…', isDense: true, filled: true, fillColor: Colors.white,
                    prefixIcon: const Icon(Icons.search, size: 18),
                    contentPadding: EdgeInsets.zero,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: kTblLine)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: kTblLine)),
                  ),
                ),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Row(children: [
            Expanded(child: Text('${_rows.length} lines', style: const TextStyle(fontSize: 12, color: _sub))),
            _btn('Copy CSV', _copyCsv),
            const SizedBox(width: 8),
            _btn('+ Pay salary', () => _openPayroll(), main: true),
            const SizedBox(width: 8),
            _btn('+ Advance', () {
              if (people.isEmpty) { _say('No staff yet'); return; }
              _advanceFor(cid, people, people.first['recep_id'] as int);
            }),
          ]),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [_allStaff(cid), _register(cid), _advances(cid), _paid(cid), _statement(cid)],
          ),
        ),
      ])),
    );
  }
}
