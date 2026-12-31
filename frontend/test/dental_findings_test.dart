import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qless/presentation/doctor/widgets/dental_findings_card.dart';

void main() {
  test('findings round-trip through rows and notes', () {
    final d = DentalFindings()
      ..teeth['26'] = ToothFinding('Deep caries', surfaces: 'O,D', note: 'cold')
      ..teeth['27'] = ToothFinding('Missing')
      ..mouth.addAll(['Calculus', 'Stains']);
    expect(d.toNotes(), '26 Deep caries (O,D) – cold; 27 Missing. Whole mouth: Calculus, Stains');
    final back = DentalFindings()..fromRows(d.toRows());
    expect(back.teeth['26']!.surfaces, 'O,D');
    expect(back.mouth, {'Calculus', 'Stains'});
  });

  testWidgets('tapping a tooth, picking a condition and saving records it', (t) async {
    final d = DentalFindings();
    String? planned;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: DentalFindingsCard(data: d, onChanged: () {}, onAddToPlan: (a, b) => planned = '$a $b'))),
    ));
    expect(find.text('26'), findsNothing); // folded to start with
    await t.tap(find.text('Findings'));
    await t.pump();
    await t.tap(find.text('26'));
    await t.pump();
    await t.tap(find.text('Deep caries'));
    await t.tap(find.text('O'));
    await t.pump();
    await t.tap(find.text('Save finding for 26'));
    await t.pump();
    expect(d.teeth['26']!.condition, 'Deep caries');
    expect(d.teeth['26']!.surfaces, 'O');
    await t.tap(find.text('+ Add to plan: Root canal treatment'));
    expect(planned, '26 Root canal treatment');
  });
}
