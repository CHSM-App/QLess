// Medicine stock ledger, laid out like the Vittam stock report: a period bar
// (preset + dates + search), a bordered grid Open / In / Out / Close per
// medicine with a Total row, and a tap-through to that medicine entry by entry.
// Backend returns the latest 200 changes; opening/closing are worked back from
// today's balance, so very old history beyond those 200 is not itemised.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui show TextDirection;

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:qless/presentation/doctor/screens/ledger_table_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart' show PdfColor, PdfPageFormat;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/core/network/network_errors.dart';
import 'package:qless/domain/models/clinic_stock.dart';
import 'package:qless/presentation/doctor/providers/doctor_view_model_provider.dart';
import 'package:qless/presentation/doctor/screens/expenses_screen.dart' show ExpensesScreen;
import 'package:qless/presentation/doctor/screens/doctor_prescription_history.dart' show DoctorPrescriptionDetailScreen;
import 'package:qless/presentation/shared/widgets/app_expandable_header_search.dart';

part 'patient_account_screen.dart';
part 'cashbook_screen.dart';
part 'appointment_ledger_screen.dart';
part 'payroll_screen.dart';
part 'ledger_reports_screen.dart';

const _primary = Color(0xFF26C6B0);
const _text = Color(0xFF2D3748);
const _sub = Color(0xFF718096);
const _green = Color(0xFF276749);
const _red = Color(0xFFC53030);
const _bg = Color(0xFFF5F7FA);
const _line = BorderSide(color: kTblLine, width: 1);

const _reason = {
  'purchase': 'Purchase', 'dispense': 'Given', 'administer': 'Injected',
  'adjust': 'Adjusted', 'return': 'Returned',
};

// Phone: full width. Laptop: content stays 1240 wide and centred, like Expenses.
Widget _wide(Widget child) => Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1240), child: child));

// Display only: Indian grouping (1,08,270). Exports keep the plain number.
String _group(String v) {
  final n = num.tryParse(v);
  if (n == null || v.trim().isEmpty) return v;
  final neg = n < 0;
  final fixed = n.abs().toStringAsFixed(v.contains('.') ? 2 : 0).split('.');
  final d = fixed[0];
  final head = d.length > 3 ? d.substring(0, d.length - 3).replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+$)'), (m) => '${m[1]},') + ',' + d.substring(d.length - 3) : d;
  return '${neg ? '-' : ''}$head${fixed.length > 1 ? '.${fixed[1]}' : ''}';
}

String _fmt(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
final _day = DateFormat('d MMM yy');

// ── Period presets (same list idea as Vittam reports) ─────────────────
enum _Preset {
  today('Today'), yesterday('Yesterday'), last7('Last 7 days'), thisMonth('This month'),
  lastMonth('Last month'), last3('Last 3 months'), all('All time'), custom('Custom range…');

  final String label;
  const _Preset(this.label);
}

DateTimeRange? _rangeFor(_Preset p) {
  final n = DateTime.now();
  final t = DateTime(n.year, n.month, n.day);
  switch (p) {
    case _Preset.today: return DateTimeRange(start: t, end: t);
    case _Preset.yesterday:
      final y = t.subtract(const Duration(days: 1));
      return DateTimeRange(start: y, end: y);
    case _Preset.last7: return DateTimeRange(start: t.subtract(const Duration(days: 6)), end: t);
    case _Preset.thisMonth: return DateTimeRange(start: DateTime(n.year, n.month, 1), end: t);
    case _Preset.lastMonth:
      return DateTimeRange(start: DateTime(n.year, n.month - 1, 1), end: DateTime(n.year, n.month, 0));
    case _Preset.last3: return DateTimeRange(start: DateTime(n.year, n.month - 2, 1), end: t);
    default: return null; // all time / custom
  }
}

// ── Export: PDF, or CSV (opens in Excel) ───────────────────────────────
Future<void> _export(BuildContext context, bool pdf, String title, List<String> head,
    List<List<String>> rows, List<String> foot) async {
  final clinic = (ProviderScope.containerOf(context).read(doctorLoginViewModelProvider).clinicName ?? '').trim();
  final name = title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
  final all = [head, ...rows, foot];
  final Uint8List bytes;
  if (pdf) {
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(
        base: await PdfGoogleFonts.notoSansRegular(),
        bold: await PdfGoogleFonts.notoSansBold(),
      ),
    );
    final made = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());
    // A column is a number column when every filled cell is a number: right-aligned, Indian grouping.
    final numeric = <int>{
      for (var c = 0; c < head.length; c++)
        if (rows.any((r) => r[c].trim().isNotEmpty) && rows.every((r) => r[c].trim().isEmpty || num.tryParse(r[c].trim()) != null)) c,
    };
    String cell(String v, int c) => numeric.contains(c) ? _group(v) : v;
    const ink = PdfColor.fromInt(0xFF1E293B), muted = PdfColor.fromInt(0xFF64748B);
    const rule = PdfColor.fromInt(0xFFE2E8F0), headBg = PdfColor.fromInt(0xFFF1F5F9), teal = PdfColor.fromInt(0xFF26C6B0);
    // Landscape: ledgers have up to 11 columns and did not fit upright.
    doc.addPage(pw.MultiPage(
      maxPages: 200,
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(32, 30, 32, 30),
      footer: (c) => pw.Container(
        padding: const pw.EdgeInsets.only(top: 6),
        decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: rule, width: 0.6))),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('${clinic.isEmpty ? '' : '$clinic · '}Generated $made',
              style: const pw.TextStyle(fontSize: 8, color: muted)),
          pw.Text('Page ${c.pageNumber} of ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: muted)),
        ]),
      ),
      build: (_) => [
        pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 10),
          margin: const pw.EdgeInsets.only(bottom: 12),
          decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: teal, width: 2))),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              if (clinic.isNotEmpty)
                pw.Text(clinic, style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold, color: ink)),
              pw.SizedBox(height: 2),
              pw.Text(title, style: const pw.TextStyle(fontSize: 11, color: muted)),
            ]),
            pw.Text('${rows.length} ${rows.length == 1 ? 'entry' : 'entries'}', style: const pw.TextStyle(fontSize: 9, color: muted)),
          ]),
        ),
        pw.Table(
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: rule, width: 0.5), bottom: pw.BorderSide(color: rule, width: 0.5)),
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: headBg),
              children: [
                for (var c = 0; c < head.length; c++)
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    child: pw.Text(head[c].toUpperCase(),
                        textAlign: numeric.contains(c) ? pw.TextAlign.right : pw.TextAlign.left,
                        style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: muted)),
                  ),
              ],
            ),
            for (final r in rows)
              pw.TableRow(children: [
                for (var c = 0; c < head.length; c++)
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                    child: pw.Text(cell(r[c], c),
                        textAlign: numeric.contains(c) ? pw.TextAlign.right : pw.TextAlign.left,
                        style: const pw.TextStyle(fontSize: 8.5, color: ink)),
                  ),
              ]),
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: headBg),
              children: [
                for (var c = 0; c < head.length; c++)
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    child: pw.Text(cell(foot[c], c),
                        textAlign: numeric.contains(c) ? pw.TextAlign.right : pw.TextAlign.left,
                        style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: ink)),
                  ),
              ],
            ),
          ],
        ),
      ],
    ));
    bytes = await doc.save();
  } else {
    bytes = _xlsx(all, [if (clinic.isNotEmpty) clinic, title]);
  }
  final file = '$name.${pdf ? 'pdf' : 'xlsx'}';
  // Desktop has no share sheet for files: ask where to save. Phone/web: share sheet.
  final desktop = !kIsWeb &&
      const {TargetPlatform.windows, TargetPlatform.macOS, TargetPlatform.linux}.contains(defaultTargetPlatform);
  if (desktop) {
    final path = await FilePicker.platform.saveFile(
        dialogTitle: pdf ? 'Save PDF' : 'Save Excel file',
        fileName: file,
        type: FileType.custom,
        allowedExtensions: [pdf ? 'pdf' : 'xlsx']);
    if (path == null) return;
    await File(path).writeAsBytes(bytes);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved: $path')));
    }
    return;
  }
  await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(bytes, mimeType: pdf ? 'application/pdf' : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')],
    fileNameOverrides: [file],
  ));
}

