// Cashbook (part of the stock ledger library: shares its grid, period presets and
// PDF/Excel export). Money in = paid visit payments, money out = clinic expenses.
// Statement style: opening balance, every entry with the running balance, closing.
part of 'stock_ledger_screen.dart';

class _Cash {
  final num open;
  final List<Map<String, dynamic>> entries; // oldest first
  const _Cash(this.open, this.entries);
}

final _cashProvider = FutureProvider.autoDispose.family<_Cash, (String, DateTimeRange, bool)>((ref, k) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/cashbook',
      queryParameters: {'clinic_id': k.$1, 'from': _iso(k.$2.start), 'to': _iso(k.$2.end), 'book': k.$3 ? 'bank' : 'cash'});
  final d = res.data as Map;
  return _Cash(num.tryParse('${d['opening']}') ?? 0,
      (d['entries'] as List? ?? const []).cast<Map<String, dynamic>>());
});

class CashbookScreen extends ConsumerStatefulWidget {
  final String? clinicId; // null = the clinic the doctor is logged into
  final String? clinicName;
  final bool bank; // false = cash book (cash only), true = bank book (UPI, card, bank...)
  const CashbookScreen({super.key, this.clinicId, this.clinicName, this.bank = false});
  @override
  ConsumerState<CashbookScreen> createState() => _CashbookState();
}

