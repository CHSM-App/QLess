import 'package:flutter/material.dart';
import 'package:qless/core/clinical_notes.dart' show PlanRow, planDue, planMoney, planRows;

/// "26 Root canal" + a green TODAY tag when it was worked on in that visit.
Widget _name(PlanRow r, TextStyle st) => Text.rich(TextSpan(text: r.$2, style: st, children: [
      if (r.$7) const TextSpan(text: '  TODAY', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF0F7B6C))),
    ]));

/// A visit's saved "Treatment plan" line as rows: tooth, procedure, status chip, fee.
/// Null when the text is not in the saved form (an older visit): the caller shows it as plain text.
Widget? planRowsView(String plan, {bool table = false}) {
  final rows = planRows(plan);
  if (rows == null) return null;
  Widget chip(String s) {
    final (bg, fg) = switch (s) {
      'Done' => (const Color(0xFFE3F5F1), const Color(0xFF0F7B6C)),
      'Ongoing' => (const Color(0xFFFFEFE2), const Color(0xFFB54708)),
      _ => (const Color(0xFFEDF0F4), const Color(0xFF4A5568)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Text(s, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)),
    );
  }

  if (table) {
    const head = TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .4, color: Color(0xFF718096));
    Widget c(String t, double w, {TextStyle? st, bool right = true}) =>
        SizedBox(width: w, child: Text(t, textAlign: right ? TextAlign.right : TextAlign.left, style: st ?? const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)));
    const line = BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFE2E8F0))));
    final fee = rows.fold<num>(0, (s, r) => s + (num.tryParse(r.$4) ?? 0));
    return Column(children: [
      Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [
        c('TOOTH', 54, st: head, right: false),
        const Expanded(child: Text('PROCEDURE', style: head)),
        c('STATUS', 90, st: head, right: false),
        c('FEE ₹', 70, st: head), c('PAID ₹', 70, st: head), c('DUE ₹', 70, st: head),
      ])),
      for (final r in rows)
        Container(
          decoration: line,
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            c(r.$1, 54, st: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800), right: false),
            Expanded(child: _name(r, const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
            SizedBox(width: 90, child: Align(alignment: Alignment.centerLeft, child: chip(r.$3))),
            c(planMoney(num.tryParse(r.$4) ?? 0), 70),
            c(planMoney(num.tryParse(r.$5) ?? 0), 70, st: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0F7B6C))),
            c(planMoney(planDue(r)), 70, st: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: planDue(r) > 0 ? const Color(0xFFB42318) : const Color(0xFF2D3748))),
          ]),
        ),
      Container(
        decoration: line,
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          const Expanded(child: Text('Total', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800))),
          c(planMoney(fee), 70, st: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          const SizedBox(width: 140),
        ]),
      ),
    ]);
  }

  return Column(children: [
    for (final r in rows)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          SizedBox(width: 34, child: Text(r.$1, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800))),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _name(r, const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            if ((num.tryParse(r.$6) ?? 0) > 0)
              Text('Received today ₹${planMoney(num.parse(r.$6))}',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF0F7B6C))),
            if ((num.tryParse(r.$5) ?? 0) > 0)
              Text('Paid ₹${planMoney(num.parse(r.$5))} in all${planDue(r) > 0 ? ' · Due ₹${planMoney(planDue(r))}' : ''}',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: planDue(r) > 0 ? const Color(0xFFB42318) : const Color(0xFF0F7B6C))),
          ])),
          const SizedBox(width: 8),
          chip(r.$3),
          SizedBox(width: 64, child: Text('₹${planMoney(num.parse(r.$4))}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
        ]),
      ),
  ]);
}
