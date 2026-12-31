// Clinic medicine stock — doctor and receptionist manage it together.
// Balance = sum of every stock change (purchase, given on a prescription,
// adjustment) and may go negative. Online only: each change carries a
// client_uuid, so a retried save is recorded once.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/core/network/network_errors.dart';
import 'package:qless/domain/models/clinic_stock.dart';
import 'package:qless/domain/models/medicine.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';

const _primary   = Color(0xFF26C6B0);
const _primaryLt = Color(0xFFD9F5F1);
const _text      = Color(0xFF2D3748);
const _textSub   = Color(0xFF718096);
const _textMuted = Color(0xFFA0AEC0);
const _border    = Color(0xFFEDF2F7);
const _bg        = Color(0xFFF7F8FA);
const _green     = Color(0xFF276749);
const _greenLt   = Color(0xFFDCFCE7);
const _amber     = Color(0xFF975A16);
const _amberLt   = Color(0xFFFEF3C7);
const _red       = Color(0xFFC53030);
const _redLt     = Color(0xFFFEE2E2);

const _units = ['tablet', 'capsule', 'strip', 'bottle', 'vial', 'ampoule', 'tube', 'sachet', 'piece', 'ml'];

// An expiry date is good through that whole day: expired from the next day on.
int _daysLeft(DateTime exp) {
  final n = DateTime.now();
  return DateTime(exp.year, exp.month, exp.day).difference(DateTime(n.year, n.month, n.day)).inDays;
}

bool _expired(DateTime exp) => _daysLeft(exp) < 0;

String _fmt(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

/// Random v4 UUID — dedupes a stock change sent twice.
String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Latest changes for one medicine at one clinic.
final _movementsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, (String, int)>((ref, key) async {
  final raw = await ref.read(apiServiceProvider).getStockMovements(key.$1, key.$2) as Map<String, dynamic>;
  return (raw['data'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
});

/// Purchase bills, one row each (newest first), for a period (null = all time).
final _billsProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, (String, String?, String?)>((ref, k) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/stock/${k.$1}/bills', queryParameters: {
    if (k.$2 != null) 'from': k.$2,
    if (k.$3 != null) 'to': k.$3,
  });
  return ((res.data as Map)['data'] as List? ?? const []).cast<Map<String, dynamic>>();
});

/// Supplier names the clinic has used, for the Vendor suggestions.
final _vendorsProvider = FutureProvider.autoDispose.family<List<String>, String>((ref, clinicId) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/stock/$clinicId/vendors');
  return ((res.data as Map)['data'] as List? ?? const []).cast<String>();
});

/// Batches of one medicine with what is left (oldest expiry first).
final _batchesProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, (String, int)>((ref, key) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/stock/${key.$1}/batches', queryParameters: {'medicine_id': key.$2});
  return ((res.data as Map)['data'] as List? ?? const []).cast<Map<String, dynamic>>();
});

/// Batches that have expired or expire within 90 days, with stock left.
final _expiringProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, clinicId) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/stock/$clinicId/expiring');
  return ((res.data as Map)['data'] as List? ?? const []).cast<Map<String, dynamic>>();
});

// ════════════════════════════════════════════════════════════════════
//  Entry row on the Medicines page: "Clinic stock · 3 low"
// ════════════════════════════════════════════════════════════════════
class ClinicStockEntry extends ConsumerWidget {
  const ClinicStockEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId));
    final stock = ref.watch(clinicStockProvider(clinicId)).valueOrNull ?? const {};
    final low = stock.values.where((s) => s.isLow || s.balance <= 0).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      child: Material(
        color: _primaryLt,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ClinicStockPage())),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              const Icon(Icons.inventory_2_outlined, color: _primary, size: 18),
              const SizedBox(width: 10),
              const Expanded(child: Text('Clinic stock',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _text))),
              if (low > 0)
                _Badge('$low low', _amberLt, _amber)
              else if (stock.isNotEmpty)
                _Badge('${stock.length} items', Colors.white, _textSub),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded, color: _textSub, size: 20),
            ]),
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════
//  Stock page
// ════════════════════════════════════════════════════════════════════
class ClinicStockPage extends ConsumerStatefulWidget {
  const ClinicStockPage({super.key});

  @override
  ConsumerState<ClinicStockPage> createState() => _ClinicStockPageState();
}

class _ClinicStockPageState extends ConsumerState<ClinicStockPage> {
  final _search = TextEditingController();
  bool _lowOnly = false;

  @override
  void initState() {
    super.initState();
    // The Medicines tab keeps this provider alive; prescriptions saved since
    // then changed the balances.
    Future.microtask(() => ref.invalidate(clinicStockProvider(ref.read(doctorLoginViewModelProvider).clinicId)));
  }

