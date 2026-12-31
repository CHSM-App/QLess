import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qless/core/network/dio_provider.dart';

const _kPrimary = Color(0xFF26C6B0);
const _kText = Color(0xFF1A202C);
const _kMuted = Color(0xFF94A3B8);
const _kLine = Color(0xFFE2E8F0);
const _kWarn = Color(0xFFB7791F);
const _kError = Color(0xFFE53E3E);

final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _day = DateFormat('d MMM yyyy');
final _iso = DateFormat('yyyy-MM-dd');

const _freqTag = {'monthly': 'MONTHLY', 'quarterly': 'QUARTERLY', 'yearly': 'YEARLY'};
const _modes = {'cash': 'Cash', 'upi': 'UPI', 'card': 'Card', 'other': 'Other'};
const _categories = [
  'Electricity', 'Rent', 'Dental material', 'Lab charges', 'Water / Internet / Phone', 'Repair / Maintenance', 'Other'
];

String _err(Object e, String fallback) =>
    (e is DioException && e.response?.data is Map ? e.response!.data['message'] : null)?.toString() ?? fallback;

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Expenses > Recurring: a cost paid on a schedule (rent, electricity, AMC). "Log" records this
/// period's payment as an ordinary expense and moves the next due date on.
class ExpenseRecurringPanel extends ConsumerStatefulWidget {
  const ExpenseRecurringPanel({super.key, required this.clinicId, this.onLog});

  final String clinicId;
  /// "Log this month": the Expenses screen opens its New expense form filled from the template.
  final void Function(Map<String, dynamic> template)? onLog;

  @override
  ConsumerState<ExpenseRecurringPanel> createState() => ExpenseRecurringPanelState();
}