// A real .xlsx (zip of XML): column widths fit the text, so dates never show ####.
// First row (head) and last row (total) are bold; numbers are numbers.
Uint8List _xlsx(List<List<String>> all, [List<String> top = const []]) {
  final off = top.isEmpty ? 0 : top.length + 1; // title rows, then a blank row
  String esc(String v) =>
      v.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
  String ref(int c, int r) => '${String.fromCharCode(65 + c)}${r + 1 + off}';
  final cols = all.first.length;
  final width = [
    for (var c = 0; c < cols; c++)
      (all.map((r) => r[c].length).reduce((a, b) => a > b ? a : b) + 3).clamp(8, 60),
  ];
  final rows = StringBuffer();
  for (var t = 0; t < top.length; t++) {
    rows.write('<row r="${t + 1}"><c r="A${t + 1}" s="1" t="inlineStr"><is><t>${esc(top[t])}</t></is></c></row>');
  }
  for (var r = 0; r < all.length; r++) {
    final bold = r == 0 || r == all.length - 1 ? ' s="1"' : '';
    rows.write('<row r="${r + 1 + off}">');
    for (var c = 0; c < cols; c++) {
      final v = all[r][c];
      if (v.isEmpty) continue;
      final n = r == 0 || r == all.length - 1 ? null : num.tryParse(v);
      rows.write(n != null
          ? '<c r="${ref(c, r)}"$bold><v>$n</v></c>'
          : '<c r="${ref(c, r)}"$bold t="inlineStr"><is><t>${esc(v)}</t></is></c>');
    }
    rows.write('</row>');
  }
  const ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const pkg = 'http://schemas.openxmlformats.org/package/2006/relationships';
  final files = <String, String>{
    '[Content_Types].xml':
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>',
    '_rels/.rels': '<Relationships xmlns="$pkg"><Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '<workbook xmlns="$ns" xmlns:r="$rel"><sheets><sheet name="Ledger" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels':
        '<Relationships xmlns="$pkg"><Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="$rel/styles" Target="styles.xml"/></Relationships>',
    'xl/styles.xml':
        '<styleSheet xmlns="$ns"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs></styleSheet>',
    'xl/worksheets/sheet1.xml':
        '<worksheet xmlns="$ns"><cols>${[for (var c = 0; c < cols; c++) '<col min="${c + 1}" max="${c + 1}" width="${width[c]}" customWidth="1"/>'].join()}</cols>'
        '<sheetData>$rows</sheetData></worksheet>',
  };
  final zip = Archive();
  files.forEach((name, xml) {
    final b = utf8.encode(xml);
    zip.addFile(ArchiveFile(name, b.length, b));
  });
  return Uint8List.fromList(ZipEncoder().encode(zip)!);
}

// ── Data ───────────────────────────────────────────────────────────────
class _Data {
  final Map<int, ClinicStockItem> stock; // today's balance, for status chips
  final List<Map<String, dynamic>> sums; // per medicine: opening, in_qty, out_qty, closing
  const _Data(this.stock, this.sums);
}

String? _iso(DateTime? d) => d == null ? null : DateFormat('yyyy-MM-dd').format(d);
Map<String, String> _q(DateTimeRange? r) =>
    {if (r != null) 'from': _iso(r.start)!, if (r != null) 'to': _iso(r.end)!};

// Opening / in / out / closing come from the backend (summed in SQL), so they
// stay right however many entries there are.
final _ledgerProvider =
    FutureProvider.autoDispose.family<_Data, (String, DateTimeRange?)>((ref, k) async {
  final dio = await ref.read(dioProvider.future);
  final stock = await ref.watch(clinicStockProvider(k.$1).future);
  final res = await dio.get('doctor/stock/${k.$1}/ledger', queryParameters: _q(k.$2));
  final sums = ((res.data as Map)['data'] as List? ?? const []).cast<Map<String, dynamic>>();
  return _Data(stock, sums);
});

final _entriesProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, (String, int?, DateTimeRange?)>((ref, k) async {
  final dio = await ref.read(dioProvider.future);
  final res = await dio.get('doctor/stock/${k.$1}/movements',
      queryParameters: {if (k.$2 != null) 'medicine_id': k.$2, ..._q(k.$3)});
  // An edited purchase and the row that cancelled it net to zero: leave both out, so the
  // ledger shows what really came in and went out (same rule as the backend's /ledger totals).
  final list = ((res.data as Map)['data'] as List? ?? const []).cast<Map<String, dynamic>>()
      .where((m) => m['reverses_id'] == null && m['reversed'] != 1 && m['reversed'] != true).toList();
  list.sort((a, b) {
    final c = '${b['created_at']}'.compareTo('${a['created_at']}');
    return c != 0 ? c : ((b['movement_id'] as num?) ?? 0).compareTo((a['movement_id'] as num?) ?? 0);
  });
  return list;
});

