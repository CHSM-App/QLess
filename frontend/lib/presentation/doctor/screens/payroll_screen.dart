// Staff salary & advance — a record only, the app does not pay anyone (part of the stock ledger library: shares its colours, month
// helpers and error text). Like the hotel app: a salary sheet per month for each
// receptionist (base + bonus - deductions - advance recovered = net), advances, and
// paying a salary or giving an advance books an ordinary expense, so the Cashbook and
// Expenses count it once.
part of 'stock_ledger_screen.dart';

num _n(Object? v) => num.tryParse('$v') ?? 0;

final _payrollProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, (String, String)>((ref, k) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/payroll', queryParameters: {'clinic_id': k.$1, 'month': k.$2});
  return Map<String, dynamic>.from(res.data as Map);
});

// Every advance given in this clinic (the Advances tab).
// 'advances' = every advance given, 'summary' = what each person still owes.
final _allAdvancesProvider = FutureProvider.autoDispose.family<Map<String, List<Map<String, dynamic>>>, String>((ref, clinicId) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/payroll/advances', queryParameters: {'clinic_id': clinicId});
  final d = res.data as Map;
  return {
    'advances': ((d['advances'] ?? const []) as List).cast<Map<String, dynamic>>(),
    'summary': ((d['summary'] ?? const []) as List).cast<Map<String, dynamic>>(),
  };
});

const _payModes = ['cash', 'upi', 'card', 'other'];
const _modeNames = {'cash': 'Cash', 'upi': 'UPI', 'card': 'Card', 'other': 'Other'};

// The hotel app's modal look: a tinted icon badge, a serif title with a grey line under it, fields with
// the label ABOVE them, and one coloured confirm button.
const _ink = Color(0xFF16212E);
const _label = Color(0xFF48566A);
const _muted = Color(0xFF78859A);
const _fieldLine = Color(0xFFDDE3EC);

InputDecoration _dec([String? hint]) => InputDecoration(
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _fieldLine)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _fieldLine)),
    );

Widget _lab(String label, Widget child) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _label)),
      const SizedBox(height: 6),
      child,
    ]);

Widget _badge(IconData icon, Color soft, Color fg) => Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(color: const Color(0xFFE0F7F4), borderRadius: BorderRadius.circular(12)), // always the app green
      child: Icon(icon, color: _primary),
    );

Widget _title(Widget badge, String title, [String? message]) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      badge,
      const SizedBox(width: 14),
      Expanded(child: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _ink)),
          if (message != null) Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(message, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w400, color: _muted)),
          ),
        ]),
      )),
    ]);

// One dialog shape for Pay, Settle and Give: Cancel (white, rimmed) and a coloured confirm.
Widget _hotelDialog(BuildContext c, {required Widget title, required Widget body, required String confirm,
        required Color solid, Color onSolid = Colors.white}) =>
    AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
      title: title,
      content: SingleChildScrollView(child: body),
      actions: [
        OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: _label, side: const BorderSide(color: _fieldLine),
              minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 22),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: solid, foregroundColor: onSolid,
              minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 22),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          onPressed: () => Navigator.pop(c, true), child: Text(confirm)),
      ],
    );

const _amberSoft = Color(0xFFFFF4D1);
const _okGreen = Color(0xFF28A745);

Widget _modeDrop(String value, ValueChanged<String> on, {String label = 'Paid by'}) => _lab(label, DropdownButtonFormField<String>(
      initialValue: value,
      decoration: _dec(),
      items: [for (final m in _payModes) DropdownMenuItem(value: m, child: Text(_modeNames[m]!))],
      onChanged: (v) => on(v ?? value),
    ));

Widget _dateField(BuildContext context, DateTime value, ValueChanged<DateTime> on, {DateTime? first}) => _lab('Date', InkWell(
      onTap: () async {
        final d = await showDatePicker(context: context, initialDate: value, firstDate: first ?? DateTime(2020), lastDate: DateTime.now());
        if (d != null) on(d);
      },
      child: InputDecorator(
        decoration: _dec().copyWith(suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)),
        child: Text(DateFormat('dd-MM-yyyy').format(value)),
      ),
    ));

