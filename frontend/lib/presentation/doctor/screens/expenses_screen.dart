import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:qless/presentation/doctor/screens/ledger_table_style.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:qless/core/network/auth_image_url.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';
import 'package:qless/presentation/doctor/screens/expense_categories_panel.dart';
import 'package:qless/presentation/doctor/screens/expense_recurring_panel.dart';
import 'package:qless/presentation/doctor/screens/expense_vendors_panel.dart';
import 'package:qless/presentation/doctor/screens/expenses_report.dart';
import 'package:qless/presentation/doctor/screens/expenses_report_screen.dart';
import 'package:qless/presentation/shared/widgets/skeleton.dart';
import 'package:qless/presentation/shared/widgets/app_expandable_header_search.dart';

const _kPrimary = Color(0xFF26C6B0);
const _kText = Color(0xFF1A202C);
const _kMuted = Color(0xFF94A3B8);
const _kError = Color(0xFFE53E3E);
const _kOk = Color(0xFF2E7D32);
const _kWarn = Color(0xFFB7791F);

/// Suggestions; same list as CATEGORIES in backend/src/routes/doctor/insert/expenses.js.
const kExpenseCategories = [
  'Electricity', 'Rent', 'Dental material', 'Lab charges',
  'Water / Internet / Phone', 'Repair / Maintenance', 'Other',
];

const _kModes = {'cash': 'Cash', 'upi': 'UPI', 'card': 'Card', 'other': 'Other'};

/// Offered in the Title box, along with every title used before. Salary is paid from Staff salary.
const _kTitleSuggestions = [
  'Electricity bill', 'Water bill', 'Internet / Wi-Fi bill', 'Telephone bill', 'Building rent',
  'Cleaning supplies', 'Dental material', 'Lab charges', 'Plumbing repair', 'Electrical repair',
  'Pest control', 'Property tax', 'Advertising', 'Printing & stationery',
];

/// What the doctor still owes on an expense (0 when paid in full).
double _dueOf(Map<String, dynamic> e) =>
    ((e['amount'] as num) - ((e['amount_paid'] as num?) ?? e['amount'] as num)).toDouble();

/// Amount spent per category, biggest first.
List<MapEntry<String, double>> categoryTotals(List<Map<String, dynamic>> expenses) {
  final totals = <String, double>{};
  for (final e in expenses) {
    final c = e['category'] as String;
    totals[c] = (totals[c] ?? 0) + (e['amount'] as num).toDouble();
  }
  return totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
}

final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _moneyExact = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
/// ₹ with Indian grouping; paise only when there are any.
String rupees(num x) => (x % 1 == 0 ? _money : _moneyExact).format(x);

String _errorText(Object e, String fallback) =>
    (e is DioException && e.response?.data is Map ? e.response!.data['message'] : null)?.toString() ?? fallback;

class ExpensesScreen extends ConsumerStatefulWidget {
  final bool addNew; // open the new-expense form as soon as the screen is ready (from the Expense ledger)
  const ExpensesScreen({super.key, this.addNew = false});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTimeRange? _range; // custom dates; null = the whole of _month
  String? _clinicId;
  List<Map<String, dynamic>>? _expenses; // null = loading
  List<Map<String, dynamic>> _due = []; // repeating expenses not yet recorded
  String _tab = 'expenses'; // 'expenses' | 'recurring' | 'vendors' | 'categories'
  final _vendorsKey = GlobalKey<ExpenseVendorsPanelState>();
  final _recurringKey = GlobalKey<ExpenseRecurringPanelState>();
  // search and cuts of the entry list (the totals above stay for the whole period)
  final _search = TextEditingController();
  String? _fCategory, _fMethod, _fStatus;


  @override
  void dispose() {
    _search.dispose();
    _hScroll.dispose();
    super.dispose();
  }

  final _hScroll = ScrollController(); // the ledger table scrolls sideways on a narrow screen

  List<Map<String, dynamic>> _shown(List<Map<String, dynamic>> all) {
    final q = _search.text.trim().toLowerCase();
    return [
      for (final e in all)
        if ((_fCategory == null || e['category'] == _fCategory) &&
            (_fMethod == null || e['payment_mode'] == _fMethod) &&
            (_fStatus == null || e['payment_status'] == _fStatus) &&
            (q.isEmpty ||
                [e['title'], e['category'], e['vendor_name'], e['note']].any((x) => '${x ?? ''}'.toLowerCase().contains(q))))
          e,
    ];
  }

