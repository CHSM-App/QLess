import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

/// Excel opens this CSV directly. The BOM keeps Marathi notes readable.
String expensesCsv(List<Map<String, dynamic>> expenses) {
  String cell(Object? v) {
    var s = '${v ?? ''}';
    // a note starting with = + - @ would run as a formula in Excel
    if (v is String && s.startsWith(RegExp(r'[=+\-@]'))) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  final spent = expenses.fold<double>(0, (t, e) => t + (e['amount'] as num).toDouble());
  final rows = [
    ['Date', 'Category', 'Note', 'Paid by', 'Amount'],
    for (final e in expenses)
      [e['expense_date'], e['category'], e['note'], e['payment_mode'], e['amount']],
    [],
    ['Total', spent],
  ];
  return '﻿${rows.map((r) => r.map(cell).join(',')).join('\r\n')}';
}

/// Desktop has no share sheet for files, so it asks where to save; phones and
/// the web share. Returns a note to show the user, or null when they cancelled.
Future<String?> shareExpensesCsv(String name, List<Map<String, dynamic>> expenses) async {
  final bytes = Uint8List.fromList(utf8.encode(expensesCsv(expenses)));
  final desktop = !kIsWeb &&
      const {TargetPlatform.windows, TargetPlatform.macOS, TargetPlatform.linux}
          .contains(defaultTargetPlatform);
  if (desktop) {
    final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save Excel file',
        fileName: '$name.csv',
        type: FileType.custom,
        allowedExtensions: ['csv']);
    if (path == null) return null;
    await File(path).writeAsBytes(bytes);
    return 'Saved: $path';
  }
  await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(bytes, mimeType: 'text/csv')],
    fileNameOverrides: ['$name.csv'],
  ));
  return null;
}

Future<void> shareExpensesPdf(
    String name, String title, List<Map<String, dynamic>> expenses) async {
  final money = NumberFormat.currency(locale: 'en_IN', symbol: 'Rs. ', decimalDigits: 2);
  final spent = expenses.fold<double>(0, (t, e) => t + (e['amount'] as num).toDouble());
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(
      base: await PdfGoogleFonts.notoSansRegular(),
      bold: await PdfGoogleFonts.notoSansBold(),
      fontFallback: [await PdfGoogleFonts.notoSansDevanagariRegular()],
    ),
  );
  doc.addPage(pw.MultiPage(
    maxPages: 200,
    build: (_) => [
      pw.Text(title, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 8),
      pw.Text('Total expense: ${money.format(spent)}'),
      pw.SizedBox(height: 12),
      pw.TableHelper.fromTextArray(
        headers: ['Date', 'Category', 'Note', 'Paid by', 'Amount'],
        data: [
          for (final e in expenses)
            [e['expense_date'], e['category'], e['note'] ?? '', e['payment_mode'], money.format(e['amount'])],
        ],
      ),
    ],
  ));
  await Printing.sharePdf(bytes: await doc.save(), filename: '$name.pdf');
}