// "Purchase - Invoice 118", not "Purchase - Purchase - Invoice 118".
String _particulars(Map<String, dynamic> m) {
  final r = '${_reason[m['reason']] ?? m['reason']}';
  final who = m['patient_name'] is String ? (m['patient_name'] as String).trim() : '';
  if (who.isNotEmpty) return '$r to $who'; // dispense / administer: the patient it went to
  final n = m['note'] is String ? (m['note'] as String).trim() : '';
  if (n.isEmpty) return r;
  return n.toLowerCase().startsWith(r.toLowerCase()) ? n : '$r - $n';
}

String _str(Map<String, dynamic> m, String k) => m[k] is String ? (m[k] as String).trim() : '';
String _expiryOf(Map<String, dynamic> m, [String f = 'd MMM yy']) {
  final d = DateTime.tryParse('${m['expiry_date']}');
  return d == null ? '' : DateFormat(f).format(d);
}
String _rateOf(Map<String, dynamic> m) {
  final c = num.tryParse('${m['unit_cost']}');
  return c == null ? '' : _fmt(c);
}
// Batch / expiry / vendor of a stock-in row, for the phone cards.
List<String> _lotBits(Map<String, dynamic> m) => [
      if (_str(m, 'batch_no').isNotEmpty) 'Batch ${_str(m, 'batch_no')}',
      if (_expiryOf(m).isNotEmpty) 'Exp ${_expiryOf(m)}',
      if (_str(m, 'vendor').isNotEmpty) _str(m, 'vendor'),
      if (_rateOf(m).isNotEmpty) '₹${_rateOf(m)}',
    ];

// One day's entries folded to one per medicine+reason (4 patients got Paracetamol = 1 row).
// Purchases are not folded: each has its own batch, expiry and vendor.
List<List<Map<String, dynamic>>> _groupDay(List<Map<String, dynamic>> l) {
  final g = <String, List<Map<String, dynamic>>>{};
  for (final m in l) {
    // in and out stay apart: +32 and -32 adjusted would fold to a blank row while the day total counts both
    (g[m['reason'] == 'purchase' ? 'p${m['movement_id']}' : '${m['medicine_id']}|${m['reason']}|${_qty(m) < 0}'] ??= []).add(m);
  }
  return g.values.toList();
}

Map<String, dynamic> _merged(List<Map<String, dynamic>> g) {
  if (g.length == 1) return g.first;
  final r = '${_reason[g.first['reason']] ?? g.first['reason']}';
  final pts = g.every((m) => m['patient_name'] is String && (m['patient_name'] as String).trim().isNotEmpty);
  return {
    ...g.first,
    'qty': g.fold<num>(0, (a, m) => a + (num.tryParse('${m['qty']}') ?? 0)),
    'patient_name': null,
    'batch_no': null, 'expiry_date': null, 'vendor': null, 'unit_cost': null,
    'note': pts ? '$r to ${g.length} patients' : '$r · ${g.length} entries',
  };
}

num _qty(Map<String, dynamic> m) => num.tryParse('${m['qty']}') ?? 0;
DateTime? _at(Map<String, dynamic> m) => DateTime.tryParse('${m['created_at']}');

class _Line {
  final ClinicStockItem item;
  final num open, inQty, out, close;
  const _Line(this.item, this.open, this.inQty, this.out, this.close);
}

List<_Line> _lines(_Data d) {
  final out = <_Line>[];
  for (final r in d.sums) {
    final it = d.stock[r['medicine_id']];
    if (it == null) continue;
    num n(String k) => num.tryParse('${r[k]}') ?? 0;
    out.add(_Line(it, n('opening'), n('in_qty'), n('out_qty'), n('closing')));
  }
  out.sort((a, b) => (a.item.medicineName ?? '').compareTo(b.item.medicineName ?? ''));
  return out;
}

// ── Screen ─────────────────────────────────────────────────────────────
class StockLedgerScreen extends ConsumerStatefulWidget {
  const StockLedgerScreen({super.key});
  @override
  ConsumerState<StockLedgerScreen> createState() => _StockLedgerScreenState();
}

class _StockLedgerScreenState extends ConsumerState<StockLedgerScreen> {
  _Preset _preset = _Preset.thisMonth;
  DateTimeRange? _range = _rangeFor(_Preset.thisMonth);
  bool _byMedicine = false; // false = day-wise entries, true = Opening/In/Out/Closing per medicine
  bool? _asTable; // null = default: table view
  bool _searching = false;
  String _search = '';
  String _reasonFilter = 'all';
  List<String> _expHead = const [];
  List<List<String>> _expRows = const [];
  List<String> _expFoot = const [];

  Future<void> _custom() async {
    final r = await pickDateRange(
        context: context, firstDate: DateTime(2020), lastDate: DateTime.now(),
        initialDateRange: _range);
    if (r != null) setState(() { _preset = _Preset.custom; _range = r; });
  }

  String get _rangeLabel => _range == null
      ? 'All dates'
      : _range!.start == _range!.end
          ? _day.format(_range!.start)
          : '${_day.format(_range!.start)} – ${_day.format(_range!.end)}';

