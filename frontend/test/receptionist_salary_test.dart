// The Monthly salary field on the Edit Receptionist form: prefilled from the payroll sheet and
// saved through doctor/payroll/salary against the receptionist's own clinic.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qless/core/database/offline_queue_store.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/domain/models/doctor_details.dart';
import 'package:qless/domain/models/receptionist_model.dart';
import 'package:qless/domain/usecase/doctor_login_usecase.dart';
import 'package:qless/domain/usecase/receptionist_usecase.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';
import 'package:qless/presentation/doctor/screens/receptionist_screen.dart';
import 'package:qless/presentation/doctor/view_models/doctor_login_viewmodel.dart';
import 'package:qless/presentation/doctor/view_models/receptionist_viewmodel.dart';

final _puts = <Map<String, dynamic>>[];
ReceptionistApiModel? _saved; // what the form handed to the save call
List<DoctorDetails> _clinicList = [];
String? _staffClinic = 'CL001';
Map<String, dynamic>? _left; // body of POST doctor/payroll/left
String? _joined; // the joining date the server already has

class _Fake implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    Object body = {'success': true};
    if (o.path.contains('fetchReceptionistList')) {
      body = [
        {'recep_id': 7, 'mobile_no': '9876543210', 'clinic_id': _staffClinic, 'clinic_ids': 'CL001,CL002'},
      ];
    } else if (o.path.endsWith('doctor/payroll')) {
      body = {'success': true, 'rows': [{'recep_id': 7, 'monthly_salary': 12000, 'joining_date': _joined}]};
    } else if (o.method == 'POST' && o.path.endsWith('doctor/payroll/left')) {
      _left = Map<String, dynamic>.from(o.data as Map);
    } else if (o.method == 'PUT') {
      _puts.add({'path': o.path, ...Map<String, dynamic>.from(o.data as Map)});
    }
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