class _CashbookState extends ConsumerState<CashbookScreen> {
  _Preset _preset = _Preset.thisMonth;
  DateTimeRange _range = _rangeFor(_Preset.thisMonth)!;
  bool _searching = false;
  String _q = '', _f = 'all', _cat = 'all'; // search text; all | in | out | a payment mode; all | a category
  List<String> _cats = const []; // categories found in the entries on screen, for the filter dialog
  List<List<String>> _expRows = const [];
  List<String> _expFoot = const [];
  static const _head = ['Date', 'Details', 'In', 'Out', 'Balance'];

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
    final loginClinic = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    final clinicId = widget.clinicId ?? loginClinic;
    final key = (clinicId, _range, widget.bank);
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: _searchTitle(ref, _searching, widget.bank ? 'Clinic bank book' : 'Clinic cashbook',
            'Search patient, category, note', (v) => setState(() => _q = v), clinic: widget.clinicName),
        actions: [
          _searchBtn(_searching, () => setState(() { _searching = !_searching; if (!_searching) _q = ''; })),
          _downloadMenu('${widget.bank ? 'Clinic bank book' : 'Clinic cashbook'} $_label', () => _head, () => _expRows, () => _expFoot),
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
                  // "All time" has no range; the cashbook always needs one.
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
            // filter icon: Money in / out and payment mode open in a bottom sheet
            Badge(
              isLabelVisible: _f != 'all',
              smallSize: 9,
              backgroundColor: _primary,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _openFilter,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _f != 'all' ? _primary.withValues(alpha: 0.15) : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _f != 'all' ? _primary : kTblLine),
                  ),
                  child: Icon(Icons.tune_rounded, size: 20, color: _f != 'all' ? _primary : _sub),
                ),
              ),
            ),
          ]),
        ),
        Expanded(
          child: ref.watch(_cashProvider(key)).when(
                loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
                error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
                    child: Text('Could not load: ${errorMessage(e)}', textAlign: TextAlign.center))),
                data: (c) => _body(c),
              ),
        ),
      ])),
    );
  }

  // What an entry is called in the Category filter: Visit fee, Vendor payment, or the expense category (Rent...).
  String _catOf(Map<String, dynamic> m) => switch (int.tryParse('${m['src']}')) {
        1 => 'Visit fee',
        3 => 'Vendor payment',
        4 => 'Advance repaid',
        _ => '${m['title'] ?? 'Other'}',
      };

  void _openFilter() => _filterDialog(context, groups: [
        _FGroup('Category', [('all', 'All'), for (final c in _cats) (c, c)], () => _cat, (v) => setState(() => _cat = v)),
        _FGroup('Show', const [('all', 'All'), ('in', 'Money in'), ('out', 'Money out')], () => _f, (v) => setState(() => _f = v)),
        if (widget.bank)
          _FGroup('Paid via', const [('upi', 'UPI'), ('card', 'Card'), ('other', 'Other')], () => _f, (v) => setState(() => _f = v)),
      ]);

  String _rs(Object? v) => '₹${_group(_fmt(num.tryParse('$v') ?? 0))}';

  static const _srcLabel = {1: 'Visit fee', 2: 'Expense', 3: 'Vendor payment', 4: 'Advance repaid'};

  // One entry in full, in a small dialog in the middle.
  void _entryDialog(Map<String, dynamic> m, num balance) {
    final a = _amt(m);
    final c = a > 0 ? _green : _red;
    final at = DateTime.tryParse('${m['at'] ?? ''}')?.toLocal();
    Widget line(String k, String v) => v.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 96, child: Text(k, style: const TextStyle(fontSize: 12.5, color: _sub))),
              Expanded(child: Text(v, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: _text))),
            ]),
          );
    final mode = '${m['mode'] ?? ''}'.toUpperCase();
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
              Text(a > 0 ? 'MONEY IN' : 'MONEY OUT',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _sub, letterSpacing: .6)),
              const SizedBox(height: 4),
              Text('${a > 0 ? '+' : '-'} ₹${_group(_fmt(a.abs()))}', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: c)),
              const SizedBox(height: 4),
              Text('${m['title'] ?? ''}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _text)),
              const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider(height: 1, color: kTblLine)),
              line('Date', _dmy(m['date'])),
              line('Time', at == null || (at.hour == 0 && at.minute == 0) ? '' : DateFormat('h:mm a').format(at)),
              line('Type', _srcLabel[int.tryParse('${m['src']}')] ?? ''),
              line('Mobile', '${m['mobile'] ?? ''}'),
              line('Appointment', [
                if (m['appt_date'] != null) _dmy(m['appt_date']),
                if (m['booking_type'] == 1 && m['queue_number'] != null) 'Token ${m['queue_number']}'
                else if ('${m['appt_time'] ?? ''}'.isNotEmpty) '${m['appt_time']}',
              ].join(' · ')),
              line('Vendor', '${m['vendor_name'] ?? ''}'),
              line('Vendor phone', '${m['vendor_phone'] ?? ''}'),
              line('Category', '${m['exp_category'] ?? ''}'),
              line('Note', '${m['exp_note'] ?? ''}'),
              if (m['exp_total'] != null) ...[
                line('Bill total', _rs(m['exp_total'])),
                line('Paid so far', _rs(m['exp_paid'])),
                line('Due', (num.tryParse('${m['exp_total']}') ?? 0) - (num.tryParse('${m['exp_paid']}') ?? 0) > 0.004
                    ? _rs((num.tryParse('${m['exp_total']}') ?? 0) - (num.tryParse('${m['exp_paid']}') ?? 0)) : ''),
                line('Bill status', '${m['exp_status']}'.toUpperCase()),
              ],
              line('Visit status', '${m['appt_status'] ?? ''}'),
              line('Invoice no', '${m['invoice_no'] ?? ''}'),
              line('Medicines', '${m['medicines'] ?? m['purchase_items'] ?? ''}'.replaceAll(' Rs ', ' ₹')),
              if (m['vendor_owed'] != null)
                line('Still owed', (num.tryParse('${m['vendor_owed']}') ?? 0) > 0.004 ? _rs(m['vendor_owed']) : 'Nothing, all paid'),
              line('Details', '${m['detail'] ?? ''}'),
              line('Paid via', mode),
              line('Balance after', '${balance < 0 ? '-' : ''}₹${_group(_fmt(balance.abs()))}'),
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

  Widget _body(_Cash c) {
    num tIn = 0, tOut = 0, bal = c.open;
    final byMode = <String, num>{}; // money in, by how it was paid
    final rows = <List<String>>[['', 'Opening balance', '', '', _fmt(c.open)]];
    final q = _q.trim().toLowerCase();
    final shownEntries = <(Map<String, dynamic>, num)>[]; // each shown row with the balance after it, for the detail dialog
    _cats = ({for (final m in c.entries) _catOf(m)}.toList()..sort());
    final cat = _cats.contains(_cat) ? _cat : 'all';
    num fIn = 0, fOut = 0; // of the rows shown; the balance below always runs over every entry
    for (final m in c.entries) {
      final a = _amt(m);
      a > 0 ? tIn += a : tOut += -a;
      if (a > 0) {
        final md = '${m['mode'] ?? ''}'.isEmpty ? 'OTHER' : '${m['mode']}'.toUpperCase();
        byMode[md] = (byMode[md] ?? 0) + a;
      }
      bal += a;
      final detail = ['${m['title'] ?? ''}', if ('${m['detail'] ?? ''}'.isNotEmpty) '${m['detail']}',
        if ('${m['mode'] ?? ''}'.isNotEmpty) '${m['mode']}'.toUpperCase()].where((s) => s.isNotEmpty).join(' · ');
      final mode = '${m['mode'] ?? ''}'.toLowerCase();
      final keep = (cat == 'all' || _catOf(m) == cat) && (_f == 'all' || (_f == 'in' && a > 0) || (_f == 'out' && a < 0) || mode == _f || (_f == 'other' && !const {'cash', 'upi', 'card'}.contains(mode))) &&
          (q.isEmpty || detail.toLowerCase().contains(q) || '${m['date']}'.contains(q));
      if (!keep) continue;
      a > 0 ? fIn += a : fOut += -a;
      shownEntries.add((m, bal));
      rows.add([_dmy(m['date']), detail, a > 0 ? _fmt(a) : '', a < 0 ? _fmt(-a) : '', _fmt(bal)]); // like the hotel book: money out is a plain number, only the balance goes minus
    }
    _expRows = rows;
    _expFoot = ['', 'Closing balance', _fmt(fIn), _fmt(fOut), _fmt(bal)];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Row(children: [
          _statBox('Opening', _fmt(c.open), _text),
          const SizedBox(width: 8),
          _statBox('Money in', _fmt(tIn), _green),
          const SizedBox(width: 8),
          _statBox('Money out', _fmt(tOut), _red),
          const SizedBox(width: 8),
          _statBox('Closing', _fmt(bal), bal < 0 ? _red : _text),
        ]),
      ),
      if (byMode.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Received: ${byMode.entries.map((e) => '${e.key} ${_fmt(e.value)}').join(' · ')}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _sub)),
          ),
        ),
      Expanded(
        child: rows.length == 1
            ? Center(child: Text(c.entries.isEmpty ? 'No cash entries for these dates' : 'Nothing matches',
                style: const TextStyle(color: _sub)))
            : _Grid(head: _head, rows: rows, footer: _expFoot, leftCols: const {0, 1}, negRed: true, tint: const {2: _green, 3: _red},
                onTap: (i) => i == 0 ? null : _entryDialog(shownEntries[i - 1].$1, shownEntries[i - 1].$2)),
      ),
    ]);
  }
}
