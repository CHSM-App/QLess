@Skip('Expenses/ledger screens are hidden and being reworked; update these tests when they return')
library;

// The Add / Edit expense form (same fields as the hotel app): title, vendor, payment status,
// part payments, and what it posts.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qless/core/database/offline_queue_store.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/domain/models/doctor_details.dart';
import 'package:qless/domain/usecase/doctor_login_usecase.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';
import 'package:qless/presentation/doctor/screens/expenses_screen.dart';
import 'package:qless/presentation/doctor/view_models/doctor_login_viewmodel.dart';

final _posts = <Map<String, dynamic>>[]; // {path, ...body}
final _deletes = <String>[];
Map<String, dynamic>? _row; // the expense the list returns, if any

class _Fake implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    Object body = {'success': true};
    if (o.method == 'POST') {
      _posts.add({'path': o.path, ...Map<String, dynamic>.from(o.data as Map)});
      body = {'success': true, 'expense_id': 5};
    } else if (o.method == 'DELETE') {
      _deletes.add(o.path);
    } else if (o.path.endsWith('expense-suggestions')) {
      body = {
        'titles': ['Clinic cleaning'],
        'vendors': [
          {'vendor_name': 'Sai Electricals', 'vendor_phone': '9876543210', 'vendor_specialty': 'Electrical'},
        ],
      };
    } else if (o.path.endsWith('/payments')) {
      body = {
        'payments': [
          {'payment_id': 9, 'amount': 400, 'payment_mode': 'upi', 'paid_date': '2026-12-05', 'reference_no': null},
        ],
      };
    } else if (o.path.endsWith('doctor/insert/expenses')) {
      body = {'success': true, 'expenses': [if (_row != null) _row], 'due': []};
    } else if (o.path.contains('/bills')) {
      body = {'data': []};
    }
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

