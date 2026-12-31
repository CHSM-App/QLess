# Medicine stock: purchase bills, batches, expiry, vendor dues

How a clinic gets medicine into stock, tracks which lot it came in and who it
was bought from, and pays the supplier. Modelled on the Billing_Software
(Vittam) purchase flow, trimmed to what a clinic needs.

## The idea

- **Stock is an append-only ledger** (`Clinic_Stock_Movement`). Balance =
  `SUM(qty)`. Purchases add rows, prescriptions and corrections add negative
  rows. Quantity and price on a row never change after it is saved.
- **A purchase bill brings stock in.** One supplier invoice can carry several
  medicines. Each medicine line is one stock-in row.
- **Batch no, expiry, vendor, price and payment are all optional.** Only the
  medicine and quantity are required. A clinic that fills in nothing else gets
  exactly the old behaviour. There is no on/off switch.
- **Vendor money lives in the vendor ledger** (`vendor_entries`): a bill raises
  what the clinic owes, a payment lowers it. A purchase with a vendor and prices
  writes its bill (and payment) there in the same transaction, so nobody types
  it twice.

## Day-to-day flow

1. **Stock page → "Purchase bill"**: vendor (suggestions from past names),
   invoice no, bill date; one card per medicine (qty, price, batch no, expiry);
   total; Paid / Partial / Unpaid and, if paid, Cash / UPI / Card / Bank.
2. **Save**: every line is stock-in. With a vendor and prices there is one bill
   in the vendor ledger plus a payment if paid now. All in one transaction.
3. **Stock page → tap a medicine**: Purchase (one medicine), Remove (reason),
   Set count, Price & unit. Below: *Batches* (what is left per lot) and
   *History* (every change).
4. **Fix a purchase later**: tap ✎ on a purchase row in History. The whole bill
   opens again with every field filled in (vendor, invoice, date, each medicine's
   qty, price, batch, expiry, payment) and everything can be changed, like
   Vittam. Saving does not rewrite the stock rows: each old line is cancelled by
   an equal and opposite row and the corrected lines are saved as new rows (see
   *Editing a bill*). A purchase can be edited again from its newest entry only.
5. **Pay a supplier later**: edit the bill and set Paid (or raise the paid
   amount), or add a Payment in Ledger → Vendor & supplier.
6. **Expired or damaged stock**: Remove → Expired / Damaged. Nothing leaves stock
   on its own when a date passes.

## Rules worth knowing

- **Batches are worked out on read** (`GET /doctor/stock/:clinic/batches`). Each
  stock-in row is a batch; everything that went out is taken from the batch that
  expires first (FEFO), undated ones last. The total always equals the balance,
  and a deleted prescription's dispense simply comes back.
  Out-rows are not tied to a batch, so "left" is the FEFO view, not a record of
  which box was handed over.
- **Expiry is good through the whole day**: expired from the next day. "Soon" =
  30 days or less.
- **Editing a bill** (`PUT /doctor/stock/purchase`): in one transaction the old
  lines are cancelled by rows with `reverses_id` pointing at them, the new lines
  are inserted with a new `bill_group`, and the vendor-ledger bill moves to the
  new version (payments already made stay; a higher paid adds a payment dated
  today; a lower one rebuilds the payments). History then shows +100, -100,
  +120. Batches treat a cancelled line as never received, so its lot is not
  double counted. The old row shows "edited" and cannot be edited again.
- **Payment status is not stored.** It is read from the vendor ledger
  (`bill_amount` vs `paid_amount`). Lowering "paid" on an edit rebuilds the
  purchase's payments; raising it adds a payment dated today.
- **A re-sent save is recorded once**: the app sends a `bill_group` UUID per
  bill (and a `client_uuid` per single purchase).
- Negative stock is still allowed (medicine given before the purchase was keyed).

## Data

