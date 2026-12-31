import 'package:flutter/material.dart';

// One look for every table in the app (Expenses and all Ledgers): light, thin lines, no heavy bold.
const kTblLine = Color(0xFFEAEEF3);
const kTblHeadBg = Color(0xFFF4F6FB);
const kTblDayBg = Color(0xFFF8FAFC);
const kTblHead = TextStyle(fontSize: 11.5, height: 1.2, fontWeight: FontWeight.w700, color: Color(0xFF111827), letterSpacing: .3);
const kTblCell = TextStyle(fontSize: 13, color: Color(0xFF1E293B));
const kTblDay = TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF334155));

/// One small calendar dialog to pick a date range: quick presets, month grid, tap the first day then the last.
Future<DateTimeRange?> pickDateRange({
  required BuildContext context,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTimeRange? initialDateRange,
}) =>
    showDialog<DateTimeRange>(
      context: context,
      builder: (_) => _RangeDialog(first: firstDate, last: lastDate, initial: initialDateRange),
    );

class _RangeDialog extends StatefulWidget {
  const _RangeDialog({required this.first, required this.last, this.initial});
  final DateTime first, last;
  final DateTimeRange? initial;

  @override
  State<_RangeDialog> createState() => _RangeDialogState();
}

class _RangeDialogState extends State<_RangeDialog> {
  static const _teal = Color(0xFF26C6B0), _ink = Color(0xFF1A202C), _muted = Color(0xFF64748B);
  static const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  static const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  DateTime? _from, _to;
  String _view = 'days'; // days -> tap the title -> years -> months -> days
  int _year = 0;
  late DateTime _month;

  DateTime _d(DateTime x) => DateTime(x.year, x.month, x.day);

  @override
  void initState() {
    super.initState();
    _from = widget.initial == null ? null : _d(widget.initial!.start);
    _to = widget.initial == null ? null : _d(widget.initial!.end);
    final at = _to ?? _d(DateTime.now());
    _month = DateTime(at.year, at.month);
  }

  String _label(DateTime d) => '${d.day} ${_mon[d.month - 1]} ${d.year}';

  bool _ok(DateTime d) => !d.isBefore(_d(widget.first)) && !d.isAfter(_d(widget.last));

  void _tap(DateTime d) => setState(() {
        if (_from == null || _to != null) {
          _from = d;
          _to = null;
        } else if (d.isBefore(_from!)) {
          _from = d;
        } else {
          _to = d;
        }
      });

  @override
  Widget build(BuildContext context) {
    final now = _d(DateTime.now());
    final first = DateTime(_month.year, _month.month, 1);
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    final lead = first.weekday % 7; // Sunday first
    final canPrev = DateTime(_month.year, _month.month).isAfter(DateTime(widget.first.year, widget.first.month));
    final canNext = DateTime(_month.year, _month.month).isBefore(DateTime(widget.last.year, widget.last.month));
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Select dates', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _ink)),
            const SizedBox(height: 4),
            Text(
                _from == null ? 'Tap the first day' : _to == null ? '${_label(_from!)}  →  tap the last day' : '${_label(_from!)}  →  ${_label(_to!)}',
                style: const TextStyle(fontSize: 12.5, color: _muted)),
            const SizedBox(height: 8),
            Row(children: [
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: _view == 'days' && canPrev ? () => setState(() => _month = DateTime(_month.year, _month.month - 1)) : null,
                  icon: const Icon(Icons.chevron_left_rounded)),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() {
                    if (_view == 'days') {
                      _view = 'years';
                    } else {
                      _view = 'days';
                    }
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(
                          _view == 'years' ? 'Select year' : _view == 'months' ? '$_year' : '${_months[_month.month - 1]} ${_month.year}',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
                      Icon(_view == 'days' ? Icons.arrow_drop_down_rounded : Icons.arrow_drop_up_rounded, color: _muted),
                    ]),
                  ),
                ),
              ),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: _view == 'days' && canNext ? () => setState(() => _month = DateTime(_month.year, _month.month + 1)) : null,
                  icon: const Icon(Icons.chevron_right_rounded)),
            ]),
            if (_view == 'years')
              Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                for (var y = widget.last.year; y >= widget.first.year; y--)
                  ChoiceChip(
                    label: Text('$y', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: y == _month.year ? Colors.white : _ink)),
                    selected: y == _month.year,
                    showCheckmark: false,
                    selectedColor: _teal,
                    backgroundColor: Colors.white,
                    side: BorderSide(color: y == _month.year ? _teal : const Color(0xFFE2E8F0)),
                    onSelected: (_) => setState(() {
                      _year = y;
                      _view = 'months';
                    }),
                  ),
              ])
            else if (_view == 'months')
              Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                for (var m = 1; m <= 12; m++)
                  Builder(builder: (_) {
                    final start = DateTime(_year, m, 1), end = DateTime(_year, m + 1, 0);
                    final on = !end.isBefore(_d(widget.first)) && !start.isAfter(_d(widget.last));
                    final cur = _year == _month.year && m == _month.month;
                    return SizedBox(
                      width: 92,
                      child: ChoiceChip(
                        label: SizedBox(
                            width: double.infinity,
                            child: Text(_mon[m - 1],
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cur ? Colors.white : on ? _ink : const Color(0xFFCBD5E1)))),
                        selected: cur,
                        showCheckmark: false,
                        selectedColor: _teal,
                        backgroundColor: Colors.white,
                        side: BorderSide(color: cur ? _teal : const Color(0xFFE2E8F0)),
                        onSelected: on
                            ? (_) => setState(() {
                                  _month = DateTime(_year, m);
                                  _view = 'days';
                                })
                            : null,
                      ),
                    );
                  }),
              ])
            else ...[
            Row(children: [
              for (final w in const ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
                Expanded(
                    child: Center(
                        child: Text(w, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _muted)))),
            ]),
            const SizedBox(height: 4),
            for (var row = 0; row < ((lead + days + 6) ~/ 7); row++)
              Row(children: [
                for (var col = 0; col < 7; col++)
                  Builder(builder: (_) {
                    final n = row * 7 + col - lead + 1;
                    if (n < 1 || n > days) return const Expanded(child: SizedBox(height: 40));
                    final d = DateTime(_month.year, _month.month, n);
                    final on = _ok(d);
                    final isFrom = _from != null && d == _from, isTo = _to != null && d == _to;
                    final inside = _from != null && _to != null && d.isAfter(_from!) && d.isBefore(_to!);
                    final edge = isFrom || isTo;
                    return Expanded(
                      child: GestureDetector(
                        onTap: on ? () => _tap(d) : null,
                        child: Container(
                          height: 40,
                          margin: const EdgeInsets.symmetric(vertical: 1),
                          decoration: BoxDecoration(
                            color: inside ? _teal.withValues(alpha: .15) : null,
                            borderRadius: BorderRadius.horizontal(
                                left: Radius.circular(isFrom ? 20 : 0), right: Radius.circular(isTo || (isFrom && _to == null) ? 20 : 0)),
                          ),
                          child: Center(
                            child: Container(
                              width: 36,
                              height: 36,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: edge ? _teal : null,
                                shape: BoxShape.circle,
                                border: d == now && !edge ? Border.all(color: _teal) : null,
                              ),
                              child: Text('$n',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: edge ? Colors.white : on ? _ink : const Color(0xFFCBD5E1))),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
              ]),
            ],
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                    foregroundColor: _muted,
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 10),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: _teal,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                onPressed: _from == null ? null : () => Navigator.pop(context, DateTimeRange(start: _from!, end: _to ?? _from!)),
                child: const Text('Apply', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
