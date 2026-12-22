import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:qless/core/network/auth_image_url.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/domain/models/doctor_details.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';
import 'package:qless/presentation/doctor/screens/expenses_report.dart';
import 'package:qless/presentation/doctor/screens/expenses_report_screen.dart';
import 'package:qless/presentation/shared/widgets/skeleton.dart';

const _kPrimary = Color(0xFF26C6B0);
const _kText = Color(0xFF1A202C);
const _kMuted = Color(0xFF94A3B8);
const _kError = Color(0xFFE53E3E);

/// Suggestions; same list as CATEGORIES in backend/src/routes/doctor/insert/expenses.js.
const kExpenseCategories = [
  'Electricity', 'Staff salary', 'Rent', 'Dental material', 'Lab charges',
  'Water / Internet / Phone', 'Repair / Maintenance', 'Other',
];

const _kModes = {'cash': 'Cash', 'upi': 'UPI', 'card': 'Card', 'other': 'Other'};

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
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTimeRange? _range; // custom dates; null = the whole of _month
  String? _clinicId;
  List<Map<String, dynamic>>? _expenses; // null = loading
  List<Map<String, dynamic>> _due = []; // repeating expenses not yet recorded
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
        range = await showDateRangePicker(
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

  Future<void> _openForm([Map<String, dynamic>? expense, bool repeat = false]) async {
    final saved = await showDialog<DateTime>(
      context: context,
      barrierDismissible: false, // a stray tap must not throw away a filled form
      builder: (_) => _ExpenseForm(clinicId: _clinicId!, expense: expense, repeat: repeat,
          // own categories seen on screen are suggested again
          categories: {
            ...kExpenseCategories,
            for (final e in [...?_expenses, ..._due]) e['category'] as String,
          }),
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

  Future<void> _delete(Map<String, dynamic> e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete expense?'),
        content: Text('${e['category']} · ${rupees(e['amount'] as num)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete', style: TextStyle(color: _kError))),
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_errorText(err, 'Could not delete expense.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final clinics = ref.watch(doctorLoginViewModelProvider).clinicsList?.maybeWhen(
          data: (c) => c,
          orElse: () => null,
        );
    if (_clinicId == null && clinics != null && clinics.isNotEmpty) {
      _clinicId = clinics.first.clinicId;
      Future.microtask(_load);
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Text('Expenses',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
        actions: [
          if (_clinicId != null)
            IconButton(
              tooltip: 'Report',
              icon: const Icon(Icons.bar_chart_rounded, color: _kText),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => ExpensesReportScreen(clinicId: _clinicId!))),
            ),
          if (_clinicId != null)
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
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: _body(clinics),
                  ),
                ),
      floatingActionButton: _clinicId == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openForm(),
              backgroundColor: _kPrimary,
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text('New expense',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
    );
  }

  Widget _body(List<DoctorDetails> clinics) {
    final expenses = _expenses;
    final spent = (expenses ?? []).fold<double>(0, (s, e) => s + (e['amount'] as num).toDouble());

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        if (clinics.length > 1)
          DropdownButtonFormField<String>(
            initialValue: _clinicId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Clinic'),
            items: [
              for (final c in clinics)
                DropdownMenuItem(value: c.clinicId, child: Text(c.clinicName ?? c.clinicId ?? '')),
            ],
            onChanged: (v) {
              _clinicId = v;
              _load();
            },
          ),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              tooltip: 'Previous month',
              onPressed: () => _shiftMonth(-1),
              icon: const Icon(Icons.chevron_left)),
          Flexible(
            child: PopupMenuButton<String>(
              tooltip: 'Choose dates',
              onSelected: _pickPeriod,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'today', child: Text('Today')),
                PopupMenuItem(value: 'date', child: Text('Select a date')),
                PopupMenuItem(value: 'range', child: Text('Date range')),
                PopupMenuItem(value: 'month', child: Text('This month')),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.calendar_month_outlined, size: 18, color: _kPrimary),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(_periodName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w700, color: _kText)),
                  ),
                  const Icon(Icons.arrow_drop_down, color: _kMuted),
                ]),
              ),
            ),
          ),
          IconButton(
              tooltip: 'Next month',
              onPressed: () => _shiftMonth(1),
              icon: const Icon(Icons.chevron_right)),
        ]),
        if (_error != null) ...[
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: _kError)),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ] else if (expenses == null)
          const Padding(
              padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else ...[
          Card(
            elevation: 0,
            color: const Color(0xFFF7FAFC),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(children: [
                const Text('Total expense', style: TextStyle(fontSize: 12, color: _kMuted)),
                Text(rupees(spent),
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: _kText)),
              ]),
            ),
          ),
          if (_range == null && _month == DateTime(DateTime.now().year, DateTime.now().month))
            for (final e in _due)
              Card(
                elevation: 0,
                color: const Color(0xFFFFF8E1),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('${e['category']} ${rupees(e['amount'] as num)} — paid this month?'),
                    if (e['note'] != null)
                      Text(e['note'] as String, style: const TextStyle(fontSize: 12, color: _kMuted)),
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
              ),
          if (expenses.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text('No expenses in these dates.',
                  textAlign: TextAlign.center, style: TextStyle(color: _kMuted)),
            )
          else ...[
            _heading('By category'),
            for (final t in categoryTotals(expenses))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [Expanded(child: Text(t.key)), Text(rupees(t.value))]),
              ),
            _heading('All entries'),
            for (final e in expenses)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => _openForm(e),
                title: Text(e['category'] as String),
                subtitle: Text([
                  DateFormat('dd MMM').format(DateTime.parse(e['expense_date'] as String)),
                  _kModes[e['payment_mode']] ?? 'Cash',
                  if (e['repeat_monthly'] == true) 'Monthly',
                  if (e['bill_url'] != null) 'Bill attached',
                  if (e['note'] != null) e['note'] as String,
                ].join(' · ')),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(rupees(e['amount'] as num),
                      style: const TextStyle(fontWeight: FontWeight.w700, color: _kText)),
                  IconButton(
                      tooltip: 'Delete',
                      onPressed: () => _delete(e),
                      icon: const Icon(Icons.delete_outline, size: 20, color: _kMuted)),
                ]),
              ),
          ],
        ],
      ],
    );
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, color: _kText)),
      );

}

