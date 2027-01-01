/// A dentist's clinical_notes are "Label: value" lines. The case sheet (history, findings) stays with the
/// doctor; the patient's copy (PDF, prescription list) gets only this visit's details.
const _caseLabels = {'Chief complaint', 'Medical history', 'Dental history', 'Skin history', 'Findings', 'Treatment plan'};
/// A dermatologist's lines are saved under their own names; they are read as the dentist's equivalents.
const _dermLabels = {'Skin findings': 'Findings', 'Procedures': 'Treatment plan', 'Past medical history': 'Medical history'};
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
  /// The notes came from a dermatologist's form (skin findings / procedures): the PDF shows Procedure, not the tooth columns.
  final bool derm;
  const SplitNotes(this.visit, this.caseSheet, this.other, {this.derm = false});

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
  var derm = false;
  for (final l in notes.split('\n')) {
    if (_dermLabels.containsKey(_label(l)) || _label(l) == 'Skin history') derm = true;
    final label = _label(l) == null ? null : (_dermLabels[_label(l)] ?? _label(l));
    final value = label == null ? '' : l.substring(l.indexOf(':') + 1).trim();
    if (label != null && _caseLabels.contains(label)) {
      if (value.isNotEmpty) caseSheet.add((label, value));
    } else if (label != null && _visitLabels.contains(label)) {
      if (value.isNotEmpty) visit.add((label == 'Total amount' ? 'Amount' : label, value));
    } else if (l.trim().isNotEmpty) {
      other.add(l.trim());
    }
  }
  return SplitNotes(visit, caseSheet, other.join('\n'), derm: derm);
}

/// "26 Root canal treatment (Ongoing) 4000 paid 100; 16 Composite filling (Planned) 1000" →
/// (tooth, procedure, status, fee, paid, today, worked) rows; "worked" = done in that visit (written as a trailing "worked"). "paid" (total received so far) and "today" (received in that
/// visit) are optional: older visits do not have them.
/// Null when any part is not in that form (an older visit's free text): the caller prints it as plain text.
typedef PlanRow = (String, String, String, String, String, String, bool);

List<PlanRow>? planRows(String plan) {
  final re = RegExp(r'^(\d{2}|All) (.+) \((Planned|Ongoing|Done)\) (-?\d+(?:\.\d+)?)(?: paid (\d+(?:\.\d+)?))?(?: today (\d+(?:\.\d+)?))?( worked)?$');
  final rows = <PlanRow>[];
  for (final part in plan.split(';')) {
    final m = re.firstMatch(part.trim());
    if (m == null) return null;
    rows.add((m[1]!, m[2]!, m[3]!, m[4]!, m[5] ?? '0', m[6] ?? '0', m[7] != null));
  }
  return rows.isEmpty ? null : rows;
}

/// "4000.0" → "4000"; the amount left to pay on one plan row (never below 0).
String planMoney(num n) => n % 1 == 0 ? n.toInt().toString() : n.toStringAsFixed(2);
num planDue(PlanRow r) {
  final d = (num.tryParse(r.$4) ?? 0) - (num.tryParse(r.$5) ?? 0);
  return d < 0 ? 0 : d;
}