| Migration | Change |
|---|---|
| 037 | `vendor_entries` (vendor ledger; vendor is a name, not an id) |
| 038 | `Clinic_Stock_Movement.vendor` (`batch_no`, `expiry_date` already existed) |
| 039 | `vendor_entries.movement_id`: a single purchase's bill/payments |
| 040 | `Clinic_Stock_Movement.bill_group`, `invoice_no`; `vendor_entries.bill_group`: a multi-medicine bill's bill/payments |
| 041 | `Clinic_Stock_Movement.reverses_id`: the row an edit cancelled |
| 042 | `Clinic_Stock_Alert`: which expiry / low-stock push was already sent |
| 043 | `vendor_entries.payment_mode`: how a vendor payment was made; the cashbook shows it as money out |
| 044 | `receptionist_clinic`: which clinics a receptionist works in (existing ones copied in from `receptionist.clinic_id`) |
| 045 | salary can be paid in parts: unique index on `clinic_expenses.salary_entry_id` replaced by a plain one |
| 046 | `staff_salary_advances` settled_* columns: close an advance as paid back or forgiven |
| 047 | `receptionist.salary_history`: a new monthly salary applies from this month, earlier months keep the old rate |
| 048 | `receptionist.joining_date` / `left_date`: the month someone joins or leaves is paid pro rata |
| 049 | `clinic_expenses` title, vendor, `payment_status`; `expense_payments` (part payments of an expense; NULL status = paid in full, as before) |

Each has a `_rollback.sql`. Apply with `npm run migrate:up`.

## API (`routes/doctor/stock.js`)

| Route | Use |
|---|---|
| `POST /doctor/stock/purchase` | A bill with several medicines (+ vendor bill / payment) |
| `POST /doctor/stock/movement` | One purchase, adjustment or return |
| `PUT  /doctor/stock/purchase` | Edit a bill (`replaces` = any line's movement_id, new `bill_group`) |
| `GET  /doctor/stock/:clinic/purchase?movement_id=` | The whole bill a purchase row belongs to, to open it for editing |
| `GET  /doctor/stock/:clinic/batches?medicine_id=` | Lots with what is left |
| `GET  /doctor/stock/:clinic/expiring` | Batches with stock left that expired or expire within 90 days (the "Expiring soon" screen) |
| `GET  /doctor/stock/:clinic/vendors` | Supplier names for suggestions |
| `GET  /doctor/stock/:clinic/movements` | History (now with batch, expiry, vendor, bill and paid) |

UI: `clinic_stock_page.dart` (Purchase bill page, medicine sheet, edit dialog, Expiring soon banner and list).

## Alerts (`routes/doctor/insert/stockExpiry.js`)

Every morning at 9:00 (IST) the doctor gets a push for what is new, never the same alert twice:

- **Expiry:** a batch (with an expiry date and stock left) alerts as it reaches 90, 60, 30, 15, 7 days, the expiry day, and once when expired.
- **Low stock:** a medicine at or below its reorder level alerts once; it alerts again only after its stock went back above the level.

Sent alerts are remembered in `Clinic_Stock_Alert` (marked before sending, taken back if the send fails). Needs migration 042 and the doctor's FCM token. Doctors only, not receptionists.

## Not covered

- Which batch a given dispense came from (see FEFO note above).
- Free quantity, discounts, GST/HSN, bill scanning (Vittam has these; a clinic
  purchase does not need them).
- Profit from batch cost (Vittam has it; a clinic gives medicine inside the fee).
- An "expiring soon" list for the whole clinic; only the medicine sheet shows it.
- Vendor master table: vendor is a name, so "ABC" and "abc" are two vendors.
  Suggestions limit this; a table is the next step if it bites.
- A medicine's stock that already went out cannot be un-received: editing a
  purchase down below what was dispensed leaves the balance negative, which is
  allowed.
- No audit trail beyond the History rows (who edited is the creator of the
  cancelling row; the old values stay on the cancelled row).

## Demo and undo

`backend/scripts/add-demo-batches-vendors-9876000002.sql` (needs
`add-demo-stock-ledger-9876000002.sql` first); undo with
`remove-demo-batches-vendors-9876000002.sql`.
