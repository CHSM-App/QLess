import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qless/presentation/doctor/widgets/dental_findings_card.dart';
import 'package:qless/presentation/doctor/widgets/treatment_plan_card.dart';

TreatmentPlan sample() {
  final p = TreatmentPlan();
  p.items.addAll([
    PlanItem('26', 'Root canal treatment', fee: 4000, visitsTotal: 3, visitsDone: 1, status: 'Ongoing'),
    PlanItem('26', 'Crown (PFM)', fee: 3500, visitsTotal: 2, notes: 'After RCT'),
    PlanItem('16', 'Composite filling', fee: 1000, surfaces: 'O'),
    PlanItem('11', 'Composite build-up', fee: 1200),
    PlanItem('All', 'Scaling & polishing', fee: 1000, discount: 200, paid: 800, status: 'Done'),
  ]);
  return p;
}

void main() {
  workTests();
  tableViewTest();
  closePlanTest();
  paidTests();
  paidSheetTest();
  test('estimate is the sum of fee minus discount; text lists each procedure', () {
    final p = sample();
    expect(p.estimate, 10500);
    expect(p.items[0].detail, 'Visit 1 of 3');
    expect(p.items[1].detail, 'After RCT');
    expect(p.items[2].detail, 'O');
    expect(p.toText().split('; ').length, 5);
    expect(p.toText(), startsWith('26 Root canal treatment (Ongoing) 4000'));
  });

  test('adding from a finding fills the default fee and visits', () {
    final p = TreatmentPlan()..add('26', 'Root canal treatment', surfaces: 'O,D');
    expect(p.items.single.fee, 4000);
    expect(p.items.single.visitsTotal, 3);
    expect(p.hasTooth('26'), isTrue);
  });

  testWidgets('shows estimate, paid and balance, and suggests only findings not yet planned', (t) async {
    final plan = sample();
    final f = DentalFindings()
      ..teeth['26'] = ToothFinding('Deep caries', surfaces: 'O,D')
      ..teeth['27'] = ToothFinding('Missing');
    var changed = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: TreatmentPlanCard(
      plan: plan, findings: f, completed: false, onCompleted: (_) {}, onChanged: () => changed++, payMode: 'cash', onPayMode: (_) {},
    )))));
    expect(find.text('₹10,500'), findsOneWidget);
    expect(find.text('₹800'), findsWidgets);
    expect(find.text('₹9,700'), findsOneWidget);
    expect(find.text('5 procedures'), findsOneWidget);
    expect(find.text('Suggested from findings'), findsOneWidget);
    expect(find.text('Implant / Bridge'), findsOneWidget); // 27 only; 26 is already in the plan
    await t.ensureVisible(find.text('Add'));
    await t.tap(find.text('Add'));
    await t.pump();
    expect(plan.hasTooth('27'), isTrue);
    expect(changed, 1);
    expect(find.text('Suggested from findings'), findsNothing);
  });

  testWidgets('editing a row changes its fee and status; delete removes it', (t) async {
    final plan = sample();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: TreatmentPlanCard(
      plan: plan, findings: DentalFindings(), completed: false, onCompleted: (_) {}, onChanged: () {}, payMode: 'cash', onPayMode: (_) {},
    )))));
    await t.tap(find.text('Composite filling'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Fee ₹'), '1500');
    await t.tap(find.text('Ongoing').last);
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(plan.items[2].fee, 1500);
    expect(plan.items[2].status, 'Ongoing');
    await t.tap(find.text('Composite build-up'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(plan.items.length, 4);
  });
}

void workTests() {
  test('work details are the procedures added or edited in this visit', () {
    final p = sample();
    expect(p.workToday, '');
    p.items[0].touched = true;
    p.items[4].touched = true;
    expect(p.workToday, '26 Root canal treatment, Scaling & polishing');
    expect(p.teethToday, '26');
    p.add('36', 'Extraction');
    expect(p.teethToday, '26, 36');
  });
}

void paidTests() {
  test('paid is per procedure: header sums them, today is what this visit added', () {
    final p = TreatmentPlan()
      ..items.add(PlanItem('26', 'Root canal treatment', fee: 4000, paid: 800)..paidToday = 300)
      ..items.add(PlanItem('All', 'Scaling & polishing', fee: 1000, discount: 200, paid: 800)..paidToday = 800);
    expect(p.paid, 1600);
    expect(p.paidToday, 1100);
    expect(p.items[0].due, 3200);
    expect(p.estimate - p.paid, 3200);
  });
}

void paidSheetTest() {
  Future<TreatmentPlan> open(WidgetTester t, TextEditingController today) async {
    final plan = sample();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: TreatmentPlanCard(
      plan: plan, findings: DentalFindings(), completed: false, onCompleted: (_) {}, onChanged: () => today.text = '${plan.paidToday}',
      payMode: 'cash', onPayMode: (_) {},
    )))));
    await t.tap(find.text('Root canal treatment'));
    await t.pumpAndSettle();
    return plan;
  }

  testWidgets('paid more than the procedure fee is refused', (t) async {
    final plan = await open(t, TextEditingController());
    await t.enterText(find.widgetWithText(TextField, 'Paid today ₹ (for this procedure)'), '5000');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Paid cannot be more than ₹4000 for this procedure'), findsOneWidget);
    expect(plan.items[0].paid, 0);
  });

  testWidgets('Paid today on a row sets that procedure paid, the header and the visit payment', (t) async {
    final today = TextEditingController();
    final plan = await open(t, today);
    await t.enterText(find.widgetWithText(TextField, 'Paid today ₹ (for this procedure)'), '1500');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(plan.items[0].paid, 1500);
    expect(plan.items[0].paidToday, 1500);
    expect(plan.paid, 2300); // 1,500 here + 800 for the scaling
    expect(today.text, '1500');
    expect(find.text('Paid ₹1,500 · Due ₹2,500'), findsOneWidget);
    expect(find.text('₹8,200'), findsOneWidget); // balance 10,500 − 2,300
  });
}

