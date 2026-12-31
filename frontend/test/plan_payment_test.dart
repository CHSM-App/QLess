import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/presentation/doctor/widgets/payment_section.dart';

final _posts = <Map<String, dynamic>>[];

class _Fake implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    Object body = {'success': true, 'payment': null};
    if (o.method == 'POST') _posts.add({'path': o.path, ...Map<String, dynamic>.from(o.data as Map)});
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

const _plan = '26 Root canal treatment (Ongoing) 4000 paid 100 today 100; 16 Composite filling (Planned) 1000; All Scaling & polishing (Done) 800 paid 800';

void main() {
  testWidgets('"+ Payment" asks which treatment, then posts that procedure, amount and mode', (t) async {
    _posts.clear();
    var saved = 0;
    await t.pumpWidget(ProviderScope(
      overrides: [dioProvider.overrideWith((ref) => Dio(BaseOptions(baseUrl: 'http://x/'))..httpClientAdapter = _Fake())],
      child: MaterialApp(home: Scaffold(body: PaymentSummary(appointmentId: 7, total: '5800', plan: _plan, onSaved: () => saved++))),
    ));
    await t.pumpAndSettle();
    expect(find.text('Treatment plan'), findsOneWidget);
    await t.tap(find.text('Payment'));
    await t.pumpAndSettle();
    expect(find.text('For which treatment?'), findsOneWidget);
    // the fully paid scaling is not offered; the first open one is the root canal
    await t.tap(find.byType(DropdownButtonFormField<int>));
    await t.pumpAndSettle();
    expect(find.textContaining('All Scaling'), findsNothing);
    expect(find.textContaining('26 Root canal treatment · due ₹3900'), findsWidgets);
    await t.tap(find.textContaining('16 Composite filling').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '5000'); // more than the ₹1000 due
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.textContaining('More than the ₹1000 due'), findsOneWidget);
    expect(_posts, isEmpty);
    await t.enterText(find.byType(TextField), '300');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(_posts.single['path'], 'doctor/insert/planPayment');
    expect(_posts.single['tooth'], '16');
    expect(_posts.single['procedure'], 'Composite filling');
    expect(_posts.single['amount'], 300);
    expect(_posts.single['mode'], 'cash');
    expect(saved, 1);
  });
}
