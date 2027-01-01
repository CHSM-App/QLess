import 'package:flutter/material.dart';
import 'package:qless/data/api/reports_api.dart' show MedicalReport;
import 'package:qless/presentation/doctor/widgets/derm_findings_card.dart' show DermFindings;

const _teal = Color(0xFF0F7B6C);

/// Dermatologist's "External findings": blood and skin tests to advise, plus "+ Upload report".
/// Edits [DermFindings.tests], the same set the hair-fall "Suggested tests" in Findings tick, so the two always agree.
/// shortcut: the test list is fixed in the app (not confirmed with a dermatologist); edit it here.
class DermInvestigationCard extends StatefulWidget {
  final DermFindings data;
  final List<MedicalReport> reports; // uploaded in this visit
  final ValueChanged<MedicalReport>? onOpenReport;
  final ValueChanged<MedicalReport>? onDeleteReport; // removes a report uploaded by mistake (clinic uploads only)
  final VoidCallback onUpload, onChanged;
  const DermInvestigationCard({super.key, required this.data, required this.onUpload, required this.onChanged, this.reports = const [], this.onOpenReport, this.onDeleteReport});

  static const blood = ['CBC', 'TSH', 'Vitamin D', 'B12', 'Ferritin', 'LFT'];
  static String label(String t) => t == 'TSH' ? 'Thyroid (TSH)' : t; // same value as the hair-fall tests in Findings

  @override
  State<DermInvestigationCard> createState() => _DermInvestigationCardState();
}

class _DermInvestigationCardState extends State<DermInvestigationCard> {
  DermFindings get d => widget.data;

  void _change(VoidCallback f) { setState(f); widget.onChanged(); }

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

  Future<void> _other() async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Other test'),
        content: TextField(controller: c, autofocus: true, maxLength: 40),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    c.dispose();
    if (v != null && v.isNotEmpty && mounted) _change(() => d.tests.add(v));
  }
  @override
  Widget build(BuildContext context) {
    final custom = d.tests.where((t) => !DermInvestigationCard.blood.contains(t));
    // ticked tests with no uploaded report yet
    final pending = d.tests.where((t) => widget.reports.isEmpty).map(DermInvestigationCard.label).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label('BLOOD TESTS'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in [...DermInvestigationCard.blood, ...custom]) _pill(DermInvestigationCard.label(o), d.tests.contains(o), () => _change(() => d.tests.contains(o) ? d.tests.remove(o) : d.tests.add(o))),
          _pill('+ Other', false, _other),
        ]),
        if (d.diagnosis.contains('Hair fall'))
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFEAF3FD), borderRadius: BorderRadius.circular(10)),
            child: const Text.rich(TextSpan(children: [
              TextSpan(text: 'Suggested because patient has '),
              TextSpan(text: 'Hair fall', style: TextStyle(fontWeight: FontWeight.w800)),
              TextSpan(text: ' (CBC, Ferritin, TSH).'),
            ]), style: TextStyle(fontSize: 13)),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(children: [
            const Expanded(child: Text('REPORTS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .4))),
            OutlinedButton(
              onPressed: widget.onUpload,
              style: OutlinedButton.styleFrom(foregroundColor: _teal, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              child: const Text('+ Upload report'),
            ),
          ]),
        ),
        for (final r in widget.reports)
          InkWell(
            onTap: widget.onOpenReport == null ? null : () => widget.onOpenReport!(r),
            child: Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE2E8F0))),
              child: Row(children: [
                const Icon(Icons.description_outlined, color: _teal),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.reportType.isNotEmpty ? r.reportType : (r.files.contains('pdf') ? 'PDF report' : 'Report'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text('Uploaded today · ${r.files.contains('pdf') ? 'PDF' : 'Image'}', style: const TextStyle(fontSize: 12.5, color: Color(0xFF718096))),
                ])),
                const Text('View', style: TextStyle(fontWeight: FontWeight.w700, color: _teal)),
                if (widget.onDeleteReport != null && !r.uploadedByPatient)
                  InkWell(onTap: () => widget.onDeleteReport!(r), child: const Padding(padding: EdgeInsets.only(left: 12), child: Icon(Icons.delete_outline, size: 22, color: Color(0xFFD32F2F)))),
              ]),
            ),
          ),
        if (pending.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFCBD5E0))),
            child: Row(children: [
              const Icon(Icons.schedule, color: Color(0xFF8A94A6)),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(pending.join(', '), style: const TextStyle(fontWeight: FontWeight.w800)),
                const Text('Advised today · report pending', style: TextStyle(fontSize: 12.5, color: Color(0xFF718096))),
              ])),
            ]),
          ),
      ]),
    );
  }
}