  @override
  Widget build(BuildContext context) {
    final clinicId = ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicId)) ?? '';
    final data = ref.watch(_ledgerProvider((clinicId, _range)));
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: _searchTitle(ref, _searching, 'Medicine stock ledger', 'Search medicine or note', (v) => setState(() => _search = v)),
        actions: [
          _viewBtn(_asTable ?? true, (v) => setState(() => _asTable = v)),
          PopupMenuButton<bool>(
            tooltip: 'Download',
            icon: const Icon(Icons.file_download_outlined),
            onSelected: (pdf) => _expRows.isEmpty
                ? null
                : _export(context, pdf, 'Medicine stock ledger $_rangeLabel', _expHead, _expRows, _expFoot),
            itemBuilder: (_) => const [
              PopupMenuItem(value: true, child: ListTile(
                  dense: true, contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.picture_as_pdf_outlined), title: Text('PDF'))),
              PopupMenuItem(value: false, child: ListTile(
                  dense: true, contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.table_chart_outlined), title: Text('Excel'))),
            ],
          ),
        ],
      ),
      body: _wide(Column(children: [
        _filterBar(),
        Expanded(
          child: _byMedicine ? _medicineBody(data) : _entriesBody(clinicId, data),
        ),
      ])),
    );
  }

  Widget _filterBar() => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 38,
            child: Row(children: [
                  _periodPill(DropdownButtonHideUnderline(
                      child: DropdownButton<_Preset>(
                        value: _preset,
                        isDense: true,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF1A202C)),
                        icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                        items: [for (final p in _Preset.values) DropdownMenuItem(value: p, child: Text(p.label))],
                        onChanged: (p) {
                          if (p == null) return;
                          if (p == _Preset.custom) { _custom(); return; }
                          setState(() { _preset = p; _range = _rangeFor(p); });
                        },
                      ),
                    )),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: _custom,
                      child: Align(alignment: Alignment.centerLeft,
                          child: Text(_rangeLabel, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B)))),
                    ),
                  ),
                  _toggleIcons(true, (_) {}, showView: false, groups: [
                    _FGroup('Show', const [('entries', 'Entries'), ('medicines', 'All medicines')],
                        () => _byMedicine ? 'medicines' : 'entries', (v) => setState(() => _byMedicine = v == 'medicines')),
                    _FGroup('Reason', _reasons, () => _reasonFilter, (v) => setState(() => _reasonFilter = v)),
                  ]),
                ]),
          ),
        ]),
      );

  // Two dropdowns instead of rows of tabs: what to show, and (for entries) which kind.
  static const _reasons = [
    ('all', 'All'), ('purchase', 'Purchase'), ('dispense', 'Given'),
    ('administer', 'Injected'), ('adjust', 'Adjusted'), ('return', 'Returned'),
  ];

  // Every medicine: Opening / In / Out / Closing for the ledger's dates (like the
  // hotel Bar report). Tap a medicine for its own statement.
  Widget _medicineBody(AsyncValue<_Data> data) => data.when(
        loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
        error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
            child: Text('Could not load ledger: ${errorMessage(e)}', textAlign: TextAlign.center))),
        data: (d) {
          final q = _search.toLowerCase();
          final lines = _lines(d).where((l) => (l.item.medicineName ?? '').toLowerCase().contains(q)).toList();
          num sum(num Function(_Line) g) => lines.fold<num>(0, (a, l) => a + g(l));
          _expHead = const ['Medicine', 'Open', 'In', 'Out', 'Close'];
          _expRows = [
            for (final l in lines)
              [l.item.medicineName ?? 'Medicine', _fmt(l.open), _fmt(l.inQty), _fmt(l.out), _fmt(l.close)],
          ];
          _expFoot = ['Total', '', _fmt(sum((l) => l.inQty)),
              _fmt(sum((l) => l.out)), ''];
          if (lines.isEmpty) return const Center(child: Text('No medicines', style: TextStyle(color: _sub)));
          final asTable = _asTable ?? true;
          if (asTable) {
            return _Grid(
 money: false,
              head: const ['Medicine', 'Open', 'In', 'Out', 'Close'],
              rows: _expRows,
              footer: _expFoot,
              onTap: (i) => _open(lines[i], d),
            );
          }
          Widget cell(String t, num v, [Color? c]) => Expanded(
                child: Column(children: [
                  Text(t, style: const TextStyle(fontSize: 10.5, color: _sub)),
                  const SizedBox(height: 2),
                  Text(_fmt(v), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c ?? _text)),
                ]),
              );
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: lines.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final l = lines[i];
              return Card(
                margin: EdgeInsets.zero,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _open(l, d),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text('${l.item.medicineName ?? 'Medicine'}${l.item.unit != null ? ' · ${l.item.unit}' : ''}',
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _text))),
                        const Icon(Icons.chevron_right_rounded, color: _sub, size: 20),
                      ]),
                      const Divider(height: 16),
                      Row(children: [
                        cell('Opening', l.open),
                        cell('In', l.inQty, _green),
                        cell('Out', l.out, _red),
                        cell('Closing', l.close, l.close < 0 ? _red : null),
                      ]),
                    ]),
                  ),
                ),
              );
            },
          );
        },
      );

  // Like the hotel ledger: stat boxes, filter chips, then every entry grouped by
  // day. Phone = a card per entry under a day header; wide screen = one table
  // with a total row per day and a grand total pinned at the bottom.
  Widget _entriesBody(String clinicId, AsyncValue<_Data> summary) {
    final async = ref.watch(_entriesProvider((clinicId, null, _range)));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator(color: _primary)),
      error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24),
          child: Text('Could not load ledger: ${errorMessage(e)}', textAlign: TextAlign.center))),
      data: (all) {
        final q = _search.toLowerCase();
        final rows = all.where((m) =>
            (_reasonFilter == 'all' || m['reason'] == _reasonFilter) &&
            // medicine, note, batch, vendor, invoice and patient are all searchable
            ['medicine_name', 'note', 'batch_no', 'vendor', 'invoice_no', 'patient_name']
                .any((k) => '${m[k] ?? ''}'.toLowerCase().contains(q))).toList();
        num tIn = 0, tOut = 0;
        final days = <String, List<Map<String, dynamic>>>{};
        for (final m in rows) {
          final v = _qty(m);
          v > 0 ? tIn += v : tOut += -v;
          final at = _at(m);
          (days[at == null ? '' : DateFormat('yyyy-MM-dd').format(at)] ??= []).add(m);
        }
        String dayLabel(String k) =>
            k.isEmpty ? '' : DateFormat('EEE, d MMM yyyy').format(DateTime.parse(k));
        num dIn(List<Map<String, dynamic>> l) => l.fold<num>(0, (a, m) => a + (_qty(m) > 0 ? _qty(m) : 0));
        num dOut(List<Map<String, dynamic>> l) => l.fold<num>(0, (a, m) => a + (_qty(m) < 0 ? -_qty(m) : 0));

        _expHead = const ['Date', 'Medicine', 'Reason', 'Batch', 'Expiry', 'Vendor', 'In', 'Out', 'Rate', 'By', 'Note'];
        _expRows = [
          for (final m in rows)
            [
              _at(m) == null ? '' : DateFormat('yyyy-MM-dd').format(_at(m)!),
              '${m['medicine_name'] ?? ''}', _reason[m['reason']] ?? '${m['reason']}',
              _str(m, 'batch_no'), _expiryOf(m, 'yyyy-MM-dd'), _str(m, 'vendor'),
              _qty(m) > 0 ? _fmt(_qty(m)) : '', _qty(m) < 0 ? _fmt(-_qty(m)) : '', _rateOf(m),
              '${m['created_by_name'] ?? ''}', '${m['note'] ?? ''}',
            ],
        ];
        _expFoot = ['Total', '', '', '', '', '', _fmt(tIn), _fmt(tOut), '', '', ''];

        Widget stat(String t, String v, Color c) => Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.shade200)),
                child: Column(children: [
                  Text(v, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: c)),
                  const SizedBox(height: 2),
                  Text(t, style: const TextStyle(fontSize: 11, color: _sub)),
                ]),
              ),
            );
        final head = Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: Row(children: [
              stat('Stock in', _fmt(tIn), _green),
              const SizedBox(width: 8),
              stat('Stock out', _fmt(tOut), _red),
              const SizedBox(width: 8),
              stat('Net', _fmt(tIn - tOut), _text),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
            child: Align(alignment: Alignment.centerLeft,
                child: Text('${rows.length} ${rows.length == 1 ? 'entry' : 'entries'}',
                    style: const TextStyle(fontSize: 12, color: _sub))),
          ),
        ]);

        if (rows.isEmpty) {
          return Column(children: [head, const Expanded(child: Center(child: Text('Nothing for these dates',
              style: TextStyle(color: _sub))))]);
        }

        // Tap a row -> the medicine statement for just that day (opening, entries, closing).
        void openGroup(List<Map<String, dynamic>> g) {
          final d = summary.valueOrNull;
          final at = _at(g.first);
          if (d == null || at == null) return;
          final id = g.first['medicine_id'];
          final base = _lines(d).where((l) => l.item.medicineId == id).firstOrNull;
          if (base == null) return;
          final day = DateTime(at.year, at.month, at.day);
          num open = base.open, i = 0, o = 0;
          for (final m in all) {
            final t = _at(m);
            if (m['medicine_id'] != id || t == null) continue;
            final q = _qty(m);
            final md = DateTime(t.year, t.month, t.day);
            if (md.isBefore(day)) {
              open += q;
            } else if (md == day) {
              q > 0 ? i += q : o += -q;
            }
          }
          Navigator.push(context, MaterialPageRoute(builder: (_) => _MedicineEntries(
              line: _Line(base.item, open, i, o, open + i - o),
              clinicId: ref.read(doctorLoginViewModelProvider).clinicId ?? '',
              range: DateTimeRange(start: day, end: day),
              label: DateFormat('EEE, d MMM yyyy').format(day))));
        }

        final asTable = _asTable ?? true;
        if (asTable) {
          final tRows = <List<String>>[];
          final dayRows = <int>{};
          final owner = <int, List<Map<String, dynamic>>>{};
          for (final e in days.entries) {
            final groups = _groupDay(e.value);
            dayRows.add(tRows.length);
            tRows.add([dayLabel(e.key), '${groups.length} ${groups.length == 1 ? 'entry' : 'entries'}', '', '', '', '',
                _fmt(dIn(e.value)), _fmt(dOut(e.value)), '', '']);
            for (final g in groups) {
              final m = _merged(g);
              owner[tRows.length] = g;
              tRows.add([
                _at(m) == null ? '' : DateFormat('h:mm a').format(_at(m)!),
                '${m['medicine_name'] ?? ''}',
                _particulars(m),
                _str(m, 'batch_no'), _expiryOf(m), _str(m, 'vendor'),
                _qty(m) > 0 ? _fmt(_qty(m)) : '', _qty(m) < 0 ? _fmt(-_qty(m)) : '', _rateOf(m),
                '${m['created_by_name'] ?? ''}',
              ]);
            }
          }
          return Column(children: [
            head,
            Expanded(
              child: _Grid(
 money: false,
                head: const ['Date', 'Medicine', 'Details', 'Batch', 'Expiry', 'Vendor', 'In', 'Out', 'Rate', 'By'],
                rows: tRows,
                dayRows: dayRows,
                footer: ['Total', '', '', '', '', '', _fmt(tIn), _fmt(tOut), '', ''],
                leftCols: const {0, 1, 2, 3, 4, 5, 9},
                onTap: (i) {
                  final m = owner[i];
                  if (m != null) openGroup(m);
                },
              ),
            ),
          ]);
        }

        return Column(children: [
          head,
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [
              for (final e in days.entries) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
                  child: Row(children: [
                    Expanded(child: Text(dayLabel(e.key),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _text))),
                    Text('In ${_fmt(dIn(e.value))} · Out ${_fmt(dOut(e.value))}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _sub)),
                  ]),
                ),
                for (final g in _groupDay(e.value)) _entryCard(_merged(g), () => openGroup(g)),
              ],
            ]),
          ),
        ]);
      },
    );
  }

  Widget _entryCard(Map<String, dynamic> m, VoidCallback onTap) {
    final v = _qty(m);
    final isIn = v > 0;
    final color = isIn ? _green : _red;
    final at = _at(m);
    final sub = [
      if (at != null) DateFormat('h:mm a').format(at),
      if ('${m['created_by_name'] ?? ''}'.isNotEmpty) '${m['created_by_name']}',
      if (m['note'] is String && (m['note'] as String).isNotEmpty) m['note'],
      ..._lotBits(m),
      if (m['prescription_id'] != null) 'Rx #${m['prescription_id']}',
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
              child: Icon(isIn ? Icons.south_west_rounded : Icons.north_east_rounded, color: color, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${m['medicine_name'] ?? 'Medicine'}',
                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: _text)),
                if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 12.5, color: _sub, height: 1.3)),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(10)),
                  child: Text(_reason[m['reason']] ?? '${m['reason']}',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF2B6CB0))),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            Text('${isIn ? '+ ' : '- '}${_fmt(v.abs())}',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
          ]),
        ),
      ),
    );
  }

  void _open(_Line l, _Data d) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => _MedicineEntries(line: l, clinicId: ref.read(doctorLoginViewModelProvider).clinicId ?? '', range: _range, label: _rangeLabel)));

}

