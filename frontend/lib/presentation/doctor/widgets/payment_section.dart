import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/core/clinical_notes.dart' show PlanRow, planDue, planMoney, planRows;
import 'package:qless/presentation/doctor/widgets/dental_visit_table.dart' show dueOf;

const _kTeal = Color(0xFF2BB5A0);

/// Optional payment note on the prescription screen: amount, status.
/// Nothing is charged through the app. Left blank, no payment is recorded.
class PaymentSection extends ConsumerStatefulWidget {
  final int appointmentId;
  final Map<String, dynamic>? initial; // existing payment, when editing (its mode is kept)
  /// The visit's total. When set, the doctor types only the money received now; it is added to
  /// what was already paid (no Paid / Pending choice).
  final double? total;
  const PaymentSection({super.key, required this.appointmentId, this.initial, this.total});

  double get paidBefore => initial != null && initial!['status'] == 'paid' ? (initial!['amount'] as num).toDouble() : 0;

  @override
  ConsumerState<PaymentSection> createState() => PaymentSectionState();
}

class PaymentSectionState extends ConsumerState<PaymentSection>
    with AutomaticKeepAliveClientMixin {
  // Keep the entered amount when the parent ListView scrolls this off-screen.
  @override
  bool get wantKeepAlive => true;

  final _amountCtrl = TextEditingController();
  String _mode = 'cash';
  String? _status; // not pre-selected: the doctor picks Paid or Pending

  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    if (p != null) {
      final a = p['amount'] as num;
      if (widget.total == null) _amountCtrl.text = _rs(a);
      _mode = const ['cash', 'upi', 'card', 'other'].contains(p['mode']) ? '${p['mode']}' : 'cash';
      _status = p['status'] as String?;
    }
  }

  static String _rs(num x) => x.toStringAsFixed(x % 1 == 0 ? 0 : 2);

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  bool get isEmpty => _amountCtrl.text.trim().isEmpty;

  /// Saves the payment when an amount was entered. Returns an error message,
  /// or null on success / when the doctor left it blank.
  Future<String?> save() async {
    final text = _amountCtrl.text.trim();
    if (text.isEmpty) return null;
    final typed = double.tryParse(text);
    if (typed == null) return 'Enter a valid payment amount.';
    final total = widget.total;
    final amount = total == null ? typed : widget.paidBefore + typed; // a minus entry corrects a mistake
    if (amount < 0) return 'Paid cannot go below 0.';
    if (total != null && typed > 0 && amount > total) return 'Only ₹${_rs(total - widget.paidBefore)} is due.';
    if (total == null && _status == null) return 'Payment not saved: select Paid or Pending.';
    final dio = ref.read(dioProvider).value;
    if (dio == null) return 'Not connected. Payment was not saved.';
    try {
      final r = await dio.post('doctor/insert/appointmentPayment', data: {
        'appointment_id': widget.appointmentId,
        'amount': amount,
        'mode': _mode,
        'status': total == null ? _status : 'paid',
      });
      return r.data['success'] == true ? null : (r.data['message'] ?? 'Payment was not saved.').toString();
    } on DioException catch (e) {
      return (e.response?.data is Map ? e.response?.data['message'] : null)?.toString() ??
          'Payment was not saved. Check your connection.';
    } catch (_) {
      return 'Payment was not saved.';
    }
  }

  // Selected = solid colour, white text, filled tick. Not selected = plain grey.
  Widget _statusBtn(String value, String label, IconData icon, Color color) {
    final sel = _status == value;
    const grey = Color(0xFF9AA5B1);
    return GestureDetector(
      // Tapping the selected one again clears it.
      onTap: () => setState(() => _status = sel ? null : value),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          color: sel ? color : const Color(0xFFF1F3F5),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: sel ? color : const Color(0xFFDDE1E6)),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(sel ? Icons.check_circle : icon, size: 15, color: sel ? Colors.white : grey),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(
                  fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 12,
                  color: sel ? Colors.white : grey)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: const [
          Text('Payment', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          SizedBox(width: 6),
          Text('(optional)', style: TextStyle(fontSize: 11, color: Colors.black54)),
        ]),
        const SizedBox(height: 10),
        if (widget.total != null) ...[
          Text(
              'Amount ₹${_rs(widget.total!)}  ·  Paid ₹${_rs(widget.paidBefore)}  ·  '
              'Due ₹${dueOf('${widget.total}', widget.paidBefore)}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _amountCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^-?\d*\.?\d{0,2}'))],
          decoration: InputDecoration(
            prefixText: '₹ ',
            labelText: widget.total == null ? 'Amount' : 'Received now',
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        // How the patient paid: shows in the clinic cashbook (cash / UPI / card).
        DropdownButtonFormField<String>(
          initialValue: _mode,
          isDense: true,
          decoration: const InputDecoration(labelText: 'Payment mode', isDense: true, border: OutlineInputBorder()),
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Cash')),
            DropdownMenuItem(value: 'upi', child: Text('UPI')),
            DropdownMenuItem(value: 'card', child: Text('Card')),
            DropdownMenuItem(value: 'other', child: Text('Other')),
          ],
          onChanged: (v) => setState(() => _mode = v ?? 'cash'),
        ),
        if (widget.total == null) ...[
        const SizedBox(height: 12),
        Text.rich(TextSpan(style: const TextStyle(fontSize: 12, color: Colors.black54), children: [
          const TextSpan(text: 'Payment status:  '),
          TextSpan(
              text: _status == null ? 'not selected' : (_status == 'paid' ? 'PAID' : 'PENDING'),
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: _status == null ? Colors.black45 : (_status == 'paid' ? _kTeal : const Color(0xFFF39C12)))),
        ])),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: _statusBtn('paid', 'Paid', Icons.check_circle_outline, _kTeal)),
          const SizedBox(width: 10),
          Expanded(child: _statusBtn('pending', 'Pending', Icons.schedule, const Color(0xFFF39C12))),
        ]),
        ],
      ]),
    );
  }
}