// The hotel app's "Settle advance" dialog: how it was closed, paid by, date. Returns the message to
// show when it was settled, null when cancelled. Errors are thrown for the caller to show.
Future<String?> _settleAdvance(BuildContext context, WidgetRef ref, String clinicId, Map<String, dynamic> a, String name) async {
  var kind = 'REPAID';
  var mode = 'cash';
  var on = DateTime.now();
  final given = DateTime.tryParse('${a['date']}') ?? DateTime(2020);
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (c, set) => _hotelDialog(c,
        title: _title(_badge(Icons.handshake_outlined, _amberSoft, _ink), 'Settle advance · $name'),
        confirm: 'Settle', solid: _primary,
        body: Column(mainAxisSize: MainAxisSize.min, children: [
          _lab('How was it closed?', DropdownButtonFormField<String>(
            initialValue: kind,
            decoration: _dec(),
            items: const [
              DropdownMenuItem(value: 'REPAID', child: Text('Repaid in money')),
              DropdownMenuItem(value: 'WRITE_OFF', child: Text('Write off (becomes a cost)')),
            ],
            onChanged: (v) => set(() => kind = v ?? kind),
          )),
          if (kind == 'REPAID') ...[
            const SizedBox(height: 14),
            _modeDrop(mode, (v) => set(() => mode = v)),
          ],
          const SizedBox(height: 14),
          _dateField(c, on, (d) => set(() => on = d), first: given),
        ]),
      ),
    ),
  );
  if (ok != true) return null;
  final dio = await ref.read(dioProvider.future);
  await dio.post('doctor/payroll/advance/${a['advance_id']}/settle', data: {
    'clinic_id': clinicId, 'kind': kind, 'date': _iso(on),
    if (kind == 'REPAID') 'payment_mode': mode,
  });
  return kind == 'REPAID' ? 'Advance paid back: recorded as money in' : 'Advance written off';
}

// The hotel app's "Give advance" dialog: employee, amount, paid by + date, reason. Returns true when
// an advance was saved (it is booked as an expense). Errors are thrown for the caller to show.
Future<bool> _giveAdvance(BuildContext context, WidgetRef ref, String clinicId, List<Map<String, dynamic>> staff, int selected) async {
  var who = staff.any((r) => r['recep_id'] == selected) ? selected : staff.first['recep_id'] as int;
  var mode = 'cash';
  var on = DateTime.now();
  final amount = TextEditingController();
  final reason = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (c, set) => _hotelDialog(c,
        title: _title(_badge(Icons.account_balance_wallet_outlined, _amberSoft, _ink), 'Give advance'),
        confirm: 'Give', solid: _primary,
        body: Column(mainAxisSize: MainAxisSize.min, children: [
          _lab('Employee', DropdownButtonFormField<int>(
            initialValue: who,
            decoration: _dec(),
            items: [for (final r in staff) DropdownMenuItem(value: r['recep_id'] as int, child: Text('${r['name']}'))],
            onChanged: (v) => set(() => who = v ?? who),
          )),
          const SizedBox(height: 14),
          _lab('Amount', TextField(controller: amount, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: _dec())),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _modeDrop(mode, (v) => set(() => mode = v))),
            const SizedBox(width: 12),
            Expanded(child: _dateField(c, on, (d) => set(() => on = d))),
          ]),
          const SizedBox(height: 14),
          _lab('Reason (optional)', TextField(textCapitalization: TextCapitalization.sentences, controller: reason, decoration: _dec())),
        ]),
      ),
    ),
  );
  final amt = _n(amount.text), why = reason.text;
  amount.dispose();
  reason.dispose();
  if (ok != true) return false;
  final dio = await ref.read(dioProvider.future);
  await dio.post('doctor/payroll/advance', data: {
    'clinic_id': clinicId, 'recep_id': who, 'amount': amt, 'reason': why,
    'payment_mode': mode, 'advance_date': _iso(on),
  });
  return true;
}

class PayrollScreen extends ConsumerStatefulWidget {
  final String? initialMonth; // 'yyyy-MM': open on that month (the Staff ledger's Pay buttons)
  const PayrollScreen({super.key, this.initialMonth});
  @override
  ConsumerState<PayrollScreen> createState() => _PayrollState();
}