class ExpenseRecurringPanelState extends ConsumerState<ExpenseRecurringPanel> {
  List<Map<String, dynamic>>? _templates; // null = loading
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ExpenseRecurringPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clinicId != widget.clinicId) _load();
  }

  Future<void> _load() async {
    setState(() {
      _templates = null;
      _error = null;
    });
    try {
      final dio = await ref.read(dioProvider.future);
      final r = await dio.get('doctor/insert/expense-templates', queryParameters: {'clinic_id': widget.clinicId});
      if (!mounted) return;
      setState(() => _templates = List<Map<String, dynamic>>.from(r.data['templates'] as List));
    } catch (e) {
      if (mounted) setState(() => _error = _err(e, 'Could not load recurring expenses. Check your connection.'));
    }
  }

  /// From the screen's "New recurring" button (via a GlobalKey) and from a row.
  Future<void> openForm([Map<String, dynamic>? template]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false, // a stray tap must not throw away a filled form
      builder: (_) => _TemplateForm(clinicId: widget.clinicId, template: template),
    );
    if (saved == true && mounted) _load();
  }

  void _log(Map<String, dynamic> t) => widget.onLog?.call(t);

  /// After the Expenses screen logged one: its next due date has moved.
  Future<void> reload() => _load();

  Future<void> _togglePause(Map<String, dynamic> t) async {
    try {
      final dio = await ref.read(dioProvider.future);
      await dio.post('doctor/insert/expense-template', data: {
        'clinic_id': widget.clinicId,
        'template_id': t['template_id'],
        'title': t['title'],
        'category': t['category'],
        'vendor_name': t['vendor_name'],
        'amount': t['amount'],
        'frequency': t['frequency'],
        'next_due_date': t['next_due_date'],
        'is_active': t['is_active'] != true,
      });
      if (mounted) _load();
    } catch (e) {
      if (mounted) _snack(context, _err(e, 'Could not update.'));
    }
  }

  /// Asks first; true once it is deleted (the caller takes the row off the list).
  Future<bool> _delete(Map<String, dynamic> t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete recurring expense?'),
        content: Text('"${t['title']}" will stop. Expenses it already logged stay.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: _kError))),
        ],
      ),
    );
    if (ok != true) return false;
    try {
      final dio = await ref.read(dioProvider.future);
      await dio.delete('doctor/insert/expense-template/${t['template_id']}');
      return true;
    } catch (e) {
      if (mounted) _snack(context, _err(e, 'Could not delete.'));
      return false;
    }
  }

  Future<void> _history(Map<String, dynamic> t) async {
    List<Map<String, dynamic>> rows = [];
    try {
      final dio = await ref.read(dioProvider.future);
      final r = await dio.get('doctor/insert/expense-template/${t['template_id']}/history');
      rows = List<Map<String, dynamic>>.from(r.data['history'] as List);
    } catch (e) {
      if (mounted) _snack(context, _err(e, 'Could not load history.'));
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .7),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('${t['title']} · history', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
              ),
            ),
            if (rows.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('Nothing logged yet.', style: TextStyle(color: _kMuted)))
            else
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final h in rows)
                    ListTile(
                      title: Text(_day.format(DateTime.parse(h['expense_date'] as String))),
                      subtitle: Text(_modes[h['payment_mode']] ?? '${h['payment_mode']}'),
                      trailing: Text(_money.format(h['amount'] as num), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!, textAlign: TextAlign.center),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ]),
      );
    }
    final list = _templates;
    if (list == null) return const Center(child: CircularProgressIndicator(color: _kPrimary));
    final today = DateUtils.dateOnly(DateTime.now());
    return list.isEmpty
        ? const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('No recurring expenses yet.\nTap "New recurring" for rent, electricity, AMC and the like.',
                  textAlign: TextAlign.center, style: TextStyle(color: _kMuted)),
            ),
          )
        : ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final t = list[i];
              final active = t['is_active'] == true;
              final due = DateTime.parse(t['next_due_date'] as String);
              final days = due.difference(today).inDays;
              final dueColor = days < 0 ? _kError : days <= 7 ? _kWarn : const Color(0xFF2F855A);
              final dueLabel = days < 0
                  ? 'Overdue since ${_day.format(due)}'
                  : days == 0
                      ? 'Due today'
                      : 'Due in $days day${days == 1 ? '' : 's'}';
              final narrow = MediaQuery.sizeOf(context).width < 460;
              Widget iconBtn(IconData icon, String tip, VoidCallback onTap) => IconButton(
                    tooltip: tip,
                    onPressed: onTap,
                    icon: Icon(icon, size: 19, color: _kMuted),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    padding: EdgeInsets.zero,
                  );
              // swipe left to delete (asks first)
              return Dismissible(
                key: ValueKey('tpl-${t['template_id']}'),
                direction: DismissDirection.endToStart,
                confirmDismiss: (_) => _delete(t),
                onDismissed: (_) => setState(() => _templates?.removeWhere((x) => x['template_id'] == t['template_id'])),
                background: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.only(right: 20),
                  alignment: Alignment.centerRight,
                  decoration: BoxDecoration(color: const Color(0xFFEF4444), borderRadius: BorderRadius.circular(12)),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.delete_outline, color: Colors.white),
                    SizedBox(width: 6),
                    Text('Delete', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  ]),
                ),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFEDF2F7)),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _history(t),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${t['title']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: active ? _kText : _kMuted)),
                            const SizedBox(height: 2),
                            Text.rich(
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              TextSpan(style: const TextStyle(fontSize: 11.5, color: _kMuted), children: [
                                TextSpan(text: '${t['category']} · ${_freqTag[t['frequency']] ?? t['frequency']}'),
                                TextSpan(text: active ? '  ·  ' : '  ·  PAUSED'),
                                if (active)
                                  TextSpan(text: dueLabel, style: TextStyle(color: dueColor, fontWeight: FontWeight.w800)),
                              ]),
                            ),
                          ]),
                        ),
                        if (active)
                          TextButton(
                            onPressed: () => _log(t),
                            style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                foregroundColor: _kText,
                                backgroundColor: const Color(0xFFF1F5F9)),
                            child: Text(narrow ? 'Log' : 'Log this month',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                          ),
                        iconBtn(Icons.edit_outlined, 'Edit', () => openForm(t)),
                        iconBtn(active ? Icons.pause_circle_outline : Icons.play_circle_outline, active ? 'Pause' : 'Resume',
                            () => _togglePause(t)),
                      ]),
                    ),
                  ),
                ),
              );
            },
          );
  }
}

class _TemplateForm extends ConsumerStatefulWidget {
  const _TemplateForm({required this.clinicId, this.template});

  final String clinicId;
  final Map<String, dynamic>? template;

  @override
  ConsumerState<_TemplateForm> createState() => _TemplateFormState();
}