// ── One medicine, entry by entry with running balance ──────────────────
class _MedicineEntries extends ConsumerWidget {
  final _Line line;
  final String clinicId;
  final DateTimeRange? range;
  final String label;
  const _MedicineEntries({required this.line, required this.clinicId, required this.range, required this.label});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_entriesProvider((clinicId, line.item.medicineId, range)));
    return data.when(
      loading: () => Scaffold(appBar: AppBar(title: Text(line.item.medicineName ?? 'Medicine')),
          body: _wide(const Center(child: CircularProgressIndicator(color: _primary)))),
      error: (e, _) => Scaffold(appBar: AppBar(title: Text(line.item.medicineName ?? 'Medicine')),
          body: _wide(Center(child: Text('Could not load: ${errorMessage(e)}')))),
      data: (mine) => _body(context, ref, mine),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, List<Map<String, dynamic>> mine) {
    // mine is newest first, already limited to this medicine and period.
    // Statement (Vittam customer-statement style): opening row, then every entry
    // oldest first with the running balance, closing balance in the footer.
    const head = ['Date', 'Particulars', 'Batch', 'Expiry', 'Vendor', 'In', 'Out', 'Rate', 'Balance'];
    final rows = <List<String>>[['', 'Opening balance', '', '', '', '', '', '', _fmt(line.open)]];
    num bal = line.open;
    final entries = mine.reversed.toList(), afters = <num>[]; // each entry and the balance after it, for the detail dialog
    for (final m in entries) {
      final q = _qty(m);
      final at = _at(m);
      bal += q;
      afters.add(bal);
      rows.add([
        at == null ? '' : DateFormat('d MMM').format(at),
        _particulars(m),
        _str(m, 'batch_no'), _expiryOf(m), _str(m, 'vendor'),
        q > 0 ? _fmt(q) : '',
        q < 0 ? _fmt(-q) : '',
        _rateOf(m),
        _fmt(bal),
      ]);
    }
    final tableN = ValueNotifier<bool>(true); // table by default; the header icon switches to cards
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
        title: _searchTitle(ref, false, line.item.medicineName ?? 'Medicine', '', (_) {}),
        actions: [
          ValueListenableBuilder<bool>(valueListenable: tableN, builder: (_, t, __) => _viewBtn(t, (v) => tableN.value = v)),
          PopupMenuButton<bool>(
            tooltip: 'Download',
            icon: const Icon(Icons.file_download_outlined),
            onSelected: (pdf) => rows.length == 1
                ? null
                : _export(context, pdf, '${line.item.medicineName ?? 'Medicine'} ledger $label',
                    head, rows,
                    ['', 'Closing balance', '', '', '', _fmt(line.inQty), _fmt(line.out), '', _fmt(line.close)]),
            itemBuilder: (_) => const [
              PopupMenuItem(value: true, child: ListTile(
                  dense: true, contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.picture_as_pdf_outlined), title: Text('PDF'))),
              PopupMenuItem(value: false, child: ListTile(
                  dense: true, contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.table_chart_outlined), title: Text('Excel'))),
            ],
          ),
        ],
      ),
      body: _wide(ValueListenableBuilder<bool>(valueListenable: tableN, builder: (context, table, _) {
        final it = line.item;
        final (statusText, statusColor, statusBg) = it.balance <= 0
            ? ('Out of stock', _red, const Color(0xFFFEE2E2))
            : it.isLow
                ? ('Low stock', const Color(0xFF975A16), const Color(0xFFFEF3C7))
                : ('In stock', _green, const Color(0xFFDCFCE7));
        Widget box(String t, num v, Color c) => Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.shade200)),
                child: Column(children: [
                  Text(_fmt(v), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c)),
                  const SizedBox(height: 2),
                  Text(t, style: const TextStyle(fontSize: 11, color: _sub)),
                ]),
              ),
            );
        return Column(children: [
          // who: medicine, stock today, status
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('In stock now: ${_fmt(it.balance)} ${it.unit ?? ''}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _text)),
                  const SizedBox(height: 2),
                  Text(label, style: const TextStyle(fontSize: 12, color: _sub)),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(color: statusBg, borderRadius: BorderRadius.circular(12)),
                child: Text(statusText,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: statusColor)),
              ),
            ]),
          ),
          // what happened in this period
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
            child: Row(children: [
              box('Opening', line.open, _text),
              box('In', line.inQty, _green),
              box('Out', line.out, _red),
              box('Closing', line.close, line.close < 0 ? _red : _text),
            ]),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 12, 6),
            child: Align(alignment: Alignment.centerLeft, child: Text('Statement',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _text))),
          ),
          Expanded(
            child: rows.length == 1
                ? const Center(child: Text('No entries in this period', style: TextStyle(color: _sub)))
                    : table
                    ? _Grid(
 money: false,
                        head: head,
                        rows: rows,
                        footer: ['', 'Closing balance', '', '', '', _fmt(line.inQty), _fmt(line.out), '', _fmt(line.close)],
                        leftCols: const {0, 1, 2, 3, 4},
                        onTap: (i) => i == 0 ? null : _showMovementDialog(context, entries[i - 1], afters[i - 1], line.item.medicineName ?? 'Medicine'),
                      )
                    : _statementCards(context, mine),
          ),
        ]);
      })),
    );
  }

  // Phone: opening card, one card per entry (date, particulars, +/- qty, balance
  // after it), closing card. Oldest first, like a bank passbook.
  Widget _statementCards(BuildContext context, List<Map<String, dynamic>> mine) {
    Widget edge(String t, num v) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFE6FAF7),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(children: [
            Expanded(child: Text(t, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _text))),
            Text(_fmt(v), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _text)),
          ]),
        );
    final cards = <Widget>[edge('Opening balance', line.open)];
    num bal = line.open;
    for (final m in mine.reversed) {
      final q = _qty(m);
      final at = _at(m);
      bal += q;
      final after = bal;
      final color = q > 0 ? _green : _red;
      final sub = [
        if ('${m['created_by_name'] ?? ''}'.isNotEmpty) '${m['created_by_name']}',
        if (m['note'] is String && (m['note'] as String).isNotEmpty) m['note'],
        ..._lotBits(m),
        if (m['prescription_id'] != null) 'Rx #${m['prescription_id']}',
      ].join(' · ');
      cards.add(Card(
        margin: const EdgeInsets.only(bottom: 8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _showMovementDialog(context, m, after, line.item.medicineName ?? 'Medicine'),
          child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 42,
              child: Column(children: [
                Text(at == null ? '' : DateFormat('d').format(at),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _text)),
                Text(at == null ? '' : DateFormat('MMM').format(at),
                    style: const TextStyle(fontSize: 11, color: _sub)),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${_reason[m['reason']] ?? m['reason']}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _text)),
                if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 12.5, color: _sub, height: 1.3)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${q > 0 ? '+ ' : '- '}${_fmt(q.abs())}',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
              const SizedBox(height: 2),
              Text('Balance ${_fmt(bal)}', style: const TextStyle(fontSize: 11.5, color: _sub)),
            ]),
          ]),
        )),
      ));
    }
    cards.add(edge('Closing balance', line.close));
    return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: cards);
  }
}