  @override
  void dispose() { _search.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId));
    final async = ref.watch(clinicStockProvider(clinicId));

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Clinic stock', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _text)),
        actions: [
          if (clinicId != null)
            TextButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _PurchasesPage(clinicId: clinicId))),
              icon: const Icon(Icons.receipt_long_outlined, size: 18),
              label: const Text('Purchases'),
            ),
        ],
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: _text,
        elevation: 0,
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1, color: _border)),
      ),
      floatingActionButton: clinicId == null ? null : FloatingActionButton.extended(
        onPressed: () => _addStock(clinicId),
        backgroundColor: _primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Purchase bill', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: clinicId == null
          ? const _Empty(icon: Icons.store_outlined, text: 'Select a clinic first')
          : Column(children: [
              _ExpiryBanner(clinicId: clinicId),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: Row(children: [
                  Expanded(child: TextField(textCapitalization: TextCapitalization.sentences, 
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: _deco('Search stock…').copyWith(
                      prefixIcon: const Icon(Icons.search_rounded, size: 18, color: _textMuted)),
                  )),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: const Text('Low', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    selected: _lowOnly,
                    onSelected: (v) => setState(() => _lowOnly = v),
                    selectedColor: _amberLt,
                    checkmarkColor: _amber,
                    side: const BorderSide(color: _border),
                  ),
                ]),
              ),
              Expanded(child: async.when(
                loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
                error: (_, __) => const _Empty(icon: Icons.cloud_off_rounded, text: 'Could not load stock'),
                data: (stock) {
                  final q = _search.text.trim().toLowerCase();
                  final items = stock.values.where((s) =>
                      (!_lowOnly || s.isLow || s.balance <= 0) &&
                      (q.isEmpty || (s.medicineName ?? '').toLowerCase().contains(q))).toList()
                    ..sort((a, b) => (a.medicineName ?? '').toLowerCase().compareTo((b.medicineName ?? '').toLowerCase()));
                  return RefreshIndicator(
                    color: _primary,
                    onRefresh: () => ref.refresh(clinicStockProvider(clinicId).future),
                    child: items.isEmpty
                        ? ListView(children: [
                            SizedBox(height: 300, child: _Empty(
                              icon: Icons.inventory_2_outlined,
                              text: stock.isEmpty ? 'No stock yet — tap "Add stock"' : 'Nothing matches',
                            )),
                          ])
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(12, 6, 12, 90),
                            itemCount: items.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 6),
                            itemBuilder: (_, i) => _StockTile(
                              item: items[i],
                              onTap: () => _openItem(clinicId, items[i]),
                            ),
                          ),
                  );
                },
              )),
            ]),
    );
  }

  // One supplier bill with several medicines (a single medicine: open it, then Purchase).
  Future<void> _addStock(String clinicId) async {
    final saved = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => _PurchaseBillPage(clinicId: clinicId)));
    if (saved == true) {
      ref.invalidate(clinicStockProvider(clinicId));
      ref.invalidate(_expiringProvider(clinicId));
    }
  }

  // ✎ on a purchase: the whole bill opens again, every field editable.
  Future<void> _editBill(String clinicId, int medicineId, int movementId) async {
    final saved = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => _PurchaseBillPage(clinicId: clinicId, editMovementId: movementId)));
    if (saved == true) {
      ref.invalidate(clinicStockProvider(clinicId));
      _refresh(clinicId, medicineId);
    }
  }

  Future<void> _openItem(String clinicId, ClinicStockItem item) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
        builder: (sheet) => _ItemSheet(
          clinicId: clinicId,
          item: item,
          onEdit: (m) async {
            Navigator.pop(sheet);
            await _editBill(clinicId, item.medicineId, (m['movement_id'] as num).toInt());
          },
          onAction: (mode) async {
            Navigator.pop(sheet);
            if (mode == null) {
              await _settings(clinicId, item);
            } else {
              await _change(clinicId, item, mode);
            }
          },
        ),
      );

  Future<void> _change(String clinicId, ClinicStockItem item, _Mode mode) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ChangeDialog(clinicId: clinicId, item: item, mode: mode),
    );
    if (saved == true) _refresh(clinicId, item.medicineId);
  }

  Future<void> _settings(String clinicId, ClinicStockItem item) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SettingsDialog(clinicId: clinicId, item: item),
    );
    if (saved == true) _refresh(clinicId, item.medicineId);
  }

  void _refresh(String clinicId, int medicineId) {
    ref.invalidate(clinicStockProvider(clinicId));
    ref.invalidate(_movementsProvider((clinicId, medicineId)));
    ref.invalidate(_batchesProvider((clinicId, medicineId)));
    ref.invalidate(_expiringProvider(clinicId));
    ref.invalidate(_vendorsProvider(clinicId));
  }
}

// ════════════════════════════════════════════════════════════════════
//  Pieces
// ════════════════════════════════════════════════════════════════════
class _StockTile extends StatelessWidget {
  final ClinicStockItem item;
  final VoidCallback onTap;
  const _StockTile({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg) = item.balance <= 0
        ? (_redLt, _red)
        : item.isLow ? (_amberLt, _amber) : (_greenLt, _green);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: _border)),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.medicineName ?? 'Medicine', overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _text)),
              const SizedBox(height: 2),
              Text([
                if (item.salePrice != null) '₹${_fmt(item.salePrice!)} / ${item.unit ?? 'unit'}',
                if (item.reorderLevel != null) 'reorder at ${_fmt(item.reorderLevel!)}',
              ].join(' · ').ifEmpty('Tap to set price and reorder level'),
                  style: const TextStyle(fontSize: 11, color: _textSub)),
            ])),
            const SizedBox(width: 8),
            Container(
              constraints: const BoxConstraints(minWidth: 56),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
              child: Column(children: [
                Text(_fmt(item.balance), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: fg)),
                if (item.unit != null) Text(item.unit!, style: TextStyle(fontSize: 9.5, color: fg)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

enum _Mode { purchase, remove, count }

class _ItemSheet extends ConsumerWidget {
  final String clinicId;
  final ClinicStockItem item;
  final ValueChanged<_Mode?> onAction; // null = settings
  final ValueChanged<Map<String, dynamic>> onEdit; // a purchase row tapped in History
  const _ItemSheet({required this.clinicId, required this.item, required this.onAction, required this.onEdit});

  static const _reasonLabel = {
    'purchase': 'Purchase', 'dispense': 'Given', 'administer': 'Injected',
    'adjust': 'Adjusted', 'return': 'Returned',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(_movementsProvider((clinicId, item.medicineId)));
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (_, scroll) => ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 10, 16, 24), children: [
        Center(child: Container(width: 36, height: 4,
            decoration: BoxDecoration(color: _border, borderRadius: BorderRadius.circular(2)))),
        const SizedBox(height: 12),
        Text(item.medicineName ?? 'Medicine', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _text)),
        const SizedBox(height: 2),
        Text('In stock: ${_fmt(item.balance)} ${item.unit ?? ''}',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: item.balance <= 0 ? _red : _textSub)),
        ref.watch(_batchesProvider((clinicId, item.medicineId))).maybeWhen(
          data: _nextExpiry,
          orElse: () => const SizedBox.shrink(),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _action(Icons.add_shopping_cart_rounded, 'Add stock', () => onAction(_Mode.purchase)),
          _action(Icons.remove_circle_outline_rounded, 'Remove', () => onAction(_Mode.remove)),
          _action(Icons.edit_outlined, 'Edit', () => onAction(null)),
        ]),
        const SizedBox(height: 18),
        const Text('Stock in and out', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _textSub)),
        const SizedBox(height: 6),
        history.when(
          loading: () => const Padding(padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator(color: _primary))),
          error: (e, _) => Text(errorMessage(e), style: const TextStyle(fontSize: 12, color: _red)),
          data: (all) {
            // an edited purchase shows once, as its newest version (the old row and the row
            // that cancelled it are hidden)
            final rows = all.where((m) => m['reversed'] != 1 && m['reversed'] != true && m['reverses_id'] == null).toList();
            final got = rows.where((m) => m['reason'] == 'purchase')
                .fold<num>(0, (t, m) => t + (num.tryParse('${m['qty']}') ?? 0));
            final used = got - item.balance; // everything that left (given, removed, edited away)
            return rows.isEmpty
                ? const Text('No stock yet', style: TextStyle(fontSize: 12, color: _textMuted))
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (used > 0)
                      Padding(padding: const EdgeInsets.only(bottom: 4),
                          child: Text('Received ${_fmt(got)} · Used ${_fmt(used)} · In stock ${_fmt(item.balance)}',
                              style: const TextStyle(fontSize: 11.5, color: _textMuted))),
                    for (final m in rows) _historyRow(m),
                  ]);
          },
        ),
      ]),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback onTap) => ActionChip(
        avatar: Icon(icon, size: 16, color: _primary),
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _text)),
        onPressed: onTap,
        backgroundColor: _bg,
        side: const BorderSide(color: _border),
      );

  // The earliest expiry among batches that still have stock (none dated: nothing shown).
  Widget _nextExpiry(List<Map<String, dynamic>> rows) {
    DateTime? next;
    for (final b in rows) {
      final left = num.tryParse('${b['remaining']}') ?? 0;
      final exp = DateTime.tryParse('${b['expiry_date']}');
      if (left > 0 && exp != null && (next == null || exp.isBefore(next))) next = exp;
    }
    if (next == null) return const SizedBox.shrink();
    final expired = _expired(next);
    final soon = !expired && _daysLeft(next) <= 30;
    final color = expired ? _red : soon ? _amber : _textSub;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text('Next expiry: ${DateFormat('d MMM yyyy').format(next)}${expired ? ' (expired)' : soon ? ' (soon)' : ''}',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
    );
  }

  Widget _historyRow(Map<String, dynamic> m) {
    final qty = num.tryParse('${m['qty']}') ?? 0;
    final at = DateTime.tryParse('${m['created_at']}');
    final who = m['created_by_name'] as String?;
    final exp = DateTime.tryParse('${m['expiry_date']}');
    final edited = m['reversed'] == 1 || m['reversed'] == true;
    final detail = [
      if (at != null) DateFormat('d MMM, h:mm a').format(at),
      if (m['batch_no'] is String) 'Batch ${m['batch_no']}',
      if (exp != null) 'Exp ${DateFormat('d MMM yyyy').format(exp)}${_expired(exp) ? ' (expired)' : ''}',
      if (m['vendor'] is String) m['vendor'],
      if (who != null && who.isNotEmpty) who,
      if (m['note'] is String && (m['note'] as String).isNotEmpty) m['note'],
      if (m['prescription_id'] != null) 'Rx #${m['prescription_id']}',
      if (edited) 'edited, see the newer entry',
    ].join(' · ');
    final bill = num.tryParse('${m['bill_amount']}');
    final paid = num.tryParse('${m['paid_amount']}') ?? 0;
    final due = bill == null ? 0 : bill - paid;
    final isPurchase = m['reason'] == 'purchase' && !edited;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        SizedBox(width: 56, child: Text('${qty > 0 ? '+' : ''}${_fmt(qty)}',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: qty > 0 ? _green : _red))),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_reasonLabel[m['reason']] ?? '${m['reason']}',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _text)),
          if (detail.isNotEmpty) Text(detail, style: const TextStyle(fontSize: 11, color: _textMuted)),
          if (bill != null)
            Text(due <= 0 ? 'Bill ₹${_fmt(bill)} · Paid' : paid > 0 ? 'Bill ₹${_fmt(bill)} · Paid ₹${_fmt(paid)} · Due ₹${_fmt(due)}'
                    : 'Bill ₹${_fmt(bill)} · Unpaid',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: due <= 0 ? _green : _amber)),
        ])),
        if (isPurchase) const Icon(Icons.edit_outlined, size: 15, color: _textMuted),
      ]),
    );
    return isPurchase ? InkWell(onTap: () => onEdit(m), child: row) : row;
  }
}

