import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Vertical bar between two panes: drag to resize, double-tap to reset.
/// Put it in a Row with CrossAxisAlignment.stretch.
class ResizeHandle extends StatelessWidget {
  const ResizeHandle({
    super.key,
    required this.onStart,
    required this.onDrag,
    required this.onEnd,
    required this.onReset,
  });

  final VoidCallback onStart; // copy the on-screen (clamped) size into state
  final ValueChanged<double> onDrag; // horizontal pixels, + is rightwards
  final VoidCallback onEnd;
  final VoidCallback onReset;

  static const width = 14.0;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => onStart(),
          onHorizontalDragUpdate: (d) => onDrag(d.delta.dx),
          onHorizontalDragEnd: (_) => onEnd(),
          onDoubleTap: onReset,
          child: Tooltip(
            message: 'Drag to resize',
            child: SizedBox(
              width: width,
              child: Center(
                child: Container(
                  width: 4,
                  height: 44,
                  decoration: BoxDecoration(
                      color: Colors.grey.shade400, borderRadius: BorderRadius.circular(2)),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Pane sizes are remembered per device.
Future<double?> loadPaneSize(String key) async =>
    (await SharedPreferences.getInstance()).getDouble(key);

Future<void> savePaneSize(String key, double value) async =>
    (await SharedPreferences.getInstance()).setDouble(key, value);
