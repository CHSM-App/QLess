import 'package:flutter/material.dart';

/// Compact branded date picker. Tap "Month Year" in the header to jump to any
/// month/year in range. Pass the screen's own kPrimary (it differs per screen).
Future<DateTime?> pickDate(
  BuildContext context, {
  required Color primary,
  required DateTime initial,
  required DateTime first,
  required DateTime last,
  bool Function(DateTime)? selectable,
}) =>
    showDialog<DateTime>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: _PickerBody(
              primary: primary, initial: initial, first: first, last: last, selectable: selectable),
        ),
      ),
    );

class _PickerBody extends StatefulWidget {
  final Color primary;
  final DateTime initial, first, last;
  final bool Function(DateTime)? selectable;
  const _PickerBody({
    required this.primary, required this.initial, required this.first,
    required this.last, this.selectable,
  });
  @override
  State<_PickerBody> createState() => _PickerBodyState();
}

class _PickerBodyState extends State<_PickerBody> {
  static const _months = ['January','February','March','April','May','June','July',
      'August','September','October','November','December'];
  static const _muted = Color(0xFF6B7280);

  late DateTime _sel = DateUtils.dateOnly(widget.initial);
  late DateTime _view = DateTime(_sel.year, _sel.month);
  bool _monthMode = false;
  bool _yearMode = false; // header tap: years first, then months, then days

  // In range = the month/year overlaps [first, last].
  bool _monthOk(int y, int m) =>
      !DateTime(y, m + 1, 0).isBefore(widget.first) && !DateTime(y, m).isAfter(widget.last);

  bool _dayOk(DateTime d) =>
      !d.isBefore(DateUtils.dateOnly(widget.first)) && !d.isAfter(widget.last) &&
      (widget.selectable?.call(d) ?? true);

  void _shiftMonth(int by) {
    final n = DateTime(_view.year, _view.month + by);
    if (_monthOk(n.year, n.month)) setState(() => _view = n);
  }

  Widget _arrow(IconData i, bool on, VoidCallback f) => IconButton(
        icon: Icon(i, size: 20),
        color: _muted,
        onPressed: on ? f : null,
        visualDensity: VisualDensity.compact,
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.primary;
    final prevOk = _yearMode
        ? false
        : _monthMode
            ? _view.year > widget.first.year
            : _monthOk(_view.year, _view.month - 1);
    final nextOk = _yearMode
        ? false
        : _monthMode
            ? _view.year < widget.last.year
            : _monthOk(_view.year, _view.month + 1);

    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: Row(children: [
          _arrow(Icons.chevron_left, prevOk,
              () => _monthMode ? setState(() => _view = DateTime(_view.year - 1, _view.month)) : _shiftMonth(-1)),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() {
                _yearMode = !(_yearMode || _monthMode);
                _monthMode = false;
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(
                      _yearMode
                          ? 'Select year'
                          : _monthMode ? '${_view.year}' : '${_months[_view.month - 1]} ${_view.year}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  Icon(_yearMode || _monthMode ? Icons.arrow_drop_up : Icons.arrow_drop_down, color: _muted),
                ]),
              ),
            ),
          ),
          _arrow(Icons.chevron_right, nextOk,
              () => _monthMode ? setState(() => _view = DateTime(_view.year + 1, _view.month)) : _shiftMonth(1)),
        ]),
      ),
      SizedBox(height: 252, child: _yearMode ? _yearGrid(p) : _monthMode ? _monthGrid(p) : _dayGrid(p)),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(foregroundColor: _muted),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: _dayOk(_sel) ? () => Navigator.pop(context, _sel) : null,
            style: TextButton.styleFrom(
                foregroundColor: p, textStyle: const TextStyle(fontWeight: FontWeight.w700)),
            child: const Text('OK'),
          ),
        ]),
      ),
    ]);
  }

  Widget _yearGrid(Color p) {
    final years = [for (var y = widget.first.year; y <= widget.last.year; y++) y];
    return GridView.count(
      crossAxisCount: 3,
      childAspectRatio: 1.8,
      padding: const EdgeInsets.all(12),
      children: [
        for (final y in years)
          Padding(
            padding: const EdgeInsets.all(4),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() {
                _view = DateTime(y, _view.month);
                _yearMode = false;
                _monthMode = true; // year picked → now pick the month
              }),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: y == _view.year ? p : null,
                  borderRadius: BorderRadius.circular(8),
                  border: y == _view.year ? null : Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Text('$y',
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600,
                        color: y == _view.year ? Colors.white : Colors.black87)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _monthGrid(Color p) => GridView.count(
        crossAxisCount: 3,
        childAspectRatio: 1.8,
        padding: const EdgeInsets.all(12),
        physics: const NeverScrollableScrollPhysics(),
        children: List.generate(12, (i) {
          final ok = _monthOk(_view.year, i + 1);
          final cur = _view.month == i + 1;
          return Padding(
            padding: const EdgeInsets.all(4),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: ok ? () => setState(() { _view = DateTime(_view.year, i + 1); _monthMode = false; }) : null,
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: cur ? p : null,
                  borderRadius: BorderRadius.circular(8),
                  border: cur ? null : Border.all(color: ok ? const Color(0xFFE5E7EB) : Colors.transparent),
                ),
                child: Text(_months[i].substring(0, 3),
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600,
                        color: cur ? Colors.white : (ok ? Colors.black87 : Colors.black26))),
              ),
            ),
          );
        }),
      );

  Widget _dayGrid(Color p) {
    final lead = DateTime(_view.year, _view.month).weekday % 7; // Sunday-first
    final count = DateUtils.getDaysInMonth(_view.year, _view.month);
    final today = DateUtils.dateOnly(DateTime.now());
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          for (final w in const ['S','M','T','W','T','F','S'])
            Expanded(child: Center(child: Text(w,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _muted)))),
        ]),
      ),
      Expanded(
        child: GridView.count(
          crossAxisCount: 7,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 0; i < lead; i++) const SizedBox.shrink(),
            for (var d = 1; d <= count; d++) _dayCell(DateTime(_view.year, _view.month, d), today, p),
          ],
        ),
      ),
    ]);
  }

  Widget _dayCell(DateTime d, DateTime today, Color p) {
    final ok = _dayOk(d);
    final sel = DateUtils.isSameDay(d, _sel);
    return GestureDetector(
      onTap: ok ? () => setState(() => _sel = d) : null,
      child: Container(
        margin: const EdgeInsets.all(2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: sel ? p : null,
          border: !sel && DateUtils.isSameDay(d, today) ? Border.all(color: p) : null,
        ),
        child: Text('${d.day}',
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w500,
                color: sel ? Colors.white : (ok ? Colors.black87 : Colors.black26))),
      ),
    );
  }
}
