import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/l10n/app_strings.dart';

import 'seam_geometry.dart';
import 'seam_trace.dart';

enum _ChartView {
  height(2),
  // 坐标轴固定三位；悬浮读数用 seamSpeedText 的同一精度口径（见 _readoutValue）。
  speed(3),
  seam(1);

  const _ChartView(this.decimals);

  final int decimals;

  String label(AppStrings strings) => switch (this) {
    height => strings.chartHeight,
    speed => strings.chartSpeedLabel,
    seam => strings.chartSeam,
  };

  String axis(AppStrings strings) => switch (this) {
    height => strings.chartHeightAxis,
    speed => strings.chartSpeedAxis,
    seam => strings.chartSeamAxis,
  };

  double? value(SeamPoint point) => switch (this) {
    height => point.height,
    speed => point.recentClimbRate,
    seam => null,
  };
}

/// 图上一条曲线：断开处重新起笔，[values] 里 value 为 null 的点不画。
/// [dashed] 为 true 时画虚线（夹角组）。
class _Series {
  const _Series(this.color, this.label, this.values, {this.dashed = false});

  final Color color;
  final String label;
  final List<_SeriesPoint> values;
  final bool dashed;
}

class _SeriesPoint {
  const _SeriesPoint(
    this.elapsed,
    this.value, {
    this.gap = false,
    this.dot = false,
  });

  final Duration elapsed;
  final double? value;
  final bool gap;
  final bool dot;
}

/// 图表坐标换算：绘制与悬停读数共用同一套映射。
class _ChartLayout {
  const _ChartLayout({
    required this.plot,
    required this.low,
    required this.high,
    required this.total,
    required this.decimals,
    required this.unit,
  });

  final Rect plot;
  final double low;
  final double high;
  final Duration total;
  final int decimals;
  final String unit;

  static _ChartLayout compute({
    required List<_Series> series,
    required Duration total,
    required int decimals,
    required String unit,
    required TextStyle labelStyle,
    required TextDirection direction,
    required Size size,
  }) {
    TextPainter label(String value) => TextPainter(
      text: TextSpan(
        text: value,
        style: labelStyle.copyWith(color: const Color(0x00000000)),
      ),
      textDirection: direction,
    )..layout();
    var low = double.infinity;
    var high = double.negativeInfinity;
    for (final s in series) {
      for (final point in s.values) {
        final value = point.value;
        if (value == null) continue;
        low = math.min(low, value);
        high = math.max(high, value);
      }
    }
    if (!low.isFinite) {
      return _ChartLayout(
        plot: Rect.zero,
        low: 0,
        high: 0,
        total: total,
        decimals: decimals,
        unit: unit,
      );
    }
    final padding = math.max(
      unit.isEmpty ? (decimals >= 3 ? 0.001 : 0.01) : 2.0,
      (high - low) * 0.06,
    );
    low -= padding;
    high += padding;
    final left =
        math.max(
          label('${low.toStringAsFixed(decimals)}$unit').width,
          label('${high.toStringAsFixed(decimals)}$unit').width,
        ) +
        8;
    return _ChartLayout(
      plot: Rect.fromLTRB(
        left,
        10,
        math.max(left, size.width - 28),
        size.height - 20,
      ),
      low: low,
      high: high,
      total: total,
      decimals: decimals,
      unit: unit,
    );
  }

  bool get usable => plot.width > 0 && plot.height > 0;

  double xFor(Duration elapsed) =>
      plot.left +
      elapsed.inMicroseconds / math.max(1, total.inMicroseconds) * plot.width;

  Duration elapsedAt(double x) {
    final fraction = ((x - plot.left) / plot.width).clamp(0.0, 1.0);
    return Duration(milliseconds: (total.inMilliseconds * fraction).round());
  }

  double yFor(double value) =>
      plot.bottom - (value - low) / (high - low) * plot.height;

  String format(double value) => '${value.toStringAsFixed(decimals)}$unit';

  String formatTime(Duration elapsed) {
    final seconds = elapsed.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  /// 时间轴上离 [elapsed] 最近的采样点；没有数据返回 null。
  _SeriesPoint? nearest(_Series series, Duration elapsed) {
    var lo = 0;
    var hi = series.values.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (series.values[mid].elapsed < elapsed) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    _SeriesPoint? best;
    Duration? bestDistance;
    for (final index in [lo - 1, lo]) {
      if (index < 0 || index >= series.values.length) continue;
      final candidate = series.values[index];
      final distance = (candidate.elapsed - elapsed).abs();
      if (bestDistance == null || distance < bestDistance) {
        bestDistance = distance;
        best = candidate;
      }
    }
    return best;
  }
}

class SeamChart extends StatefulWidget {
  const SeamChart({super.key, required this.points, this.geometry = const []});