class _MedicinePicker extends StatefulWidget {
  final List<Medicine> medicines;
  const _MedicinePicker({required this.medicines});

  @override
  State<_MedicinePicker> createState() => _MedicinePickerState();
}

class _MedicinePickerState extends State<_MedicinePicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = widget.medicines
        .where((m) => m.displayName.toLowerCase().contains(_q.toLowerCase()))
        .toList()
      ..sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(textCapitalization: TextCapitalization.sentences, 
              autofocus: true,
              onChanged: (v) => setState(() => _q = v.trim()),
              decoration: _deco('Search your medicines…').copyWith(
                  prefixIcon: const Icon(Icons.search_rounded, size: 18, color: _textMuted)),
            ),
          ),
          Expanded(child: list.isEmpty
              ? const _Empty(icon: Icons.medication_outlined, text: 'Add the medicine to your list first')
              : ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: _border),
                  itemBuilder: (_, i) => ListTile(
                    dense: true,
                    title: Text(list[i].displayName, style: const TextStyle(fontSize: 13, color: _text)),
                    subtitle: list[i].medTypeName == null ? null
                        : Text(list[i].medTypeName!, style: const TextStyle(fontSize: 11, color: _textMuted)),
                    onTap: () => Navigator.pop(context, list[i]),
                  ),
                )),
        ]),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════
//  Dialogs
// ════════════════════════════════════════════════════════════════════
class _ChangeDialog extends ConsumerStatefulWidget {
  final String clinicId;
  final ClinicStockItem item;
  final _Mode mode;
  const _ChangeDialog({required this.clinicId, required this.item, required this.mode});

  @override
  ConsumerState<_ChangeDialog> createState() => _ChangeDialogState();
}

class _ChangeDialogState extends ConsumerState<_ChangeDialog> {
  final _qty = TextEditingController();
  final _cost = TextEditingController();
  final _note = TextEditingController();
  final _batch = TextEditingController();
  final _vendor = TextEditingController();
  final _paid = TextEditingController();
  final _vendorFocus = FocusNode();
  String _payment = 'unpaid';
  bool _more = false; // price, batch, expiry, vendor, payment stay folded until asked for
  DateTime? _expiry;
  final _clientUuid = _uuid(); // one per dialog: a retried save is recorded once
  String _why = 'Expired';
  String? _error;
  bool _saving = false;

  static const _removeReasons = ['Expired', 'Damaged', 'Lost', 'Returned to supplier', 'Other'];

  @override
  void dispose() {
    _qty.dispose(); _cost.dispose(); _note.dispose(); _batch.dispose(); _vendor.dispose(); _paid.dispose(); _vendorFocus.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _cost.addListener(() => setState(() {})); // the payment chips appear once there is a price
  }

  double get _unitCost => double.tryParse(_cost.text.trim()) ?? 0;