/// Read-only payment line for a saved prescription. Shows nothing when no
/// payment was recorded for the visit.
class PaymentSummary extends ConsumerStatefulWidget {
  final int appointmentId;
  /// The visit's total ("Total amount" note). When set, the line shows Amount / Paid / Due and the
  /// form edits what was paid; blank = only the recorded payment.
  final String total;
  final VoidCallback? onSaved;
  /// The visit's saved "Treatment plan" line. When it carries the per-procedure paid amounts, the line shows the
  /// whole plan (Plan total / Paid so far / Balance) and this visit's payment below it.
  final String plan;
  const PaymentSummary({super.key, required this.appointmentId, this.total = '', this.onSaved, this.plan = ''});

  @override
  ConsumerState<PaymentSummary> createState() => _PaymentSummaryState();
}

class _PaymentSummaryState extends ConsumerState<PaymentSummary> {
  Map<String, dynamic>? _payment;
  bool _loaded = false; // hidden until we know (offline: stays hidden)
  final _formKey = GlobalKey<PaymentSectionState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// Add (none yet) or edit (e.g. Pending -> Paid) from the saved prescription.
  /// Money received now for ONE procedure of this (already completed) visit: pick the treatment, the amount and
  /// the mode. The server adds it to that procedure's paid, to this visit's text and to this visit's payment.
  Future<void> _openPlanPayment(List<PlanRow> rows) async {
    final open = rows.where((r) => planDue(r) > 0).toList();
    if (open.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Every procedure in this plan is fully paid.')));
      return;
    }
    var pick = 0;
    var mode = 'cash';
    String? error;
    final amount = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Payment received'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('For which treatment?', style: TextStyle(fontSize: 12, color: Colors.black54)),
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: pick,
                items: [for (final (i, r) in open.indexed) DropdownMenuItem(value: i, child: Text('${r.$1} ${r.$2} · due ₹${planMoney(planDue(r))}', overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setD(() => pick = v ?? 0),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: const InputDecoration(labelText: 'Amount received ₹'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: mode,
                decoration: const InputDecoration(labelText: 'Mode'),
                items: [for (final m in ['cash', 'upi', 'card', 'other']) DropdownMenuItem(value: m, child: Text(m))],
                onChanged: (v) => setD(() => mode = v ?? 'cash'),
              ),
              if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: Colors.red, fontSize: 12))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: _kTeal, foregroundColor: Colors.white),
              onPressed: () async {
                final a = double.tryParse(amount.text.trim());
                final r = open[pick];
                if (a == null || a <= 0) { setD(() => error = 'Enter the amount.'); return; }
                if (a > planDue(r)) { setD(() => error = 'More than the ₹${planMoney(planDue(r))} due on this treatment.'); return; }
                try {
                  await ref.read(dioProvider).value!.post('doctor/insert/planPayment', data: {
                    'appointment_id': widget.appointmentId, 'tooth': r.$1, 'procedure': r.$2, 'amount': a, 'mode': mode,
                  });
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } on DioException catch (e) {
                  setD(() => error = (e.response?.data is Map ? e.response!.data['message'] : null)?.toString() ?? 'Could not save. Check the internet and try again.');
                } catch (_) {
                  setD(() => error = 'Could not save. Check the internet and try again.');
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    // not disposed here: the dialog is still animating out and its TextField uses it; nothing holds on to it after that
    if (saved == true) {
      await _load();
      widget.onSaved?.call();
    }
  }

  Future<void> _openForm() async {
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(_payment == null ? 'Add payment' : 'Edit payment'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              PaymentSection(key: _formKey, appointmentId: widget.appointmentId, initial: _payment,
                  total: double.tryParse(widget.total)),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: _kTeal, foregroundColor: Colors.white),
              onPressed: () async {
                // The form saves nothing when the amount is empty, so check it here.
                final err = _formKey.currentState?.isEmpty == true ? 'Enter the amount.' : await _formKey.currentState?.save();
                if (err == null) {
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } else {
                  setD(() => error = err);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      await _load();
      widget.onSaved?.call();
    }
  }

  Future<void> _load() async {
    try {
      final dio = ref.read(dioProvider).value;
      if (dio == null) return;
      final r = await dio.get('doctor/insert/appointmentPayment/${widget.appointmentId}');
      if (mounted) {
        setState(() {
          _payment = r.data['payment'] as Map<String, dynamic>?;
          _loaded = true;
        });
      }
    } catch (_) {
      // Could not load: still offer "Add payment" (saving shows its own error).
      if (mounted) setState(() => _loaded = true);
    }
  }

  Widget _totalLine(Map<String, dynamic>? p) {
    final paid = p != null && p['status'] == 'paid' ? p['amount'] as num : 0;
    Widget cell(String label, String value) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 11, color: Colors.black54)),
            Text('₹$value', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          ]),
        );
    final rows = widget.plan.contains(' paid ') ? planRows(widget.plan) : null; // old visits have no per-procedure paid
    final planTotal = rows?.fold<num>(0, (s, r) => s + (num.tryParse(r.$4) ?? 0)) ?? 0;
    final planPaid = rows?.fold<num>(0, (s, r) => s + (num.tryParse(r.$5) ?? 0)) ?? 0;
    final thisVisit = paid.toStringAsFixed(paid % 1 == 0 ? 0 : 2);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: rows != null
          ? Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  cell('Treatment plan', planMoney(planTotal)),
                  cell('Paid so far', planMoney(planPaid)),
                  cell('Balance', planMoney(planTotal - planPaid)),
                ]),
                const SizedBox(height: 6),
                Text('Received in this visit: ₹$thisVisit', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                // which treatment it was for
                for (final r in rows.where((r) => (num.tryParse(r.$6) ?? 0) > 0))
                  Text('₹${planMoney(num.parse(r.$6))} → ${r.$1} ${r.$2}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F7B6C))),
              ])),
              TextButton.icon(onPressed: () => _openPlanPayment(rows), icon: const Icon(Icons.add, size: 18), label: const Text('Payment')),
            ])
          : Row(children: [
        cell('Amount', widget.total),
        cell('Paid', paid.toStringAsFixed(paid % 1 == 0 ? 0 : 2)),
        cell('Due', dueOf(widget.total, paid)),
        IconButton(
          tooltip: 'Edit payment',
          icon: const Icon(Icons.edit_outlined, size: 18),
          onPressed: _openForm,
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final p = _payment;
    if (widget.total.isNotEmpty) return _totalLine(p);
    if (p == null) {
      // Not recorded yet: a tinted card with a solid button so it is easy to spot.
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF4E0),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFF39C12)),
        ),
        child: Row(children: [
          const Icon(Icons.payments_outlined, size: 22, color: Color(0xFFB9770E)),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Payment not recorded', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              Text('Add what the patient paid', style: TextStyle(fontSize: 11, color: Colors.black54)),
            ]),
          ),
          ElevatedButton.icon(
            onPressed: _openForm,
            style: ElevatedButton.styleFrom(
              backgroundColor: _kTeal,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add payment', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      );
    }
    final paid = p['status'] == 'paid';
    final amount = (p['amount'] as num).toStringAsFixed((p['amount'] as num) % 1 == 0 ? 0 : 2);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(children: [
        const Icon(Icons.payments_outlined, size: 18, color: _kTeal),
        const SizedBox(width: 8),
        const Text('Payment', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        const Spacer(),
        Text('₹$amount',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: paid ? const Color(0xFFE6F7F3) : const Color(0xFFFFF4E0),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(paid ? 'Paid' : 'Pending',
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: paid ? _kTeal : const Color(0xFFB9770E))),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: 'Edit payment',
          icon: const Icon(Icons.edit_outlined, size: 18),
          onPressed: _openForm,
        ),
      ]),
    );
  }
}