  final List<SeamPoint> points;

  /// 岩缝属性拟合结果；为空时属性视图显示占位文案。
  final List<SeamGeometryPoint> geometry;

  @override
  State<SeamChart> createState() => _SeamChartState();
}

class _SeamChartState extends State<SeamChart> {
  _ChartView _view = _ChartView.height;

  /// 悬停/点击位置（图表区域内坐标）；null 表示不显示读数。
  Offset? _hover;

  /// 每段标注：双面段用左右面名；单面/贴死缝段无法定左右，左面线是
  /// 「岩壁坡度」、缝倾角线是「爬升方向坡度估计」，两面夹角线在该段无值。
  ({
    String left,
    String right,
    String gradient,
    String dihedral,
    String planView,
  })
  _seamLabels(AppStrings strings, SeamFitType fitType) {
    final wallLike =
        fitType == SeamFitType.singleFace || fitType == SeamFitType.axisOnly;
    return (
      left: wallLike ? strings.chartWallSlope : strings.chartFaceSlopeLeft,
      right: strings.chartFaceSlopeRight,
      gradient: wallLike
          ? strings.chartClimbSlopeEstimate
          : strings.chartSeamGradient,
      dihedral: strings.chartSeamDihedralAngle,
      planView: strings.chartSeamPlanViewAngle,
    );
  }

  List<_Series> _series(AppStrings strings, ColorScheme colors) {
    switch (_view) {
      case _ChartView.height:
      case _ChartView.speed:
        final values = <_SeriesPoint>[];
        var connected = false;
        for (final (index, point) in widget.points.indexed) {
          final value = _view.value(point);
          if (value == null) {
            connected = false;
            continue;
          }
          values.add(
            _SeriesPoint(
              point.elapsed,
              value,
              gap: point.gap,
              dot:
                  point.marked ||
                  !connected ||
                  index == widget.points.length - 1,
            ),
          );
          connected = true;
        }
        return [(_Series(colors.primary, _view.label(strings), values))];
      case _ChartView.seam:
        // 五条线：坡度组（左面/右面/岩缝坡度，实线）与夹角组（二面角/
        // 俯视角，虚线）。图例按内容标注：混合单/双面段时同时注明两种
        // 口径，双面段不被冠以单面名称；悬停读数再按所在段的拟合方式
        // 逐段标注。俯视角（红色）是主要指标。
        final hasDual = widget.geometry.any(
          (g) => g.fitType == SeamFitType.dualFace,
        );
        final hasSingle = widget.geometry.any(
          (g) => g.fitType == SeamFitType.singleFace,
        );
        final hasClimbEstimate = widget.geometry.any(
          (g) =>
              g.fitType == SeamFitType.singleFace ||
              g.fitType == SeamFitType.axisOnly,
        );
        final dual = _seamLabels(strings, SeamFitType.dualFace);
        final wall = _seamLabels(strings, SeamFitType.singleFace);
        String both(String a, String b) => hasDual ? '$a/$b' : b;
        return [
          _Series(
            colors.primary,
            hasSingle ? both(dual.left, wall.left) : dual.left,
            [
              for (final g in widget.geometry)
                _SeriesPoint(
                  g.elapsed,
                  g.fitType == SeamFitType.singleFace
                      ? g.faceInclinationDeg
                      : g.leftFaceInclinationDeg,
                ),
            ],
          ),
          _Series(colors.tertiary, dual.right, [
            for (final g in widget.geometry)
              _SeriesPoint(g.elapsed, g.rightFaceInclinationDeg),
          ]),
          _Series(
            colors.secondary,
            hasClimbEstimate
                ? both(dual.gradient, wall.gradient)
                : dual.gradient,
            [
              for (final g in widget.geometry)
                _SeriesPoint(g.elapsed, g.seamInclinationDeg),
            ],
          ),
          _Series(colors.onSurfaceVariant, dual.dihedral, [
            for (final g in widget.geometry)
              _SeriesPoint(g.elapsed, g.seamDihedralAngleDeg),
          ], dashed: true),
          _Series(colors.error, dual.planView, [
            for (final g in widget.geometry)
              _SeriesPoint(g.elapsed, g.seamPlanViewAngleDeg),
          ], dashed: true),
        ];
    }
  }

  bool _hasValues(List<_Series> series) =>
      series.any((s) => s.values.any((point) => point.value != null));