  bool _busy = false;
  String? _error;
  int _request = 0; // a slow reply for an old month / clinic is ignored

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      final doctorId = ref.read(doctorLoginViewModelProvider).doctorId ?? 0;
      if (doctorId > 0) ref.read(doctorLoginViewModelProvider.notifier).getDoctorClinics(doctorId);
    });
  }

  Map<String, dynamic> get _period {
    final day = DateFormat('yyyy-MM-dd');
    return _range == null
        ? {'month': DateFormat('yyyy-MM').format(_month)}
        : {'from': day.format(_range!.start), 'to': day.format(_range!.end)};
  }

  String get _periodName {
    final r = _range;
    if (r == null) return DateFormat('MMMM yyyy').format(_month);
    final day = DateFormat('dd MMM yyyy');
    return r.start == r.end ? day.format(r.start) : '${day.format(r.start)} - ${day.format(r.end)}';
  }

  Future<void> _pickPeriod(String choice) async {
    final today = DateUtils.dateOnly(DateTime.now());
    DateTimeRange? range;
    switch (choice) {
      case 'month':
        _month = DateTime(today.year, today.month);
      case 'today':
        range = DateTimeRange(start: today, end: today);
      case 'date':
        final d = await showDatePicker(
            context: context,
            initialDate: _range?.start ?? today,
            firstDate: DateTime(2020),
            lastDate: DateTime(2100));
        if (d == null) return;
        range = DateTimeRange(start: d, end: d);
      case 'range':
        range = await pickDateRange(
            context: context,
            initialDateRange: _range,
            firstDate: DateTime(2020),
            lastDate: DateTime(2100));
        if (range == null) return;
    }
    if (!mounted) return;
    _range = range;
    _load();
  }

  bool _autoOpened = false;

  Future<void> _load() async {
    final clinicId = _clinicId;
    if (clinicId == null) return;
    final request = ++_request;
    setState(() {
      _expenses = null;
      _error = null;
    });
    try {
      final dio = await ref.read(dioProvider.future);
      final r = await dio.get('doctor/insert/expenses',
          queryParameters: {'clinic_id': clinicId, ..._period});
      if (!mounted || request != _request) return;
      setState(() {
        _expenses = List<Map<String, dynamic>>.from(r.data['expenses'] as List);
        _due = List<Map<String, dynamic>>.from(r.data['due'] as List? ?? []);
      });
      if (widget.addNew && !_autoOpened) {
        _autoOpened = true;
        _openForm(); // came from the Expense ledger's Add expense: the form is the first thing to see
      }
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() => _error = _errorText(e, 'Could not load expenses. Check your connection.'));
    }
  }

  void _shiftMonth(int by) {
    _range = null;
    _month = DateTime(_month.year, _month.month + by);
    _load();
  }

  /// Recurring > Log this month: the full New expense form, filled from the template.
  Future<void> _logTemplate(Map<String, dynamic> t) => _openForm({
        'title': t['title'],
        'category': t['category'],
        'vendor_name': t['vendor_name'],
        if (t['amount'] != null) 'amount': t['amount'],
      }, true, t['template_id'] as int?, 'Log: ${t['title']}');

  Future<void> _openForm([Map<String, dynamic>? expense, bool repeat = false, int? templateId, String? heading]) async {
    final saved = await showDialog<DateTime>(
      context: context,
      barrierDismissible: false, // a stray tap must not throw away a filled form
      builder: (_) => _ExpenseForm(clinicId: _clinicId!, expense: expense, repeat: repeat, templateId: templateId, heading: heading,
          // own categories seen on screen are suggested again
          categories: {
            ...kExpenseCategories,
            for (final e in [...?_expenses, ..._due]) e['category'] as String,
          }..remove('Staff salary')), // pay goes through Staff salary & advance
    );
    if (saved == null || !mounted) return;
    // keep the chosen dates only if the saved entry falls inside them
    final r = _range;
    final day = DateUtils.dateOnly(saved);
    if (r == null || day.isBefore(r.start) || day.isAfter(r.end)) {
      _range = null;
      _month = DateTime(saved.year, saved.month);
    }
    _load();
    if (templateId != null) _recurringKey.currentState?.reload(); // its next due date moved
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// "Paid this month?" — yes records it today, stop ends the repeat.
  Future<void> _answerDue(Map<String, dynamic> e, {required bool paid}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final dio = await ref.read(dioProvider.future);
      await dio.post('doctor/insert/expense', data: {
        if (paid) 'repeat_from': e['expense_id'] else 'expense_id': e['expense_id'],
        'clinic_id': _clinicId,
        'expense_date': paid ? DateFormat('yyyy-MM-dd').format(DateTime.now()) : e['expense_date'],
        'category': e['category'],
        'amount': e['amount'],
        'note': e['note'],
        'payment_mode': e['payment_mode'],
        'repeat_monthly': paid,
        for (final k in ['title', 'vendor_name', 'vendor_contact', 'vendor_phone', 'vendor_alt_phone', 'vendor_email', 'vendor_specialty'])
          if (e[k] != null) k: e[k],
      });
    } catch (err) {
      if (mounted) _snack(_errorText(err, 'Could not save. Check your connection.'));
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _load();
  }

  /// PDF / Excel of exactly the dates shown on this screen.
  Future<void> _export({required bool pdf}) async {
    final period = _periodName;
    try {
      final dio = await ref.read(dioProvider.future);
      final r = await dio.get('doctor/insert/expenses', queryParameters: {
        'clinic_id': _clinicId,
        ..._period,
      });
      final rows = List<Map<String, dynamic>>.from(r.data['expenses'] as List);
      final name = 'expenses-${period.replaceAll(' ', '-')}';
      String? note;
      if (pdf) {
        await shareExpensesPdf(name, 'Clinic expenses — $period', rows);
      } else {
        note = await shareExpensesCsv(name, rows);
      }
      if (note != null && mounted) _snack(note);
    } catch (err) {
      debugPrint('expense export failed: $err');
      if (mounted) _snack(_errorText(err, 'Could not make the report: $err'));
    }
  }

  static const _wideAt = 900.0; // from here the entries are a table and the actions sit in the page
  static const _kPage = Color(0xFFF5F7FA);

  BoxDecoration get _cardBox => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEDF2F7)),
        boxShadow: const [BoxShadow(color: Color(0x0F1A202C), blurRadius: 16, offset: Offset(0, 4))],
      );

  @override
  Widget build(BuildContext context) {
    final clinics = ref.watch(doctorLoginViewModelProvider).clinicsList?.maybeWhen(
          data: (c) => c,
          orElse: () => null,
        );
    if (_clinicId == null && clinics != null && clinics.isNotEmpty) {
      final home = ref.read(doctorLoginViewModelProvider).clinicId;
      _clinicId = clinics.any((c) => c.clinicId == home) ? home : clinics.first.clinicId;
      Future.microtask(_load);
    }
    final wide = MediaQuery.sizeOf(context).width >= _wideAt;

    return Scaffold(
      backgroundColor: _kPage,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        title: _clinicId != null && (_tab == 'expenses' || _tab == 'vendors')
            ? AppExpandableHeaderSearch(
                key: ValueKey(_tab),
                controller: _search,
                title: 'Expenses',
                subtitle: 'Rent, bills, repairs',
                hintText: _tab == 'vendors' ? 'Search vendors' : 'Search title, vendor or note',
                onChanged: (_) => setState(() {}),
                surfaceColor: Colors.transparent,
                titleColor: _kText,
                subtitleColor: _kMuted,
                accentColor: _kPrimary,
                fieldColor: _kPage,
              )
            : const Text('Expenses', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
        actions: [
          // on a wide screen these sit in the page (View Report, Excel, PDF)
          if (_clinicId != null && !wide)
            IconButton(
              tooltip: 'Report',
              icon: const Icon(Icons.bar_chart_rounded, color: _kText),
              onPressed: _openReport,
            ),
          if (_clinicId != null && !wide)
            PopupMenuButton<bool>(
              tooltip: 'Download',
              icon: const Icon(Icons.download_outlined, color: _kText),
              onSelected: (pdf) => _export(pdf: pdf),
              itemBuilder: (_) => const [
                PopupMenuItem(value: true, child: Text('PDF')),
                PopupMenuItem(value: false, child: Text('Excel')),
              ],
            ),
        ],
      ),
      body: clinics == null
          ? const SkeletonList(count: 3)
          : clinics.isEmpty
              ? const Center(child: Text('Add a clinic in My Clinics first.'))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1240),
                    child: Column(children: [
                      _tabs(wide),
                      Expanded(
                        child: _clinicId == null
                            ? const SizedBox.shrink()
                            : switch (_tab) {
                                // these lists read best in a column, not stretched across a wide screen
                                'recurring' => _narrowColumn(ExpenseRecurringPanel(key: _recurringKey, clinicId: _clinicId!, onLog: _logTemplate)),
                                'vendors' => _narrowColumn(ExpenseVendorsPanel(key: _vendorsKey, clinicId: _clinicId!, query: _search.text)),
                                'categories' => _narrowColumn(ExpenseCategoriesPanel(clinicId: _clinicId!)),
                                _ => _body(wide),
                              },
                      ),
                    ]),
                  ),
                ),
      floatingActionButton: _clinicId == null || _tab == 'categories' || wide
          ? null
          : FloatingActionButton.extended(
              onPressed: _newForTab,
              backgroundColor: _kPrimary,
              icon: const Icon(Icons.add, color: Colors.white),
              label: Text(_newLabel, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
    );
  }

  String get _newLabel => switch (_tab) { 'vendors' => 'New vendor', 'recurring' => 'New recurring', _ => 'New expense' };

  void _newForTab() => switch (_tab) {
        'vendors' => _vendorsKey.currentState?.openForm(),
        'recurring' => _recurringKey.currentState?.openForm(),
        _ => _openForm(),
      };

  void _openReport() =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => ExpensesReportScreen(clinicId: _clinicId!)));

  Widget _narrowColumn(Widget child) =>
      Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: child));

  /// Expenses | Recurring | Vendors | Categories as underlined tabs; on a wide screen the page
  /// actions (View Report, New ...) sit at the right.
  Widget _tabs(bool wide) {
    Widget tab(String id, String label) {
      final on = _tab == id;
      return InkWell(
        onTap: () => setState(() {
          if (_tab != id) _search.clear();
          _tab = id;
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: on ? _kText : Colors.transparent, width: 2))),
          child: Text(label,
              style: TextStyle(fontSize: 13.5, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? _kText : _kMuted)),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 12 : 4, 4, wide ? 20 : 8, 4),
      child: Row(children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              tab('expenses', 'Expenses'),
              tab('recurring', 'Recurring'),
              tab('vendors', 'Vendors'),
              tab('categories', 'Categories'),
            ]),
          ),
        ),
        if (wide && _clinicId != null) ...[
          OutlinedButton(
            onPressed: _openReport,
            style: OutlinedButton.styleFrom(
                foregroundColor: _kText,
                side: const BorderSide(color: _kLine),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            child: const Text('View Report'),
          ),
          if (_tab != 'categories') ...[
            const SizedBox(width: 10),
            FilledButton.icon(
              onPressed: _newForTab,
              style: FilledButton.styleFrom(backgroundColor: _kPrimary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              icon: const Icon(Icons.add, size: 18),
              label: Text(_newLabel),
            ),
          ],
        ],
      ]),
    );
  }

  Widget _periodControl() => Container(
        height: 40,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: _kLine)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
              tooltip: 'Previous month',
              visualDensity: VisualDensity.compact,
              onPressed: () => _shiftMonth(-1),
              icon: const Icon(Icons.chevron_left, size: 20)),
          PopupMenuButton<String>(
            tooltip: 'Choose dates',
            onSelected: _pickPeriod,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'today', child: Text('Today')),
              PopupMenuItem(value: 'date', child: Text('Select a date')),
              PopupMenuItem(value: 'range', child: Text('Date range')),
              PopupMenuItem(value: 'month', child: Text('This month')),
            ],
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.calendar_month_outlined, size: 17, color: _kPrimary),
              const SizedBox(width: 6),
              Text(_periodName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _kText)),
              const Icon(Icons.arrow_drop_down, color: _kMuted),
            ]),
          ),
          IconButton(
              tooltip: 'Next month',
              visualDensity: VisualDensity.compact,
              onPressed: () => _shiftMonth(1),
              icon: const Icon(Icons.chevron_right, size: 20)),
        ]),
      );

  Widget _statusPill(String? status) {
    final (label, color) = switch (status) {
      'pending' => ('PENDING', _kError),
      'partial' => ('PARTIAL', _kWarn),
      _ => ('PAID', _kOk),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
          color: color.withValues(alpha: .08), borderRadius: BorderRadius.circular(20), border: Border.all(color: color.withValues(alpha: .6))),
      child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: color, letterSpacing: .3)),
    );
  }

  Widget _kpi(bool wide, IconData icon, String label, double value, Color color) => Expanded(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: wide ? 18 : 12, vertical: wide ? 14 : 12),
          decoration: _cardBox,
          child: wide
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _kMuted, letterSpacing: .6)),
                  const SizedBox(height: 4),
                  Text(rupees(value), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color)),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(icon, size: 14, color: color),
                    const SizedBox(width: 4),
                    Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _kMuted))),
                  ]),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(rupees(value), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color)),
                  ),
                ]),
        ),
      );

  double _paidOf(Map<String, dynamic> e) => ((e['amount_paid'] as num?) ?? (e['amount'] as num)).toDouble();

  Widget _body(bool wide) {
    final expenses = _expenses;
    final pad = wide ? 20.0 : 16.0;
    final shown = _shown(expenses ?? []);
    final spent = shown.fold<double>(0, (s, e) => s + (e['amount'] as num).toDouble());
    final paid = shown.fold<double>(0, (s, e) => s + _paidOf(e));
    final counts = <String, int>{};
    for (final e in expenses ?? const <Map<String, dynamic>>[]) {
      counts[e['category'] as String] = (counts[e['category']] ?? 0) + 1;
    }
    final days = <String, List<Map<String, dynamic>>>{};
    for (final e in shown) {
      days.putIfAbsent(e['expense_date'] as String, () => []).add(e);
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, 12, pad, 96),
      children: [
        // search, period, cuts and the page actions
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _cardBox,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
              _periodControl(),
              Badge(
                  isLabelVisible: _fStatus != null || _fMethod != null || _fCategory != null,
                  smallSize: 9,
                  backgroundColor: _kWarn,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _openFilters,
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: (_fStatus != null || _fMethod != null || _fCategory != null) ? const Color(0xFFE6F8F5) : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: (_fStatus != null || _fMethod != null || _fCategory != null) ? const Color(0xFF26C6B0) : _kLine),
                      ),
                      child: Icon(Icons.tune_rounded, size: 20, color: (_fStatus != null || _fMethod != null || _fCategory != null) ? const Color(0xFF26C6B0) : _kText),
                    ),
                  ),
                ),
              if (wide) ...[
                OutlinedButton(
                  onPressed: () => _export(pdf: false),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: _kText,
                      side: const BorderSide(color: _kLine),
                      minimumSize: const Size(0, 40),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                  child: const Text('Excel'),
                ),
                OutlinedButton(
                  onPressed: () => _export(pdf: true),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: _kText,
                      side: const BorderSide(color: _kLine),
                      minimumSize: const Size(0, 40),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                  child: const Text('PDF'),
                ),
              ],
            ]),
          ]),
        ),
        const SizedBox(height: 14),
        if (_error != null) ...[
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: _kError)),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ] else if (expenses == null)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else ...[
          Row(children: [
            _kpi(wide, Icons.pie_chart_rounded, 'Spent', spent, _kText),
            SizedBox(width: wide ? 16 : 8),
            _kpi(wide, Icons.check_circle_rounded, 'Paid', paid, _kOk),
            SizedBox(width: wide ? 16 : 8),
            _kpi(wide, Icons.schedule_rounded, 'Still to pay', spent - paid, _kWarn),
          ]),
          if (_range == null && _month == DateTime(DateTime.now().year, DateTime.now().month))
            for (final e in _due)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                decoration: BoxDecoration(color: const Color(0xFFFFF8E1), borderRadius: BorderRadius.circular(14)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('${e['category']} ${rupees(e['amount'] as num)} — paid this month?'),
                  if (e['note'] != null) Text(e['note'] as String, style: const TextStyle(fontSize: 12, color: _kMuted)),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(
                        onPressed: _busy ? null : () => _answerDue(e, paid: false),
                        child: const Text('Stop repeat', style: TextStyle(color: _kMuted))),
                    TextButton(onPressed: () => _openForm(e, true), child: const Text('Change')),
                    FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: _kPrimary),
                        onPressed: _busy ? null : () => _answerDue(e, paid: true),
                        child: const Text('Yes, paid')),
                  ]),
                ]),
              ),
          const SizedBox(height: 14),
          if (shown.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: _cardBox,
              child: Text(expenses.isEmpty ? 'No expenses in these dates.' : 'No expense matches.',
                  textAlign: TextAlign.center, style: const TextStyle(color: _kMuted)),
            )
          else
            _ledgerTable(days, spent, paid),
        ],
      ],
    );
  }

  String _dayName(String iso) => DateFormat('EEE, d MMM yyyy').format(DateTime.parse(iso));

  String _dueText(double due) => due > 0.004 ? rupees(due) : '';

  /// Tapping a row opens this read-only summary (like the hotel app); Edit/Delete live in the form.
  Future<void> _openDetail(Map<String, dynamic> e) async {
    final dio = await ref.read(dioProvider.future);
    if (!mounted) return;
    Future<List<Map<String, dynamic>>> fetchPayments() => dio
        .get('doctor/insert/expense/${e['expense_id']}/payments')
        .then((r) => List<Map<String, dynamic>>.from(r.data['payments'] as List))
        .catchError((_) => <Map<String, dynamic>>[]);
    var payments = fetchPayments();
    final title = '${e['title'] ?? e['category']}';
    final initials = title.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0].toUpperCase()).join();
    final amount = (e['amount'] as num).toDouble();
    final due = _dueOf(e);
    final go = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Widget field(String k, String v) => Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(k, style: const TextStyle(fontSize: 11.5, color: _kMuted)),
                const SizedBox(height: 2),
                Text(v, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _kText)),
              ]),
            );
        Widget card(String name, List<Widget> kids) => Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: _cardBox,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const CircleAvatar(
                      radius: 14,
                      backgroundColor: Color(0xFFE8F0FE),
                      child: Icon(Icons.account_balance_wallet_outlined, size: 15, color: Color(0xFF1E3A8A))),
                  const SizedBox(width: 10),
                  Text(name, style: const TextStyle(fontWeight: FontWeight.w800, color: _kText)),
                ]),
                const SizedBox(height: 12),
                ...kids,
              ]),
            );
        Widget chip(String t, Color c) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(color: c.withValues(alpha: .18), borderRadius: BorderRadius.circular(20)),
              child: Text(t, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: c)),
            );
        final (statusLabel, statusColor) = switch (e['payment_status']) {
          'pending' => ('PENDING', const Color(0xFFFF8A80)),
          'partial' => ('PARTIAL', const Color(0xFFFFD54F)),
          _ => ('PAID', const Color(0xFF69F0AE)),
        };
        return Dialog(
          backgroundColor: const Color(0xFFF5F7FA),
          insetPadding: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 680),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(18, 16, 8, 16),
                decoration: const BoxDecoration(
                    color: Color(0xFF0F2548), border: Border(bottom: BorderSide(color: Color(0xFFFFC107), width: 2))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    CircleAvatar(
                        radius: 20,
                        backgroundColor: Colors.white12,
                        child: Text(initials, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                        Text('EXP-${e['expense_id']} · ${DateFormat('EEE, d MMM yyyy').format(DateTime.parse(e['expense_date'] as String))}',
                            style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ]),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, color: Colors.white)),
                  ]),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(rupees(amount), style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                    chip('${e['category']}'.toUpperCase(), Colors.white),
                    chip(statusLabel, statusColor),
                  ]),
                ]),
              ),
              Flexible(
                child: ListView(padding: const EdgeInsets.all(14), shrinkWrap: true, children: [
                  card('Expense', [
                    Row(children: [field('Title', title), field('Category', '${e['category']}')]),
                    const SizedBox(height: 12),
                    Row(children: [field('Vendor', '${e['vendor_name'] ?? '-'}'), field('Paid by', _kModes[e['payment_mode']] ?? 'Cash')]),
                    const SizedBox(height: 12),
                    Row(children: [field('Total', rupees(amount)), field('Paid', rupees(_paidOf(e))), field('Due', due > 0.004 ? rupees(due) : '-')]),
                    const SizedBox(height: 12),
                    Row(children: [field('Status', switch (e['payment_status']) { 'pending' => 'Pending', 'partial' => 'Partly paid', _ => 'Paid' })]),
                    if (e['note'] != null && '${e['note']}'.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Row(children: [field('Note', '${e['note']}')]),
                    ],
                  ]),
                  card('Payments', [
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: payments,
                      builder: (_, s) {
                        if (!s.hasData) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
                        // an expense paid in full before part payments existed has no rows
                        final list = s.data!.isEmpty && e['payment_status'] == 'paid'
                            ? [<String, dynamic>{'paid_date': e['expense_date'], 'payment_mode': e['payment_mode'], 'amount': amount}]
                            : s.data!;
                        if (list.isEmpty) return const Text('No payment yet', style: TextStyle(color: _kMuted));
                        return Column(children: [
                          for (final p in list)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(children: [
                                Expanded(child: Text('${'${p['paid_date'] ?? ''}'.split('T').first} · ${_kModes[p['payment_mode']] ?? 'Cash'}')),
                                Text(rupees(p['amount'] as num), style: const TextStyle(fontWeight: FontWeight.w800, color: _kText)),
                              ]),
                            ),
                        ]);
                      },
                    ),
                  ]),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF26C6B0),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    onPressed: () => Navigator.pop(ctx, 'edit'),
                    child: const Text('Edit expense', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
            ]),
          ),
        );
      }),
    );
    if (!mounted) return;
    if (go == 'edit') _openPayments(e);
  }

  /// Second step (as in the hotel app): the payments of one expense, add / remove, then Delete or
  /// Edit details (the full form).
  Future<void> _openPayments(Map<String, dynamic> e) async {
    final dio = await ref.read(dioProvider.future);
    if (!mounted) return;
    final isAdvance = e['salary_advance_id'] != null;
    final total = (e['amount'] as num).toDouble(); // for a salary: the month's net
    final legacy = e['payment_status'] == 'paid'; // paid in full before part payments existed
    var list = <Map<String, dynamic>>[];
    var loaded = false;
    var started = false;
    var changed = false;
    String? err;
    final amountC = TextEditingController();
    var mode = 'cash';
    var date = DateTime.now();

    Future<void> reload(void Function(void Function()) setD) async {
      try {
        final r = await dio.get('doctor/insert/expense/${e['expense_id']}/payments');
        list = List<Map<String, dynamic>>.from(r.data['payments'] as List);
      } catch (_) {
        err = 'Could not load payments.';
      }
      setD(() => loaded = true);
    }

    final go = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        if (!started) {
          started = true; // load once
          reload(setD);
        }
        final paid = list.isEmpty && legacy ? total : list.fold<double>(0, (s, p) => s + (p['amount'] as num).toDouble());
        final left = total - paid;
        Widget label(String t, String v) => Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.toUpperCase(), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _kMuted, letterSpacing: .5)),
                const SizedBox(height: 3),
                Text(v, style: const TextStyle(fontSize: 14, color: _kText)),
              ]),
            );
        Future<void> add() async {
          final a = double.tryParse(amountC.text);
          if (a == null || a <= 0) return setD(() => err = 'Enter a valid amount.');
          if (a > left + 0.001) return setD(() => err = 'That is more than is left to pay.');
          try {
            await dio.post('doctor/insert/expense/${e['expense_id']}/payments', data: {
              'amount': a,
              'payment_mode': mode,
              'paid_date': DateFormat('yyyy-MM-dd').format(date),
              'reference_no': '',
            });
            amountC.clear();
            err = null;
            changed = true;
            await reload(setD);
          } catch (x) {
            setD(() => err = _errorText(x, 'Could not add that payment.'));
          }
        }

        return Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
                child: Row(children: [
                  Expanded(
                    child: Text('${e['title'] ?? e['category']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
                  ),
                  IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: const Color(0xFFEF4444), foregroundColor: Colors.white),
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ]),
              ),
              const Divider(height: 1, color: _kLine),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [label('Category', '${e['category']}'), label('Amount', rupees(total))]),
                    const SizedBox(height: 14),
                    Row(children: [
                      label('Date', DateFormat('d MMM yyyy').format(DateTime.parse(e['expense_date'] as String))),
                      const Expanded(child: SizedBox()),
                    ]),
                    const SizedBox(height: 16),
                    const Text('Payments', style: TextStyle(fontWeight: FontWeight.w800, color: _kText)),
                    Text('${rupees(paid)} of ${rupees(total)} paid${left > 0.004 ? ' · ${rupees(left)} left' : ''}',
                        style: const TextStyle(fontSize: 12, color: _kMuted)),
                    const SizedBox(height: 8),
                    if (list.isEmpty && !legacy && loaded)
                      const Text('No payment yet', style: TextStyle(color: _kMuted)),
                    // salary / advance entries are paid by Staff salary and have no payment rows: show the one payment
                    for (final p in list.isEmpty && legacy && loaded
                        ? [<String, dynamic>{'amount': e['amount'], 'payment_mode': e['payment_mode'], 'paid_date': e['expense_date']}]
                        : list)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                        decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFEDF2F7)),
                            boxShadow: const [BoxShadow(color: Color(0x141A202C), blurRadius: 8, offset: Offset(0, 2))]),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Text(rupees(p['amount'] as num), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                      color: _kOk.withValues(alpha: .1), borderRadius: BorderRadius.circular(20), border: Border.all(color: _kOk)),
                                  child: Text((_kModes[p['payment_mode']] ?? 'Cash').toUpperCase(),
                                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _kOk)),
                                ),
                              ]),
                              Text('${p['paid_date'] ?? ''}'.split('T').first, style: const TextStyle(fontSize: 12, color: _kMuted)),
                            ]),
                          ),
                          if (p['payment_id'] != null)
                          TextButton(
                            style: TextButton.styleFrom(backgroundColor: const Color(0xFFFFEBEE), foregroundColor: _kError),
                            onPressed: () async {
                              try {
                                await dio.delete('doctor/insert/expense/${e['expense_id']}/payments/${p['payment_id']}');
                                changed = true;
                                await reload(setD);
                                // the server drops a salary expense with its last payment
                                if (e['salary_entry_id'] != null && list.isEmpty && ctx.mounted) Navigator.pop(ctx, 'removed');
                              } catch (x) {
                                setD(() => err = _errorText(x, 'Could not remove that payment.'));
                              }
                            },
                            child: const Text('Remove', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                        ]),
                      ),
                    if (left > 0.004 && isAdvance)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text('Pay the rest from Ledgers → Staff salary & advance.', style: TextStyle(fontSize: 12, color: _kMuted)),
                      ),
                    if (left > 0.004 && !isAdvance) ...[
                      const SizedBox(height: 6),
                      Wrap(spacing: 10, runSpacing: 10, children: [
                        SizedBox(
                          width: 150,
                          child: _lab(
                            'Amount',
                            TextField(
                              controller: amountC,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,8}(\.\d{0,2})?'))],
                              decoration: _deco(),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 150,
                          child: _lab(
                            'Paid via',
                            DropdownButtonFormField<String>(
                              initialValue: mode,
                              isExpanded: true,
                              decoration: _deco(),
                              items: [for (final m in _kModes.entries) DropdownMenuItem(value: m.key, child: Text(m.value))],
                              onChanged: (v) => setD(() => mode = v ?? mode),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 160,
                          child: _lab(
                            'Date',
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () async {
                                final d = await showDatePicker(
                                    context: ctx, initialDate: date, firstDate: DateTime(2020), lastDate: DateTime.now());
                                if (d != null) setD(() => date = d);
                              },
                              child: InputDecorator(
                                decoration: _deco(suffix: const Icon(Icons.calendar_today_outlined, size: 18, color: _kMuted)),
                                child: Text(DateFormat('dd-MM-yyyy').format(date)),
                              ),
                            ),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      FilledButton(
                        style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            backgroundColor: const Color(0xFF26C6B0),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                        onPressed: add,
                        child: const Text('Add payment', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                    if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: const TextStyle(color: _kError))),
                  ]),
                ),
              ),
              const Divider(height: 1, color: _kLine),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Wrap(alignment: WrapAlignment.end, spacing: 10, runSpacing: 8, children: [
                  // an advance is also a row in the advances ledger; deleting only this half would split them
                  if (!isAdvance)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        foregroundColor: _kError,
                        side: const BorderSide(color: _kError),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    onPressed: () => Navigator.pop(ctx, 'delete'),
                    child: const Text('Delete', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        foregroundColor: _kText,
                        side: const BorderSide(color: _kLine),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        backgroundColor: const Color(0xFF26C6B0),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    onPressed: () => Navigator.pop(ctx, 'edit'),
                    child: const Text('Edit details', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ]),
              ),
            ]),
          ),
        );
      }),
    );
    amountC.dispose();
    if (!mounted) return;
    if (go == 'edit') {
      _openForm(e);
    } else if (go == 'delete') {
      _delete(e);
    } else if (go == 'removed' || changed) {
      _load();
    }
  }

  Future<void> _delete(Map<String, dynamic> e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete expense?'),
        content: Text('${e['title'] ?? e['category']} · ${rupees(e['amount'] as num)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: _kError))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final dio = await ref.read(dioProvider.future);
      await dio.delete('doctor/insert/expense/${e['expense_id']}');
      _load();
    } catch (err) {
      if (!mounted) return;
      _snack(_errorText(err, 'Could not delete expense.'));
    }
  }

  /// Spreadsheet-style ledger grouped by day, with the day's totals and a grand total. Scrolls
  /// sideways when the screen is narrower than the columns need.
  // Status, mode and category in a small dialog in the middle (same as the ledger pages); a tap applies at once.
  void _openFilters() {
    final cats = {for (final e in _expenses ?? const <Map<String, dynamic>>[]) e['category'] as String}.toList();
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        Widget group(String title, List<(String, String)> items, String? value, void Function(String?) set) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(title.toUpperCase(),
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _kMuted, letterSpacing: .6)),
                ),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (k, l) in items)
                    ChoiceChip(
                      label: Text(l, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: value == k ? Colors.white : _kText)),
                      selected: value == k,
                      showCheckmark: false,
                      selectedColor: const Color(0xFF26C6B0),
                      backgroundColor: Colors.white,
                      side: BorderSide(color: value == k ? const Color(0xFF26C6B0) : _kLine),
                      onSelected: (on) {
                        set(on ? k : null);
                        setSheet(() {});
                      },
                    ),
                ]),
              ],
            );
        return Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(child: Text('Filter', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText))),
                TextButton(
                  onPressed: () {
                    setState(() { _fStatus = null; _fMethod = null; _fCategory = null; });
                    setSheet(() {});
                  },
                  child: const Text('Clear'),
                ),
              ]),
              const SizedBox(height: 6),
              group('Status', const [('paid', 'Paid'), ('partial', 'Partially paid'), ('pending', 'Pending')], _fStatus,
                  (v) => setState(() => _fStatus = v)),
              const SizedBox(height: 16),
              group('Paid via', [for (final m in _kModes.entries) (m.key, m.value)], _fMethod, (v) => setState(() => _fMethod = v)),
              if (cats.isNotEmpty) ...[
                const SizedBox(height: 16),
                group('Category', [for (final c in cats) (c, c)], _fCategory, (v) => setState(() => _fCategory = v)),
              ],
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF26C6B0),
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ]),
          ),
        )));
      }),
    );
  }

  Widget _ledgerTable(Map<String, List<Map<String, dynamic>>> days, double spent, double paid) {
    const head = kTblHead;
    const cell = kTblCell;
    const flex = [11, 14, 15, 28, 9, 11, 11, 11, 11];
    Widget row(List<Widget> cells, {Color? color, VoidCallback? onTap, double height = 48}) => InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(color: color, border: const Border(bottom: BorderSide(color: kTblLine))),
            child: SizedBox(
              height: height,
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < cells.length; i++)
                  Expanded(
                    flex: flex[i],
                    child: Container(
                      alignment: Alignment.centerLeft,
                      padding: EdgeInsets.symmetric(horizontal: i == 0 ? 14 : 8, vertical: 6),
                      decoration: i == cells.length - 1 ? null : const BoxDecoration(border: Border(right: BorderSide(color: kTblLine))),
                      child: DefaultTextStyle.merge(maxLines: 1, overflow: TextOverflow.ellipsis, child: cells[i]),
                    ),
                  ),
              ]),
            ),
          ),
        );
    Widget amt(String s, {bool bold = false, Color? color}) => Text(s,
        textAlign: TextAlign.right, style: cell.copyWith(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color));
    const blank = SizedBox.shrink();
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth < 1000 ? 1000.0 : box.maxWidth;
      final table = SizedBox(
        width: w,
        child: Column(children: [
          row(const [
            Text('VOUCHER', style: head),
            Text('VENDOR', style: head),
            Text('CATEGORY', style: head),
            Text('DETAILS', style: head),
            Text('MODE', style: head),
            Text('STATUS', style: head),
            Text('AMOUNT', style: head, textAlign: TextAlign.right),
            Text('PAID', style: head, textAlign: TextAlign.right),
            Text('DUE', style: head, textAlign: TextAlign.right),
          ], color: kTblHeadBg, height: 38),
          for (final d in days.entries) ...[
            Container(
              decoration: const BoxDecoration(color: kTblDayBg, border: Border(bottom: BorderSide(color: kTblLine))),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(children: [
                Expanded(
                  flex: 88,
                  child: Text('${_dayName(d.key)}  ·  ${d.value.length} ${d.value.length == 1 ? 'entry' : 'entries'}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: kTblDay),
                ),
                Expanded(flex: 11, child: amt(rupees(d.value.fold<double>(0, (s, e) => s + (e['amount'] as num).toDouble())), bold: true)),
                Expanded(flex: 11, child: amt(rupees(d.value.fold<double>(0, (s, e) => s + _paidOf(e))), bold: true)),
                Expanded(flex: 11, child: amt(_dueText(d.value.fold<double>(0, (s, e) => s + _dueOf(e))), bold: true)),
              ]),
            ),
            for (final e in d.value)
              row([
                Text('EXP-${e['expense_id']}', style: cell.copyWith(fontWeight: FontWeight.w700)),
                Text('${e['vendor_name'] ?? ''}', style: cell, overflow: TextOverflow.ellipsis),
                Text('${e['category']}', style: cell, overflow: TextOverflow.ellipsis),
                Text(
                    [e['title'], e['note']].where((x) => x != null && '$x'.isNotEmpty).join(' · ').isEmpty
                        ? '${e['category']}'
                        : [e['title'], e['note']].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                    style: cell,
                    overflow: TextOverflow.ellipsis),
                Text(_kModes[e['payment_mode']] ?? 'Cash', style: cell),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _statusPill(e['payment_status'] as String?)),
                amt(rupees(e['amount'] as num)),
                amt(rupees(_paidOf(e))),
                amt(_dueText(_dueOf(e)), color: _dueOf(e) > 0.004 ? _kWarn : null),
              ], onTap: () => _openDetail(e)),
          ],
          row([
            Text('Total', style: cell.copyWith(fontWeight: FontWeight.w800)),
            blank,
            blank,
            blank,
            blank,
            blank,
            amt(rupees(spent), bold: true),
            amt(rupees(paid), bold: true),
            amt(_dueText(spent - paid), bold: true),
          ], color: kTblHeadBg),
        ]),
      );
      return Container(
        decoration: _cardBox,
        clipBehavior: Clip.antiAlias,
        child: w == box.maxWidth
            ? table
            : Scrollbar(
                controller: _hScroll,
                thumbVisibility: true,
                trackVisibility: true,
                child: SingleChildScrollView(
                  controller: _hScroll,
                  scrollDirection: Axis.horizontal,
                  child: Padding(padding: const EdgeInsets.only(bottom: 12), child: table),
                ),
              ),
      );
    });
  }


}

