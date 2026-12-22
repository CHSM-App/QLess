/// A dentist's clinical_notes are "Label: value" lines. The case sheet (history, findings) stays with the
/// doctor; the patient's copy (PDF, prescription list) gets only this visit's details.
const _caseLabels = {'Chief complaint', 'Medical history', 'Dental history', 'Findings', 'Treatment plan'};
const _visitLabels = {'Work details', 'Tooth no', 'Working length', 'Total amount', 'Treatment completed'};

/// Visits of the running treatment (rows newest first): everything after the last one marked completed.
List<Map<String, dynamic>> currentCase(List<Map<String, dynamic>> rows) => rows
    .takeWhile((v) => !'${v['clinical_notes'] ?? ''}'.split('\n').any((l) => l.startsWith('Treatment completed:')))
    .toList();

class SplitNotes {
  /// This visit's lines, in saved order, as (label, value). "Total amount" is shown as "Amount".
  final List<(String, String)> visit;
  /// The case sheet lines saved in this visit (Chief complaint, Medical / Dental history, Findings, Treatment plan).
  final List<(String, String)> caseSheet;
  /// Everything else (plain instructions of a non-dental doctor, or free text).
  final String other;
  const SplitNotes(this.visit, this.caseSheet, this.other);

  /// True when the notes came from the dental form. An amount alone does not count: every doctor records it.
  bool get isDental => visit.any((v) => v.$1 != 'Amount') || caseSheet.isNotEmpty;

  String visitValue(String label) {
    for (final (l, v) in visit) {
      if (l == label) return v;
    }
    return '';
  }
}

String? _label(String line) {
  final i = line.indexOf(':');
  return i < 1 ? null : line.substring(0, i).trim();
}

SplitNotes splitClinicalNotes(String notes) {
  final visit = <(String, String)>[];
  final caseSheet = <(String, String)>[];
  final other = <String>[];
  for (final l in notes.split('\n')) {
    final label = _label(l);
    final value = label == null ? '' : l.substring(l.indexOf(':') + 1).trim();
    if (label != null && _caseLabels.contains(label)) {
      if (value.isNotEmpty) caseSheet.add((label, value));
    } else if (label != null && _visitLabels.contains(label)) {
      if (value.isNotEmpty) visit.add((label == 'Total amount' ? 'Amount' : label, value));
    } else if (l.trim().isNotEmpty) {
      other.add(l.trim());
    }
  }
  return SplitNotes(visit, caseSheet, other.join('\n'));
}