/// Add / edit sheet. Pops with the saved date.
class _ExpenseForm extends ConsumerStatefulWidget {
  const _ExpenseForm(
      {required this.clinicId, required this.categories, this.expense, this.repeat = false});

  final Set<String> categories;

  final String clinicId;
  final Map<String, dynamic>? expense;
  final bool repeat; // save as this month's copy of [expense]

  @override
  ConsumerState<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<_ExpenseForm> {
  late DateTime _date = widget.expense == null || widget.repeat
      ? DateTime.now()
      : DateTime.parse(widget.expense!['expense_date'] as String);
  late final _category = TextEditingController(text: widget.expense?['category'] as String? ?? '');
  final _other = TextEditingController(); // own name, when "Other" is picked
  late final _amount = TextEditingController(text: widget.expense?['amount']?.toString() ?? '');
  late final _note = TextEditingController(text: widget.expense?['note'] as String? ?? '');
  late String _mode = widget.expense?['payment_mode'] as String? ?? 'cash';
  late bool _monthly = widget.expense?['repeat_monthly'] == true;
  XFile? _bill;
  int? _savedId; // set once saved, so a retry never adds a second entry
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _category.dispose();
    _other.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text);
    final own = _other.text.trim();
    final category = _category.text == 'Other' && own.isNotEmpty ? own : _category.text;
    if (category.isEmpty) return setState(() => _error = 'Select a category.');
    if (amount == null || amount <= 0) return setState(() => _error = 'Enter the amount.');
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final dio = await ref.read(dioProvider.future);
      final old = widget.expense?['expense_id'];
      final r = await dio.post('doctor/insert/expense', data: {
        'expense_id': _savedId ?? (widget.repeat ? null : old),
        if (widget.repeat && _savedId == null) 'repeat_from': old,
        'payment_mode': _mode,
        'repeat_monthly': _monthly,
        'clinic_id': widget.clinicId,
        'expense_date': DateFormat('yyyy-MM-dd').format(_date),
        'category': category,
        'amount': amount,
        'note': _note.text.trim(),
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

  @override
  Widget build(BuildContext context) {
    final billUrl = widget.repeat
        ? null
        : ref.watch(authImageUrlProvider)(widget.expense?['bill_url'] as String?);
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(widget.expense == null || widget.repeat ? 'New expense' : 'Edit expense',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
            ),
            IconButton(
                tooltip: 'Close',
                onPressed: _saving ? null : () => Navigator.pop(context, _savedId == null ? null : _date),
                icon: const Icon(Icons.close)),
          ]),
          DropdownMenu<String>(
            controller: _category,
            label: const Text('Category'),
            requestFocusOnTap: false, // pick only; "Other" opens a box to type
            onSelected: (_) => setState(() {}),
            expandedInsets: EdgeInsets.zero,
            menuHeight: 280,
            dropdownMenuEntries: [
              for (final c in widget.categories) DropdownMenuEntry(value: c, label: c),
            ],
          ),
          const SizedBox(height: 8),
          if (_category.text == 'Other')
            TextField(
              controller: _other,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: [LengthLimitingTextInputFormatter(30)],
              decoration: const InputDecoration(labelText: 'Type category name'),
            ),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,8}(\.\d{0,2})?'))],
            decoration: const InputDecoration(labelText: 'Amount', prefixText: '₹ '),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Date'),
            trailing: Text(DateFormat('dd MMM yyyy').format(_date)),
            onTap: () async {
              final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100));
              if (picked != null && mounted) setState(() => _date = picked);
            },
          ),
          DropdownButtonFormField<String>(
            initialValue: _mode,
            decoration: const InputDecoration(labelText: 'Paid by'),
            items: [for (final m in _kModes.entries) DropdownMenuItem(value: m.key, child: Text(m.value))],
            onChanged: (v) => _mode = v!,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Repeat every month'),
            subtitle: const Text('The app will ask you to confirm it each month'),
            value: _monthly,
            activeTrackColor: _kPrimary,
            onChanged: (v) => setState(() => _monthly = v),
          ),
          Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(_bill != null ? 'Bill photo selected' : 'Bill photo (optional)'),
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
            if (billUrl != null)
              TextButton(onPressed: () => _viewBill(billUrl), child: const Text('View bill')),
          ]),
          TextField(
            controller: _note,
            maxLength: 200,
            decoration: const InputDecoration(labelText: 'Note (optional)'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!, style: const TextStyle(color: _kError)),
            ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _kPrimary),
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Save'),
          ),
        ]),
        ),
      ),
    );
  }
}