class _TemplateFormState extends ConsumerState<_TemplateForm> {
  Map<String, dynamic>? get _t => widget.template;
  late final _title = TextEditingController(text: '${_t?['title'] ?? ''}');
  late final _category = TextEditingController(text: '${_t?['category'] ?? ''}');
  late String _frequency = '${_t?['frequency'] ?? 'monthly'}';
  late DateTime _next = _t == null ? DateTime.now() : DateTime.parse(_t!['next_due_date'] as String);
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_title, _category]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final amount = _t?['amount'] as num?;
    if (_title.text.trim().isEmpty) return setState(() => _error = 'Give this a title.');
    if (_category.text.trim().isEmpty) return setState(() => _error = 'Enter or choose a category.');
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final dio = await ref.read(dioProvider.future);
      await dio.post('doctor/insert/expense-template', data: {
        'clinic_id': widget.clinicId,
        if (_t != null) 'template_id': _t!['template_id'],
        'title': _title.text.trim(),
        'category': _category.text.trim(),
        'vendor_name': _t?['vendor_name'],
        'amount': amount,
        'frequency': _frequency,
        'next_due_date': _iso.format(_next),
        'is_active': _t?['is_active'] != false,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _err(e, 'Could not save.');
        });
      }
    }
  }

  static const _dueUnit = {'monthly': ('Monthly', 'month'), 'quarterly': ('Quarterly', '3 months'), 'yearly': ('Yearly', 'year')};

  @override
  Widget build(BuildContext context) {
    final unit = _dueUnit[_frequency] ?? _dueUnit['monthly']!;
    InputDecoration deco() => InputDecoration(
          isDense: true,
          filled: true,
          fillColor: const Color(0xFFFAFBFD),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _kLine)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _kPrimary)),
        );
    Widget lab(String text, Widget child, {String? helper}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text.rich(TextSpan(text: text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _kText), children: const [
              TextSpan(text: ' *', style: TextStyle(color: _kError)),
            ])),
          ),
          child,
          if (helper != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(helper, style: const TextStyle(fontSize: 11.5, color: _kMuted))),
        ]);
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: LayoutBuilder(builder: (context, box) {
          final twoUp = box.maxWidth >= 440;
          Widget two(Widget a, Widget b) => twoUp
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 12), b]);
          return Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
              child: Row(children: [
                Expanded(
                  child: Text(_t == null ? 'New recurring expense' : 'Edit recurring expense',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
                ),
                IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: const Color(0xFFEF4444), foregroundColor: Colors.white),
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ]),
            ),
            const Divider(height: 1, color: _kLine),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  lab(
                    'Title',
                    TextField(
                      controller: _title,
                      maxLength: 120,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: deco().copyWith(hintText: 'Rent, electricity bill…', counterText: ''),
                    ),
                  ),
                  const SizedBox(height: 14),
                  two(
                    lab(
                      'Category',
                      Autocomplete<String>(
                        initialValue: TextEditingValue(text: _category.text),
                        optionsBuilder: (v) => _categories.where((c) => c.toLowerCase().contains(v.text.toLowerCase())),
                        onSelected: (v) => _category.text = v,
                        fieldViewBuilder: (_, c, f, __) => TextField(
                          controller: c,
                          focusNode: f,
                          textCapitalization: TextCapitalization.sentences,
                          onChanged: (v) => _category.text = v,
                          decoration: deco(),
                        ),
                      ),
                    ),
                    lab(
                      'Repeats',
                      DropdownButtonFormField<String>(
                        initialValue: _frequency,
                        isExpanded: true,
                        decoration: deco(),
                        items: [for (final f in _dueUnit.entries) DropdownMenuItem(value: f.key, child: Text(f.value.$1))],
                        onChanged: (v) => setState(() => _frequency = v ?? 'monthly'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  lab(
                    '${unit.$1} due date',
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        final d = await showDatePicker(context: context, initialDate: _next, firstDate: DateTime(2020), lastDate: DateTime(2100));
                        if (d != null) setState(() => _next = d);
                      },
                      child: InputDecorator(
                        decoration: deco().copyWith(suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18, color: _kMuted)),
                        child: Text(DateFormat('dd-MM-yyyy').format(_next)),
                      ),
                    ),
                    helper: 'Due every ${unit.$2}. Moves ahead one ${unit.$2} each time you log it.',
                  ),
                  if (_error != null)
                    Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: const TextStyle(color: _kError, fontSize: 12.5))),
                  const SizedBox(height: 20),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size(100, 46),
                      foregroundColor: _kText,
                      side: const BorderSide(color: _kLine),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                      minimumSize: const Size(120, 46),
                      backgroundColor: const Color(0xFF26C6B0),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  child: Text(_saving ? 'Saving…' : 'Save', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ]),
                ]),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}
