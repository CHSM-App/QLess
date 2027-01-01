@Skip('Ledger screens are hidden and being reworked; update these tests when they return')
library;

// Runs the ledger screens in the test engine with canned answers (no server), so a layout
// crash or a wrong number shows up here and not in a doctor's hands. Text is checked, not pixels.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qless/core/database/offline_queue_store.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/domain/models/clinic_stock.dart';
import 'package:qless/domain/usecase/doctor_login_usecase.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';
import 'package:qless/presentation/doctor/screens/clinic_stock_page.dart';
import 'package:qless/presentation/doctor/screens/stock_ledger_screen.dart';
import 'package:qless/presentation/doctor/view_models/doctor_login_viewmodel.dart';

final _today = DateTime.now();
String _d(int daysAgo) {
  final x = DateTime(_today.year, _today.month, _today.day).subtract(Duration(days: daysAgo));
  return '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
}

bool _partPaid = false;
bool _partMonth = false; // Sunita joined mid-month: 17 of 31 days
num _advOwed = 0; // advance outstanding shown for Sunita
Map<String, dynamic> _lastEntry = {}; // body of the last PUT doctor/payroll/entry
final _calls = <String>[]; // 'METHOD path' of every request

// What the server would answer, by path.
Object _answer(String path) {
  if (path.endsWith('doctor/payroll/advances')) {
    return {'success': true, 'advances': [
      {'advance_id': 1, 'recep_id': 1, 'name': 'Sunita', 'date': _d(1), 'amount': 2000, 'reason': 'Medical', 'settled_amount': 0, 'settled_kind': null},
      {'advance_id': 2, 'recep_id': 1, 'name': 'Sunita', 'date': _d(9), 'amount': 500, 'settled_amount': 500, 'settled_kind': 'REPAID'},
    ], 'summary': [{'recep_id': 1, 'name': 'Sunita', 'outstanding': 2000}]};
  }
  if (path.endsWith('doctor/payroll/entry')) return {'success': true, 'entry_id': 55};
  if (path.endsWith('doctor/payroll')) {
    return {'success': true, 'month': '2026-01', 'totals': {'count': 2, 'payable': 12000, 'paid': 0, 'pending': 12000}, 'rows': [
      {'recep_id': 1, 'name': 'Sunita', 'active': true, 'monthly_salary': 12000, 'base_salary': 12000, 'bonus': 0, 'deductions': 0,
        'advance_recovered': 0, 'net': 12000, 'paid': _partPaid ? 5000 : 0, 'advance_outstanding': _advOwed, 'booked_in': null,
        // once the month is saved (PUT entry) the sheet has an entry for her
        'prorated_days': _partMonth ? 17 : null, 'days_in_month': 31,
        'entry_id': _partPaid ? 55 : _calls.any((c) => c.startsWith('PUT') && c.endsWith('doctor/payroll/entry')) ? 55 : null,
        'status': _partPaid ? 'PART_PAID' : _calls.any((c) => c.startsWith('PUT') && c.endsWith('doctor/payroll/entry')) ? 'UNPAID' : 'NOT_SET'},
      {'recep_id': 2, 'name': 'Priya', 'active': true, 'monthly_salary': 15000, 'base_salary': 15000, 'bonus': 0, 'deductions': 0,
        'advance_recovered': 0, 'net': 15000, 'paid': 15000, 'status': 'PAID', 'advance_outstanding': 0, 'booked_in': 'ABC Clinic'},
    ]};
  }
  if (path.endsWith('doctor/vendors')) {
    return {'success': true, 'entries': [
      {'entry_id': 1, 'vendor': 'ABC Pharma', 'date': '2020-01-05', 'kind': 'bill', 'amount': 500, 'ref_no': 'OLD1'},
      {'entry_id': 2, 'vendor': 'ABC Pharma', 'date': _d(0), 'kind': 'bill', 'amount': 1200, 'ref_no': 'INV9'},
      {'entry_id': 3, 'vendor': 'ABC Pharma', 'date': _d(0), 'kind': 'payment', 'amount': 700},
      {'entry_id': 4, 'vendor': 'Zed Labs', 'date': '2020-01-06', 'kind': 'bill', 'amount': 300},
    ]};
  }
  if (path.endsWith('doctor/patientAccount')) {
    return {'success': true, 'payments': [
      {'payment_id': 2, 'patient_id': 11, 'appointment_id': 102, 'user_type': 1, 'patient_name': 'Asha', 'date': _d(0), 'amount': 300, 'mode': 'upi', 'status': 'pending'},
      {'payment_id': 1, 'patient_id': 11, 'appointment_id': 101, 'user_type': 1, 'patient_name': 'Asha', 'date': _d(2), 'amount': 200, 'mode': 'cash', 'status': 'paid'},
      {'payment_id': null, 'patient_id': 12, 'appointment_id': 103, 'user_type': 1, 'patient_name': 'Bhima', 'date': _d(1), 'amount': 0, 'mode': null, 'status': null},
    ]};
  }
  if (path.endsWith('patientAccount/medicines')) {
    return {'success': true, 'medicines': [
      {'appointment_id': 101, 'date': _d(2), 'diagnosis': 'Fever', 'medicine_name': 'Paracetamol', 'frequency': '1-0-1', 'duration': '5'},
    ]};
  }
  if (path.endsWith('doctor/appointmentLedger')) {
    return {'success': true, 'appointments': [
      {'appointment_id': 101, 'date': _d(0), 'time': '10:30', 'booking_type': 2, 'status': 'completed', 'patient_name': 'Asha',
        'amount': 300, 'payment_status': 'paid', 'medicines': 'Paracetamol 1-0-1, Amoxicillin 1-0-1'},
      {'appointment_id': 102, 'date': _d(0), 'time': '11:00', 'booking_type': 2, 'status': 'cancelled', 'patient_name': 'Bhima'},
    ]};
  }
  if (path.endsWith('doctor/cashbook')) {
    return {'success': true, 'opening': 1000, 'entries': [
      {'date': _d(0), 'amount': 300, 'mode': 'upi', 'title': 'Asha', 'detail': 'Visit fee', 'id': 1, 'src': 1},
      {'date': _d(0), 'amount': -700, 'mode': 'bank', 'title': 'ABC Pharma', 'detail': 'Vendor payment', 'id': 3, 'src': 3},
      {'date': _d(0), 'amount': -50, 'mode': null, 'title': 'Tea', 'detail': null, 'id': 4, 'src': 2},
    ]};
  }
  if (path.contains('doctor/ledgerReports/profit')) {
    return {'success': true, 'rows': [
      {'kind': 'income', 'label': 'cash', 'amount': 500},
      {'kind': 'expense', 'label': 'Medicine purchases', 'amount': 1200},
    ]};
  }
  if (path.endsWith('/bills')) {
    return {'success': true, 'data': [
      {'movement_id': 9, 'bill_date': _d(0), 'vendor': 'ABC Pharma', 'invoice_no': 'INV9', 'items': 2, 'total': 1250, 'medicines': 'Amoxicillin, dolo 600', 'bill_amount': 1250, 'paid_amount': 500},
      {'movement_id': 8, 'bill_date': _d(1), 'vendor': null, 'items': 1, 'total': 50, 'medicines': 'Amoxicillin'},
    ]};
  }
  if (path.endsWith('/expiring') || path.endsWith('/vendors')) return {'success': true, 'data': []};
  if (path.endsWith('/ledger')) {
    return {'success': true, 'data': [
      {'medicine_id': 1, 'medicine_name': 'Paracetamol', 'opening': 10, 'in_qty': 20, 'out_qty': 5, 'closing': 25},
    ]};
  }
  if (path.endsWith('/movements')) {
    return {'success': true, 'data': [
      {'movement_id': 5, 'medicine_id': 1, 'medicine_name': 'Paracetamol', 'qty': 20, 'reason': 'purchase', 'batch_no': 'B1',
        'expiry_date': '2027-01-01T00:00:00.000Z', 'vendor': 'ABC Pharma', 'unit_cost': 2, 'created_at': '${_d(0)}T10:00:00.000Z', 'created_by_name': 'Dr A'},
      {'movement_id': 6, 'medicine_id': 1, 'medicine_name': 'Paracetamol', 'qty': -5, 'reason': 'dispense', 'patient_name': 'Asha',
        'created_at': '${_d(0)}T11:00:00.000Z'},
    ]};
  }
  return {'success': true};
}

