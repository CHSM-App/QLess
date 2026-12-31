// Profile → Accounts (where money is entered) and Ledger (every ledger to look at, grouped by what it is about).
import 'package:flutter/material.dart';
import 'package:qless/presentation/doctor/screens/expenses_screen.dart';
import 'package:qless/presentation/doctor/screens/stock_ledger_screen.dart';

const _kText = Color(0xFF1A202C);
const _kMuted = Color(0xFF64748B);
const _kPrimary = Color(0xFF26C6B0);

// Like the hotel app's "Accounting ledgers": the screens where entries are made. The books themselves are under Ledger.
class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) => _ListPage(title: 'Accounts', groups: [
        _Group('ENTRIES', [
          _Row(Icons.account_balance_wallet_outlined, 'Expenses', 'Add rent, bills, repairs; recurring, vendors, categories', () => const ExpensesScreen()),
          _Row(Icons.badge_outlined, 'Staff salary & advance', 'Pay salary, give and settle advances', () => const PayrollScreen()),
        ]),
      ]);
}

class LedgersScreen extends StatelessWidget {
  const LedgersScreen({super.key});

  @override
  Widget build(BuildContext context) => _ListPage(title: 'Ledgers', groups: [
        _Group('MONEY', [
          _Row(Icons.payments_outlined, 'Clinic cashbook', 'Cash in hand: money in and out', () => const CashbookScreen()),
          _Row(Icons.account_balance_outlined, 'Clinic bank book', 'UPI, card and bank: money in and out', () => const CashbookScreen(bank: true)),
          _Row(Icons.receipt_outlined, 'Expense ledger', 'All expenses by date, with totals',
              () => const LedgerReportScreen(report: 'expenses', title: 'Expense ledger')),
        ]),
        _Group('PATIENTS', [
          _Row(Icons.receipt_long_outlined, 'Patient account', 'Fees, payments, dues', () => const PatientAccountScreen()),
          _Row(Icons.event_note_outlined, 'Appointments', 'Booked, done, cancelled', () => const AppointmentLedgerScreen()),
        ]),
        _Group('STAFF', [
          _Row(Icons.badge_outlined, 'Staff ledger', 'Salary, paid, due and advances', () => const StaffLedgerScreen()),
        ]),
        _Group('STOCK & SUPPLIERS', [
          _Row(Icons.inventory_2_outlined, 'Medicine stock', 'Purchase, given, balance', () => const StockLedgerScreen()),
          _Row(Icons.local_shipping_outlined, 'Vendor & supplier', 'Purchases and dues', () => const VendorLedgerScreen()),
        ]),
      ]);
}

// Profile → Reports: summaries (totals by month, profit). Entry-by-entry lists live in Ledgers.
class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context) => _ListPage(title: 'Reports', groups: [
        _Group('MONEY', [
          _Row(Icons.bar_chart_rounded, 'Monthly income vs expense', 'Last 12 months, profit or loss each month',
              () => const MonthlySummaryScreen()),
          _Row(Icons.trending_up_rounded, 'Profit & loss', 'Income minus expenses, for any period',
              () => const LedgerReportScreen(report: 'profit', title: 'Profit & loss')),
          _Row(Icons.hourglass_bottom_rounded, 'Outstanding payments', 'Who owes the clinic, biggest first',
              () => const OutstandingScreen()),
        ]),
        _Group('PATIENTS', [
          _Row(Icons.event_note_outlined, 'Appointments summary', 'Done, cancelled, skipped by month',
              () => const AppointmentsSummaryScreen()),
        ]),
      ]);
}

class _Row {
  final IconData icon;
  final String title, subtitle;
  final Widget Function()? page; // null = not built yet
  const _Row(this.icon, this.title, this.subtitle, this.page);
}

class _Group {
  final String name;
  final List<_Row> rows;
  const _Group(this.name, this.rows);
}

class _ListPage extends StatelessWidget {
  final String title;
  final List<_Group> groups;
  const _ListPage({required this.title, required this.groups});

  Widget _tile(BuildContext context, _Row r) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: r.page == null ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => r.page!())),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFEDF2F7)),
              boxShadow: const [BoxShadow(color: Color(0x0F1A202C), blurRadius: 6, offset: Offset(0, 2))],
            ),
            child: Row(children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: _kPrimary.withValues(alpha: .12), borderRadius: BorderRadius.circular(9)),
                child: Icon(r.icon, color: _kPrimary, size: 18),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _kText)),
                  const SizedBox(height: 1),
                  Text(r.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: _kMuted)),
                ]),
              ),
              if (r.page == null)
                const Text('Soon', style: TextStyle(color: _kMuted, fontSize: 12))
              else
                const Icon(Icons.chevron_right_rounded, color: _kMuted, size: 20),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          title: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _kText)),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: LayoutBuilder(builder: (context, box) {
              // two cards across on a tablet / laptop, one on a phone
              final two = box.maxWidth >= 640;
              final tileW = two ? (box.maxWidth - 32 - 12) / 2 : box.maxWidth - 32;
              return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                for (final g in groups) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                    child: Text(g.name, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1, color: _kMuted)),
                  ),
                  Wrap(spacing: 12, runSpacing: 8, children: [
                    for (final r in g.rows) SizedBox(width: tileW, child: _tile(context, r)),
                  ]),
                ],
              ]);
            }),
          ),
        ),
      );
}
