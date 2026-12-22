import 'package:flutter_test/flutter_test.dart';
import 'package:qless/core/clinical_notes.dart';

void main() {
  test('an amount alone does not make the notes dental; tooth or case lines do', () {
    expect(splitClinicalNotes('Total amount: 500').isDental, isFalse);
    expect(splitClinicalNotes('Total amount: 500').visitValue('Amount'), '500');
    expect(splitClinicalNotes('Tooth no: 36\nTotal amount: 500').isDental, isTrue);
    expect(splitClinicalNotes('Treatment plan: crown').isDental, isTrue);
  });

  test('a completed treatment ends the running case', () {
    Map<String, dynamic> visit(String notes) => {'clinical_notes': notes};
    final old = visit('Findings: a\nTreatment completed: Yes');
    final now = visit('Treatment plan: b');
    expect(currentCase([now, old]), [now]);
    expect(currentCase([old]), isEmpty);
  });
}
