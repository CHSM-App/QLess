import 'package:flutter/material.dart';
import 'package:qless/data/api/reports_api.dart' show MedicalReport;
import 'package:qless/presentation/doctor/widgets/tooth_chart.dart';

/// Dentist's investigation for one visit: X-ray / scan and blood tests. Saved as the prescription's
/// `investigation` text (see [toText]), so nothing changes on the backend.
class DentalInvestigation {
  static const xrays = ['IOPA', 'OPG', 'Bitewing', 'CBCT'];
  static const bloodTests = ['RBS (sugar)', 'HbA1c', 'CBC', 'BT / CT'];

  final Set<String> xray = {}, blood = {};
  final Set<String> suggested = {}; // already ticked for the patient once; unticking it stays unticked
  String iopaTooth = '';

  bool get isEmpty => xray.isEmpty && blood.isEmpty;

  /// Tests worth ordering for what the medical history says: (tests, reason).
  static (List<String>, String)? suggest(Iterable<String> conditions) {
    final c = conditions.toSet();
    final tests = [if (c.contains('Diabetes')) 'RBS (sugar)', if (c.contains('Bleeding disorder')) 'BT / CT'];
    if (tests.isEmpty) return null;
    return (tests, [if (c.contains('Diabetes')) 'Diabetes', if (c.contains('Bleeding disorder')) 'Bleeding disorder'].join(' and '));
  }

  /// "IOPA (26), OPG; RBS (sugar), CBC": X-rays first, then blood tests.
  String toText() {
    final x = [for (final t in xrays.where(xray.contains)) t == 'IOPA' && iopaTooth.trim().isNotEmpty ? 'IOPA (${iopaTooth.trim()})' : t, ...xray.where((t) => !xrays.contains(t))];
    final b = [...bloodTests.where(blood.contains), ...blood.where((t) => !bloodTests.contains(t))];
    return [x.join(', '), b.join(', ')].where((s) => s.isNotEmpty).join('; ');
  }
}

const _teal = Color(0xFF0F7B6C);

class DentalInvestigationCard extends StatefulWidget {
  final DentalInvestigation data;
  final Iterable<String> conditions; // from the medical history, for the suggestion
  final int reportCount;
  final List<MedicalReport> reports; // uploaded in this visit, listed under the button
  final ValueChanged<MedicalReport>? onOpenReport;
  final ValueChanged<MedicalReport>? onDeleteReport; // removes a report uploaded by mistake (clinic uploads only)
  final VoidCallback onUpload;
  final VoidCallback onChanged;
  final bool bare; // inside a box that already has the title: no box, no title of its own
  const DentalInvestigationCard({super.key, required this.data, required this.conditions, required this.onUpload, required this.onChanged, this.reportCount = 0, this.reports = const [], this.onOpenReport, this.onDeleteReport, this.bare = false});

  @override
  State<DentalInvestigationCard> createState() => _DentalInvestigationCardState();
}

class _DentalInvestigationCardState extends State<DentalInvestigationCard> {
  late final _tooth = TextEditingController(text: widget.data.iopaTooth);

  @override
  void initState() { super.initState(); _applySuggestion(); }

  @override
  void didUpdateWidget(covariant DentalInvestigationCard old) { super.didUpdateWidget(old); _applySuggestion(); }

