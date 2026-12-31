import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qless/presentation/doctor/widgets/dental_investigation_card.dart';

void main() {
  test('text lists X-rays with the IOPA tooth, then blood tests', () {
    final d = DentalInvestigation()..xray.addAll(['OPG', 'IOPA'])..iopaTooth = '26'..blood.addAll(['CBC', 'RBS (sugar)', 'Lipid']);
    expect(d.toText(), 'IOPA (26), OPG; RBS (sugar), CBC, Lipid');
    expect(DentalInvestigation().toText(), '');
  });

  testWidgets('diabetes ticks RBS once and shows the note; unticking stays unticked', (t) async {
    final d = DentalInvestigation();
    final conditions = <String>['Diabetes'];
    var rebuild = () {};
    await t.pumpWidget(MaterialApp(home: StatefulBuilder(builder: (c, set) {
      rebuild = () { set(() {}); };
      return Scaffold(body: SingleChildScrollView(child: DentalInvestigationCard(data: d, conditions: conditions, onUpload: () {}, onChanged: () {})));
    })));
    await t.pump();
    expect(d.blood, {'RBS (sugar)'});
    expect(find.text('✓ RBS (sugar)'), findsOneWidget);
    expect(find.textContaining('Suggested because patient has'), findsOneWidget);
    await t.tap(find.text('✓ RBS (sugar)'));
    rebuild();
    await t.pump();
    expect(d.blood, isEmpty);
    await t.tap(find.text('IOPA'));
    await t.pump();
    expect(find.text('pick from chart'), findsOneWidget);
    expect(find.text('+ Upload report / X-ray'), findsOneWidget);
  });
}
