import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qless/presentation/doctor/widgets/payment_section.dart';

void main() {
  testWidgets('with a total: shows the due and refuses more than it', (t) async {
    final key = GlobalKey<PaymentSectionState>();
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: Scaffold(
                body: PaymentSection(
                    key: key, appointmentId: 1, total: 500, initial: const {'amount': 200, 'mode': 'cash', 'status': 'paid'})))));
    expect(find.text('Amount ₹500  ·  Paid ₹200  ·  Due ₹300'), findsOneWidget);
    expect(find.text('Pending'), findsNothing);
    await t.enterText(find.byType(TextField), '400');
    expect(await key.currentState!.save(), 'Only ₹300 is due.');
    await t.enterText(find.byType(TextField), '-250');
    expect(await key.currentState!.save(), 'Paid cannot go below 0.');
  });
}