class _PayrollState extends ConsumerState<PayrollScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  List<List<String>> _expRows = const [];
  List<String> _expFoot = const [];
  bool? _asTable;
  int _tab = 0; // 0 salary sheet, 1 advances (like the hotel app)
  final _sideways = ScrollController(); // the salary table on a narrow screen

  @override
  void initState() {
    super.initState();
    final m = DateTime.tryParse('${widget.initialMonth}-01');
    if (m != null) _month = DateTime(m.year, m.month);
  }

  @override
  void dispose() {
    _sideways.dispose();
    super.dispose();
  }

  void _refresh(String clinicId, (String, String) k) {
    ref.invalidate(_payrollProvider(k));
    ref.invalidate(_allAdvancesProvider(clinicId));
  }
  static const _head = ['Receptionist', 'Base', 'Bonus', 'Deduct', 'Adv. cut', 'Net', 'Paid', 'Remaining', 'Status'];

  String get _key => DateFormat('yyyy-MM').format(_month);

  void _shift(int by) {
    final next = DateTime(_month.year, _month.month + by);
    if (next.isAfter(DateTime(DateTime.now().year, DateTime.now().month))) return;
    setState(() => _month = next);
  }

  @override
  Widget build(BuildContext context) {
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    final k = (clinicId, _key);
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: const Text('Staff salary & advance', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _text)),
        // the download / refresh buttons belong to the salary sheet only
        actions: _tab == 1 ? const [] : [
          _viewBtn(_asTable ?? true, (v) => setState(() => _asTable = v)),
          _downloadMenu('Salary ${DateFormat('MMM yyyy').format(_month)}', () => _head, () => _expRows, () => _expFoot),
        ],
      ),
      body: _wide(Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(children: [
            for (final (i, label) in ['Salary sheet', 'Advances'].indexed)
              InkWell(
                onTap: () => setState(() => _tab = i),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                  margin: const EdgeInsets.only(right: 20),
                  decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: _tab == i ? const Color(0xFF1A202C) : Colors.transparent, width: 2))),
                  child: Text(label,
                      style: TextStyle(fontSize: 14, fontWeight: _tab == i ? FontWeight.w800 : FontWeight.w600,
                          color: _tab == i ? const Color(0xFF1A202C) : _sub)),
                ),
              ),
          ]),
        ),
        if (_tab == 1) Expanded(child: _advancesTab(clinicId, k)) else ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Row(children: [
            Container(
              height: 40,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: kTblLine)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.chevron_left_rounded), onPressed: () => _shift(-1)),
                const Icon(Icons.calendar_month_outlined, size: 18, color: _primary),
                const SizedBox(width: 6),
                Text(DateFormat('MMMM yyyy').format(_month),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _text)),
                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.chevron_right_rounded), onPressed: () => _shift(1)),
              ]),
            ),
            const Spacer(),
          ]),
        ),
        Expanded(
          child: ref.watch(_payrollProvider(k)).when(
                loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
                error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
                    child: Text('Could not load: ${errorMessage(e)}', textAlign: TextAlign.center))),
                data: (d) => _body(d, clinicId, k),
              ),
        ),
        ],
      ])),
    );
  }

  Future<void> _giveAdvanceFrom(String clinicId, (String, String) k, int? selected) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final d = await ref.read(_payrollProvider(k).future);
      final rows = (d['rows'] as List).cast<Map<String, dynamic>>().where((r) => r['booked_in'] == null).toList();
      if (!mounted) return;
      if (rows.isEmpty) {
        messenger.showSnackBar(const SnackBar(content: Text('No staff work in this clinic yet.')));
        return;
      }
      final done = await _giveAdvance(context, ref, clinicId, rows, selected ?? rows.first['recep_id'] as int);
      if (done) {
        _refresh(clinicId, k);
        messenger.showSnackBar(const SnackBar(content: Text('Advance recorded in Expenses')));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorMessage(e))));
    }
  }

  String _initials(String name) {
    final p = name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (p.isEmpty) return '?';
    return (p.first[0] + (p.length > 1 ? p.last[0] : '')).toUpperCase();
  }

  Future<void> _settleFrom(String clinicId, (String, String) k, Map<String, dynamic> a) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final done = await _settleAdvance(context, ref, clinicId, a, '${a['name']}');
      if (done != null) {
        _refresh(clinicId, k);
        messenger.showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorMessage(e))));
    }
  }

  Widget _advancesTab(String clinicId, (String, String) k) {
    Future<void> give() => _giveAdvanceFrom(clinicId, k, null);

    return ref.watch(_allAdvancesProvider(clinicId)).when(
          loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
          error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
              child: Text('Could not load: ${errorMessage(e)}', textAlign: TextAlign.center))),
          data: (data) {
            final list = data['advances']!, owing = data['summary']!;
            return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 24), children: [
            Row(children: [
              const Expanded(child: Text('An advance is paid out now and can be cut from a later salary.',
                  style: TextStyle(fontSize: 13, color: _sub))),
              const SizedBox(width: 8),
              FilledButton.icon(onPressed: give, icon: const Icon(Icons.add, size: 18), label: const Text('Give advance')),
            ]),
            const SizedBox(height: 12),
            if (list.isEmpty) const Padding(padding: EdgeInsets.only(top: 16), child: Text('No advances given.', style: TextStyle(color: _sub))),
            if (owing.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text('STILL OWED BY STAFF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _sub, letterSpacing: 0.4)),
              ),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final o in owing)
                  SizedBox(
                    width: 150,
                    child: Row(children: [_statBox('${o['name']}', _fmt(_n(o['outstanding'])), const Color(0xFFB45309))]),
                  ),
              ]),
              const SizedBox(height: 12),
            ],
            if (list.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text('ADVANCES GIVEN', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _sub, letterSpacing: 0.4)),
              ),
            for (final a in list)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: kTblLine),
                    boxShadow: const [BoxShadow(color: Color(0x0F1A202C), blurRadius: 8, offset: Offset(0, 2))]),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFFE0F7F4),
                    child: Text(_initials('${a['name']}'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _primary)),
                  ),
                  title: Text('${a['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text([DateFormat('d MMM yyyy').format(DateTime.tryParse('${a['date']}') ?? DateTime(2020)),
                      if ((a['reason'] ?? '').toString().isNotEmpty) '${a['reason']}'].join(' · ')),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('₹${_group(_fmt(_n(a['amount'])))}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: _text)),
                    const SizedBox(width: 8),
                    if (_n(a['settled_amount']) > 0)
                      Text(a['settled_kind'] == 'REPAID' ? 'Repaid' : 'Written off',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _sub))
                    else if (owing.any((o) => o['recep_id'] == a['recep_id'])) // nothing owed any more: nothing to settle
                      OutlinedButton(
                        onPressed: () => _settleFrom(clinicId, k, a),
                        style: OutlinedButton.styleFrom(
                            foregroundColor: _primary,
                            side: const BorderSide(color: _primary),
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                        child: const Text('Settle')),
                  ]),
                ),
              ),
          ]);
          },
        );
  }


  // The hotel's Pay (PayrollPanel.jsx startPay/proceedPay):
  //  - a saved month that does not cut an advance still owed: ask first (Cancel / Pay in full / Cut advance);
  //  - a month nobody has saved: if an advance is owed open the month first (Save, then the pay dialog),
  //    otherwise save it with its default pay and pay at once (dropped again if the pay dialog is cancelled);
  //  - otherwise straight to the pay dialog.
  Future<void> _pay(Map<String, dynamic> r, String clinicId, (String, String) k) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String m) => messenger.showSnackBar(SnackBar(content: Text(m)));
    Future<bool?> openMonth() => showDialog<bool>(
          context: context,
          builder: (_) => _StaffSheet(row: r, month: k.$2, clinicId: clinicId, onChanged: () => _refresh(clinicId, k)),
        );
    int? entryId = r['entry_id'] as int?;
    var savedForPay = false;
    try {
      final dio = await ref.read(dioProvider.future);
      final owed = _n(r['advance_outstanding']);
      var left = _n(r['net']) - _n(r['paid']);
      if (entryId != null && owed > 0 && _n(r['advance_recovered']) == 0 && '${r['status']}' != 'PART_PAID') {
        if (!mounted) return;
        final choice = await showDialog<String>(
          context: context,
          builder: (c) => AlertDialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Text('${r['name']} has an advance', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _ink)),
            content: Text('${_fmt(owed)} advance is still owed, and this salary does not cut it. '
                'Cut it from this salary, or pay the full ${_fmt(left)} anyway?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, 'cancel'), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(c, 'pay'), child: const Text('Pay in full')),
              TextButton(onPressed: () => Navigator.pop(c, 'cut'), child: const Text('Cut advance')),
            ],
          ),
        );
        if (!mounted || choice == null || choice == 'cancel') return;
        if (choice == 'cut') {
          await openMonth();
          return;
        }
      }
      if (entryId == null) {
        if (owed > 0) {
          if (!mounted) return;
          if (await openMonth() != true || !mounted) return;
          final res = await dio.get('doctor/payroll', queryParameters: {'clinic_id': clinicId, 'month': k.$2});
          final fresh = ((res.data as Map)['rows'] as List).cast<Map<String, dynamic>>()
              .firstWhere((x) => x['recep_id'] == r['recep_id'], orElse: () => <String, dynamic>{});
          entryId = fresh['entry_id'] as int?;
          if (entryId == null) return;
          left = _n(fresh['net']) - _n(fresh['paid']);
        } else {
          final res = await dio.put('doctor/payroll/entry', data: {
            'clinic_id': clinicId, 'recep_id': r['recep_id'], 'month': k.$2,
            'base_salary': _n(r['base_salary']), 'bonus': 0, 'deductions': 0, 'advance_recovered': 0,
          });
          entryId = (res.data as Map)['entry_id'] as int;
          savedForPay = true;
          left = _n(r['base_salary']);
        }
      }
      if (left <= 0) {
        say('Nothing left to pay.');
        return;
      }
      if (!mounted) return;
      final amount = TextEditingController(text: _fmt(left));
      var mode = 'cash';
      var on = DateTime.now();
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => StatefulBuilder(
          builder: (c, set) => _hotelDialog(c,
            title: _title(_badge(Icons.check, const Color(0xFFE8F6EC), _okGreen), 'Pay ${r['name']}', 'Left to pay ₹${_fmt(left)}'),
            confirm: 'Pay', solid: _primary,
            body: Column(mainAxisSize: MainAxisSize.min, children: [
              _lab('Amount', TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: _dec())),
              const SizedBox(height: 14),
              _modeDrop(mode, (v) => set(() => mode = v)),
              const SizedBox(height: 14),
              _dateField(c, on, (d) => set(() => on = d)),
            ]),
          ),
        ),
      );
      final amt = _n(amount.text);
      amount.dispose();
      if (ok != true) {
        if (savedForPay) await dio.delete('doctor/payroll/entry/$entryId'); // saved only so it could be paid
        return;
      }
      savedForPay = false;
      await dio.post('doctor/payroll/entry/$entryId/pay', data: {
        'clinic_id': clinicId, 'payment_mode': mode, 'paid_date': _iso(on), 'amount': amt,
      });
      say('Paid ${r['name']}. Recorded in Expenses.');
    } catch (e) {
      if (savedForPay && entryId != null) {
        try { await (await ref.read(dioProvider.future)).delete('doctor/payroll/entry/$entryId'); } catch (_) {}
      }
      say(errorMessage(e));
    } finally {
      _refresh(clinicId, k);
    }
  }

  Widget _body(Map<String, dynamic> d, String clinicId, (String, String) k) {
    final rows = (d['rows'] as List).cast<Map<String, dynamic>>();
    final t = Map<String, dynamic>.from(d['totals'] as Map);
    // a person who works in two clinics is set up and paid from ONE of them; here it only shows where
    bool elsewhere(Map<String, dynamic> r) => r['booked_in'] != null;
    String status(Map<String, dynamic> r) => elsewhere(r)
        ? '${r['status'] == 'PAID' ? 'Paid' : 'Set'} in ${r['booked_in']}'
        : switch (r['status']) {
          'PAID' => 'Paid',
          'PART_PAID' => 'Part paid',
          'UNPAID' => 'Unpaid',
          _ => 'Not set',
        };
    num sum(String key) => rows.where((r) => !elsewhere(r)).fold<num>(0, (a, r) => a + _n(r[key]));
    final table = _asTable ?? true; // table by default, the header icon switches to cards
    _expRows = [
      for (final r in rows)
        elsewhere(r)
            ? ['${r['name']}', _fmt(_n(r['base_salary'])), '–', '–', '–', '–', '–', '–', status(r)]
            : ['${r['name']}', _fmt(_n(r['base_salary'])), _fmt(_n(r['bonus'])), _fmt(_n(r['deductions'])),
                _fmt(_n(r['advance_recovered'])), _fmt(_n(r['net'])), _fmt(_n(r['paid'])),
                _fmt(_n(r['net']) - _n(r['paid'])), status(r)],
    ];
    _expFoot = ['Total', _fmt(sum('base_salary')), _fmt(sum('bonus')), _fmt(sum('deductions')),
        _fmt(sum('advance_recovered')), _fmt(_n(t['payable'])), _fmt(_n(t['paid'])), _fmt(_n(t['pending'])), ''];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Row(children: [
          _statBox('To pay', _fmt(_n(t['payable'])), _text),
          const SizedBox(width: 8),
          _statBox('Paid', _fmt(_n(t['paid'])), _green),
          const SizedBox(width: 8),
          _statBox('Still to pay', _fmt(_n(t['pending'])), _n(t['pending']) > 0 ? _red : _text),
        ]),
      ),
      Expanded(
        child: rows.isEmpty
            ? const Center(child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('No staff work in this clinic yet.\nOpen Receptionists → Edit and tick this clinic.',
                    textAlign: TextAlign.center, style: TextStyle(color: _sub))))
            : table
                ? _salaryTable(rows, status, elsewhere, _expFoot, clinicId, k)
                : ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                itemCount: rows.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) => _card(rows[i], status(rows[i]), elsewhere(rows[i]), clinicId, k),
              ),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Text('Net = base + bonus − deductions − advance recovered. Paying books it as an expense under Staff Salaries.',
            style: TextStyle(fontSize: 12, color: _sub)),
      ),
    ]);
  }

  // Same card as the hotel app: who, status, the month's numbers, what is left, and the buttons.
  Widget _card(Map<String, dynamic> r, String st, bool other, String clinicId, (String, String) k) {
    final state = '${r['status']}';
    final locked = state == 'PAID' || state == 'PART_PAID'; // money already in Expenses: cannot be edited
    final net = _n(r['net']), paid = _n(r['paid']);
    final c = other ? _sub : state == 'PAID' ? _green : (state == 'UNPAID' || state == 'PART_PAID') ? _red : _sub;
    final name = '${r['name']}';
    final due = _n(r['advance_outstanding']);
    void edit() => showDialog<void>(
          context: context,
          builder: (_) => _StaffSheet(row: r, month: k.$2, clinicId: clinicId,
              onChanged: () => _refresh(clinicId, k)),
        );
    final cardOutlined = OutlinedButton.styleFrom(
        foregroundColor: _primary, side: const BorderSide(color: _primary), minimumSize: const Size(0, 36),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)));
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: kTblLine),
          boxShadow: const [BoxShadow(color: Color(0x0F1A202C), blurRadius: 8, offset: Offset(0, 2))]),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(radius: 16, backgroundColor: _primary.withValues(alpha: 0.12),
                child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(color: _primary, fontWeight: FontWeight.w700))),
            const SizedBox(width: 10),
            Expanded(child: Text('$name${r['active'] == true ? '' : ' (inactive)'}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _text))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
              child: Text(st, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c)),
            ),
          ]),
          const SizedBox(height: 8),
          if (other)
            Text('This month is handled in ${r['booked_in']}.', style: const TextStyle(fontSize: 13, color: _sub))
          else ...[
            Row(children: [
              for (final (l, v) in [
                ('BASE', r['base_salary']), ('BONUS', r['bonus']), ('DEDUCT', r['deductions']), ('ADV. CUT', r['advance_recovered']),
              ])
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: _sub, letterSpacing: .4)),
                    const SizedBox(height: 2),
                    Text('₹${_group(_fmt(_n(v)))}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _text)),
                  ]),
                ),
            ]),
            if (r['prorated_days'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Part month: ${r['prorated_days']} of ${r['days_in_month']} days',
                    style: const TextStyle(fontSize: 13, color: Color(0xFFB45309), fontWeight: FontWeight.w600)),
              ),
            if (due > 0 && _n(r['advance_recovered']) == 0 && !locked)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Advance ${_fmt(due)} owed. You can cut it from this salary.',
                    style: const TextStyle(fontSize: 13, color: Color(0xFFB45309), fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 8),
            Row(children: [
              const Expanded(child: Text('To pay', style: TextStyle(fontSize: 13))),
              Text('₹${_group(_fmt(net))}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _text)),
            ]),
            if (paid > 0)
              Row(children: [
                const Expanded(child: Text('Paid so far', style: TextStyle(fontSize: 13))),
                Text('₹${_group(_fmt(paid))}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _green)),
              ]),
            const SizedBox(height: 10),
            Row(children: [
              if (!locked) ...[
                Expanded(child: OutlinedButton(style: cardOutlined, onPressed: edit, child: const Text('Edit'))),
                const SizedBox(width: 8),
              ],
              if (state != 'PAID' && (net > 0 || state == 'NOT_SET'))
                Expanded(child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: _primary, foregroundColor: Colors.white, minimumSize: const Size(0, 36),
                        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                    onPressed: () => _pay(r, clinicId, k),
                    child: Text(state == 'PART_PAID' ? 'Pay rest' : 'Pay'))),
              if (locked) ...[
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(style: cardOutlined, onPressed: _openExpense, child: const Text('Open expense'))),
              ],
            ]),
          ],
        ]),
      ),
    );
  }

  // Every salary payment is an ordinary expense: this opens the Expenses screen to see it.
  void _openExpense() =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ExpensesScreen()));

  // The hotel's salary sheet, with every column on every screen:
  //  - wide screen: all columns stretched to fill the card;
  //  - phone / tablet upright: the whole table (header, rows, Total) slides sideways as one.
  Widget _salaryTable(List<Map<String, dynamic>> rows, String Function(Map<String, dynamic>) status,
      bool Function(Map<String, dynamic>) elsewhere, List<String> foot, String clinicId, (String, String) k) {
    const headBg = kTblHeadBg, headFg = Color(0xFF111827), amber = Color(0xFFB45309);
    const heads = ['RECEPTIONIST', 'BASE', 'BONUS', 'DEDUCTIONS', 'ADVANCE CUT', 'NET', 'STATUS', ''];
    // soft rounded buttons with a light shadow; Paid / Part paid pills have a thin rim (as the hotel sheet)
    Widget shadowed(Widget child) => DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
              boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 6, offset: Offset(0, 2))]),
          child: child,
        );
    Widget btn(String t, VoidCallback f, {bool main = false}) => shadowed(FilledButton(
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
            elevation: const WidgetStatePropertyAll(0),
            shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            backgroundColor: WidgetStatePropertyAll(main ? _primary : Colors.white),
            foregroundColor: WidgetStatePropertyAll(main ? Colors.white : _ink),
          ),
          onPressed: f,
          child: Text(t, softWrap: false),
        ));
    Widget pill(String state, String t, Color c) {
      final rimmed = state == 'PAID' || state == 'PART_PAID';
      final bg = state == 'PART_PAID' ? const Color(0xFFFFF4D1) : state == 'PAID' ? Colors.white : c.withValues(alpha: 0.12);
      final fg = state == 'PART_PAID' ? const Color(0xFF8A5B00) : c;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: rimmed ? Border.all(color: state == 'PART_PAID' ? const Color(0xFFFFC107) : _okGreen) : null,
        ),
        child: Text(t.toUpperCase(), maxLines: 1, softWrap: false, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
      );
    }

    return LayoutBuilder(builder: (_, box) {
      final avail = box.maxWidth - 24 - 2; // 12dp margin each side, and the card border takes 1dp each side
      // Employee is as wide as the longest name needs (a name of 12 letters ~ 130dp), never wider than 190;
      // the other columns are as tight as their headings allow
      final longest = rows.fold<int>(0, (m, r) {
        final n = '${r['name']}'.length;
        return n > m ? n : m;
      });
      final nameW = (30 + longest * 7.5).clamp(112.0, 190.0);
      final base = [nameW, 68.0, 62.0, 96.0, 104.0, 72.0, 108.0, 270.0];
      final baseTotal = base.fold<double>(0, (a, b) => a + b);
      final frozen = avail < baseTotal; // not enough room: the table slides sideways
      final scale = frozen ? 1.0 : avail / baseTotal;
      final w = [for (final x in base) x * scale];
      const rowH = 48.0, barH = 38.0;

      Widget cell(int i, Widget child, {Alignment al = Alignment.centerRight, bool rule = true}) => Container(
            width: w[i],
            alignment: al,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: rule && i < 7 ? BoxDecoration(border: Border(right: _line)) : null, // column rules, as the hotel
            child: child,
          );
      Widget money(int i, num v, {bool bold = false}) => cell(i, Text(v == 0 ? '' : '₹${_group(_fmt(v))}',
          maxLines: 1, softWrap: false, style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)));
      Alignment alOf(int i) => i == 0 || i == 6 ? Alignment.centerLeft : Alignment.centerRight;

      // one cell of one person's row
      Widget body(int i, Map<String, dynamic> r) {
        final other = elsewhere(r);
        final state = '${r['status']}';
        final locked = state == 'PAID' || state == 'PART_PAID';
        final net = _n(r['net']);
        final due = _n(r['advance_outstanding']);
        final c = other ? _sub : state == 'PAID' ? _green : (state == 'UNPAID' || state == 'PART_PAID') ? _red : _sub;
        switch (i) {
          case 0:
            final name = '${r['name']}';
            final note = due > 0 && !locked && !other
                ? 'Advance ₹${_fmt(due)} owed'
                : r['prorated_days'] != null && !other ? 'Part month: ${r['prorated_days']}/${r['days_in_month']} days' : null;
            return cell(0, Row(children: [
              Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (note != null)
                  Text(note, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: amber)),
              ])),
            ]), al: Alignment.centerLeft);
          case 1: return money(1, _n(r['base_salary']));
          case 2: return money(2, other ? 0 : _n(r['bonus']));
          case 3: return money(3, other ? 0 : _n(r['deductions']));
          case 4: return money(4, other ? 0 : _n(r['advance_recovered']));
          case 5: return money(5, other ? 0 : net, bold: true);
          case 6: return cell(6, pill(state, status(r), c), al: Alignment.centerLeft);
          default:
            void edit() => showDialog<void>(
                  context: context,
                  builder: (_) => _StaffSheet(row: r, month: k.$2, clinicId: clinicId, onChanged: () => _refresh(clinicId, k)),
                );
            return cell(7, other
                ? Text('Handled in ${r['booked_in']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: _sub))
                : FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (!locked) btn('Edit', edit),
                    if (state != 'PAID' && (net > 0 || state == 'NOT_SET')) ...[
                      if (!locked) const SizedBox(width: 8),
                      btn(state == 'PART_PAID' ? 'Pay rest' : 'Pay', () => _pay(r, clinicId, k), main: true),
                    ],
                    if (locked) ...[
                      if (state != 'PAID') const SizedBox(width: 8),
                      btn('Open expense', _openExpense),
                    ],
                  ])), rule: false);
        }
      }

      // the columns `cols` of every line: header, the people, Total
      Widget block(List<int> cols) {
        Widget line(double h, Color color, List<Widget> cells, {bool rule = true}) => Container(
              height: h,
              decoration: BoxDecoration(color: color, border: rule ? Border(bottom: _line) : null),
              child: Row(children: cells),
            );
        return Column(mainAxisSize: MainAxisSize.min, children: [
          line(barH, headBg, [
            for (final i in cols)
              cell(i, Text(heads[i], maxLines: 1, softWrap: false,
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: headFg, letterSpacing: .3)), al: alOf(i), rule: false),
          ], rule: false),
          for (final r in rows)
            line(rowH, Colors.white, [for (final i in cols) body(i, r)]),
          line(barH, headBg, [
            for (final i in cols)
              cell(i, i == 0 ? const Text('Total', style: TextStyle(fontWeight: FontWeight.w700))
                  : i == 5 ? Text('₹${_group(foot[5])}', style: const TextStyle(fontWeight: FontWeight.w700)) : const SizedBox(),
                  al: alOf(i), rule: false),
          ], rule: false),
        ]);
      }

      final all = List<int>.generate(8, (i) => i);
      // too narrow for every column: the whole table (Employee too) slides sideways together
      final table = frozen
          ? Scrollbar(
              controller: _sideways,
              thumbVisibility: true, // always drawn, so it is clear the table slides
              trackVisibility: true,
              thickness: 8,
              radius: const Radius.circular(4),
              child: SingleChildScrollView(
                controller: _sideways,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 12), // room for the scrollbar under the Total row
                child: SizedBox(width: w.fold<double>(0, (a, b) => a + b), child: block(all)),
              ),
            )
          : block(all);
      return SingleChildScrollView(
        child: Column(children: [
          if (frozen)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(children: [
                Icon(Icons.swipe_rounded, size: 16, color: _sub),
                SizedBox(width: 6),
                Expanded(child: Text('Swipe sideways to see all columns and buttons',
                    style: TextStyle(fontSize: 12, color: _sub))),
              ]),
            ),
          Align(
          alignment: Alignment.topCenter,
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kTblLine),
            ),
            child: table,
          ),
        ),
        ]),
      );
    });
  }
}

