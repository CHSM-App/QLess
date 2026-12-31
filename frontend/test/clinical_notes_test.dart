import 'package:flutter_test/flutter_test.dart';
import 'package:qless/core/clinical_notes.dart';

void main() {
  planRowsTests();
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

void planRowsTests() {
  test('planRows reads the saved plan text into table rows; older free text gives null', () {
    expect(planRows('26 Root canal treatment (Ongoing) 4000 paid 100 today 100; All Scaling & polishing (Done) 800.0'),
        [('26', 'Root canal treatment', 'Ongoing', '4000', '100', '100', false), ('All', 'Scaling & polishing', 'Done', '800.0', '0', '0', false)]);
    expect(planRows('26 Root canal treatment (Done) 4000 paid 100 today 100 worked')!.first.$7, isTrue);
    expect(planDue(planRows('26 Root canal treatment (Ongoing) 4000 paid 100')!.first), 3900);
    expect(planRows('Root canal on 26, crown later'), isNull);
    expect(planRows(''), isNull);
  });
}