  /// 悬停处所在缝段的逐段标注：名称跟随该段的拟合方式（混合单/双面时，
  /// 双面段显示左右面名、单面段显示岩壁/爬升估计名），夹角行按序保留。
  /// 非岩缝视图返回 null。
  List<String>? _hoveredSeamLabels(AppStrings strings, Duration elapsed) {
    if (_view != _ChartView.seam) return null;
    SeamFitType? type;
    Duration? best;
    for (final g in widget.geometry) {
      final distance = (g.elapsed - elapsed).abs();
      if (best == null || distance < best) {
        best = distance;
        type = g.fitType;
      }
    }
    if (type == null) return null;
    final labels = _seamLabels(strings, type);
    return [
      labels.left,
      labels.right,
      labels.gradient,
      labels.dihedral,
      labels.planView,
    ];
  }

  /// 悬停读数的数值格式：速度视图与 readout/汇总共用 [seamSpeedText] 的
  /// 精度口径（<0.02 m/s 四位小数）——同一速度在图上与汇总显示一致；
  /// 其余视图沿用坐标轴的固定小数位。
  String _readoutValue(_ChartLayout layout, double value) => switch (_view) {
    _ChartView.speed => seamSpeedText(value),
    _ => layout.format(value),
  };

  /// 悬停读数浮层：时间 + 各线条在最近采样处的值。
  Widget _readout(
    BuildContext context,
    Size size,
    _ChartLayout layout,
    List<_Series> series,
    ThemeData theme,
  ) {
    final hovered = _hover!;
    final elapsed = layout.elapsedAt(hovered.dx);
    final colors = theme.colorScheme;
    final rowLabels = _hoveredSeamLabels(AppStrings.of(context), elapsed);
    final rows = <Widget>[
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          layout.formatTime(elapsed),
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ];
    for (final (index, s) in series.indexed) {
      final point = layout.nearest(s, elapsed);
      final value = point?.value;
      rows.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 3,
              decoration: BoxDecoration(
                color: s.color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 5),
            Text(
              rowLabels?[index] ?? s.label,
              style: theme.textTheme.labelSmall,
            ),
            const SizedBox(width: 6),
            Text(
              value == null ? '—' : _readoutValue(layout, value),
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }
    // 悬浮读数宽度按慢速四位小数（0.0024）留足余量，避免读数行溢出。
    const width = 216.0;
    final height = 22.0 + 22.0 * series.length;
    var left = hovered.dx + 14;
    if (left + width > size.width) left = hovered.dx - 14 - width;
    left = left.clamp(0.0, math.max(0, size.width - width));
    var top = hovered.dy + 12;
    if (top + height > size.height) top = hovered.dy - 12 - height;
    top = top.clamp(0.0, math.max(0, size.height - height));
    return Positioned(
      left: left,
      top: top,
      child: Container(
        key: const ValueKey('seam-chart-readout'),
        width: width,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: colors.surface.withValues(alpha: 0.96),
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withValues(alpha: 0.18),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: rows,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppStrings.of(context);
    final colors = theme.colorScheme;
    final series = _series(strings, colors);
    final hasValues = _hasValues(series);
    final total = _view == _ChartView.seam
        ? (widget.geometry.isEmpty
              ? Duration.zero
              : widget.geometry.last.elapsed)
        : widget.points.last.elapsed;
    final unit = _view == _ChartView.seam ? '°' : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TfSegmentedControl<_ChartView>(
          segments: [
            for (final view in _ChartView.values)
              TfSegment(value: view, label: view.label(strings)),
          ],
          selected: _view,
          onChanged: (view) => setState(() {
            _view = view;
            _hover = null;
          }),
        ),
        const SizedBox(height: 12),
        Text(_view.axis(strings), style: theme.textTheme.labelSmall),
        if (_view == _ChartView.seam)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              strings.seamAngleExplanation,
              style: theme.textTheme.labelSmall,
            ),
          ),
        if (_view == _ChartView.seam && hasValues)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final s in series)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (s.dashed)
                        // 虚线图例：三小段。
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var k = 0; k < 3; k++) ...[
                              if (k > 0) const SizedBox(width: 2),
                              Container(
                                width: 4,
                                height: 3,
                                decoration: BoxDecoration(
                                  color: s.color,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ],
                          ],
                        )
                      else
                        Container(
                          width: 10,
                          height: 3,
                          decoration: BoxDecoration(
                            color: s.color,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      const SizedBox(width: 4),
                      Text(s.label, style: theme.textTheme.labelSmall),
                    ],
                  ),
              ],
            ),
          ),
        SizedBox(
          height: 195,
          child: hasValues
              ? LayoutBuilder(
                  builder: (context, constraints) {
                    final size = Size(
                      constraints.maxWidth,
                      constraints.maxHeight,
                    );
                    final layout = _ChartLayout.compute(
                      series: series,
                      total: total,
                      decimals: _view.decimals,
                      unit: unit,
                      labelStyle:
                          theme.textTheme.labelSmall ??
                          const TextStyle(fontSize: 11),
                      direction: Directionality.of(context),
                      size: size,
                    );
                    return Stack(
                      children: [
                        MouseRegion(
                          cursor: SystemMouseCursors.precise,
                          onHover: (event) =>
                              setState(() => _hover = event.localPosition),
                          onExit: (_) => setState(() => _hover = null),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (details) =>
                                setState(() => _hover = details.localPosition),
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _SeamChartPainter(
                                layout: layout,
                                series: series,
                                hover: layout.usable ? _hover : null,
                                colors: colors,
                                labelStyle:
                                    theme.textTheme.labelSmall ??
                                    const TextStyle(fontSize: 11),
                                direction: Directionality.of(context),
                              ),
                            ),
                          ),
                        ),
                        if (_hover != null && layout.usable)
                          _readout(context, size, layout, series, theme),
                      ],
                    );
                  },
                )
              : Center(
                  child: Text(
                    _view == _ChartView.seam
                        ? strings.chartSeamWaiting
                        : strings.waitingSpeedData,
                  ),
                ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: Text(strings.effectiveTime, style: theme.textTheme.labelSmall),
        ),
      ],
    );
  }
}

