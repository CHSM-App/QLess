import 'package:flutter/material.dart';

/// FDI tooth chart (same for every dentist): tap teeth to select; the numbers are
/// written to [controller] as "36, 37", and typing in that field updates the chart.
class ToothChart extends StatefulWidget {
  final TextEditingController controller;
  const ToothChart({super.key, required this.controller});

  @override
  State<ToothChart> createState() => _ToothChartState();
}

class _ToothChartState extends State<ToothChart> {
  static const _upper = [18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28];
  static const _lower = [48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38];

  Set<int> get _selected => widget.controller.text
      .split(RegExp(r'[,\s]+'))
      .map(int.tryParse)
      .whereType<int>()
      .toSet();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});

  void _toggle(int n) {
    final s = _selected;
    s.contains(n) ? s.remove(n) : s.add(n);
    // Keep the chart's own order (upper right → lower left), not tap order.
    widget.controller.text = [..._upper, ..._lower].where(s.contains).join(', ');
  }

  Widget _row(List<int> teeth) {
    final sel = _selected;
    return Row(children: [
      for (var i = 0; i < teeth.length; i++) ...[
        if (i == 8) const SizedBox(width: 6), // midline between the right and left side
        Expanded(
          child: GestureDetector(
            onTap: () => _toggle(teeth[i]),
            child: Container(
              height: 24,
              margin: const EdgeInsets.all(1),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sel.contains(teeth[i]) ? const Color(0xFF2BB5A0) : Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: sel.contains(teeth[i]) ? const Color(0xFF2BB5A0) : const Color(0xFFCBD5E0)),
              ),
              child: Text('${teeth[i]}',
                  style: TextStyle(
                    fontSize: 10, fontWeight: FontWeight.w700,
                    color: sel.contains(teeth[i]) ? Colors.white : const Color(0xFF2D3748),
                  )),
            ),
          ),
        ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        _row(_upper),
        const SizedBox(height: 6),
        _row(_lower),
      ]);
}
