# Doctor Expenses: short design

**Changed 2026-12-21:** expenses only. Income and Balance were dropped at the doctor's request; lines below that mention them no longer apply.

## Intent
The doctor records clinic expenses in the app and sees, per month, what came in, what went out and what is left.

## In scope
- Entry point: **Expenses** item on the doctor profile screen (`profile_screen.dart`, next to "My Clinics").
- Screen: month picker; Income, Expense and Balance totals; total per category; list of entries; "+ New expense".
- Entry: date (default today, editable), category, amount, note (optional). Edit and delete (delete asks for confirmation).
- Categories: Electricity, Staff salary, Rent, Dental material, Lab charges, Water / Internet / Phone, Repair / Maintenance, Other.
- Income: sum of the doctor's paid rows in `dbo.appointment_payments` for the month.
- Separate books per clinic: the screen has a clinic selector (hidden when the doctor has one clinic). Every expense belongs to one clinic, and Income, Expense and Balance cover the selected clinic only.
- Doctor only. A doctor never sees another doctor's expenses.

## Not in scope
Personal (home) expenses, reports, PDF export, bill photos, a bottom-nav tab, staff access.

## Approaches
1. Plain list of expenses: fastest, but shows no balance.
2. **List plus monthly balance (chosen):** reuses the existing patient payments for income.
3. Reports, bill photos, PDF: much more work, can be added later.

## Proposed calls (correct if wrong)
- No combined "all clinics" total.
- Default categories as suggestions; the doctor may also type their own (30 characters).

## Left to the builder
New table and migration with rollback (next free number), backend routes following `routes/doctor/insert/payments.js`, the Flutter screen and API calls, and one backend test.