class _SeamChartPainter extends CustomPainter {
  const _SeamChartPainter({
    required this.layout,
    required this.series,
    required this.hover,
    required this.colors,
    required this.labelStyle,
    required this.direction,
  });

  final _ChartLayout layout;
  final List<_Series> series;
  final Offset? hover;
  final ColorScheme colors;
  final TextStyle labelStyle;
  final TextDirection direction;

  TextPainter _label(String value) => TextPainter(
    text: TextSpan(
      text: value,
      style: labelStyle.copyWith(color: colors.onSurfaceVariant),
    ),
    textDirection: direction,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    if (series.isEmpty || size.width < 100) return;
    final plot = layout.plot;
    if (plot.width <= 0) return;
    final low = layout.low;
    final high = layout.high;
    final grid = Paint()..color = colors.outlineVariant;
    for (var i = 0; i <= 4; i++) {
      final y = plot.top + plot.height * i / 4;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      final text = _label(layout.format(high - (high - low) * i / 4));
      text.paint(
        canvas,
        Offset(plot.left - text.width - 6, y - text.height / 2),
      );
    }
    final ticks = math.min(
      layout.total.inSeconds + 1,
      plot.width < 230 ? 3 : 5,
    );
    for (var i = 0; i < ticks; i++) {
      final fraction = ticks == 1 ? 0.0 : i / (ticks - 1);
      final seconds = (layout.total.inMilliseconds * fraction / 1000).round();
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
    Offset location(_SeriesPoint point, double value) =>
        Offset(layout.xFor(point.elapsed), layout.yFor(value));
    final dots = <({Offset position, Color color})>[];
    for (final s in series) {
      final path = Path();
      var connected = false;
      for (final point in s.values) {
        final value = point.value;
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
        if (point.dot) dots.add((position: position, color: s.color));
        connected = true;
      }
      if (s.dashed) {
        // 虚线（夹角组）：沿路径按「6 实 4 虚」截取小段绘制。
        final dash = Paint()
          ..color = s.color
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
        for (final metric in path.computeMetrics()) {
          var distance = 0.0;
          while (distance < metric.length) {
            canvas.drawPath(
              metric.extractPath(
                distance,
                math.min(distance + 6, metric.length),
              ),
              dash,
            );
            distance += 10;
          }
        }
      } else {
        canvas.drawPath(
          path,
          Paint()
            ..color = s.color
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
      }
    }
    final paint = Paint()..color = colors.primary;
    for (final dot in dots) {
      paint.color = dot.color;
      canvas.drawCircle(dot.position, 2.5, paint);
    }
    // 悬停指示：竖向参考线 + 各线最近采样处的高亮圆点。
    final hovered = hover;
    if (hovered != null && layout.usable) {
      final x = hovered.dx.clamp(plot.left, plot.right);
      canvas.drawLine(
        Offset(x, plot.top),
        Offset(x, plot.bottom),
        Paint()
          ..color = colors.onSurfaceVariant.withValues(alpha: 0.45)
          ..strokeWidth = 1,
      );
      final elapsed = layout.elapsedAt(x);
      for (final s in series) {
        final point = layout.nearest(s, elapsed);
        final value = point?.value;
        if (value == null) continue;
        paint.color = s.color;
        canvas.drawCircle(Offset(x, layout.yFor(value)), 3.5, paint);
        paint.color = colors.surface;
        canvas.drawCircle(Offset(x, layout.yFor(value)), 1.5, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SeamChartPainter oldDelegate) =>
      layout != oldDelegate.layout ||
      series != oldDelegate.series ||
      hover != oldDelegate.hover ||
      colors != oldDelegate.colors ||
      labelStyle != oldDelegate.labelStyle ||
      direction != oldDelegate.direction;
}