// One receptionist, one month, as the hotel app's Edit dialog: base, bonus, deductions, "cut advance
// from this salary", note, and the sum. Paying and advances are their own dialogs (_pay, _giveAdvance, _settleAdvance).
class _StaffSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> row;
  final String month, clinicId;
  final VoidCallback onChanged;
  const _StaffSheet({
    required this.row,
    required this.month,
    required this.clinicId,
    required this.onChanged,
  });
  @override
  ConsumerState<_StaffSheet> createState() => _StaffSheetState();
}

class _StaffSheetState extends ConsumerState<_StaffSheet> {
  late final _base = TextEditingController(text: _fmt(_n(widget.row['base_salary'])));
  late final _bonus = TextEditingController(text: _fmt(_n(widget.row['bonus'])));
  late final _ded = TextEditingController(text: _fmt(_n(widget.row['deductions'])));
  late final _notes = TextEditingController(text: '${widget.row['notes'] ?? ''}');
  late final _cutAmt = TextEditingController();
  late bool _cut;
  late final int? _entryId = widget.row['entry_id'] as int?;
  bool _busy = false;

  int get _recep => widget.row['recep_id'] as int;
  num get _outstanding => _n(widget.row['advance_outstanding']);
  num get _saved => _n(widget.row['advance_recovered']);
  // money already booked for this month: the figures can no longer be changed
  bool get _locked => '${widget.row['status']}' == 'PAID' || '${widget.row['status']}' == 'PART_PAID';
  num get _before => _n(_base.text) + _n(_bonus.text) - _n(_ded.text);
  num get _cutNow => _cut ? _n(_cutAmt.text) : 0;
  num get _net => _before - _cutNow;

