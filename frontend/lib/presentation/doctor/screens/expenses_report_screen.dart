import 'package:flutter/material.dart';
import 'package:qless/presentation/doctor/screens/ledger_table_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/presentation/doctor/screens/expenses_report.dart';
import 'package:qless/presentation/doctor/screens/expenses_screen.dart';

const _kPrimary = Color(0xFF26C6B0);
const _kText = Color(0xFF1A202C);
const _kMuted = Color(0xFF94A3B8);

/// First calendar year of the April–March year that [d] falls in.
int financialYear(DateTime d) => d.month >= 4 ? d.year : d.year - 1;

/// Spend per calendar month (oldest first), only for months that have entries.
List<MapEntry<DateTime, double>> monthTotals(List<Map<String, dynamic>> expenses) {
  final totals = <DateTime, double>{};
  for (final e in expenses) {
    final d = DateTime.parse(e['expense_date'] as String);
    final month = DateTime(d.year, d.month);
    totals[month] = (totals[month] ?? 0) + (e['amount'] as num).toDouble();
  }
  return totals.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
}

enum _Kind { month, year, dates }

/// Report of one clinic for a month, a financial year (April–March) or any dates.
class ExpensesReportScreen extends ConsumerStatefulWidget {
  const ExpensesReportScreen({super.key, required this.clinicId});

  final String clinicId;

  @override
  ConsumerState<ExpensesReportScreen> createState() => _ExpensesReportScreenState();
}

class _ExpensesReportScreenState extends ConsumerState<ExpensesReportScreen> {
  _Kind _kind = _Kind.year;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  int _fy = financialYear(DateTime.now());
  DateTimeRange? _range;
  List<Map<String, dynamic>>? _rows; // null = loading
  bool _failed = false;
  int _request = 0; // a slow reply for an old period is ignored

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  String get _label {
    final day = DateFormat('dd MMM yyyy');
    switch (_kind) {
      case _Kind.year:
        return 'FY $_fy-${(_fy + 1) % 100}';
      case _Kind.month:
        return DateFormat('MMMM yyyy').format(_month);
      case _Kind.dates:
        final r = _range!;
        return r.start == r.end ? day.format(r.start) : '${day.format(r.start)} - ${day.format(r.end)}';
    }
  }

  Map<String, dynamic> get _query {
    final day = DateFormat('yyyy-MM-dd');
    switch (_kind) {
      case _Kind.year:
        return {'month': '$_fy-04', 'months': 12};
      case _Kind.month:
        return {'month': DateFormat('yyyy-MM').format(_month)};
      case _Kind.dates:
        return {'from': day.format(_range!.start), 'to': day.format(_range!.end)};
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _rows = null;
      _failed = false;
    });
    try {
      final dio = await ref.read(dioProvider.future);
      final r = await dio.get('doctor/insert/expenses',
          queryParameters: {'clinic_id': widget.clinicId, ..._query});
      if (!mounted || request != _request) return;
      setState(() => _rows = List<Map<String, dynamic>>.from(r.data['expenses'] as List));
    } catch (_) {
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  void _step(int by) {
    if (_kind == _Kind.year) {
      _fy += by;
    } else {
      final from = _kind == _Kind.dates ? _range!.start : _month;
      _month = DateTime(from.year, from.month + by);
      _kind = _Kind.month;
    }
    _load();
  }

  Future<void> _choose(String choice) async {
    final today = DateUtils.dateOnly(DateTime.now());
    switch (choice) {
      case 'year':
        _kind = _Kind.year;
        _fy = financialYear(today);
      case 'month':
        _kind = _Kind.month;
        _month = DateTime(today.year, today.month);
      case 'today':
        _kind = _Kind.dates;
        _range = DateTimeRange(start: today, end: today);
      case 'date':
        final d = await showDatePicker(
            context: context,
            initialDate: _range?.start ?? today,
            firstDate: DateTime(2020),
            lastDate: DateTime(2100));
        if (d == null) return;
        _kind = _Kind.dates;
        _range = DateTimeRange(start: d, end: d);
      case 'range':
        final r = await pickDateRange(
            context: context,
            initialDateRange: _range,
            firstDate: DateTime(2020),
            lastDate: DateTime(2100));
        if (r == null) return;
        _kind = _Kind.dates;
        _range = r;
    }
    if (mounted) _load();
  }

  Future<void> _export({required bool pdf}) async {
    final name = 'expenses-${_label.replaceAll(' ', '-')}';
    try {
      String? note;
      if (pdf) {
        await shareExpensesPdf(name, 'Clinic expenses - $_label', _rows!);
      } else {
        note = await shareExpensesCsv(name, _rows!);
      }
      if (note != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
      }
    } catch (e) {
      debugPrint('expense export failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not make the report: $e')));
      }
    }
  }

  Widget _bar(String label, double value, double max) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(label, style: const TextStyle(color: _kText))),
            Text(rupees(value), style: const TextStyle(fontWeight: FontWeight.w700, color: _kText)),
          ]),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: max == 0 ? 0 : value / max,
            minHeight: 6,
            color: _kPrimary,
            backgroundColor: const Color(0xFFF1F5F9),
          ),
        ]),
      );

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, color: _kText)),
      );

  List<Widget> _report(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.all(32),
          child: Text('No expenses in these dates.',
              textAlign: TextAlign.center, style: TextStyle(color: _kMuted)),
        )
      ];
    }
    final months = monthTotals(rows);
    final categories = categoryTotals(rows);
    final total = rows.fold<double>(0, (s, e) => s + (e['amount'] as num).toDouble());
    final biggestMonth = months.fold<double>(0, (m, e) => e.value > m ? e.value : m);
    return [
      Card(
        elevation: 0,
        color: const Color(0xFFF7FAFC),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(children: [
            const Text('Total expense', style: TextStyle(fontSize: 12, color: _kMuted)),
            Text(rupees(total),
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: _kText)),
          ]),
        ),
      ),
      if (months.length > 1) ...[
        _heading('Month wise'),
        for (final m in months) _bar(DateFormat('MMMM yyyy').format(m.key), m.value, biggestMonth),
      ],
      _heading('By category'),
      for (final c in categories) _bar(c.key, c.value, categories.first.value),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Text('Expense report',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
        actions: [
          if (rows != null && rows.isNotEmpty)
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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  tooltip: 'Previous',
                  onPressed: () => _step(-1),
                  icon: const Icon(Icons.chevron_left)),
              Flexible(
                child: PopupMenuButton<String>(
                  tooltip: 'Choose dates',
                  onSelected: _choose,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'today', child: Text('Today')),
                    PopupMenuItem(value: 'date', child: Text('Select a date')),
                    PopupMenuItem(value: 'range', child: Text('Date range')),
                    PopupMenuItem(value: 'month', child: Text('This month')),
                    PopupMenuItem(value: 'year', child: Text('Financial year')),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.calendar_month_outlined, size: 18, color: _kPrimary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(_label,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w700, color: _kText)),
                      ),
                      const Icon(Icons.arrow_drop_down, color: _kMuted),
                    ]),
                  ),
                ),
              ),
              IconButton(
                  tooltip: 'Next', onPressed: () => _step(1), icon: const Icon(Icons.chevron_right)),
            ]),
            if (_failed) ...[
              const Text('Could not load the report. Check your connection.',
                  textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFE53E3E))),
              TextButton(onPressed: _load, child: const Text('Retry')),
            ] else if (rows == null)
              const Padding(
                  padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else
              ..._report(rows),
          ]),
        ),
      ),
    );
  }
}