// One stock entry in full, in a small dialog in the middle (patient entries link to the prescription).
void _showMovementDialog(BuildContext context, Map<String, dynamic> m, num after, String medicine) {
  final q = _qty(m), at = _at(m);
  final nav = Navigator.of(context);
  Widget line(String k, String v) => v.trim().isEmpty || v == 'null'
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 96, child: Text(k, style: const TextStyle(fontSize: 12.5, color: _sub))),
            Expanded(child: Text(v, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: _text))),
          ]),
        );
  String rs(Object? v) => '₹${_group(_fmt(num.tryParse('$v') ?? 0))}';
  final rate = num.tryParse('${m['unit_cost']}');
  final apptId = (m['appointment_id'] as num?)?.toInt(), patId = (m['patient_id'] as num?)?.toInt();
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${_reason[m['reason']] ?? m['reason']}'.toUpperCase(),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _sub, letterSpacing: .6)),
            const SizedBox(height: 4),
            Text('${q > 0 ? '+' : '-'} ${_fmt(q.abs())}',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: q > 0 ? _green : _red)),
            const SizedBox(height: 4),
            Text(medicine, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _text)),
            const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider(height: 1, color: kTblLine)),
            line('Date', at == null ? '' : DateFormat('d MMM y, h:mm a').format(at)),
            line('Patient', _str(m, 'patient_name')),
            line('Balance after', _fmt(after)),
            line('Batch', _str(m, 'batch_no')),
            line('Expiry', _expiryOf(m, 'd MMM y')),
            line('Vendor', _str(m, 'vendor')),
            line('Rate', rate == null ? '' : rs(rate)),
            line('Invoice no', _str(m, 'invoice_no')),
            line('Bill amount', m['bill_amount'] == null ? '' : rs(m['bill_amount'])),
            line('Paid to vendor', m['bill_amount'] == null ? '' : rs(m['paid_amount'] ?? 0)),
            line('Recorded by', _str(m, 'created_by_name')),
            line('Note', _str(m, 'note')),
            const SizedBox(height: 10),
            if (apptId != null && patId != null) ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: _primary, side: const BorderSide(color: _primary), minimumSize: const Size(0, 42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('View prescription', style: TextStyle(fontWeight: FontWeight.w700)),
                  onPressed: () {
                    Navigator.pop(ctx);
                    nav.push(MaterialPageRoute(builder: (_) => DoctorPrescriptionDetailScreen(
                          appointmentId: apptId, patientId: patId, patientName: _str(m, 'patient_name').isEmpty ? 'Patient' : _str(m, 'patient_name'))));
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: _primary, foregroundColor: Colors.white, minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
}

// Title bar: the ledger name with the clinic it is showing (the one chosen on Home) right under it.
// Search lives here too (tap the magnifier), the same on every ledger.
// Title bar: the title with a search icon; the icon opens the search box in place (shared widget).
Widget _searchTitle(WidgetRef ref, bool on, String title, String hint, ValueChanged<String> onChanged,
    {TextEditingController? controller, String? clinic}) {
  final n = (clinic ?? ref.watch(doctorLoginViewModelProvider.select((s) => s.clinicName)) ?? '').trim();
  return AppExpandableHeaderSearch(
    controller: controller,
    title: title,
    subtitle: n,
    hintText: hint,
    onChanged: onChanged,
    surfaceColor: Colors.transparent,
    titleColor: _text,
    subtitleColor: _sub,
    accentColor: _primary,
    fieldColor: _bg,
  );
}

// The search icon now lives inside the title (see _searchTitle).
Widget _searchBtn(bool on, VoidCallback toggle) => const SizedBox.shrink();

// The period dropdown as a white pill with a calendar icon (same look as Expenses).
Widget _periodPill(Widget dropdown) => Container(
      height: 40,
      padding: const EdgeInsets.only(left: 12, right: 6),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: kTblLine)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.calendar_month_outlined, size: 18, color: _primary),
        const SizedBox(width: 8),
        dropdown,
      ]),
    );