  // A purchase from a named vendor at a known price is also a bill to that vendor.
  bool get _billed => widget.mode == _Mode.purchase && _vendor.text.trim().isNotEmpty && _unitCost > 0;

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _expiry ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 15),
    );
    if (d != null) setState(() => _expiry = d);
  }

  String get _title => switch (widget.mode) {
        _Mode.purchase => 'Add stock',
        _Mode.remove   => 'Remove from stock',
        _Mode.count    => 'Set actual count',
      };

  Future<void> _save() async {
    final n = double.tryParse(_qty.text.trim());
    final count = widget.mode == _Mode.count;
    if (n == null || n < 0 || (!count && n == 0)) {
      setState(() => _error = count ? 'Enter the count on the shelf' : 'Enter a quantity');
      return;
    }
    // "Set count" records the difference from what the app thinks is there
    final qty = switch (widget.mode) {
      _Mode.purchase => n,
      _Mode.remove   => -n,
      _Mode.count    => n - widget.item.balance,
    };
    if (qty == 0) { Navigator.pop(context, false); return; }

    final note = _note.text.trim();
    if (_billed && _payment == 'partial') {
      final bill = n * double.parse(_cost.text.trim());
      final p = double.tryParse(_paid.text.trim()) ?? 0;
      if (!(p > 0 && p < bill)) {
        setState(() => _error = 'Amount paid must be more than 0 and less than ₹${_fmt(bill)}');
        return;
      }
    }
    setState(() { _saving = true; _error = null; });
    try {
      await ref.read(apiServiceProvider).addStockMovement({
        'client_uuid': _clientUuid,
        'clinic_id':   widget.clinicId,
        'medicine_id': widget.item.medicineId,
        'qty':         qty,
        'reason':      widget.mode == _Mode.purchase ? 'purchase' : 'adjust',
        if (widget.mode == _Mode.purchase && _cost.text.trim().isNotEmpty)
          'unit_cost': double.tryParse(_cost.text.trim()),
        if (widget.mode == _Mode.purchase && _batch.text.trim().isNotEmpty) 'batch_no': _batch.text.trim(),
        if (widget.mode == _Mode.purchase && _expiry != null) 'expiry_date': DateFormat('yyyy-MM-dd').format(_expiry!),
        if (widget.mode == _Mode.purchase && _vendor.text.trim().isNotEmpty) 'vendor': _vendor.text.trim(),
        if (_billed) 'payment_status': _payment,
        if (_billed && _payment == 'partial') 'amount_paid': double.parse(_paid.text.trim()),
        'note': switch (widget.mode) {
          _Mode.remove => [_why, if (note.isNotEmpty) note].join(': '),
          _Mode.count  => ['Stock count', if (note.isNotEmpty) note].join(': '),
          _            => note.isEmpty ? null : note,
        },
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = errorMessage(e); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.item.unit ?? 'units';
    if (widget.mode == _Mode.purchase) ref.watch(_vendorsProvider(widget.clinicId)); // load the suggestions
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(_title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _text)),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${widget.item.medicineName ?? ''} — now ${_fmt(widget.item.balance)} $unit',
            style: const TextStyle(fontSize: 12, color: _textSub)),
        const SizedBox(height: 14),
        _field(_qty, widget.mode == _Mode.count ? 'Count on shelf ($unit)' : 'Quantity ($unit)', autofocus: true),
        if (widget.mode == _Mode.purchase)
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(
            onPressed: () => setState(() => _more = !_more),
            icon: Icon(_more ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
            label: Text(_more ? 'Fewer details' : 'More details (price, expiry, vendor)', style: const TextStyle(fontSize: 12.5)),
          )),
        if (widget.mode == _Mode.purchase && _more) ...[
          const SizedBox(height: 10),
          _field(_cost, 'Purchase price per unit (₹, optional)'),
          const SizedBox(height: 10),
          TextField(textCapitalization: TextCapitalization.sentences, controller: _batch, maxLength: 50, decoration: _deco('Batch no (optional)')),
          InkWell(
            onTap: _pickExpiry,
            child: InputDecorator(
              decoration: _deco('Expiry date (optional)').copyWith(
                suffixIcon: _expiry == null ? const Icon(Icons.event_rounded, size: 18)
                    : IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => setState(() => _expiry = null)),
              ),
              child: Text(_expiry == null ? '' : DateFormat('d MMM yyyy').format(_expiry!), style: const TextStyle(fontSize: 14)),
            ),
          ),
          const SizedBox(height: 10),
          RawAutocomplete<String>(
            textEditingController: _vendor,
            focusNode: _vendorFocus,
            optionsBuilder: (v) {
              final q = v.text.trim().toLowerCase();
              final all = ref.read(_vendorsProvider(widget.clinicId)).valueOrNull ?? const <String>[];
              return q.isEmpty ? all : all.where((s) => s.toLowerCase().contains(q));
            },
            onSelected: (_) => setState(() {}),
            fieldViewBuilder: (_, c, f, __) => TextField(textCapitalization: TextCapitalization.sentences, 
              controller: c, focusNode: f, maxLength: 100,
              onChanged: (_) => setState(() {}),
              decoration: _deco('Vendor (optional)'),
            ),
            optionsViewBuilder: (_, onSel, opts) => Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180, maxWidth: 280),
                  child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
                    for (final o in opts) ListTile(dense: true, title: Text(o, style: const TextStyle(fontSize: 13)), onTap: () => onSel(o)),
                  ]),
                ),
              ),
            ),
          ),
          if (_billed) ...[
            const SizedBox(height: 4),
            Wrap(spacing: 8, children: [
              for (final (k, l) in const [('paid', 'Paid'), ('partial', 'Partial'), ('unpaid', 'Unpaid')])
                ChoiceChip(label: Text(l, style: const TextStyle(fontSize: 12)), selected: _payment == k,
                    onSelected: (_) => setState(() => _payment = k)),
            ]),
            if (_payment == 'partial') ...[
              const SizedBox(height: 10),
              _field(_paid, 'Amount paid now (₹)'),
            ],
          ],
        ],
        if (widget.mode == _Mode.remove) ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _why,
            items: [for (final r in _removeReasons) DropdownMenuItem(value: r, child: Text(r, style: const TextStyle(fontSize: 13)))],
            onChanged: (v) => setState(() => _why = v ?? _why),
            decoration: _deco('Reason'),
            dropdownColor: Colors.white,
          ),
        ],
        const SizedBox(height: 10),
        TextField(textCapitalization: TextCapitalization.sentences, controller: _note, maxLength: 150, decoration: _deco('Note (optional)')),
        if (_error != null) Text(_error!, style: const TextStyle(fontSize: 12, color: _red)),
      ])),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('Cancel', style: TextStyle(color: _textSub))),
        FilledButton(
          onPressed: _saving ? null : _save,
          style: FilledButton.styleFrom(backgroundColor: _primary),
          child: _saving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Save'),
        ),
      ],
    );
  }
}

class _SettingsDialog extends ConsumerStatefulWidget {
  final String clinicId;
  final ClinicStockItem item;
  const _SettingsDialog({required this.clinicId, required this.item});

