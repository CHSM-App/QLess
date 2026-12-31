import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qless/presentation/doctor/widgets/dental_visit_table.dart';

void main() {
  planInVisitTest();
  dueTest();
  testWidgets('tapping a visit row opens the visit prescription', (t) async {
    Map<String, dynamic>? opened;
    final rows = [
      {'appointment_id': 5, 'prescription_date': '2026-12-19', 'clinical_notes': 'Findings: 26 Caries (O); 16 Missing\nMedical history: Diabetes (controlled, since 2 years)\nWork details: Root canal'},
      {'appointment_id': 4, 'prescription_date': '2026-11-14', 'clinical_notes': 'Work details: Scaling'},
    ];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: DentalVisitTable(rows: rows, allVisits: true, expandable: true, onOpen: (v) => opened = v)))));
    expect(find.text('Root canal'), findsNothing); // folded to start with
    await t.tap(find.text('VISIT HISTORY'));
    await t.pump();
    expect(find.text('Root canal'), findsOneWidget);
    expect(find.text('26 Caries (O)'), findsNothing);
    await t.tap(find.text('Root canal')); // a row opens that visit's prescription, nothing expands in place
    expect(opened?['appointment_id'], 5);
    expect(find.text('26 Caries (O)'), findsNothing);
    opened = null;
    await t.tap(find.text('Scaling')); // no case sheet: goes straight to the visit
    expect(opened?['appointment_id'], 4);
  });
}

void dueTest() {
  testWidgets('Due is what is still unpaid on the whole plan, Paid what came in during that visit', (t) async {
    final rows = [
      {'appointment_id': 5, 'prescription_date': '2026-12-19', 'amount': 0, 'payment_status': 'paid',
       'clinical_notes': 'Treatment plan: 26 Root canal treatment (Ongoing) 4000 paid 100; All Scaling & polishing (Done) 800 paid 800\nTotal amount: 4800'},
    ];
    await t.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: DentalVisitTable(rows: rows, allVisits: true, initiallyOpen: true)))));
    expect(find.text('4800'), findsOneWidget); // Amount: the plan
    expect(find.text('3900'), findsOneWidget); // Due: 4800 − (100 + 800)
  });
}

void planInVisitTest() {
  testWidgets('an opened visit shows its treatment plan as rows with Done / Ongoing chips', (t) async {
    final rows = [
      {'appointment_id': 5, 'prescription_date': '2026-12-19', 'clinical_notes': 'Treatment plan: 26 Root canal treatment (Ongoing) 4000 paid 100 today 100; All Scaling & polishing (Done) 800 paid 800\nWork details: Root canal'},
    ];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: DentalVisitTable(rows: rows, allVisits: true, expandable: true, initiallyOpen: true)))));
    await t.tap(find.text('Root canal'));
    await t.pump();
    expect(find.text('Ongoing'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('₹800'), findsOneWidget);
    expect(find.text('₹4000'), findsOneWidget);
    expect(find.text('Received today ₹100'), findsOneWidget); // which procedure got today's money
    expect(find.text('Paid ₹100 in all · Due ₹3900'), findsOneWidget);
    expect(find.text('Paid ₹800 in all'), findsOneWidget); // fully paid, nothing received today
  });
}