class _Fake implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    _calls.add('${o.method} ${o.path}');
    if (o.method == 'PUT' && o.path.endsWith('doctor/payroll/entry')) _lastEntry = Map<String, dynamic>.from(o.data as Map);
    return ResponseBody.fromString(jsonEncode(_answer(o.path)), 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

class _Usecase implements DoctorLoginUsecase {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Store implements OfflineQueueStore {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Vm extends DoctorLoginViewmodel {
  _Vm() : super(_Usecase(), _Store()) {
    state = const DoctorLoginState(doctorId: 2, clinicId: 'CL002', clinicName: 'Ravi Desai Clinic');
  }
  @override
  Future<void> loadFromStorage() async {} // no secure storage in tests
}

Future<void> _open(WidgetTester t, Widget screen) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3.0;
  addTearDown(t.view.reset);
  // The test font makes text wider than any real font, so overflow reports are ignored here.
  final prev = FlutterError.onError;
  FlutterError.onError = (d) {
    if (d.exceptionAsString().contains('A RenderFlex overflowed')) return;
    prev?.call(d);
  };
  addTearDown(() => FlutterError.onError = prev);
  await t.pumpWidget(ProviderScope(
    overrides: [
      doctorLoginViewModelProvider.overrideWith((ref) => _Vm()),
      dioProvider.overrideWith((ref) => Dio(BaseOptions(baseUrl: 'http://x/'))..httpClientAdapter = _Fake()),
      clinicStockProvider.overrideWith((ref, id) async => {
            1: const ClinicStockItem(medicineId: 1, medicineName: 'Paracetamol', unit: 'tablet', balance: 25),
          }),
    ],
    child: MaterialApp(home: screen),
  ));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('vendor ledger: opening, billed, paid, closing and the clinic under the title', (t) async {
    await _open(t, const VendorLedgerScreen());
    expect(find.text('Ravi Desai Clinic'), findsOneWidget);
    expect(find.text('Vendor & supplier'), findsOneWidget);
    // This month: ABC opened at 500, billed 1200, paid 700 -> closing 1000. Zed Labs (300) is only opening.
    expect(find.text('Opening'), findsWidgets);
    expect(find.text('Closing due'), findsWidgets);
    expect(find.text('ABC Pharma'), findsOneWidget);
    expect(find.text('1000'), findsWidgets);
    expect(find.text('1300'), findsWidgets); // total closing: ABC 1000 + Zed 300
    // open one vendor's statement
    await t.tap(find.text('ABC Pharma'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Opening due'), findsOneWidget);
    expect(find.text('Closing due'), findsWidgets);
  });

  testWidgets('patient account lists a patient with no fee and shows visits', (t) async {
    await _open(t, const PatientAccountScreen());
    expect(find.text('Ravi Desai Clinic'), findsOneWidget);
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Bhima'), findsOneWidget); // visited, nothing paid or billed
    await t.tap(find.text('Asha'));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('2 visits'), findsOneWidget);
    await t.tap(find.textContaining('2 visits'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Paracetamol'), findsWidgets);
  });

  testWidgets('appointment ledger shows the medicines column', (t) async {
    await _open(t, const AppointmentLedgerScreen());
    expect(find.text('Ravi Desai Clinic'), findsOneWidget);
    expect(find.text('Medicines'), findsWidgets);
    expect(find.textContaining('Paracetamol 1-0-1'), findsWidgets);
  });

  testWidgets('cashbook: vendor payment is money out, balance runs', (t) async {
    await _open(t, const CashbookScreen());
    expect(find.text('Ravi Desai Clinic'), findsOneWidget);
    expect(find.textContaining('ABC Pharma · Vendor payment'), findsOneWidget);
    expect(find.text('Opening'), findsWidgets);
    expect(find.text('Closing'), findsWidgets);
    // 1000 + 300 - 700 - 50 = 550
    expect(find.text('550'), findsWidgets);
  });

  testWidgets('profit & loss shows medicine purchases', (t) async {
    await _open(t, const LedgerReportScreen(report: 'profit', title: 'Profit & loss'));
    expect(find.textContaining('Medicine purchases'), findsOneWidget);
    expect(find.text('Loss'), findsOneWidget); // 500 income - 1200 expenses
  });

  testWidgets('medicine stock ledger: table by default, clinic under the title, two dropdowns', (t) async {
    await _open(t, const StockLedgerScreen());
    expect(find.text('Ravi Desai Clinic'), findsOneWidget);
    expect(find.text('Medicine stock ledger'), findsOneWidget);
    expect(find.text('Entries'), findsOneWidget);
    expect(find.byType(DropdownButton<String>), findsOneWidget); // the reason filter
    expect(find.text('Batch'), findsWidgets);
    expect(find.text('Vendor'), findsWidgets);
    expect(find.byType(ChoiceChip), findsNothing); // tabs are gone
  });

  testWidgets('purchases page: period, status, totals and a bill with no vendor', (t) async {
    await _open(t, const ClinicStockPage());
    await t.tap(find.text('Purchases'));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('This month'), findsOneWidget);
    expect(find.text('ABC Pharma'), findsOneWidget);
    expect(find.text('No vendor'), findsOneWidget);
    expect(find.text('Due ₹750'), findsOneWidget);
    expect(find.text('₹1300'), findsOneWidget); // bought 1250 + 50
    expect(find.text('₹500'), findsOneWidget); // paid
  });

  testWidgets('staff salary: a person paid from another clinic is shown as that, and not added to this clinic\'s totals', (t) async {
    await _open(t, const PayrollScreen());
    expect(find.text('Sunita'), findsOneWidget);
    expect(find.text('Priya'), findsOneWidget);
    expect(find.text('Paid in ABC Clinic'), findsOneWidget);
    // due 12000 = Sunita only; Priya's 15000 belongs to ABC
    expect(find.text('27000'), findsNothing);
    expect(find.text('12000'), findsWidgets);
  });

  testWidgets('staff salary: Pay on an unsaved month saves it and pays in one go', (t) async {
    _calls.clear();
    await _open(t, const PayrollScreen());
    expect(find.text('Edit'), findsOneWidget); // Priya is paid in ABC: no buttons on her card
    await t.tap(find.widgetWithText(FilledButton, 'Pay'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Pay Sunita'), findsOneWidget); // no advance owed: straight to the pay dialog
    expect(find.textContaining('Left to pay'), findsOneWidget);
    expect(find.text('Amount'), findsOneWidget);
    expect(find.text('Paid by'), findsOneWidget);
    expect(find.text('Date'), findsOneWidget);
    await t.tap(find.text('Pay').last);
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(_calls.where((c) => c.startsWith('PUT') && c.endsWith('doctor/payroll/entry')), hasLength(1));
    expect(_calls.where((c) => c.startsWith('POST') && c.endsWith('doctor/payroll/entry/55/pay')), hasLength(1));
  });

  testWidgets('staff salary: Pay with an advance owed opens the month first, Save then leads to the pay dialog', (t) async {
    _advOwed = 700;
    addTearDown(() => _advOwed = 0);
    _calls.clear();
    await _open(t, const PayrollScreen());
    await t.tap(find.widgetWithText(FilledButton, 'Pay'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Cut advance from this salary'), findsOneWidget);
    expect(find.text('Pay Sunita'), findsNothing);
    await t.tap(find.text('Save'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Pay Sunita'), findsOneWidget);
    expect(find.textContaining('Left to pay'), findsOneWidget);
  });

  testWidgets('staff salary: part paid shows Pay rest and Open expense in card and table', (t) async {
    _partPaid = true;
    addTearDown(() => _partPaid = false);
    await _open(t, const PayrollScreen());
    expect(find.text('Pay rest'), findsOneWidget);
    expect(find.text('Open expense'), findsOneWidget);
    expect(find.text('Edit'), findsNothing); // money is out: no editing
    await t.tap(find.byTooltip('Table view'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Pay rest'), findsOneWidget);
    expect(find.text('Open expense'), findsOneWidget);
  });

  for (final width in [360.0, 800.0, 1400.0]) {
    testWidgets('staff salary: table on ${width.toInt()}dp shows every column, and the buttons can be reached', (t) async {
      await _open(t, const PayrollScreen());
      t.view.physicalSize = Size(width * 3, 2340);
      await t.pump();
      await t.tap(find.byTooltip('Table view'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // every header is there, on every screen
      for (final h in ['EMPLOYEE', 'BASE', 'BONUS', 'DEDUCTIONS', 'ADVANCE CUT', 'NET', 'STATUS']) {
        expect(find.text(h), findsOneWidget, reason: h);
      }
      final sideways = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right);
      if (width >= 1000) {
        expect(sideways, findsNothing); // wide: all columns fit
        expect(find.textContaining('Swipe sideways'), findsNothing);
      } else {
        expect(sideways, findsOneWidget); // narrow: the whole table slides sideways
        expect(find.byType(Scrollbar), findsWidgets); // a visible bar says it slides
        expect(find.textContaining('Swipe sideways'), findsOneWidget);
        await t.dragUntilVisible(find.text('Edit'), sideways, const Offset(-150, 0));
        expect(t.getCenter(find.text('Edit')).dx, lessThan(width));
      }
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Pay'), findsOneWidget);
    });
  }

  testWidgets('staff salary: a part month says how many days it is for, in card and table', (t) async {
    _partMonth = true;
    addTearDown(() => _partMonth = false);
    await _open(t, const PayrollScreen());
    expect(find.text('Part month: 17 of 31 days'), findsOneWidget);
    await t.tap(find.byTooltip('Table view'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Part month: 17/31 days'), findsOneWidget); // shorter in the table: the name column is narrow
  });

  testWidgets('staff salary: Give advance on the card opens the advance dialog', (t) async {
    await _open(t, const PayrollScreen());
    await t.tap(find.text('Give advance'));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Give'), findsOneWidget); // the dialog's button
    expect(find.text('Employee'), findsOneWidget);
    expect(find.text('Amount'), findsOneWidget);
    expect(find.text('Paid by'), findsOneWidget);
    expect(find.text('Date'), findsOneWidget);
  });

  testWidgets('staff salary: Advances tab lists every advance and offers Give advance', (t) async {
    await _open(t, const PayrollScreen());
    await t.tap(find.text('Advances'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    // the test font is huge, so only the first advance row is on screen
    expect(find.text('STILL OWED BY STAFF'), findsOneWidget);
    expect(find.text('ADVANCES GIVEN'), findsOneWidget);
    expect(find.text('Sunita'), findsWidgets);
    await t.tap(find.text('Give advance'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Employee'), findsOneWidget);
  });

  testWidgets('staff salary: Edit has the hotel layout: cut-advance box ticked, amount, and the sum', (t) async {
    _advOwed = 700;
    addTearDown(() => _advOwed = 0);
    _calls.clear();
    await _open(t, const PayrollScreen());
    expect(find.textContaining('Advance 700 owed'), findsOneWidget);
    await t.tap(find.text('Edit'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Cut advance from this salary'), findsOneWidget);
    expect(find.text('Amount to cut'), findsOneWidget);
    expect(find.textContaining('Salary 12000 − advance 700'), findsOneWidget);
    expect(find.text('11300'), findsOneWidget);
    await t.tap(find.text('Save'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(_calls.where((c) => c.startsWith('PUT') && c.endsWith('doctor/payroll/entry')), hasLength(1));
    // the advance cut goes to advance_recovered, never to bonus or deductions
    expect(_lastEntry['advance_recovered'], 700);
    expect(_lastEntry['bonus'], 0);
    expect(_lastEntry['deductions'], 0);
  });

  testWidgets('staff salary: table view has Edit and Pay on the row, like the hotel sheet', (t) async {
    await _open(t, const PayrollScreen());
    await t.tap(find.byTooltip('Table view'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('EMPLOYEE'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Edit'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Pay'), findsOneWidget);
    expect(find.textContaining('Handled in ABC Clinic'), findsOneWidget); // Priya, paid in another clinic
  });

  testWidgets('staff salary: Settle on an advance row asks how, paid by and the date (hotel layout)', (t) async {
    await _open(t, const PayrollScreen());
    await t.tap(find.text('Advances'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('ADVANCES GIVEN'), findsOneWidget);
    await t.tap(find.widgetWithText(OutlinedButton, 'Settle')); // only the open 2000 has the button
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('How was it closed?'), findsOneWidget);
    expect(find.text('Paid by'), findsOneWidget);
    expect(find.text('Date'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Settle'), findsOneWidget);
  });
}