  /// Ticks the tests the medical history calls for (Diabetes → RBS), once each.
  void _applySuggestion() {
    final sug = DentalInvestigation.suggest(widget.conditions);
    if (sug == null) return;
    final fresh = sug.$1.where((t) => !d.suggested.contains(t)).toList();
    if (fresh.isEmpty) return;
    d.suggested.addAll(fresh);
    d.blood.addAll(fresh);
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) widget.onChanged(); });
  }

  DentalInvestigation get d => widget.data;
  void _change(VoidCallback f) { setState(f); widget.onChanged(); }

  @override
  void dispose() { _tooth.dispose(); super.dispose(); }

  Widget _label(String t) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Text(t, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .4)));

  Widget _pill(String t, bool on, VoidCallback tap) => GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: on ? const Color(0xFFE3F5F1) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: on ? _teal : const Color(0xFFE2E8F0)),
          ),
          child: Text(on ? '✓ $t' : t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? _teal : const Color(0xFF2D3748))),
        ),
      );

  Future<void> _pickTooth() async {
    final c = TextEditingController(text: _tooth.text);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Select tooth no'),
        content: SizedBox(width: 320, child: ToothChart(controller: c)),
        actions: [
          TextButton(onPressed: c.clear, child: const Text('Clear')),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
        ],
      ),
    );
    final v = c.text;
    c.dispose();
    if (!mounted) return;
    _tooth.text = v;
    _change(() => d.iopaTooth = v);
  }

  Future<void> _other() async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Other test'),
        content: TextField(controller: c, autofocus: true, maxLength: 60, textCapitalization: TextCapitalization.sentences),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    c.dispose();
    if (v != null && v.isNotEmpty && mounted) _change(() => d.blood.add(v));
  }

  @override
  Widget build(BuildContext context) {
    final sug = DentalInvestigation.suggest(widget.conditions);
    return Container(
      padding: widget.bare ? const EdgeInsets.fromLTRB(6, 0, 6, 6) : const EdgeInsets.all(14),
      decoration: widget.bare ? null : BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE2E8F0))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!widget.bare) const Text('External findings', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        _label('X-RAY / SCAN'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final x in DentalInvestigation.xrays) _pill(x, d.xray.contains(x), () => _change(() => d.xray.contains(x) ? d.xray.remove(x) : d.xray.add(x))),
        ]),
        if (d.xray.contains('IOPA'))
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFF4FAF9), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFD5EAE6))),
            child: Row(children: [
              const Text('IOPA of tooth', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(width: 12),
              SizedBox(width: 80, child: TextField(
                controller: _tooth, onChanged: (v) => _change(() => d.iopaTooth = v),
                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
              )),
              const SizedBox(width: 12),
              Flexible(child: GestureDetector(onTap: _pickTooth, child: const Text('pick from chart', style: TextStyle(fontSize: 12.5, color: Color(0xFF718096))))),
            ]),
          ),
        _label('BLOOD TESTS'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final b in DentalInvestigation.bloodTests) _pill(b, d.blood.contains(b), () => _change(() => d.blood.contains(b) ? d.blood.remove(b) : d.blood.add(b))),
          for (final b in d.blood.where((t) => !DentalInvestigation.bloodTests.contains(t))) _pill(b, true, () => _change(() => d.blood.remove(b))),
          _pill('+ Other', false, _other),
        ]),
        if (sug != null)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            width: double.infinity,
            decoration: BoxDecoration(color: const Color(0xFFE8F1FF), borderRadius: BorderRadius.circular(10)),
            child: Text.rich(TextSpan(style: const TextStyle(fontSize: 12.5, color: Color(0xFF2D3748)), children: [
              const TextSpan(text: 'Suggested because patient has '),
              TextSpan(text: sug.$2, style: const TextStyle(fontWeight: FontWeight.w800)),
              const TextSpan(text: '.'),
            ])),
          ),
        const SizedBox(height: 14),
        Row(children: [
          const Text('REPORTS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .4)),
          const Spacer(),
          OutlinedButton(
            onPressed: widget.onUpload,
            style: OutlinedButton.styleFrom(foregroundColor: _teal, side: const BorderSide(color: _teal), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            child: const Text('+ Upload report / X-ray'),
          ),
        ]),
        for (final r in widget.reports)
          InkWell(
            onTap: widget.onOpenReport == null ? null : () => widget.onOpenReport!(r),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: const Color(0xFFF7FAFC), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE2E8F0))),
              child: Row(children: [
                Icon(r.files.contains('pdf') ? Icons.picture_as_pdf_outlined : Icons.image_outlined, size: 22, color: _teal),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.reportType.isNotEmpty ? r.reportType : (r.files.contains('pdf') ? 'PDF report' : '${r.files.length} image${r.files.length == 1 ? '' : 's'}'),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  Text(r.hasSummary ? 'AI summary ready' : 'Saved · no AI summary',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF718096))),
                ])),
                if (widget.onDeleteReport != null && !r.uploadedByPatient)
                  InkWell(onTap: () => widget.onDeleteReport!(r), child: const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.delete_outline, size: 22, color: Color(0xFFD32F2F)))),
                const Icon(Icons.chevron_right, color: Color(0xFFA0AEC0)),
              ]),
            ),
          ),
      ]),
    );
  }
}