class _Fk implements DoctorLoginUsecase, ReceptionistUsecase, OfflineQueueStore {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Doctor extends DoctorLoginViewmodel {
  _Doctor() : super(_Fk(), _Fk()) {
    state = DoctorLoginState(doctorId: 2, clinicId: 'CL002', clinicsList: AsyncValue.data(_clinicList));
  }
  @override
  Future<void> loadFromStorage() async {}
}

class _Recep extends ReceptionistLoginViewmodel {
  _Recep() : super(_Fk(), _Fk());
  @override
  Future<void> loadFromStorage() async {}
  @override
  Future<void> addReceptionist(ReceptionistApiModel r, {File? image}) async => _saved = r;
  @override
  Future<List<ReceptionistApiModel>> fetchReceptionistList(int doctorId) async {
    const list = [
      ReceptionistApiModel(recepId: 7, name: 'Priya', mobileNo: '9876543210', genderId: 2, clinicId: 'CL001', activeStatus: 1),
    ];
    state = const ReceptionistLoginState(receptionistList: AsyncValue.data(list));
    return list;
  }
}

Future<void> _open(WidgetTester t, {bool add = false}) async {
  t.view.physicalSize = const Size(1080, 4200); // tall: the form is a lazy list, everything must be built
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
      receptionistLoginViewModelProvider.overrideWith((ref) => _Recep()),
      dioProvider.overrideWith((ref) => Dio(BaseOptions(baseUrl: 'http://x/'))..httpClientAdapter = _Fake()),
    ],
    child: MaterialApp(
      home: add
          ? const AddReceptionistPage(clinicId: 'CL002')
          : const AddReceptionistPage(
              existing: ReceptionistApiModel(recepId: 7, name: 'Priya', mobileNo: '9876543210', genderId: 2),
            ),
    ),
  ));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _save(WidgetTester t) async {
  final btn = find.text('Update Receptionist');
  await t.dragUntilVisible(btn, find.byType(Scrollable).first, const Offset(0, -300)); // the form is a lazy list
  await t.ensureVisible(btn);
  await t.tap(btn);
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Finder get _salary => find.widgetWithText(TextFormField, 'Monthly salary (optional)');

void main() {
  testWidgets('Mark as left: asks the last day (hotel layout) and sends it with the clinic', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    final prev = FlutterError.onError; // the test font is wide: a card row overflows, which a phone does not
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('A RenderFlex overflowed')) return;
      prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    await t.pumpWidget(ProviderScope(
      overrides: [
        doctorLoginViewModelProvider.overrideWith((ref) => _Doctor()),
        receptionistLoginViewModelProvider.overrideWith((ref) => _Recep()),
        dioProvider.overrideWith((ref) => Dio(BaseOptions(baseUrl: 'http://x/'))..httpClientAdapter = _Fake()),
      ],
      child: const MaterialApp(home: ReceptionistPage()),
    ));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing); // no delete icon any more
    await t.tap(find.text('Mark as left'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Mark Priya as left'), findsOneWidget);
    expect(find.text('Pick their last day. Pay for that month is worked out from it.'), findsOneWidget);
    expect(find.text('Last day'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Save'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(_left?['clinic_id'], 'CL001');
    expect(_left?['recep_id'], 7);
    expect(_left?['date'], matches(r'^\d{4}-\d{2}-\d{2}$'));
  });

  setUp(() {
    _puts.clear();
    _saved = null;
    _clinicList = [];
    _staffClinic = 'CL001';
    _joined = null;
    _left = null;
  });

  testWidgets('edit: current salary is prefilled and the new one goes to the receptionist\'s clinic', (t) async {
    await _open(t);
    expect(find.text('12000'), findsOneWidget);
    await t.enterText(_salary, '15000');
    await _save(t);
    expect(_puts, hasLength(1));
    expect(_puts.single['path'], endsWith('doctor/payroll/salary'));
    expect(_puts.single['clinic_id'], 'CL001'); // not the clinic chosen on Home (CL002)
    expect(_puts.single['recep_id'], 7);
    expect(_puts.single['monthly_salary'], 15000);
  });

  testWidgets('joined on: shown from the server, and an untouched date is not sent again', (t) async {
    _joined = '2026-12-15';
    await _open(t);
    expect(find.widgetWithText(TextFormField, 'Joined on (optional)'), findsOneWidget);
    expect(find.text('15-12-2026'), findsOneWidget);
    await t.enterText(_salary, '13000');
    await _save(t);
    expect(_puts.single.containsKey('joining_date'), isFalse);
  });

  testWidgets('joined on only (no salary typed) is still saved', (t) async {
    await _open(t);
    await t.enterText(_salary, '');
    await t.ensureVisible(find.text('Joined on (optional)'));
    await t.tap(find.text('Joined on (optional)'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.text('OK'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _save(t);
    expect(_puts, hasLength(1));
    expect(_puts.single['joining_date'], matches(r'^\d{4}-\d{2}-\d{2}$'));
    expect(_puts.single.containsKey('monthly_salary'), isFalse);
  });

  testWidgets('blank salary saves nothing', (t) async {
    await _open(t);
    await t.enterText(_salary, '');
    await _save(t);
    expect(_puts, isEmpty);
  });

  testWidgets('a receptionist with no clinic gets a clear message, not a silent skip', (t) async {
    _staffClinic = null;
    await _open(t);
    await t.enterText(_salary, '9000');
    await t.tap(find.text('Update Receptionist'));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 100));
    expect(_puts, isEmpty);
    expect(find.textContaining('assign a clinic'), findsOneWidget);
  });

  testWidgets('two clinics: edit shows who works where, and the ticked ones are what gets saved', (t) async {
    _clinicList = [
      DoctorDetails(clinicId: 'CL001', clinicName: 'ABC Clinic'),
      DoctorDetails(clinicId: 'CL002', clinicName: 'PQR Clinic'),
    ];
    await _open(t);
    expect(find.text('Works in these clinics'), findsOneWidget);
    // the server said CL001 and CL002; untick PQR
    await t.ensureVisible(find.text('PQR Clinic'));
    await t.tap(find.text('PQR Clinic'));
    await t.pump();
    await _save(t);
    expect(_saved?.clinicIds, 'CL001');
  });

  testWidgets('two clinics: nothing ticked is refused, nothing is saved', (t) async {
    _clinicList = [
      DoctorDetails(clinicId: 'CL001', clinicName: 'ABC Clinic'),
      DoctorDetails(clinicId: 'CL002', clinicName: 'PQR Clinic'),
    ];
    await _open(t);
    for (final n in ['ABC Clinic', 'PQR Clinic']) {
      await t.ensureVisible(find.text(n));
      await t.tap(find.text(n));
      await t.pump();
    }
    await t.tap(find.text('Update Receptionist'));
    await t.pump();
    expect(find.text('Select at least one clinic.'), findsOneWidget);
    expect(_saved, isNull);
  });

  testWidgets('one clinic: no question asked, and an edit leaves their clinics alone', (t) async {
    _clinicList = [DoctorDetails(clinicId: 'CL002', clinicName: 'PQR Clinic')];
    await _open(t);
    expect(find.text('Works in these clinics'), findsNothing);
    await _save(t);
    expect(_saved, isNotNull);
    expect(_saved!.clinicIds, isNull);
  });
}