// One ledger line as a phone card: title and sub-line on the left, amount on the right.
Widget _lineCard(String title, String sub, String amount, Color color, {VoidCallback? onTap}) => Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFEDF2F7))),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _text)),
              if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 11.5, color: _sub)),
            ])),
            Text(amount, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
          ]),
        ),
      ),
    );

// One group of filter chips in the filter dialog (value is read live from the page).
class _FGroup {
  final String title;
  final List<(String, String)> items;
  final String Function() value;
  final ValueChanged<String> set;
  const _FGroup(this.title, this.items, this.value, this.set);
}

// A small dialog in the middle of the screen: View (Table / Cards) and the chip groups; a tap applies at once.
Future<void> _filterDialog(BuildContext context, {bool? table, ValueChanged<bool>? onTable, List<_FGroup> groups = const []}) {
  var t = table;
  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
      Widget chip(String label, bool on, VoidCallback tap, {IconData? icon}) => ChoiceChip(
            avatar: icon == null ? null : Icon(icon, size: 18, color: on ? Colors.white : _sub),
            label: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: on ? Colors.white : _text)),
            selected: on,
            showCheckmark: false,
            selectedColor: _primary,
            backgroundColor: Colors.white,
            side: BorderSide(color: on ? _primary : kTblLine),
            onSelected: (_) {
              tap();
              setD(() {});
            },
          );
      Widget head(String x) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(x.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _sub, letterSpacing: .6)),
          );
      return Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Expanded(child: Text('Filter', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _text))),
                if (groups.isNotEmpty)
                  TextButton(
                    onPressed: () {
                      for (final g in groups) {
                        g.set(g.items.first.$1);
                      }
                      setD(() {});
                    },
                    child: const Text('Clear'),
                  ),
              ]),
              const SizedBox(height: 8),
              if (t != null) ...[
                head('View'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  chip('Table', t == true, () { t = true; onTable?.call(true); }, icon: Icons.table_rows_rounded),
                  chip('Cards', t == false, () { t = false; onTable?.call(false); }, icon: Icons.grid_view_rounded),
                ]),
                const SizedBox(height: 16),
              ],
              for (final g in groups) ...[
                head(g.title),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (k, l) in g.items) chip(l, g.value() == k, () => g.set(k)),
                ]),
                const SizedBox(height: 16),
              ],
              const SizedBox(height: 2),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: _primary, foregroundColor: Colors.white, minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        ),
      );
    }),
  );
}

// The filter icon (teal dot when a filter is on). Opens the centre dialog.
// Table / Cards switch as a title-bar icon: it shows the view you would switch to.
Widget _viewBtn(bool table, void Function(bool) onChanged) => IconButton(
      tooltip: table ? 'Card view' : 'Table view',
      icon: Icon(table ? Icons.grid_view_rounded : Icons.table_rows_rounded),
      onPressed: () => onChanged(!table),
    );

Widget _toggleIcons(bool table, void Function(bool) onChanged, {List<_FGroup> groups = const [], bool showView = true}) => Builder(
      builder: (context) {
        if (!showView && groups.isEmpty) return const SizedBox.shrink();
        final on = groups.any((g) => g.value() != g.items.first.$1);
        return Badge(
          isLabelVisible: on,
          smallSize: 9,
          backgroundColor: _primary,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _filterDialog(context, table: showView ? table : null, onTable: onChanged, groups: groups),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                  color: on ? _primary.withValues(alpha: 0.15) : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: on ? _primary : kTblLine)),
              child: Icon(Icons.tune_rounded, size: 20, color: on ? _primary : _sub),
            ),
          ),
        );
      },
    );

