import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qless/presentation/doctor/widgets/dental_history_card.dart';

/// Both cards start folded: open them.
Future<void> openCards(WidgetTester t) async {
  for (final n in ['Medical history', 'Dental history']) {
    await t.ensureVisible(find.text(n));
    await t.tap(find.text(n));
    await t.pump();
  }
}

void main() {
  preloadedTests();
  editDetailsTests();
  openVisitTest();
  testWidgets('diabetes opens its details, allergy shows the alert, None known excludes allergies', (t) async {
    final d = DentalHistory();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: DentalHistoryCard(
        data: d, onChanged: () {}, fromLastVisit: '15 Nov 2026',
        visits: const [PastVisit('15 Nov\n2026', 'Scaling – 1st sitting', '₹800 paid')],
      ))),
    ));
    await openCards(t);
    expect(find.text('Scaling – 1st sitting'), findsOneWidget);
    expect(find.text('Diabetes – details'), findsNothing);
    await t.tap(find.text('Diabetes'));
    await t.pump();
    expect(find.text('Diabetes – details'), findsOneWidget);
    await t.tap(find.text('Penicillin'));
    await t.pump();
    expect(d.alert, 'Diabetes · Allergic to Penicillin');
    await t.tap(find.text('None known'));
    await t.pump();
    expect(d.allergies, {'None known'});
    expect(d.alert, 'Diabetes');
    await t.tap(find.text('Nil – healthy'));
    await t.pump();
    expect(d.conditionSet, isEmpty);
    expect(d.toNotes().$1, 'Nil – healthy');
  });

  test('past treatment details go into the notes and survive json', () {
    final d = DentalHistory()..pastTreatment.addAll(['Filling', 'Extraction'])..pastDetails['Filling'] = 'Tooth 36';
    expect(d.toNotes().$2, 'Past: Filling (Tooth 36)/Extraction');
    expect((DentalHistory()..fromJson(d.toJson())).pastDetails['Filling'], 'Tooth 36');
  });
}

void openVisitTest() {
  testWidgets('tapping a past visit opens its findings/history; Open full visit calls back', (t) async {
    PastVisit? opened;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DentalHistoryCard(
      data: DentalHistory(), onChanged: () {}, onOpenVisit: (v) => opened = v,
      visits: const [
        PastVisit('15 Nov\n2026', 'Scaling – 1st sitting', '₹800 paid', appointmentId: 77, sections: {
          'Findings': '26 Caries (O); 16 Missing',
          'Medical history': 'Diabetes (controlled, since 2 years), Allergy: Penicillin',
        }),
        PastVisit('1 Oct\n2026', 'Old visit', ''),
      ],
    )))));
    await openCards(t);
    await t.ensureVisible(find.text('Scaling – 1st sitting'));
    expect(find.text('26 Caries (O)'), findsNothing);
    await t.tap(find.text('Scaling – 1st sitting'));
    await t.pump();
    expect(find.text('26 Caries (O)'), findsOneWidget);
    expect(find.text('Diabetes (controlled, since 2 years)'), findsOneWidget);
    expect(find.text('Allergy: Penicillin'), findsOneWidget);
    await t.ensureVisible(find.text('Open full visit ›'));
    await t.tap(find.text('Open full visit ›'));
    expect(opened?.appointmentId, 77);
    await t.ensureVisible(find.text('Scaling – 1st sitting'));
    await t.tap(find.text('Scaling – 1st sitting')); // folds again
    await t.pump();
    expect(find.text('26 Caries (O)'), findsNothing);
  });
}

void editDetailsTests() {
  testWidgets('saved details show as a line; Edit opens them, Done folds them again', (t) async {
    final d = DentalHistory()..fromJson({'conditions': ['Diabetes'], 'details': {'Diabetes': {'controlled': 'Yes', 'since': '2 years'}}});
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DentalHistoryCard(data: d, onChanged: () {})))));
    await openCards(t);
    expect(find.textContaining('Controlled: Yes · Since 2 years', findRichText: true), findsOneWidget);
    expect(find.text('Not sure'), findsNothing); // no form yet
    await t.tap(find.text('Edit'));
    await t.pump();
    await t.tap(find.text('No'));
    await t.pump();
    expect(d.controlledOf('Diabetes'), 'No');
    await t.tap(find.text('Done'));
    await t.pump();
    expect(find.textContaining('Controlled: No · Since 2 years', findRichText: true), findsOneWidget);
  });

  testWidgets('a condition ticked now opens as a form and stays one while it is filled in', (t) async {
    final d = DentalHistory();
    late StateSetter rebuild;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(builder: (c, set) {
      rebuild = set;
      return SingleChildScrollView(child: DentalHistoryCard(data: d, onChanged: () => set(() {})));
    }))));
    await openCards(t);
    await t.tap(find.text('Thyroid'));
    await t.pump();
    await t.tap(find.text('Yes'));
    await t.pump();
    expect(find.text('Not sure'), findsOneWidget); // still a form after the first tap
    expect(d.controlledOf('Thyroid'), 'Yes');
    rebuild(() {});
  });
}

void preloadedTests() {
  testWidgets('history loaded after the first build: boxes show it, and more can be selected on top', (t) async {
    final d = DentalHistory();
    late StateSetter rebuild;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(builder: (c, set) {
      rebuild = set;
      return SingleChildScrollView(child: DentalHistoryCard(data: d, onChanged: () => set(() {}), fromLastVisit: '31 Dec 2026'));
    }))));
    await openCards(t);
    // the server answers after the card is on screen
    rebuild(() => d.fromJson({'conditions': ['Diabetes'], 'allergies': ['Penicillin'], 'diabetes_since': '2 years', 'controlled': 'Yes', 'details': {'Thyroid': {'controlled': 'No', 'since': '5 years'}}, 'notes': 'nervous patient', 'past_treatment': ['Filling'], 'past_details': {'Filling': 'Tooth 36'}}));
    await t.pump();
    expect(find.text('✓ Diabetes'), findsOneWidget);
    expect(find.textContaining('Controlled: Yes · Since 2 years', findRichText: true), findsOneWidget); // saved last time: one line, with Edit
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('nervous patient'), findsOneWidget);
    expect(find.text('Tooth 36'), findsOneWidget);
    await t.tap(find.text('Hypertension'));
    await t.pump();
    await t.tap(find.text('Asthma'));
    await t.pump();
    await t.ensureVisible(find.text('Sulfa drugs')); // the new detail boxes push it down the page
    await t.tap(find.text('Sulfa drugs'));
    await t.pump();
    await t.ensureVisible(find.text('No').first);
    await t.tap(find.text('No').first); // boxes follow the condition list, so the first No is Hypertension's
    await t.pump();
    expect(d.conditionSet, {'Diabetes', 'Hypertension', 'Asthma'});
    expect(d.allergies, {'Penicillin', 'Sulfa drugs'});
    expect(d.controlledOf('Hypertension'), 'No');
    expect(d.controlledOf('Diabetes'), 'Yes'); // its own box is untouched
    expect(find.text('Thyroid – details'), findsNothing);
    await t.ensureVisible(find.text('Thyroid'));
    await t.tap(find.text('Thyroid'));
    await t.pump();
    expect(find.textContaining('Thyroid – details', findRichText: true), findsOneWidget);
    expect(find.textContaining('Controlled: No · Since 5 years', findRichText: true), findsOneWidget); // its saved details come back
    expect(d.toNotes().$1, contains('Diabetes (controlled, since 2 years)'));
    expect(d.toNotes().$1, contains('Thyroid (not controlled, since 5 years)'));
  });
}