  @override
  ConsumerState<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<_SettingsDialog> {
  late final _price = TextEditingController(text: widget.item.salePrice == null ? '' : _fmt(widget.item.salePrice!));
  late final _reorder = TextEditingController(text: widget.item.reorderLevel == null ? '' : _fmt(widget.item.reorderLevel!));
  late final _qty = TextEditingController(text: _fmt(widget.item.balance));
  final _clientUuid = _uuid(); // a retried save records the stock change once
  late String? _unit = widget.item.unit;
  String? _error;
  bool _saving = false;

  @override
  void dispose() { _qty.dispose(); _price.dispose(); _reorder.dispose(); super.dispose(); }

  Future<void> _save() async {
    setState(() { _saving = true; _error = null; });
    try {
      await ref.read(apiServiceProvider).saveStockItem({
        'clinic_id':     widget.clinicId,
        'medicine_id':   widget.item.medicineId,
        'unit':          _unit,
        'reorder_level': double.tryParse(_reorder.text.trim()),
        'sale_price':    double.tryParse(_price.text.trim()),
      });
      // a changed quantity is saved as an adjustment for the difference (history keeps it)
      final qty = double.tryParse(_qty.text.trim());
      final diff = qty == null ? 0 : qty - widget.item.balance;
      if (diff.abs() >= 0.005) {
        await ref.read(apiServiceProvider).addStockMovement({
          'client_uuid': _clientUuid,
          'clinic_id':   widget.clinicId,
          'medicine_id': widget.item.medicineId,
          'qty':         double.parse(diff.toStringAsFixed(2)),
          'reason':      'adjust',
          'note':        'Quantity edited',
        });
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = errorMessage(e); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final units = {..._units, if (_unit != null) _unit!}.toList();
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Edit medicine', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _text)),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.item.medicineName ?? '', style: const TextStyle(fontSize: 12, color: _textSub)),
        const SizedBox(height: 14),
        _field(_qty, 'Quantity in stock'),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _unit,
          items: [for (final u in units) DropdownMenuItem(value: u, child: Text(u, style: const TextStyle(fontSize: 13)))],
          onChanged: (v) => setState(() => _unit = v),
          decoration: _deco('Counted in'),
          dropdownColor: Colors.white,
        ),
        const SizedBox(height: 10),
        _field(_price, 'Price to patient per unit (₹)'),
        const SizedBox(height: 10),
        _field(_reorder, 'Warn when stock is at or below'),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: const TextStyle(fontSize: 12, color: _red))),
      ])),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('Cancel', style: TextStyle(color: _textSub))),
        FilledButton(
          onPressed: _saving ? null : _save,
          style: FilledButton.styleFrom(backgroundColor: _primary),
          child: _saving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Save'),
        ),
      ],
    );
  }
}

// ════════════════════════════════════════════════════════════════════
//  Small shared bits
// ════════════════════════════════════════════════════════════════════
Widget _field(TextEditingController c, String label, {bool autofocus = false}) => TextField(
      controller: c,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
      decoration: _deco(label),
    );

InputDecoration _deco(String label) => InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(fontSize: 12.5, color: _textSub),
      isDense: true,
      filled: true,
      fillColor: _bg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _primary, width: 1.5)),
    );

class _Badge extends StatelessWidget {
  final String text;
  final Color bg, fg;
  const _Badge(this.text, this.bg, this.fg);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
      );
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Empty({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 36, color: _textMuted),
        const SizedBox(height: 8),
        Text(text, style: const TextStyle(fontSize: 13, color: _textSub)),
      ]));
}

// ════════════════════════════════════════════════════════════════════
//  Purchase bill: one supplier invoice, several medicines
// ════════════════════════════════════════════════════════════════════
class _BillLine {
  int? medId;
  String? medName;
  final qty = TextEditingController();
  final price = TextEditingController();
  final batch = TextEditingController();
  DateTime? expiry;
  bool more = false;

  double get amount => (double.tryParse(qty.text.trim()) ?? 0) * (double.tryParse(price.text.trim()) ?? 0);
  bool get isEmpty => medId == null && qty.text.trim().isEmpty && price.text.trim().isEmpty && batch.text.trim().isEmpty;
  void dispose() { qty.dispose(); price.dispose(); batch.dispose(); }
}

class _PurchaseBillPage extends ConsumerStatefulWidget {
  final String clinicId;
  final int? editMovementId; // set: open that purchase's bill for editing
  const _PurchaseBillPage({required this.clinicId, this.editMovementId});

  @override
  ConsumerState<_PurchaseBillPage> createState() => _PurchaseBillPageState();
}

class _PurchaseBillPageState extends ConsumerState<_PurchaseBillPage> {
  final _vendor = TextEditingController();
  final _vendorFocus = FocusNode();
  final _invoice = TextEditingController();
  final _paid = TextEditingController();
  final _lines = <_BillLine>[_BillLine()];
  final _billId = _uuid(); // one per page: a retried save is recorded once
  String _payment = 'unpaid';
  String _mode = 'cash';
  bool _billMore = false; // vendor, invoice no and date stay folded until asked for
  bool _loading = false;
  num _paidBefore = 0; // payments already saved on the bill being edited
  bool get _editing => widget.editMovementId != null;

  @override
  void initState() {
    super.initState();
    if (_editing) { _loading = true; _load(); }
  }