const _kFill = Color(0xFFF4F6FA);
const _kLine = Color(0xFFE2E8F0);

/// A soft rounded box; red when [error]. Shared by every field of the expense form.
InputDecoration _deco({String? hint, String? prefix, Widget? suffix, bool error = false}) {
  OutlineInputBorder border(Color c, [double w = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: w));
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: _kMuted, fontSize: 14),
    prefixText: prefix,
    suffixIcon: suffix,
    counterText: '',
    filled: true,
    fillColor: _kFill,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: border(error ? _kError : _kLine),
    enabledBorder: border(error ? _kError : _kLine),
    focusedBorder: border(error ? _kError : _kPrimary, 1.6),
  );
}

/// The label above a field, with the error or a hint line under it.
Widget _lab(String label, Widget child, {String? error, String? helper}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _kText)),
        ),
        child,
        if (error != null)
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(error, style: const TextStyle(fontSize: 12, color: _kError)))
        else if (helper != null)
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(helper, style: const TextStyle(fontSize: 11.5, color: _kMuted))),
      ],
    );


/// Pick one: a row of rounded chips, each in its own colour when selected.
Widget _chips<T>(List<(T, String)> items, T value, ValueChanged<T> onPick, {Color Function(T)? tint}) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (v, label) in items)
          ChoiceChip(
            label: Text(label),
            selected: v == value,
            showCheckmark: false,
            onSelected: (_) => onPick(v),
            selectedColor: (tint?.call(v) ?? _kPrimary).withValues(alpha: 0.16),
            backgroundColor: Colors.white,
            labelStyle: TextStyle(
                fontWeight: FontWeight.w700,
                color: v == value ? (tint?.call(v) ?? _kPrimary) : _kText.withValues(alpha: 0.7)),
            side: BorderSide(color: v == value ? (tint?.call(v) ?? _kPrimary) : _kLine, width: v == value ? 1.5 : 1),
            shape: const StadiumBorder(),
          ),
      ],
    );

