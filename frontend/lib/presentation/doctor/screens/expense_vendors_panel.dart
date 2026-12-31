import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qless/core/network/dio_provider.dart';

const _kPrimary = Color(0xFF26C6B0);
const _kText = Color(0xFF1A202C);
const _kMuted = Color(0xFF94A3B8);
const _kLine = Color(0xFFE2E8F0);

String _err(Object e, String fallback) =>
    (e is DioException && e.response?.data is Map ? e.response!.data['message'] : null)?.toString() ?? fallback;

/// Expenses > Vendors: a clinic's supplier directory (add, edit, delete). An expense keeps its
/// own copy of the vendor fields, so changing a vendor here never rewrites a past expense.
class ExpenseVendorsPanel extends ConsumerStatefulWidget {
  const ExpenseVendorsPanel({super.key, required this.clinicId, this.query = ''});

  final String clinicId;
  final String query; // typed in the Expenses title bar

  @override
  ConsumerState<ExpenseVendorsPanel> createState() => ExpenseVendorsPanelState();
}

class ExpenseVendorsPanelState extends ConsumerState<ExpenseVendorsPanel> {
  List<Map<String, dynamic>>? _vendors; // null = loading
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ExpenseVendorsPanel old) {
    super.didUpdateWidget(old);
    if (old.clinicId != widget.clinicId) _load();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _vendors = null;
      _error = null;
    });
    try {
      final dio = await ref.read(dioProvider.future);
      final r = await dio.get('doctor/insert/expense-vendors', queryParameters: {'clinic_id': widget.clinicId});
      if (!mounted) return;
      setState(() => _vendors = List<Map<String, dynamic>>.from(r.data['vendors'] as List));
    } catch (e) {
      if (mounted) setState(() => _error = _err(e, 'Could not load vendors. Check your connection.'));
    }
  }

  /// Opened from the screen's "New vendor" button (via a GlobalKey) and from a row.
  Future<void> openForm([Map<String, dynamic>? vendor]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false, // a stray tap must not throw away a filled form
      builder: (_) => _VendorForm(clinicId: widget.clinicId, vendor: vendor),
    );
    if (saved == true && mounted) _load();
  }

  Future<void> _delete(Map<String, dynamic> v) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete vendor?'),
        content: Text('${v['name']} is removed from this list. Past expenses keep their vendor details.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final dio = await ref.read(dioProvider.future);
      await dio.delete('doctor/insert/expense-vendor/${v['vendor_id']}');
      if (mounted) _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e, 'Could not delete vendor.'))));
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
    final all = _vendors;
    if (all == null) return const Center(child: CircularProgressIndicator(color: _kPrimary));
    final q = widget.query.trim().toLowerCase();
    final shown = all
        .where((v) => q.isEmpty || [v['name'], v['contact'], v['phone'], v['specialty']].any((x) => '${x ?? ''}'.toLowerCase().contains(q)))
        .toList();
    return Column(children: [
      Expanded(
        child: shown.isEmpty
            ? Center(
                child: Text(all.isEmpty ? 'No vendors yet. Tap "New vendor" to add one.' : 'No vendor matches.',
                    style: const TextStyle(color: _kMuted)))
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                itemCount: shown.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final v = shown[i];
                  final line = [v['specialty'], v['contact'], v['phone']]
                      .where((x) => x != null && '$x'.isNotEmpty)
                      .join(' · ');
                  return Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => openForm(v),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                          boxShadow: const [BoxShadow(color: Color(0x0F1A202C), blurRadius: 8, offset: Offset(0, 2))],
                        ),
                        child: Row(children: [
                          const CircleAvatar(
                            radius: 20,
                            backgroundColor: Color(0xFFD9F5F1),
                            child: Icon(Icons.storefront_rounded, color: _kPrimary, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${v['name']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _kText)),
                              if (line.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(line, style: const TextStyle(fontSize: 12, color: _kMuted)),
                                ),
                            ]),
                          ),
                          IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444)),
                            onPressed: () => _delete(v),
                          ),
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

class _VendorForm extends ConsumerStatefulWidget {
  const _VendorForm({required this.clinicId, this.vendor});

  final String clinicId;
  final Map<String, dynamic>? vendor;

  @override
  ConsumerState<_VendorForm> createState() => _VendorFormState();
}

class _VendorFormState extends ConsumerState<_VendorForm> {
  late final _fields = {
    for (final k in ['name', 'contact', 'phone', 'alt_phone', 'email', 'specialty', 'notes'])
      k: TextEditingController(text: '${widget.vendor?[k] ?? ''}'),
  };
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final mobile = RegExp(r'^[6-9]\d{9}$');
    final t = {for (final e in _fields.entries) e.key: e.value.text.trim()};
    if (t['name']!.isEmpty) return setState(() => _error = 'Enter the vendor name.');
    for (final k in ['phone', 'alt_phone']) {
      if (t[k]!.isNotEmpty && !mobile.hasMatch(t[k]!)) return setState(() => _error = 'Enter a valid 10-digit mobile number.');
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final dio = await ref.read(dioProvider.future);
      await dio.post('doctor/insert/expense-vendor', data: {
        'clinic_id': widget.clinicId,
        if (widget.vendor != null) 'vendor_id': widget.vendor!['vendor_id'],
        ...t,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _err(e, 'Could not save vendor.');
        });
      }
    }
  }

  Widget _field(String key, String label, {String? hint, bool required = false, TextInputType? keyboard, bool digits = false, int? max}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text.rich(TextSpan(text: label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _kText), children: [
              if (required) const TextSpan(text: ' *', style: TextStyle(color: Color(0xFFE53E3E))),
            ])),
          ),
          TextField(
            controller: _fields[key],
            keyboardType: keyboard,
            textCapitalization: key == 'email' ? TextCapitalization.none : TextCapitalization.sentences,
            inputFormatters: [
              if (digits) FilteringTextInputFormatter.digitsOnly,
              if (digits) LengthLimitingTextInputFormatter(10),
              if (max != null) LengthLimitingTextInputFormatter(max),
            ],
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(fontSize: 13, color: _kMuted),
              isDense: true,
              filled: true,
              fillColor: const Color(0xFFFAFBFD),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _kLine)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _kPrimary)),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
              child: Row(children: [
                Expanded(
                  child: Text(widget.vendor == null ? 'Add vendor' : 'Edit vendor',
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
                  _field('name', 'Shop / business name', hint: 'e.g. Sai Electricals', required: true, max: 100),
                  _field('contact', 'Contact person', hint: 'Who you speak to there', max: 100),
                  _field('phone', 'Phone', hint: '10-digit mobile', keyboard: TextInputType.phone, digits: true),
                  _field('alt_phone', 'Alternate phone', hint: '10-digit mobile (optional)', keyboard: TextInputType.phone, digits: true),
                  _field('email', 'Email', keyboard: TextInputType.emailAddress, max: 100),
                  _field('specialty', 'Specialty', max: 100),
                  _field('notes', 'Notes', max: 500),
                  if (_error != null) Text(_error!, style: const TextStyle(color: Color(0xFFE53E3E), fontSize: 12.5)),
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
          ]),
        ),
      );
}