  Future<void> _load() async {
    try {
      final dio = await ref.read(dioProvider.future);
      final res = await dio.get('doctor/stock/${widget.clinicId}/purchase', queryParameters: {'movement_id': widget.editMovementId});
      final d = (res.data as Map)['data'] as Map<String, dynamic>;
      if (d['reversed'] == true) throw 'This purchase was already edited. Open the newer entry.';
      _vendor.text = d['vendor'] as String? ?? '';
      _invoice.text = d['invoice_no'] as String? ?? '';
      _date = DateTime.tryParse('${d['bill_date']}') ?? _date;
      final bill = num.tryParse('${d['bill_amount']}');
      final paid = num.tryParse('${d['paid_amount']}') ?? 0;
      _paidBefore = paid;
      if (bill != null) {
        _payment = paid <= 0 ? 'unpaid' : paid >= bill ? 'paid' : 'partial';
        if (_payment == 'partial') _paid.text = _fmt(paid);
      }
      for (final l in _lines) { l.dispose(); }
      _lines.clear();
      for (final m in (d['lines'] as List).cast<Map<String, dynamic>>()) {
        final l = _BillLine()
          ..medId = (m['medicine_id'] as num).toInt()
          ..medName = m['medicine_name'] as String?
          ..more = true;
        l.qty.text = _fmt(num.parse('${m['qty']}'));
        if (m['unit_cost'] != null) l.price.text = _fmt(num.parse('${m['unit_cost']}'));
        l.batch.text = m['batch_no'] as String? ?? '';
        l.expiry = DateTime.tryParse('${m['expiry_date']}');
        _lines.add(l);
      }
      _billMore = true;
    } catch (e) {
      _error = errorMessage(e);
    }
    if (mounted) setState(() => _loading = false);
  }
  DateTime _date = DateTime.now();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _vendor.dispose(); _vendorFocus.dispose(); _invoice.dispose(); _paid.dispose();
    for (final l in _lines) { l.dispose(); }
    super.dispose();
  }

  double get _total => _lines.fold(0.0, (s, l) => s + ((double.tryParse(l.price.text.trim()) ?? 0) > 0 ? l.amount : 0));
  bool get _billed => _vendor.text.trim().isNotEmpty && _total > 0;

  Future<void> _pickMedicine(_BillLine l) async {
    final meds = ref.read(doctorLoginViewModelProvider).medicines?.valueOrNull ?? const <Medicine>[];
    final picked = await showModalBottomSheet<Medicine>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => _MedicinePicker(medicines: meds),
    );
    if (picked?.medicineId != null) setState(() { l.medId = picked!.medicineId; l.medName = picked.displayName; });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context, initialDate: _date, firstDate: DateTime(now.year - 1), lastDate: now);
    if (d != null) setState(() => _date = d);
  }

  Future<void> _pickExpiry(_BillLine l) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: l.expiry ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 15),
    );
    if (d != null) setState(() => l.expiry = d);
  }

  Future<void> _save() async {
    final used = _lines.where((l) => !l.isEmpty).toList();
    if (used.isEmpty) { setState(() => _error = 'Add at least one medicine'); return; }
    for (final (i, l) in used.indexed) {
      if (l.medId == null) { setState(() => _error = 'Medicine ${i + 1}: choose the medicine'); return; }
      if (!((double.tryParse(l.qty.text.trim()) ?? 0) > 0)) { setState(() => _error = 'Medicine ${i + 1}: enter a quantity'); return; }
    }
    if (_billed && _payment == 'partial') {
      final p = double.tryParse(_paid.text.trim()) ?? 0;
      if (!(p > 0 && p < _total)) {
        setState(() => _error = 'Amount paid must be more than 0 and less than ₹${_fmt(_total)}');
        return;
      }
    }
    setState(() { _saving = true; _error = null; });
    try {
      final dio = await ref.read(dioProvider.future);
      final data = {
        'clinic_id': widget.clinicId,
        'bill_group': _billId,
        'bill_date': DateFormat('yyyy-MM-dd').format(_date),
        if (_billed && _payment != 'unpaid') 'payment_mode': _mode,
        if (_vendor.text.trim().isNotEmpty) 'vendor': _vendor.text.trim(),
        if (_invoice.text.trim().isNotEmpty) 'invoice_no': _invoice.text.trim(),
        if (_billed) 'payment_status': _payment,
        if (_billed && _payment == 'partial') 'amount_paid': double.parse(_paid.text.trim()),
        'lines': [
          for (final l in used)
            {
              'medicine_id': l.medId,
              'qty': double.parse(l.qty.text.trim()),
              if (l.price.text.trim().isNotEmpty) 'unit_cost': double.tryParse(l.price.text.trim()),
              if (l.batch.text.trim().isNotEmpty) 'batch_no': l.batch.text.trim(),
              if (l.expiry != null) 'expiry_date': DateFormat('yyyy-MM-dd').format(l.expiry!),
            },
        ],
      };
      if (_editing) {
        await dio.put('doctor/stock/purchase', data: {...data, 'replaces': widget.editMovementId});
      } else {
        await dio.post('doctor/stock/purchase', data: data);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = errorMessage(e); });
    }
  }

  Widget _num(TextEditingController c, String label) => TextField(
        controller: c,
        onChanged: (_) => setState(() {}),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
        decoration: _deco(label),
      );

  Widget _lineCard(int i, _BillLine l) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: InkWell(
              onTap: () => _pickMedicine(l),
              child: InputDecorator(
                decoration: _deco('Medicine ${i + 1}').copyWith(suffixIcon: const Icon(Icons.search_rounded, size: 18)),
                child: Text(l.medName ?? 'Choose medicine',
                    style: TextStyle(fontSize: 14, color: l.medId == null ? _textMuted : _text)),
              ),
            )),
            if (_lines.length > 1)
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded, size: 20, color: _red),
                onPressed: () => setState(() { _lines.removeAt(i).dispose(); }),
              ),
          ]),
          const SizedBox(height: 10),
          _num(l.qty, 'Quantity'),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(
            onPressed: () => setState(() => l.more = !l.more),
            icon: Icon(l.more ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
            label: Text(l.more ? 'Fewer details' : 'More details (price, expiry)', style: const TextStyle(fontSize: 12.5)),
          )),
          if (l.more) ...[
          _num(l.price, 'Price per unit (₹)'),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(textCapitalization: TextCapitalization.sentences, controller: l.batch, decoration: _deco('Batch no (optional)'))),
            const SizedBox(width: 10),
            Expanded(child: InkWell(
              onTap: () => _pickExpiry(l),
              child: InputDecorator(
                decoration: _deco('Expiry (optional)').copyWith(
                  suffixIcon: l.expiry == null ? const Icon(Icons.event_rounded, size: 18)
                      : IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => setState(() => l.expiry = null)),
                ),
                child: Text(l.expiry == null ? '' : DateFormat('d MMM yyyy').format(l.expiry!), style: const TextStyle(fontSize: 14)),
              ),
            )),
          ]),
          ],
          if (l.amount > 0)
            Padding(padding: const EdgeInsets.only(top: 8),
                child: Text('₹${_fmt(l.amount)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _textSub))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    ref.watch(_vendorsProvider(widget.clinicId)); // load the suggestions
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        title: Text(_editing ? 'Edit purchase bill' : 'Purchase bill', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        backgroundColor: Colors.white,
        foregroundColor: _text,
        elevation: 0,
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1, color: _border)),
      ),
      body: _loading ? const Center(child: CircularProgressIndicator(color: _primary)) : ListView(padding: const EdgeInsets.all(16), children: [
        Align(alignment: Alignment.centerLeft, child: TextButton.icon(
          onPressed: () => setState(() => _billMore = !_billMore),
          icon: Icon(_billMore ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
          label: Text(_billMore ? 'Fewer details' : 'Supplier & bill details (optional)', style: const TextStyle(fontSize: 12.5)),
        )),
        if (_billMore) ...[
        RawAutocomplete<String>(
          textEditingController: _vendor,
          focusNode: _vendorFocus,
          optionsBuilder: (v) {
            final q = v.text.trim().toLowerCase();
            final all = ref.read(_vendorsProvider(widget.clinicId)).valueOrNull ?? const <String>[];
            return q.isEmpty ? all : all.where((s) => s.toLowerCase().contains(q));
          },
          onSelected: (_) => setState(() {}),
          fieldViewBuilder: (_, c, f, __) => TextField(textCapitalization: TextCapitalization.sentences, 
            controller: c, focusNode: f, maxLength: 100,
            onChanged: (_) => setState(() {}),
            decoration: _deco('Vendor (optional)'),
          ),
          optionsViewBuilder: (_, onSel, opts) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200, maxWidth: 320),
                child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
                  for (final o in opts) ListTile(dense: true, title: Text(o, style: const TextStyle(fontSize: 13)), onTap: () => onSel(o)),
                ]),
              ),
            ),
          ),
        ),
        Row(children: [
          Expanded(child: TextField(textCapitalization: TextCapitalization.sentences, controller: _invoice, maxLength: 50, decoration: _deco('Invoice no (optional)'))),
          const SizedBox(width: 10),
          Expanded(child: InkWell(
            onTap: _pickDate,
            child: InputDecorator(
              decoration: _deco('Bill date').copyWith(suffixIcon: const Icon(Icons.event_rounded, size: 18)),
              child: Text(DateFormat('d MMM yyyy').format(_date), style: const TextStyle(fontSize: 14)),
            ),
          )),
        ]),
        ],
        const SizedBox(height: 14),
        for (final (i, l) in _lines.indexed) _lineCard(i, l),
        OutlinedButton.icon(
          onPressed: () => setState(() => _lines.add(_BillLine())),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add medicine'),
        ),
        const SizedBox(height: 16),
        Text('Total ₹${_fmt(_total)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _text)),
        if (_editing && _billed && _paidBefore > 0)
          Text('Paid so far ₹${_fmt(_paidBefore)} · Due ₹${_fmt((_total - _paidBefore).clamp(0, double.infinity))}',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _amber)),
        if (_billed) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final (k, lbl) in const [('paid', 'Paid'), ('partial', 'Partial'), ('unpaid', 'Unpaid')])
              ChoiceChip(label: Text(lbl, style: const TextStyle(fontSize: 12)), selected: _payment == k,
                  onSelected: (_) => setState(() => _payment = k)),
          ]),
          if (_payment == 'partial') ...[
            const SizedBox(height: 10),
            _num(_paid, _editing ? 'Total paid so far (₹)' : 'Amount paid now (₹)'),
          ],
          if (_payment != 'unpaid') ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              for (final (k, lbl) in const [('cash', 'Cash'), ('upi', 'UPI'), ('card', 'Card'), ('bank', 'Bank')])
                ChoiceChip(label: Text(lbl, style: const TextStyle(fontSize: 12)), selected: _mode == k,
                    onSelected: (_) => setState(() => _mode = k)),
            ]),
          ],
        ] else
          const Padding(padding: EdgeInsets.only(top: 6),
              child: Text('Add a vendor and prices to keep this as a bill you owe.', style: TextStyle(fontSize: 11.5, color: _textMuted))),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 10),
            child: Text(_error!, style: const TextStyle(fontSize: 12, color: _red))),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(backgroundColor: _primary, minimumSize: const Size.fromHeight(46)),
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(_editing ? 'Save changes' : 'Save purchase bill'),
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════
//  Purchases: every bill, one row each (like the purchase list in Vittam)
// ════════════════════════════════════════════════════════════════════
enum _PPeriod {
  thisMonth('This month'), lastMonth('Last month'), last3('Last 3 months'), all('All time'), custom('Custom range…');
  final String label;
  const _PPeriod(this.label);
}