/// A text box that offers [options] as you type. A typed value that is not in the list is kept.
class _Suggest extends StatefulWidget {
  const _Suggest({
    required this.controller,
    required this.label,
    required this.options,
    this.onPicked,
    this.onChanged,
    this.maxLength,
    this.hint,
    this.error = false,
  });

  final TextEditingController controller;
  final String label; // also the key tests find the box by
  final List<String> options;
  final ValueChanged<String>? onPicked;
  final ValueChanged<String>? onChanged;
  final int? maxLength;
  final String? hint;
  final bool error;

  @override
  State<_Suggest> createState() => _SuggestState();
}

class _SuggestState extends State<_Suggest> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawAutocomplete<String>(
        textEditingController: widget.controller,
        focusNode: _focus,
        optionsBuilder: (v) {
          final q = v.text.trim().toLowerCase();
          return widget.options.where((o) => q.isEmpty || o.toLowerCase().contains(q)).take(30);
        },
        onSelected: widget.onPicked,
        fieldViewBuilder: (context, c, f, _) => TextField(
          key: ValueKey(widget.label),
          controller: c,
          focusNode: f,
          onChanged: widget.onChanged,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [if (widget.maxLength != null) LengthLimitingTextInputFormatter(widget.maxLength)],
          decoration: _deco(hint: widget.hint, error: widget.error),
        ),
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220, maxWidth: 320),
              child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
                for (final o in options) ListTile(dense: true, title: Text(o), onTap: () => onSelected(o)),
              ]),
            ),
          ),
        ),
      );
}