  @override
  void initState() {
    super.initState();
    // an advance is owed and nothing is cut yet: offer the cut, ticked, for the whole amount
    _cut = _saved > 0 || (_outstanding > 0 && _entryId == null);
    final offer = _saved > 0 ? _saved : (_outstanding < _before ? _outstanding : _before);
    _cutAmt.text = _fmt(offer < 0 ? 0 : offer);
  }

  @override
  void dispose() {
    for (final c in [_base, _bonus, _ded, _notes, _cutAmt]) {
      c.dispose();
    }
    super.dispose();
  }

  void _say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  // Runs one request: busy flag, error text, refresh the sheet behind.
  Future<void> _run(Future<Object?> Function(dynamic dio) call, String done, {bool close = false}) async {
    setState(() => _busy = true);
    try {
      final dio = await ref.read(dioProvider.future);
      await call(dio);
      widget.onChanged();
      if (!mounted) return;
      _say(done);
      if (close) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _say(errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _run((dio) async {
        await dio.put('doctor/payroll/entry', data: {
          'clinic_id': widget.clinicId, 'recep_id': _recep, 'month': widget.month,
          'base_salary': _n(_base.text), 'bonus': _n(_bonus.text), 'deductions': _n(_ded.text),
          'advance_recovered': _cutNow, 'notes': _notes.text,
        });
      }, 'Saved', close: true);

  Widget _num(String label, TextEditingController c) => _lab(label, TextField(
        controller: c,
        enabled: !_locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: _dec('0'),
        onChanged: (_) => setState(() {}),
      ));

  @override
  Widget build(BuildContext context) {
    final title = '${widget.row['name']} · ${DateFormat('MMMM yyyy').format(DateTime.parse('${widget.month}-01'))}';
    // A dialog, like Pay / Settle / Give.
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _title(_badge(Icons.edit_outlined, _amberSoft, _ink), title),
            const SizedBox(height: 16),
            ..._editFaceBody(),
          ]),
        ),
      ),
    );
  }

  List<Widget> _editFaceBody() => [
        if (_locked)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('Some or all of this salary is already paid and in Expenses, so it can no longer be changed. '
                'To change it, delete those expenses first.',
                style: TextStyle(color: _red, fontWeight: FontWeight.w600)),
          ),
        _num('Base salary', _base),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _num('Bonus', _bonus)),
          const SizedBox(width: 10),
          Expanded(child: _num('Deductions', _ded)),
        ]),
        if (_outstanding > 0 || _saved > 0) ...[
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(color: const Color(0xFFFFF7DD), borderRadius: BorderRadius.circular(10)),
            child: CheckboxListTile(
              value: _cut,
              onChanged: _locked ? null : (v) => setState(() => _cut = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Cut advance from this salary', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${_fmt(_outstanding > _saved ? _outstanding : _saved)} advance still owed'),
            ),
          ),
          if (_cut) ...[
            const SizedBox(height: 10),
            _num('Amount to cut', _cutAmt),
          ],
        ],
        const SizedBox(height: 10),
        _lab('Note (optional)', TextField(textCapitalization: TextCapitalization.sentences, controller: _notes, enabled: !_locked, decoration: _dec())),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFE9F0FA), borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            Expanded(child: Text(
                _cutNow > 0
                    ? 'Salary ${_fmt(_before)} − advance ${_fmt(_cutNow)}'
                    : 'Net to pay',
                style: const TextStyle(color: _sub))),
            Text(_fmt(_net), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _net < 0 ? _red : _text)),
          ]),
        ),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: _label, side: const BorderSide(color: _fieldLine), minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 22), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          if (!_locked) ...[
            const SizedBox(width: 8),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _primary, foregroundColor: Colors.white, minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 22), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                onPressed: _busy || _net < 0 ? null : _save, child: const Text('Save')),
          ],
        ]),
      ];

}