class _PurchasesPage extends ConsumerStatefulWidget {
  final String clinicId;
  const _PurchasesPage({required this.clinicId});
  @override
  ConsumerState<_PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends ConsumerState<_PurchasesPage> {
  _PPeriod _period = _PPeriod.thisMonth;
  DateTimeRange? _custom;
  bool _searching = false;
  String _q = '';
  String _status = 'all'; // all | unpaid | partial | paid

  static String _iso(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  DateTimeRange? get _range {
    final n = DateTime.now(), t = DateTime(n.year, n.month, n.day);
    switch (_period) {
      case _PPeriod.thisMonth: return DateTimeRange(start: DateTime(n.year, n.month, 1), end: t);
      case _PPeriod.lastMonth: return DateTimeRange(start: DateTime(n.year, n.month - 1, 1), end: DateTime(n.year, n.month, 0));
      case _PPeriod.last3: return DateTimeRange(start: DateTime(n.year, n.month - 2, 1), end: t);
      case _PPeriod.custom: return _custom;
      case _PPeriod.all: return null;
    }
  }

  String get _label {
    final r = _range;
    if (r == null) return 'All dates';
    final f = DateFormat('d MMM yy');
    return r.start == r.end ? f.format(r.start) : '${f.format(r.start)} – ${f.format(r.end)}';
  }

  Future<void> _pickCustom() async {
    final r = await showDateRangePicker(
        context: context, firstDate: DateTime(2020), lastDate: DateTime.now(), initialDateRange: _custom);
    if (r != null) setState(() { _period = _PPeriod.custom; _custom = r; });
  }

  // Status of one bill: null when no vendor / price was entered (nothing to owe).
  static String? _statusOf(Map<String, dynamic> b) {
    final bill = num.tryParse('${b['bill_amount']}');
    if (bill == null) return null;
    final paid = num.tryParse('${b['paid_amount']}') ?? 0;
    return bill - paid <= 0 ? 'paid' : paid > 0 ? 'partial' : 'unpaid';
  }

  static num _amountOf(Map<String, dynamic> b) => num.tryParse('${b['bill_amount']}') ?? num.tryParse('${b['total']}') ?? 0;

  @override
  Widget build(BuildContext context) {
    final r = _range;
    final async = ref.watch(_billsProvider((widget.clinicId, r == null ? null : _iso(r.start), r == null ? null : _iso(r.end))));
    final clinicName = (ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicName)) ?? '').trim();
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        title: _searching
            ? TextField(textCapitalization: TextCapitalization.sentences, 
                autofocus: true,
                style: const TextStyle(fontSize: 15),
                decoration: const InputDecoration(hintText: 'Search vendor, invoice or medicine', border: InputBorder.none),
                onChanged: (v) => setState(() => _q = v),
              )
            : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                const Text('Purchases', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                if (clinicName.isNotEmpty)
                  Text(clinicName, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _textSub)),
              ]),
        backgroundColor: Colors.white,
        foregroundColor: _text,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search',
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
            onPressed: () => setState(() { _searching = !_searching; if (!_searching) _q = ''; }),
          ),
        ],
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1, color: _border)),
      ),
      body: Column(children: [
        _filters(),
        Expanded(
          child: async.when(
            loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
            error: (e, _) => Center(child: Text(errorMessage(e), style: const TextStyle(color: _red))),
            data: _list,
          ),
        ),
      ]),
    );
  }

  Widget _drop<T>(T value, List<(T, String)> items, ValueChanged<T> onPick) => Container(
        height: 36,
        padding: const EdgeInsets.only(left: 10, right: 4),
        decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade400), borderRadius: BorderRadius.circular(8), color: Colors.white),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isDense: true,
            style: const TextStyle(fontSize: 13, color: Colors.black87),
            icon: const Icon(Icons.keyboard_arrow_down, size: 20),
            items: [for (final (v, l) in items) DropdownMenuItem(value: v, child: Text(l))],
            onChanged: (v) { if (v != null) onPick(v); },
          ),
        ),
      );

  Widget _filters() => Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Row(children: [
          _drop<_PPeriod>(_period, [for (final p in _PPeriod.values) (p, p.label)], (p) {
            if (p == _PPeriod.custom) { _pickCustom(); return; }
            setState(() => _period = p);
          }),
          const SizedBox(width: 8),
          _drop<String>(_status, const [('all', 'All'), ('unpaid', 'Unpaid'), ('partial', 'Partial'), ('paid', 'Paid')],
              (v) => setState(() => _status = v)),
          const SizedBox(width: 8),
          Expanded(child: InkWell(onTap: _pickCustom,
              child: Text(_label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: _textSub)))),
        ]),
      );

  Widget _stat(String label, String value, Color color) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _border)),
          child: Column(children: [
            Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _textSub)),
          ]),
        ),
      );

  Widget _list(List<Map<String, dynamic>> all) {
    final q = _q.trim().toLowerCase();
    final bills = all.where((b) {
      if (_status != 'all' && _statusOf(b) != _status) return false;
      return q.isEmpty ||
          '${b['vendor'] ?? ''} ${b['invoice_no'] ?? ''} ${b['medicines'] ?? ''}'.toLowerCase().contains(q);
    }).toList();
    num bought = 0, paid = 0;
    for (final b in bills) {
      bought += _amountOf(b);
      paid += num.tryParse('${b['paid_amount']}') ?? 0;
    }
    final due = bought - paid;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Row(children: [
          _stat('Bought', '₹${_fmt(bought)}', _text),
          const SizedBox(width: 8),
          _stat('Paid', '₹${_fmt(paid)}', _green),
          const SizedBox(width: 8),
          _stat('Due', '₹${_fmt(due < 0 ? 0 : due)}', due > 0 ? _red : _text),
        ]),
      ),
      if (all.length >= 200)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: _amberLt, borderRadius: BorderRadius.circular(8)),
          child: const Text('Showing the latest 200 bills. Pick a shorter period to see older ones.',
              style: TextStyle(fontSize: 12, color: _amber)),
        ),
      Expanded(
        child: bills.isEmpty
            ? const Center(child: Text('No purchases for these filters', style: TextStyle(color: _textMuted)))
            : RefreshIndicator(
                onRefresh: () async => ref.invalidate(_billsProvider),
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                  itemCount: bills.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _row(bills[i]),
                ),
              ),
      ),
    ]);
  }

  Widget _pill(String text, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
      );

  Widget _row(Map<String, dynamic> b) {
    final date = DateTime.tryParse('${b['bill_date']}');
    final amount = _amountOf(b);
    final status = _statusOf(b);
    final paid = num.tryParse('${b['paid_amount']}') ?? 0;
    final due = amount - paid;
    final items = (b['items'] as num?)?.toInt() ?? 0;
    final vendor = b['vendor'] is String ? b['vendor'] as String : 'No vendor';
    final sub = [
      if (date != null) DateFormat('d MMM yyyy').format(date),
      if (b['invoice_no'] is String) 'Invoice ${b['invoice_no']}',
      if (items > 0) '$items ${items == 1 ? 'item' : 'items'}',
    ].join(' · ');
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final saved = await Navigator.push<bool>(context,
              MaterialPageRoute(builder: (_) => _PurchaseBillPage(clinicId: widget.clinicId, editMovementId: (b['movement_id'] as num).toInt())));
          if (saved == true) {
            ref.invalidate(_billsProvider);
            ref.invalidate(clinicStockProvider(widget.clinicId));
          }
        },
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: _border)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 38, height: 38,
              decoration: BoxDecoration(color: _primaryLt, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.receipt_long_rounded, size: 20, color: _primary),
            ),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(vendor, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _text)),
              if (sub.isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 2),
                    child: Text(sub, style: const TextStyle(fontSize: 11.5, color: _textMuted))),
              const SizedBox(height: 4),
              Text('${b['medicines']}', maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: _textSub)),
            ])),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (amount > 0)
                Text('₹${_fmt(amount)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _text)),
              const SizedBox(height: 4),
              if (status == 'paid') _pill('Paid', _green, _greenLt),
              if (status == 'partial') _pill('Due ₹${_fmt(due)}', _amber, _amberLt),
              if (status == 'unpaid') _pill('Unpaid', _red, _redLt),
            ]),
          ]),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════