/// Add / edit expense. A dialog that is almost full width on a phone, two columns on a wide
/// screen; same fields as the hotel app. Pops with the saved date.
class _ExpenseForm extends ConsumerStatefulWidget {
  const _ExpenseForm(
      {required this.clinicId, required this.categories, this.expense, this.repeat = false, this.templateId, this.heading});

  final Set<String> categories;

  final String clinicId;
  final Map<String, dynamic>? expense;
  final bool repeat; // save as this month's copy of [expense]
  final int? templateId; // logging a recurring expense: saving moves its next due date on
  final String? heading;

  @override
  ConsumerState<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<_ExpenseForm> {
  Map<String, dynamic>? get _e => widget.expense;
  bool get _editing => _e != null && !widget.repeat;
  // a salary / advance expense mirrors Staff salary: amount, date and category are fixed here
  bool get _locked => _editing && (_e?['salary_entry_id'] != null || _e?['salary_advance_id'] != null);
  Widget _fixed(Widget child) => _locked ? IgnorePointer(child: Opacity(opacity: .55, child: child)) : child;
  String _s(String key) => (_e?[key] as String?) ?? '';
  TextEditingController _box(String key) => TextEditingController(text: _s(key));

  late DateTime _date = _e == null || widget.repeat ? DateTime.now() : DateTime.parse(_e!['expense_date'] as String);
  late final _title = _box('title');
  late final _category = _box('category');
  late final _vendor = _box('vendor_name');
  late final _contact = _box('vendor_contact');
  late final _phone = _box('vendor_phone');
  late final _altPhone = _box('vendor_alt_phone');
  late final _email = _box('vendor_email');
  late final _specialty = _box('vendor_specialty');
  late final _amount = TextEditingController(text: _e?['amount']?.toString() ?? '');
  late final _note = _box('note');
  final _paidSoFar = TextEditingController();
  final _reference = TextEditingController();
  final _payAmount = TextEditingController();
  final _payRef = TextEditingController();
  late String _mode = _e?['payment_mode'] as String? ?? 'cash';
  late bool _monthly = _e?['repeat_monthly'] == true;
  String _status = 'paid'; // new expenses only; later payments are added below
  String _payMode = 'cash';
  DateTime _payDate = DateTime.now();
  List<String> _titles = [];
  List<Map<String, dynamic>> _vendors = [];
  List<Map<String, dynamic>> _payments = [];
  late double _paid = (_e?['amount_paid'] as num?)?.toDouble() ?? 0;
  bool _legacy = false; // an expense paid in full before part payments existed
  bool _changed = false; // a payment was added or removed
  Map<String, String> _errors = {};
  String? _payError;
  XFile? _bill;
  int? _savedId; // set once saved, so a retry never adds a second entry
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
    if (_editing) _loadPayments();
  }

