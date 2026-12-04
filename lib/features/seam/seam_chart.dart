import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';

import 'seam_trace.dart';

enum _ChartView {
  height('高度', '高度（米）', 2),
  speed('近 1 分钟均速', '速度（米/秒）', 3);

  const _ChartView(this.label, this.axis, this.decimals);

  final String label;
  final String axis;
  final int decimals;

  double? value(SeamPoint point) => switch (this) {
    height => point.height,
    speed => point.recentSpeed,
  };
}

class SeamChart extends StatefulWidget {
  const SeamChart({super.key, required this.points});

  final List<SeamPoint> points;

  @override
  State<SeamChart> createState() => _SeamChartState();
}

class _SeamChartState extends State<SeamChart> {
  _ChartView _view = _ChartView.height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final points = widget.points;
    final hasValues =
        _view == _ChartView.height ||
        points.any((point) => point.recentSpeed != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TfSegmentedControl<_ChartView>(
          segments: [
            for (final view in _ChartView.values)
              TfSegment(value: view, label: view.label),
          ],
          selected: _view,
          onChanged: (view) => setState(() => _view = view),
        ),
        const SizedBox(height: 12),
        Text(_view.axis, style: theme.textTheme.labelSmall),
        SizedBox(
          height: 195,
          child: hasValues
              ? CustomPaint(
                  painter: _SeamChartPainter(
                    points,
                    _view,
                    theme.colorScheme,
                    theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11),
                    Directionality.of(context),
                  ),
                )
              : const Center(child: Text('等待速度数据')),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: Text('有效时间', style: theme.textTheme.labelSmall),
        ),
      ],
    );
  }
}

class _SeamChartPainter extends CustomPainter {
  const _SeamChartPainter(
    this.points,
    this.view,
    this.colors,
    this.label,
    this.direction,
  );

  final List<SeamPoint> points;
  final _ChartView view;
  final ColorScheme colors;
  final TextStyle label;
  final TextDirection direction;

  TextPainter _label(String value) => TextPainter(
    text: TextSpan(
      text: value,
      style: label.copyWith(color: colors.onSurfaceVariant),
    ),
    textDirection: direction,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width < 100) return;
    var low = double.infinity;
    var high = double.negativeInfinity;
    for (final point in points) {
      final value = view.value(point);
      if (value == null) continue;
      low = math.min(low, value);
      high = math.max(high, value);
    }
    if (!low.isFinite) return;
    final padding = math.max(
      view == _ChartView.height ? 0.01 : 0.001,
      (high - low) * 0.06,
    );
    low -= padding;
    high += padding;
    final left =
        math.max(
          _label(low.toStringAsFixed(view.decimals)).width,
          _label(high.toStringAsFixed(view.decimals)).width,
        ) +
        8;
    final plot = Rect.fromLTRB(left, 10, size.width - 28, size.height - 20);
    if (plot.width <= 0) return;
    final elapsed = points.last.elapsed;
    final microseconds = math.max(1, elapsed.inMicroseconds);
    final grid = Paint()..color = colors.outlineVariant;
    for (var i = 0; i <= 4; i++) {
      final y = plot.top + plot.height * i / 4;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      final text = _label(
        (high - (high - low) * i / 4).toStringAsFixed(view.decimals),
      );
      text.paint(
        canvas,
        Offset(plot.left - text.width - 6, y - text.height / 2),
      );
    }
    final ticks = math.min(elapsed.inSeconds + 1, plot.width < 230 ? 3 : 5);
    for (var i = 0; i < ticks; i++) {
      final fraction = ticks == 1 ? 0.0 : i / (ticks - 1);
      final seconds = (elapsed.inMilliseconds * fraction / 1000).round();
      final text = _label(
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
      );
      final x = plot.left + plot.width * fraction;
      text.paint(
        canvas,
        Offset(
          math.min(size.width - text.width, x - text.width / 2),
          plot.bottom + 3,
        ),
      );
    }
    Offset location(SeamPoint point, double value) => Offset(
      plot.left + point.elapsed.inMicroseconds / microseconds * plot.width,
      plot.bottom - (value - low) / (high - low) * plot.height,
    );
    final path = Path();
    final dots = <({Offset position, double radius})>[];
    var connected = false;
    for (final (index, point) in points.indexed) {
      final value = view.value(point);
      if (value == null) {
        connected = false;
        continue;
      }
      final position = location(point, value);
      if (connected && !point.gap) {
        path.lineTo(position.dx, position.dy);
      } else {
        path.moveTo(position.dx, position.dy);
      }
      if (point.marked || !connected || index == points.length - 1) {
        dots.add((position: position, radius: point.marked ? 4 : 2.5));
      }
      connected = true;
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = colors.primary
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
    final paint = Paint()..color = colors.primary;
    for (final dot in dots) {
      canvas.drawCircle(dot.position, dot.radius, paint);
    }
  }

  @override
  bool shouldRepaint(_SeamChartPainter oldDelegate) =>
      points != oldDelegate.points ||
      view != oldDelegate.view ||
      colors != oldDelegate.colors ||
      label != oldDelegate.label ||
      direction != oldDelegate.direction;
}