// ── Spreadsheet-style grid: grey header, zebra rows, bold grey Total row ──
class _Grid extends StatelessWidget {
  final List<String> head;
  final List<List<String>> rows;
  final List<String> footer;
  final void Function(int)? onTap;
  final Set<int> leftCols;
  final Set<int> dayRows; // rows that are a day's header/total line
  final bool negRed; // a minus number is shown red (running balances)
  final Map<int, Color> tint; // text colour of a number column, e.g. money in green, out red
  final bool money; // number columns get a rupee sign (false for counts and quantities)
  final Widget Function(int row)? trailing; // a button at the end of every row (own column, no heading)
  final double _tailW; // width of that column
  const _Grid({required this.head, required this.rows, required this.footer, this.onTap, this.trailing, double trailingW = 96,
      this.leftCols = const {0}, this.dayRows = const {}, this.money = true, this.negRed = false, this.tint = const {}}) : _tailW = trailingW;

  // 1,52,810 -> ₹1,52,810 ; -500 -> -₹500 ; text stays as it is
  String _show(String v) {
    final g = _group(v);
    if (!money || g == v && num.tryParse(v) == null || v.trim().isEmpty) return g;
    return g.startsWith('-') ? '-₹${g.substring(1)}' : '₹$g';
  }

  Widget _row(List<String> cells, List<double> w, {Color? bg, bool bold = false, bool header = false, VoidCallback? onTap, Widget? tail}) {
    final r = Container(
      decoration: BoxDecoration(color: bg, border: Border(bottom: _line)),
      child: Row(children: [
        for (var i = 0; i < cells.length; i++)
          Container(
            width: w[i],
            height: header ? 38 : 48,
            alignment: leftCols.contains(i) ? Alignment.centerLeft : Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: i == cells.length - 1 && trailing == null ? null : BoxDecoration(border: Border(right: _line)),
            child: Text(header ? cells[i].toUpperCase() : (leftCols.contains(i) ? cells[i] : _show(cells[i])),
                maxLines: leftCols.contains(i) && !header ? 2 : 1, softWrap: leftCols.contains(i) && !header, overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: header ? 11.5 : 13,
                  letterSpacing: header ? .3 : 0,
                  fontWeight: header ? FontWeight.w700 : bold ? FontWeight.w700 : FontWeight.w400,
                  color: header ? const Color(0xFF111827) : (negRed && !header && !leftCols.contains(i) && cells[i].startsWith('-') ? const Color(0xFFC53030) : tint[i]) ?? (bold ? const Color(0xFF334155) : const Color(0xFF1E293B)),
                  
                )),
          ),
        if (trailing != null)
          Container(width: _tailW, height: header ? 38 : 48, alignment: Alignment.center, child: tail),
      ]),
    );
    return onTap == null ? r : InkWell(onTap: onTap, child: r);
  }

  double _base(int i) => head[i] == 'Particulars' || head[i] == 'Details'
      ? 230
      : head[i] == 'Category' ? 200
      : head[i] == 'Date' && head.contains('Details') ? 120
      : leftCols.contains(i) ? (head[i] == 'Medicine' || head[i] == 'Patient' || head[i] == 'Staff' ? 130 : 78) : 96;

  // Like Vittam: wider than the screen scrolls sideways; narrower stretches the
  // columns to fill it, so there is no empty column on the right. The Total row
  // sits right under the last row, not at the bottom of the screen.
  @override
  Widget build(BuildContext context) {
    // a text column is as wide as its longest text (name, category...), never more; numbers stay tight
    double textW(String t, bool bold, double size) => (TextPainter(
            text: TextSpan(text: t, style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
            textDirection: ui.TextDirection.ltr, maxLines: 1)..layout()).width;
    final w0 = [
      for (var i = 0; i < head.length; i++)
        if (!leftCols.contains(i)) _base(i) else () {
          var m = textW(head[i].toUpperCase(), true, 11.5) + 18;
          if (head[i] != 'Particulars' && head[i] != 'Details' && head[i] != 'Category') {
            for (var r = 0; r < rows.length; r++) {
              final t = textW(rows[r][i], dayRows.contains(r), 13) + 18;
              if (t > m) m = t;
            }
            return m.clamp(_base(i), 300.0);
          }
          return _base(i);
        }(),
    ];
    return Align(alignment: Alignment.topCenter, child: Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: kTblLine)),
      child: _ScrollPair(builder: (h, v) => LayoutBuilder(builder: (_, box) {
      // wider than the content: the spare width is shared evenly, so the table fills the card
      final extra = box.maxWidth - 2 - (trailing == null ? 0 : _tailW) - w0.fold<double>(0, (a, b) => a + b);
      final w = [for (final x in w0) x + (extra > 0 ? extra / w0.length : 0)];
      return Scrollbar(
        controller: h,
        thumbVisibility: true,
        child: SingleChildScrollView(
        controller: h,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: w.fold<double>(0, (a, b) => a + b) + 2 + (trailing == null ? 0 : _tailW),
          child: Container(
            decoration: BoxDecoration(border: Border(top: _line), color: Colors.white),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _row(head, w, bg: kTblHeadBg, bold: true, header: true),
              Flexible(
                child: Scrollbar(
                  controller: v,
                  thumbVisibility: true,
                  child: ListView.builder(
                  controller: v,
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: rows.length,
                  itemBuilder: (_, i) => _row(rows[i], w,
                      bold: dayRows.contains(i),
                      bg: dayRows.contains(i) ? kTblDayBg : null,
                      tail: trailing?.call(i),
                      onTap: onTap == null ? null : () => onTap!(i)),
                ),
                ),
              ),
              _row(footer, w, bg: kTblHeadBg, bold: true),
            ]),
          ),
        ),
        ),
      );
    }))));
  }
}

// Holds the two scroll controllers a scrollbar needs (sideways and up/down).
class _ScrollPair extends StatefulWidget {
  final Widget Function(ScrollController h, ScrollController v) builder;
  const _ScrollPair({required this.builder});
  @override
  State<_ScrollPair> createState() => _ScrollPairState();
}

class _ScrollPairState extends State<_ScrollPair> {
  final _h = ScrollController();
  final _v = ScrollController();

  @override
  void dispose() {
    _h.dispose();
    _v.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_h, _v);
}