  @override
  void dispose() {
    for (final c in [_title, _category, _vendor, _contact, _phone, _altPhone, _email, _specialty,
        _amount, _note, _paidSoFar, _reference, _payAmount, _payRef]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadSuggestions() async {
    try {
      final dio = await ref.read(dioProvider.future);
      final r = await dio.get('doctor/insert/expense-suggestions', queryParameters: {'clinic_id': widget.clinicId});
      if (!mounted) return;
      setState(() {
        _titles = List<String>.from(r.data['titles'] as List);
        _vendors = List<Map<String, dynamic>>.from(r.data['vendors'] as List);
      });
    } catch (e) {
      debugPrint('expense suggestions failed: $e'); // typing still works
    }
  }

  Future<void> _loadPayments() async {
    try {
      final dio = await ref.read(dioProvider.future);
      final r = await dio.get('doctor/insert/expense/${_e!['expense_id']}/payments');
      if (!mounted) return;
      final list = List<Map<String, dynamic>>.from(r.data['payments'] as List);
      setState(() {
        if (_payments.isEmpty && list.isEmpty && _e!['payment_status'] == 'paid') _legacy = true;
        _payments = list;
        if (!_legacy) _paid = list.fold<double>(0, (s, p) => s + (p['amount'] as num).toDouble());
      });
    } catch (e) {
      debugPrint('expense payments failed: $e');
    }
  }

  bool get _vendorKnown {
    final name = _vendor.text.trim().toLowerCase();
    return name.isNotEmpty && _vendors.any((v) => (v['vendor_name'] as String).toLowerCase() == name);
  }

  void _pickVendor(String name) {
    final v = _vendors.firstWhere((v) => v['vendor_name'] == name, orElse: () => {});
    setState(() {
      _contact.text = v['vendor_contact'] as String? ?? '';
      _phone.text = v['vendor_phone'] as String? ?? '';
      _altPhone.text = v['vendor_alt_phone'] as String? ?? '';
      _email.text = v['vendor_email'] as String? ?? '';
      _specialty.text = v['vendor_specialty'] as String? ?? '';
    });
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text);
    final errors = <String, String>{};
    if (_title.text.trim().isEmpty) errors['title'] = 'Give this expense a title.';
    if (_category.text.trim().isEmpty) errors['category'] = 'Enter or choose a category.';
    if (amount == null || amount <= 0) errors['amount'] = 'Enter the amount.';
    final mobile = RegExp(r'^[6-9]\d{9}$');
    if (_phone.text.isNotEmpty && !mobile.hasMatch(_phone.text)) errors['phone'] = 'Enter a valid 10-digit mobile number.';
    if (_altPhone.text.isNotEmpty && !mobile.hasMatch(_altPhone.text)) errors['alt'] = 'Enter a valid 10-digit mobile number.';
    final paidNow = double.tryParse(_paidSoFar.text);
    if (!_editing && _status == 'partial' && (paidNow == null || paidNow <= 0 || (amount != null && paidNow >= amount))) {
      errors['paid'] = 'Enter what is paid so far (less than the amount).';
    }
    if (errors.isNotEmpty) {
      return setState(() {
        _errors = errors;
      });
    }
    setState(() {
      _errors = {};
      _saving = true;
      _error = null;
    });
    try {
      final dio = await ref.read(dioProvider.future);
      final old = _e?['expense_id'];
      final r = await dio.post('doctor/insert/expense', data: {
        'expense_id': _savedId ?? (widget.repeat ? null : old),
        if (widget.repeat && _savedId == null) 'repeat_from': old,
        if (widget.templateId != null && _savedId == null) 'template_id': widget.templateId,
        'payment_mode': _mode,
        'repeat_monthly': _monthly,
        'clinic_id': widget.clinicId,
        'expense_date': DateFormat('yyyy-MM-dd').format(_date),
        'category': _category.text.trim(),
        'amount': amount,
        'note': _note.text.trim(),
        'title': _title.text.trim(),
        'vendor_name': _vendor.text.trim(),
        'vendor_contact': _contact.text.trim(),
        'vendor_phone': _phone.text,
        'vendor_alt_phone': _altPhone.text,
        'vendor_email': _email.text.trim(),
        'vendor_specialty': _specialty.text.trim(),
        if (!_editing && _savedId == null) ...{
          'payment_status': _status,
          if (_status == 'partial') 'amount_paid': paidNow,
          'reference_no': _reference.text.trim(),
        },
      });
      _savedId = r.data['expense_id'] as int;
      if (_bill != null) {
        await dio.post('doctor/insert/expense/$_savedId/bill',
            data: FormData.fromMap({
              'bill': MultipartFile.fromBytes(await _bill!.readAsBytes(),
                  filename: _bill!.name.isEmpty ? 'bill.jpg' : _bill!.name),
            }));
      }
      if (mounted) Navigator.pop(context, _date);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _errorText(e, 'Could not save. Check your connection.');
      });
    }
  }

  Future<void> _addPayment() async {
    final amount = double.tryParse(_payAmount.text);
    final left = (double.tryParse(_amount.text) ?? 0) - _paid;
    if (amount == null || amount <= 0) return setState(() => _payError = 'Enter a valid amount.');
    if (amount > left + 0.001) return setState(() => _payError = 'That is more than is left to pay.');
    setState(() => _payError = null);
    try {
      final dio = await ref.read(dioProvider.future);
      await dio.post('doctor/insert/expense/${_e!['expense_id']}/payments', data: {
        'amount': amount,
        'payment_mode': _payMode,
        'paid_date': DateFormat('yyyy-MM-dd').format(_payDate),
        'reference_no': _payRef.text.trim(),
      });
      _payAmount.clear();
      _payRef.clear();
      _changed = true;
      await _loadPayments();
    } catch (e) {
      if (mounted) setState(() => _payError = _errorText(e, 'Could not add that payment.'));
    }
  }

  Future<void> _removePayment(Map<String, dynamic> p) async {
    try {
      final dio = await ref.read(dioProvider.future);
      await dio.delete('doctor/insert/expense/${_e!['expense_id']}/payments/${p['payment_id']}');
      _changed = true;
      await _loadPayments();
    } catch (e) {
      if (mounted) setState(() => _payError = _errorText(e, 'Could not remove that payment.'));
    }
  }

  Future<void> _pickBill(ImageSource source) async {
    try {
      final f = await ImagePicker().pickImage(source: source, imageQuality: 80, maxWidth: 1600);
      if (f != null && mounted) setState(() => _bill = f);
    } catch (e) {
      debugPrint('pickBill failed: $e');
      if (mounted) setState(() => _error = 'Could not open the camera or gallery. ($e)');
    }
  }

  void _viewBill(String url) => showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          child: InteractiveViewer(
            child: Image.network(url,
                errorBuilder: (_, __, ___) =>
                    const Padding(padding: EdgeInsets.all(24), child: Text('Could not load the bill.'))),
          ),
        ),
      );

  Future<DateTime?> _pickDate(DateTime initial) => showDatePicker(
      context: context, initialDate: initial, firstDate: DateTime(2020), lastDate: DateTime(2100));

  Widget _text(TextEditingController c, String label,
          {String? error, String? hint, TextInputType? keyboard, List<TextInputFormatter>? formatters, int? maxLength, String? prefix, ValueChanged<String>? onChanged, String? helper}) =>
      _lab(
        label,
        TextField(textCapitalization: TextCapitalization.sentences, 
          key: ValueKey(label),
          controller: c,
          keyboardType: keyboard,
          onChanged: onChanged,
          inputFormatters: [...?formatters, if (maxLength != null) LengthLimitingTextInputFormatter(maxLength)],
          decoration: _deco(hint: hint, prefix: prefix, error: error != null),
        ),
        error: error,
        helper: helper,
      );

  Widget _money(TextEditingController c, String label, {String? error, ValueChanged<String>? onChanged}) => _text(c, label,
      error: error,
      prefix: '₹ ',
      hint: '0',
      keyboard: const TextInputType.numberWithOptions(decimal: true),
      formatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,8}(\.\d{0,2})?'))],
      onChanged: onChanged);

  Widget _mobile(TextEditingController c, String label, String? error, {String hint = '10-digit mobile'}) =>
      _text(c, label, error: error, hint: hint, keyboard: TextInputType.phone, maxLength: 10,
          formatters: [FilteringTextInputFormatter.digitsOnly]);

  Widget _dateBox(String label, DateTime value, ValueChanged<DateTime> onPicked) => _lab(
        label,
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            final picked = await _pickDate(value);
            if (picked != null && mounted) onPicked(picked);
          },
          child: InputDecorator(
            decoration: _deco(suffix: const Icon(Icons.calendar_today_outlined, size: 18, color: _kMuted)),
            child: Text(DateFormat('dd-MM-yyyy').format(value), style: const TextStyle(fontSize: 15)),
          ),
        ),
      );

  Widget _pickOne<T>(String label, T value, List<(T, String)> items, ValueChanged<T> onPick) => _lab(
        label,
        DropdownButtonFormField<T>(
          initialValue: value,
          isExpanded: true,
          decoration: _deco(),
          items: [for (final (v, t) in items) DropdownMenuItem<T>(value: v, child: Text(t))],
          onChanged: (v) {
            if (v != null) onPick(v);
          },
        ),
      );

  Widget _modeChips(String value, ValueChanged<String> onPick) =>
      _chips<String>([for (final m in _kModes.entries) (m.key, m.value)], value, onPick);

  Widget _paymentsSection() {
    final total = double.tryParse(_amount.text) ?? 0;
    final left = total - _paid;
    final done = left <= 0.001;
    return Container(
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kLine),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Text('Payments', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _kText))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
                color: (done ? _kOk : _kWarn).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
            child: Text(done ? 'PAID' : 'PART PAID',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: done ? _kOk : _kWarn)),
          ),
        ]),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: total > 0 ? (_paid / total).clamp(0, 1).toDouble() : 0,
            minHeight: 8,
            color: done ? _kOk : _kWarn,
            backgroundColor: _kLine,
          ),
        ),
        const SizedBox(height: 6),
        Text('${rupees(_paid)} of ${rupees(total)} paid${left > 0.001 ? ' · ${rupees(left)} left' : ''}',
            style: const TextStyle(fontSize: 12, color: _kMuted)),
        for (final p in _payments)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _kLine)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${rupees(p['amount'] as num)} · ${_kModes[p['payment_mode']] ?? 'Cash'}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                      [
                        DateFormat('dd MMM yyyy').format(DateTime.parse(p['paid_date'] as String)),
                        if (p['reference_no'] != null) 'Ref: ${p['reference_no']}',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12, color: _kMuted)),
                ]),
              ),
              TextButton(onPressed: () => _removePayment(p), child: const Text('Remove', style: TextStyle(color: _kError))),
            ]),
          ),
        if (_payError != null)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(_payError!, style: const TextStyle(color: _kError, fontSize: 12))),
        if (!_legacy && !done) ...[
          const SizedBox(height: 14),
          _money(_payAmount, 'Amount'),
          const SizedBox(height: 10),
          _lab('Paid via', _modeChips(_payMode, (v) => setState(() => _payMode = v))),
          const SizedBox(height: 10),
          _dateBox('Date', _payDate, (d) => setState(() => _payDate = d)),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF26C6B0),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            onPressed: _addPayment,
            child: const Text('Add payment', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final billUrl = widget.repeat ? null : ref.watch(authImageUrlProvider)(_e?['bill_url'] as String?);
    final vendorHelp = _vendorKnown
        ? 'Existing vendor — details are theirs on file.'
        : _vendor.text.trim().isNotEmpty
            ? 'No match — this will be added as a new vendor.'
            : 'Type a vendor name, or pick one from the list.';
    void close() => Navigator.pop(context, _savedId == null && !_changed ? null : _date);
    return LayoutBuilder(builder: (context, screen) {
      final wide = screen.maxWidth >= 640;
      return Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        insetPadding: EdgeInsets.symmetric(horizontal: wide ? 24 : 10, vertical: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: LayoutBuilder(builder: (context, box) {
            final twoUp = box.maxWidth >= 480;
            // two boxes side by side when there is room, one under the other on a phone
            Widget two(Widget a, Widget? b) => twoUp && b != null
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [a, if (b != null) ...[const SizedBox(height: 12), b]]);
            const gap = SizedBox(height: 12);
            final cancel = OutlinedButton(
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  foregroundColor: _kText,
                  side: const BorderSide(color: _kLine),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              onPressed: _saving ? null : close,
              child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
            );
            final save = FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  backgroundColor: const Color(0xFF26C6B0),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save', style: const TextStyle(fontWeight: FontWeight.w800)),
            );
            return Column(mainAxisSize: MainAxisSize.min, children: [
              // header
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
                child: Row(children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(color: const Color(0xFFE0F7F4), borderRadius: BorderRadius.circular(14)),
                    child: const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF26C6B0)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(widget.heading ?? (_editing ? 'Edit expense' : 'New expense'),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
                      Text(_editing ? 'Change it or add a payment' : 'Rent, bills, repairs: anything the clinic spent',
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: _kMuted)),
                    ]),
                  ),
                  IconButton.filled(
                    tooltip: 'Close',
                    style: IconButton.styleFrom(backgroundColor: const Color(0xFFEF4444), foregroundColor: Colors.white),
                    onPressed: _saving ? null : close,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ]),
              ),
              const Divider(height: 1, color: _kLine),
              // fields
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _lab(
                      'Title *',
                      _Suggest(
                        controller: _title,
                        label: 'Title *',
                        hint: 'Pick a title or type your own',
                        maxLength: 120,
                        options: [...{..._kTitleSuggestions, ..._titles}],
                        error: _errors.containsKey('title'),
                      ),
                      error: _errors['title'],
                    ),
                    gap,
                    two(
                      _fixed(_lab(
                        'Category *',
                        _Suggest(
                          controller: _category,
                          label: 'Category *',
                          hint: 'Utilities, Repairs, Salaries...',
                          maxLength: 30,
                          options: widget.categories.toList(),
                          error: _errors.containsKey('category'),
                        ),
                        error: _errors['category'],
                        helper: 'Pick from the list or type a new one — it\'s added the first time it\'s used.',
                      )),
                      _lab(
                        'Vendor',
                        _Suggest(
                          controller: _vendor,
                          label: 'Vendor',
                          hint: 'Vendor name or phone...',
                          maxLength: 100,
                          options: [for (final v in _vendors) v['vendor_name'] as String],
                          onPicked: _pickVendor,
                          onChanged: (_) => setState(() {}),
                        ),
                        helper: vendorHelp,
                      ),
                    ),
                    gap,
                    two(_text(_contact, 'Vendor contact person', maxLength: 100), _mobile(_phone, 'Vendor phone', _errors['phone'])),
                    gap,
                    two(_mobile(_altPhone, 'Vendor alternate phone', _errors['alt'], hint: '10-digit mobile (optional)'),
                        _text(_email, 'Vendor email', keyboard: TextInputType.emailAddress, maxLength: 100)),
                    gap,
                    two(
                      _text(_specialty, 'Vendor specialty', hint: 'AC service, Electrical, Lift AMC...', maxLength: 100),
                      _fixed(_money(_amount, 'Amount *', error: _errors['amount'], onChanged: (_) => setState(() {}))),
                    ),
                    gap,
                    if (!_editing) ...[
                      two(
                        _pickOne<String>('Payment status *', _status,
                            const [('paid', 'Paid'), ('partial', 'Partially paid'), ('pending', 'Pending')],
                            (v) => setState(() => _status = v)),
                        _status == 'pending'
                            ? null
                            : _pickOne<String>('Paid via *', _mode, [for (final m in _kModes.entries) (m.key, m.value)],
                                (v) => setState(() => _mode = v)),
                      ),
                      if (_status == 'partial') ...[gap, _money(_paidSoFar, 'Amount paid so far', error: _errors['paid'])],
                      if (_status != 'pending' && _mode != 'cash') ...[
                        gap,
                        _text(_reference, _mode == 'upi' ? 'UPI transaction ID' : 'Reference no.', maxLength: 50, hint: 'Optional'),
                      ],
                      gap,
                    ],
                    two(
                      _fixed(_dateBox('Date *', _date, (d) => setState(() => _date = d))),
                      _text(_note, 'Notes', maxLength: 200),
                    ),
                    gap,
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                      decoration: BoxDecoration(color: _kFill, borderRadius: BorderRadius.circular(12), border: Border.all(color: _kLine)),
                      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
                        const Icon(Icons.receipt_long_outlined, size: 20, color: _kMuted),
                        const SizedBox(width: 6),
                        Text(_bill != null ? 'Bill photo selected' : 'Receipt / bill (optional)'),
                        // The camera needs a phone; Windows/desktop have no camera delegate.
                        if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS))
                          IconButton(
                              tooltip: 'Camera',
                              onPressed: () => _pickBill(ImageSource.camera),
                              icon: const Icon(Icons.photo_camera_outlined)),
                        IconButton(
                            tooltip: 'Gallery',
                            onPressed: () => _pickBill(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library_outlined)),
                        if (billUrl != null) TextButton(onPressed: () => _viewBill(billUrl), child: const Text('View bill')),
                      ]),
                    ),
                    if (_editing) _paymentsSection(),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(_error!, style: const TextStyle(color: _kError)),
                      ),
                    // Cancel / Save scroll with the form (not pinned)
                    const SizedBox(height: 20),
                    twoUp
                        ? Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                            SizedBox(width: 120, child: cancel),
                            const SizedBox(width: 12),
                            SizedBox(width: 140, child: save),
                          ])
                        : Row(children: [Expanded(child: cancel), const SizedBox(width: 12), Expanded(child: save)]),
                  ]),
                ),
              ),
            ]);
          }),
        ),
      );
    });
  }
}
