import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qless/core/network/dio_provider.dart';

const _kTeal = Color(0xFF2BB5A0);

/// Optional payment note on the prescription screen: amount, mode, status.
/// Nothing is charged through the app. Left blank, no payment is recorded.
class PaymentSection extends ConsumerStatefulWidget {
  final int appointmentId;
  final Map<String, dynamic>? initial; // existing payment, when editing
  const PaymentSection({super.key, required this.appointmentId, this.initial});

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
      _amountCtrl.text = a.toStringAsFixed(a % 1 == 0 ? 0 : 2);
      _mode = p['mode'] == 'upi' ? 'upi' : 'cash';
      _status = p['status'] as String?;
    }
  }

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
    final amount = double.tryParse(text);
    if (amount == null || amount < 0) return 'Enter a valid payment amount.';
    if (_status == null) return 'Payment not saved: select Paid or Pending.';
    final dio = ref.read(dioProvider).value;
    if (dio == null) return 'Not connected. Payment was not saved.';
    try {
      final r = await dio.post('doctor/insert/appointmentPayment', data: {
        'appointment_id': widget.appointmentId,
        'amount': amount,
        'mode': _mode,
        'status': _status,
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
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 3,
            child: TextField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
              decoration: const InputDecoration(
                prefixText: '₹ ',
                labelText: 'Amount',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: DropdownButtonFormField<String>(
              initialValue: _mode,
              isDense: true,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Mode', isDense: true, border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'upi', child: Text('UPI')),
              ],
              onChanged: (v) => setState(() => _mode = v ?? _mode),
            ),
          ),
        ]),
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
      ]),
    );
  }
}

/// Read-only payment line for a saved prescription. Shows nothing when no
/// payment was recorded for the visit.
class PaymentSummary extends ConsumerStatefulWidget {
  final int appointmentId;
  const PaymentSummary({super.key, required this.appointmentId});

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
  Future<void> _openForm() async {
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(_payment == null ? 'Add payment' : 'Edit payment'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              PaymentSection(key: _formKey, appointmentId: widget.appointmentId, initial: _payment),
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
    if (saved == true) await _load();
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

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final p = _payment;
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
    final mode = '${p['mode']}';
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
        Text('₹$amount · ${mode == 'upi' ? 'UPI' : mode[0].toUpperCase() + mode.substring(1)}',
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