//  Expiring soon: banner on the stock page + the full list
// ════════════════════════════════════════════════════════════════════
class _ExpiryBanner extends ConsumerWidget {
  final String clinicId;
  const _ExpiryBanner({required this.clinicId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(_expiringProvider(clinicId)).valueOrNull ?? const [];
    var expired = 0, soon = 0;
    for (final r in rows) {
      final d = DateTime.tryParse('${r['expiry_date']}');
      if (d == null) continue;
      if (_expired(d)) { expired++; } else if (_daysLeft(d) <= 30) { soon++; }
    }
    if (expired == 0 && soon == 0) return const SizedBox.shrink();
    final text = [
      if (expired > 0) '$expired expired',
      if (soon > 0) '$soon expiring within 30 days',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Material(
        color: expired > 0 ? _redLt : _amberLt,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _ExpiringPage(clinicId: clinicId))),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: expired > 0 ? _red : _amber),
              const SizedBox(width: 8),
              Expanded(child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: expired > 0 ? _red : _amber))),
              Text('View', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: expired > 0 ? _red : _amber)),
              Icon(Icons.chevron_right_rounded, size: 18, color: expired > 0 ? _red : _amber),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ExpiringPage extends ConsumerWidget {
  final String clinicId;
  const _ExpiringPage({required this.clinicId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_expiringProvider(clinicId));
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        title: const Text('Expiring soon', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        backgroundColor: Colors.white,
        foregroundColor: _text,
        elevation: 0,
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1, color: _border)),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
        error: (e, _) => Center(child: Text(errorMessage(e), style: const TextStyle(color: _red))),
        data: (rows) {
          final groups = <String, List<Map<String, dynamic>>>{'Expired': [], 'Within 30 days': [], '31 to 90 days': []};
          for (final r in rows) {
            final d = DateTime.tryParse('${r['expiry_date']}');
            if (d == null) continue;
            groups[_expired(d) ? 'Expired' : _daysLeft(d) <= 30 ? 'Within 30 days' : '31 to 90 days']!.add(r);
          }
          if (groups.values.every((g) => g.isEmpty)) {
            return const Center(child: Text('Nothing expires in the next 90 days', style: TextStyle(color: _textMuted)));
          }
          return RefreshIndicator(
            color: _primary,
            onRefresh: () => ref.refresh(_expiringProvider(clinicId).future),
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (final g in groups.entries)
                  if (g.value.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 8, 2, 6),
                      child: Text('${g.key} (${g.value.length})', style: TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w800,
                          color: g.key == 'Expired' ? _red : g.key == 'Within 30 days' ? _amber : _textSub)),
                    ),
                    for (final r in g.value) _row(r),
                  ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _row(Map<String, dynamic> r) {
    final d = DateTime.parse('${r['expiry_date']}');
    final left = _daysLeft(d);
    final qty = num.tryParse('${r['remaining']}') ?? 0;
    final unit = r['unit'] is String ? ' ${r['unit']}' : '';
    final color = left < 0 ? _red : left <= 30 ? _amber : _textSub;
    final sub = [
      if (r['batch_no'] is String) 'Batch ${r['batch_no']}',
      '${_fmt(qty)}$unit left',
      if (r['vendor'] is String) r['vendor'] as String,
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _border)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${r['medicine_name']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _text)),
          const SizedBox(height: 2),
          Text(sub, style: const TextStyle(fontSize: 12, color: _textSub)),
        ])),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(DateFormat('d MMM yyyy').format(d), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)),
          Text(left < 0 ? 'Expired' : left == 0 ? 'Last day' : '$left days left',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: color)),
        ]),
      ]),
    );
  }
}