void closePlanTest() {
  testWidgets('closing a plan with procedures not done asks first', (t) async {
    final plan = TreatmentPlan()..items.addAll([PlanItem('26', 'Root canal treatment', status: 'Done'), PlanItem('16', 'Composite filling')]);
    bool? done;
    await t.binding.setSurfaceSize(const Size(600, 1200));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: TreatmentPlanCard(
      plan: plan, findings: DentalFindings(), completed: false, onCompleted: (v) => done = v, onChanged: () {},
      payMode: 'cash', onPayMode: (_) {},
    )))));
    await t.ensureVisible(find.textContaining('Close this plan –'));
    await t.tap(find.textContaining('Close this plan –'));
    await t.pumpAndSettle();
    expect(find.text('1 procedure is not done yet. Close the plan anyway?'), findsOneWidget);
    await t.tap(find.text('Go back'));
    await t.pumpAndSettle();
    expect(done, isNull);
    await t.tap(find.textContaining('Close this plan –'));
    await t.pumpAndSettle();
    await t.tap(find.text('Close plan'));
    await t.pumpAndSettle();
    expect(done, true);
    plan.items.last.status = 'Done'; // all done: no question
    done = null;
    await t.tap(find.textContaining('Close this plan –'));
    await t.pumpAndSettle();
    expect(done, true);
  });
}

void tableViewTest() {
  testWidgets('table view lists every column, tapping a row edits it, last row adds', (t) async {
    final plan = TreatmentPlan()
      ..items.add(PlanItem('26', 'Root canal treatment', surfaces: 'O,D', visitsTotal: 3, visitsDone: 1, fee: 4000, status: 'Ongoing', notes: 'Access opened'));
    await t.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: TreatmentPlanCard(
      plan: plan, findings: DentalFindings(), completed: false, onCompleted: (_) {}, onChanged: () {},
      payMode: 'cash', onPayMode: (_) {}, compact: true, tableView: true,
    )))));
    for (final h in ['TOOTH', 'SURFACE', 'PROCEDURE', 'VISITS', 'DISC ₹', 'NET ₹', 'NOTES']) {
      expect(find.text(h), findsOneWidget);
    }
    expect(find.text('Root canal treatment'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.text('Access opened'), findsOneWidget);
    expect(find.text('Type procedure…'), findsOneWidget);
    await t.tap(find.text('Root canal treatment'));
    await t.pumpAndSettle();
    expect(find.text('Delete'), findsWidgets); // the editor opened for an existing row
    await t.enterText(find.widgetWithText(TextField, 'Paid today ₹ (for this procedure)'), '100');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(plan.items[0].paid, 100);
    expect(find.textContaining('Not saved yet'), findsOneWidget); // until the visit is completed
    expect(find.text('3,900'), findsNWidgets(2)); // row's due and the total's: 4000 − 100
    expect(find.text('PAID ₹'), findsOneWidget);
  });
}
