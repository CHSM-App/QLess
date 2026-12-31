import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qless/core/network/dio_provider.dart';

const _kPrimary = Color(0xFF26C6B0);
const _kText = Color(0xFF1A202C);
const _kMuted = Color(0xFF94A3B8);
const _kLine = Color(0xFFE2E8F0);

final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

String _err(Object e, String fallback) =>
    (e is DioException && e.response?.data is Map ? e.response!.data['message'] : null)?.toString() ?? fallback;

const _tagNames = {'interest': 'Interest (loan EMI)', 'tax': 'Income tax'};

/// Expenses > Categories. A category exists once an expense has used it. Tag one as Interest or
/// Income tax to pull it out of "Expenses" into its own rows in Profit & loss.
class ExpenseCategoriesPanel extends ConsumerStatefulWidget {
  const ExpenseCategoriesPanel({super.key, required this.clinicId});

  final String clinicId;

  @override
  ConsumerState<ExpenseCategoriesPanel> createState() => _ExpenseCategoriesPanelState();
}

class _ExpenseCategoriesPanelState extends ConsumerState<ExpenseCategoriesPanel> {
  List<Map<String, dynamic>>? _categories; // null = loading
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ExpenseCategoriesPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clinicId != widget.clinicId) _load();
  }

  Future<void> _load() async {
    setState(() {
      _categories = null;
      _error = null;
    });
    try {
      final dio = await ref.read(dioProvider.future);
      final r = await dio.get('doctor/insert/expense-categories', queryParameters: {'clinic_id': widget.clinicId});
      if (!mounted) return;
      setState(() => _categories = List<Map<String, dynamic>>.from(r.data['categories'] as List)
          .where((c) => c['category'] != 'Staff salary') // paid from Staff salary & advance, never tagged
          .toList());
    } catch (e) {
      if (mounted) setState(() => _error = _err(e, 'Could not load categories. Check your connection.'));
    }
  }

  Future<void> _setTag(Map<String, dynamic> c) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('${c['category']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kText)),
            ),
          ),
          for (final o in const [
            ('', 'Ordinary expense', 'Counted in Expenses'),
            ('interest', 'Interest (loan EMI)', 'Its own row in Profit & loss'),
            ('tax', 'Income tax', 'Its own row in Profit & loss'),
          ])
            ListTile(
              title: Text(o.$2),
              subtitle: Text(o.$3),
              trailing: (c['tag'] ?? '') == o.$1 ? const Icon(Icons.check_circle, color: _kPrimary) : null,
              onTap: () => Navigator.pop(context, o.$1),
            ),
        ]),
      ),
    );
    if (choice == null || choice == (c['tag'] ?? '') || !mounted) return;
    try {
      final dio = await ref.read(dioProvider.future);
      await dio.put('doctor/insert/expense-category-tag',
          data: {'clinic_id': widget.clinicId, 'category': c['category'], 'tag': choice.isEmpty ? null : choice});
      if (mounted) _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e, 'Could not save category.'))));
      }
    }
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
    final list = _categories;
    if (list == null) return const Center(child: CircularProgressIndicator(color: _kPrimary));
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      const Padding(
        padding: EdgeInsets.only(bottom: 8),
        child: Text(
          'Tag a category as Interest or Income tax to show it in its own rows in Profit & loss, '
          'instead of in Expenses. Use a dedicated category for each: tagging a category that other '
          'expenses share moves all of them.',
          style: TextStyle(color: _kMuted, fontSize: 12, height: 1.4),
        ),
      ),
      if (list.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 48),
          child: Center(child: Text('No categories yet. Add an expense first.', style: TextStyle(color: _kMuted))),
        ),
      for (final c in list) ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('${c['category']}', style: const TextStyle(fontWeight: FontWeight.w700, color: _kText)),
          subtitle: Text('${c['expenses']} expense${c['expenses'] == 1 ? '' : 's'} · ${_money.format(c['total'] as num)}',
              style: const TextStyle(fontSize: 12.5)),
          trailing: c['tag'] == null
              ? const Icon(Icons.chevron_right, color: _kMuted)
              : Chip(
                  label: Text(_tagNames[c['tag']] ?? '${c['tag']}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  backgroundColor: const Color(0xFFD9F5F1),
                  side: const BorderSide(color: _kPrimary),
                  visualDensity: VisualDensity.compact,
                ),
          onTap: () => _setTag(c),
        ),
        const Divider(height: 1, color: _kLine),
      ],
    ]);
  }
}
