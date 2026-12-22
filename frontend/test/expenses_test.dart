import 'package:flutter_test/flutter_test.dart';
import 'package:qless/presentation/doctor/screens/expenses_report.dart';
import 'package:qless/presentation/doctor/screens/expenses_report_screen.dart';
import 'package:qless/presentation/doctor/screens/expenses_screen.dart';

void main() {
  test('totals per category, biggest first', () {
    final totals = categoryTotals([
      {'category': 'Rent', 'amount': 100},
      {'category': 'Electricity', 'amount': 250.5},
      {'category': 'Rent', 'amount': 200},
    ]);
    expect(totals.map((e) => '${e.key}:${e.value}'), ['Rent:300.0', 'Electricity:250.5']);
  });

  test('months are grouped oldest first, empty months left out', () {
    final months = monthTotals([
      {'expense_date': '2027-03-31', 'amount': 20},
      {'expense_date': '2026-04-01', 'amount': 10},
      {'expense_date': '2026-04-30', 'amount': 5.5},
    ]);
    expect(months.map((m) => '${m.key.year}-${m.key.month}:${m.value}'), ['2026-4:15.5', '2027-3:20.0']);
  });

  test('csv has totals and no live formulas', () {
    final csv = expensesCsv([
      {'expense_date': '2026-12-05', 'category': 'Other', 'note': '=1+1 "x"', 'payment_mode': 'upi', 'amount': 100},
    ]);
    expect(csv, contains('"\'=1+1 ""x"""'));
    expect(csv, contains('"Total","100.0"'));
  });
}