class _Fk implements DoctorLoginUsecase, OfflineQueueStore {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Doctor extends DoctorLoginViewmodel {
  _Doctor() : super(_Fk(), _Fk()) {
    state = DoctorLoginState(
        doctorId: 2, clinicId: 'CL002', clinicsList: AsyncValue.data([DoctorDetails(clinicId: 'CL002', clinicName: 'PQR Clinic')]));
  }
  @override
  Future<void> loadFromStorage() async {}
  @override
  Future<void> getDoctorClinics(int doctorId) async {}
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _open(WidgetTester t) async {
  _posts.clear();
  _deletes.clear();
  t.view.physicalSize = const Size(1080, 2400); // a phone: 360 x 800
  t.view.devicePixelRatio = 3.0;
  addTearDown(t.view.reset);
  final prev = FlutterError.onError;
  FlutterError.onError = (d) {
    if (d.exceptionAsString().contains('A RenderFlex overflowed')) return;
    prev?.call(d);
  };
  addTearDown(() => FlutterError.onError = prev);
  await t.pumpWidget(ProviderScope(
    overrides: [
      doctorLoginViewModelProvider.overrideWith((ref) => _Doctor()),
      dioProvider.overrideWith((ref) => Dio(BaseOptions(baseUrl: 'http://x/'))..httpClientAdapter = _Fake()),
    ],
    child: const MaterialApp(home: ExpensesScreen()),
  ));
  await _settle(t);
}

Finder _box(String label) => find.byKey(ValueKey(label)); // each box is keyed by its label

Future<void> _type(WidgetTester t, String label, String text) async {
  await t.ensureVisible(_box(label));
  await t.enterText(_box(label), text);
  await t.pump();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await _settle(t);
}

Future<void> _pickStatus(WidgetTester t, String to) => _tap(t, find.widgetWithText(ChoiceChip, to));

Future<void> _vendorDetails(WidgetTester t) => _tap(t, find.text('Vendor details'));

void main() {
  testWidgets('the form has the hotel fields', (t) async {
    await _open(t);
    await _tap(t, find.text('New expense'));
    await _vendorDetails(t);
    for (final label in [
      'Title *', 'Category *', 'Vendor', 'Vendor contact person', 'Vendor phone', 'Vendor alternate phone',
      'Vendor email', 'Vendor specialty', 'Amount *', 'Payment status *', 'Paid via *', 'Date *', 'Notes',
    ]) {
      await t.ensureVisible(find.text(label).first);
      expect(find.text(label), findsWidgets, reason: label);
    }
  });

  testWidgets('a wide screen shows the same form side by side', (t) async {
    await _open(t);
    t.view.physicalSize = const Size(2400, 1600); // a tablet / desktop: 800 x 533
    await t.pump();
    await _tap(t, find.text('New expense'));
    await _vendorDetails(t);
    final title = t.getTopLeft(_box('Title *'));
    expect(t.getTopLeft(_box('Amount *')).dy, t.getTopLeft(_box('Category *')).dy); // two columns
    expect(t.getTopLeft(_box('Vendor phone')).dy, t.getTopLeft(_box('Vendor contact person')).dy);
    expect(title.dx, lessThan(t.getTopLeft(_box('Amount *')).dx));
  });

  testWidgets('empty form shows what is missing and posts nothing', (t) async {
    await _open(t);
    await _tap(t, find.text('New expense'));
    await _tap(t, find.text('Save'));
    expect(find.text('Give this expense a title.'), findsOneWidget);
    expect(find.text('Enter or choose a category.'), findsOneWidget);
    expect(find.text('Enter the amount.'), findsOneWidget);
    expect(_posts, isEmpty);
  });

  testWidgets('a bad vendor phone is refused', (t) async {
    await _open(t);
    await _tap(t, find.text('New expense'));
    await _type(t, 'Title *', 'Electricity bill');
    await _type(t, 'Category *', 'Utilities');
    await _type(t, 'Amount *', '1500');
    await _vendorDetails(t);
    await _type(t, 'Vendor phone', '12345');
    await _tap(t, find.text('Save'));
    expect(find.text('Enter a valid 10-digit mobile number.'), findsOneWidget);
    expect(_posts, isEmpty);
  });

  testWidgets('a pending bill posts its status with the vendor and no payment mode box', (t) async {
    await _open(t);
    await _tap(t, find.text('New expense'));
    await _type(t, 'Title *', 'Electricity bill');
    await _type(t, 'Category *', 'Utilities');
    await _type(t, 'Vendor', 'Sai Electricals');
    await _type(t, 'Amount *', '1500');
    await _pickStatus(t, 'Pending');
    expect(find.text('Paid via *'), findsNothing);
    await _tap(t, find.text('Save'));
    expect(_posts, hasLength(1));
    expect(_posts.single['path'], 'doctor/insert/expense');
    expect(_posts.single, containsPair('payment_status', 'pending'));
    expect(_posts.single, containsPair('title', 'Electricity bill'));
    expect(_posts.single, containsPair('category', 'Utilities'));
    expect(_posts.single, containsPair('vendor_name', 'Sai Electricals'));
    expect(_posts.single, containsPair('amount', 1500.0));
  });

  testWidgets('a part paid bill needs the amount paid so far', (t) async {
    await _open(t);
    await _tap(t, find.text('New expense'));
    await _type(t, 'Title *', 'Rent');
    await _type(t, 'Category *', 'Rent');
    await _type(t, 'Amount *', '15000');
    await _pickStatus(t, 'Partially paid');
    await _tap(t, find.text('Save'));
    expect(find.text('Enter what is paid so far (less than the amount).'), findsOneWidget);
    expect(_posts, isEmpty);
    await _type(t, 'Amount paid so far', '5000');
    await _tap(t, find.text('Save'));
    expect(_posts.single, containsPair('payment_status', 'partial'));
    expect(_posts.single, containsPair('amount_paid', 5000.0));
  });

  testWidgets('a paid bill is the default', (t) async {
    await _open(t);
    await _tap(t, find.text('New expense'));
    await _type(t, 'Title *', 'Water bill');
    await _type(t, 'Category *', 'Utilities');
    await _type(t, 'Amount *', '300');
    await _tap(t, find.text('Save'));
    expect(_posts.single, containsPair('payment_status', 'paid'));
    expect(_posts.single, containsPair('payment_mode', 'cash'));
  });

  testWidgets('an open expense lists its payments, takes another and removes one', (t) async {
    _row = {
      'expense_id': 5, 'expense_date': '2026-12-05', 'category': 'Rent', 'title': 'Building rent', 'amount': 1000,
      'amount_paid': 400, 'payment_status': 'partial', 'payment_mode': 'upi', 'repeat_monthly': false,
    };
    addTearDown(() => _row = null);
    await _open(t);
    // the list says what is due
    expect(find.textContaining('Part paid'), findsOneWidget);
    await _tap(t, find.text('Building rent'));
    expect(find.text('Edit expense'), findsOneWidget);
    expect(find.text('Payments'), findsOneWidget);
    expect(find.textContaining('₹400 of ₹1,000 paid'), findsOneWidget);
    expect(find.text('Payment status *'), findsNothing); // set when it was added
    await _type(t, 'Amount', '700');
    await _tap(t, find.text('Add payment'));
    expect(find.text('That is more than is left to pay.'), findsOneWidget);
    await _type(t, 'Amount', '600');
    await _tap(t, find.text('Add payment'));
    final pay = _posts.singleWhere((p) => (p['path'] as String).endsWith('/payments'));
    expect(pay['path'], 'doctor/insert/expense/5/payments');
    expect(pay, containsPair('amount', 600.0));
    await _tap(t, find.text('Remove'));
    expect(_deletes, ['doctor/insert/expense/5/payments/9']);
  });
}
