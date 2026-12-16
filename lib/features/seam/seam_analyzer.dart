import 'dart:math';

import 'package:zipliner_client/l10n/app_strings.dart';

class SeamPositionSample {
  const SeamPositionSample(
    this.activeElapsed,
    this.x,
    this.height,
    this.z, {
    this.manualSegmentBoundary = false,
  });

  /// 距记录开始的活跃时长（暂停/断流不计）；与曲线、均速共用同一时钟。
  final Duration activeElapsed;
  final double x;
  final double height;
  final double z;

  /// 用户按了“打点”，报告在此处强制分段。
  final bool manualSegmentBoundary;
}

/// 分段原因（业务枚举）：记录里只存枚举，界面按当前语言渲染——语言切换
/// 后旧记录的分段原因跟随新语言。
enum SeamSegmentReason {
  /// 手动打点。
  manual,

  /// 水平波动自动切分。
  horizontalRange;

  String label(AppStrings strings) => switch (this) {
    manual => strings.seamMarkManual,
    horizontalRange => strings.seamHorizontalRangeSplit,
  };
}

class SeamMotionSegment {
  SeamMotionSegment(
    this.startTime,
    this.endTime,
    this.startX,
    this.startHeight,
    this.startZ,
    this.endX,
    this.endHeight,
    this.endZ,
    this.reason,
  ) : absoluteHeightChange = (endHeight - startHeight).abs(),
      duration = endTime - startTime;

  final Duration startTime;
  final Duration endTime;
  final double startX;
  final double startHeight;
  final double startZ;
  final double endX;
  final double endHeight;
  final double endZ;

  /// 分段原因（业务枚举，界面本地化渲染）。
  final SeamSegmentReason? reason;

  /// 段内高度变化的绝对值（累计爬升+下降，不是沿缝位移）。
  final double absoluteHeightChange;
  final Duration duration;

  double get seconds => duration.inMicroseconds / 1e6;

  double get verticalSpeed => seconds > 0 ? absoluteHeightChange / seconds : 0;
}

typedef SeamMotionEstimate = ({
  double remainingHeight,
  double climbRate,
  Duration? remainingTime,
});

/// 蹭缝记录被自动结束的原因。
enum SeamStopReason {
  falling,
  jumping;

  String label(AppStrings strings) => switch (this) {
    falling => strings.seamStoppedFalling,
    jumping => strings.seamStoppedJumping,
  };
}

/// 从最近的采样窗口识别失控的竖直运动：坠落与跳跃。
///
/// 坐标按推送到达（移动时通常亚秒到两秒一条），窗口取最近 [windowSize] 个
/// 采样，覆盖跳跃从上升到落地的弧线；判定看相隔一个采样的两次采样
/// （i 与 i+2），单次采样的抖动不会进入判定。
///
/// - 坠落：i 与 i+2 之间高度下降超过 [fallDrop] 米；
/// - 跳跃：窗口内先出现超过 [jumpMove] 米的两采样上升，再出现超过
///   [jumpMove] 米的两采样下降；0.5 米以内的抖动是蹭缝的正常动作。
/// - 沿壁的受控下降速度远低于坠落阈值，且不含上升段，不会命中。
abstract final class SeamStopDetector {
  static const windowSize = 5;
  static const fallDrop = 3.0;
  static const jumpMove = 0.5;

  /// 命中坠落或跳跃时返回对应原因，蹭缝记录应当立即结束。
  static SeamStopReason? stopReason(List<SeamPositionSample> samples) {
    if (samples.length < 3) return null;
    final start = max(0, samples.length - windowSize);
    var roseAt = -1;
    var fellAt = -1;
    for (var i = start; i + 2 < samples.length; i++) {
      final delta = samples[i + 2].height - samples[i].height;
      if (delta < -fallDrop) return SeamStopReason.falling;
      if (delta > jumpMove && roseAt < 0) roseAt = i;
      if (delta < -jumpMove) fellAt = i;
    }
    return roseAt >= 0 && fellAt > roseAt ? SeamStopReason.jumping : null;
  }
}

class SeamMotionReport {
  const SeamMotionReport({
    required this.start,
    required this.end,
    required this.absoluteHeightChange,
    required this.totalDuration,
    required this.averageClimbRate,
    required this.segments,
  });

  final SeamPositionSample start;
  final SeamPositionSample end;

  /// 首末高度差的绝对值（不是累计路程）。
  final double absoluteHeightChange;
  final Duration totalDuration;
  final double averageClimbRate;
  final List<SeamMotionSegment> segments;
}

/// Estimates progress along the chosen height direction from live samples.
abstract final class SeamMotionAnalyzer {
  static const _minClimbRate = 0.0015;
  static const _estimateWindow = Duration(seconds: 15);
  static const _minObservation = Duration(seconds: 2);

  /// 水平漂移超过该距离（米）视为离开缝位：报告分段在此封口；
  /// 实时估算窗口遇到单采样水平跳跃超过该距离时同样截断。
  static const _horizontalRangeThreshold = 5.0;
  static const _minSamplesForAutoSplit = 3;

  static bool reached(double height, double target, double direction) =>
      (target - height) * direction <= 0.02;

  /// 估算到 [targetHeight] 的剩余时间。窗口只取最近的有效攀爬段：
  /// [discontinuityIndices] 是断流后首个采样的下标，估算窗口不跨断流——
  /// 断流前后的高度差（可能已换缝）与断流耗时都不进入速度估算，剩余
  /// 时间按有效攀爬时间而不是墙钟时间推算。
  static SeamMotionEstimate analyze(
    List<SeamPositionSample> samples,
    double targetHeight,
    double direction, {
    List<int> discontinuityIndices = const [],
  }) {
    final gaps = Set<int>.of(discontinuityIndices);
    final end = samples.last;
    final remaining = max(0.0, (targetHeight - end.height) * direction);
    var start = end;
    for (var i = samples.length - 1; i > 0; i--) {
      if (samples[i].manualSegmentBoundary || gaps.contains(i)) break;
      final earlier = samples[i - 1];
      if (end.activeElapsed - earlier.activeElapsed > _estimateWindow) break;
      if ((samples[i].x - earlier.x).abs() >= _horizontalRangeThreshold ||
          (samples[i].z - earlier.z).abs() >= _horizontalRangeThreshold ||
          samples[i].activeElapsed - earlier.activeElapsed >
              const Duration(seconds: 12)) {
        break;
      }
      start = earlier;
    }
    final elapsed = end.activeElapsed - start.activeElapsed;
    final verticalVelocity = elapsed < _minObservation
        ? 0.0
        : (end.height - start.height) *
              direction /
              (elapsed.inMicroseconds / Duration.microsecondsPerSecond);
    final seconds = remaining / verticalVelocity;
    return (
      remainingHeight: remaining,
      climbRate: max(0.0, verticalVelocity),
      remainingTime:
          verticalVelocity < _minClimbRate ||
              seconds > const Duration(days: 7).inSeconds
          ? null
          : Duration(seconds: seconds.ceil()),
    );
  }

  static SeamMotionReport? buildReport(
    List<SeamPositionSample> samples, {
    List<int> discontinuityIndices = const [],
  }) {
    if (samples.isEmpty) return null;
    final first = samples.first;
    final last = samples.last;
    final duration = last.activeElapsed - first.activeElapsed;
    final absoluteHeightChange = (last.height - first.height).abs();
    final seconds = duration.inMicroseconds / 1e6;
    return SeamMotionReport(
      start: first,
      end: last,
      absoluteHeightChange: absoluteHeightChange,
      totalDuration: duration,
      averageClimbRate: seconds > 0 ? absoluteHeightChange / seconds : 0,
      segments: _reportSegments(samples, discontinuityIndices),
    );
  }

  /// [discontinuityIndices] 是断流后首个采样的下标：断流把记录分成多段，
  /// 水平波动累计在断流处重置，上一段就地封口。
  static List<SeamMotionSegment> _reportSegments(
    List<SeamPositionSample> samples,
    List<int> discontinuityIndices,
  ) {
    final segments = <SeamMotionSegment>[];
    if (samples.length < 2) return segments;
    final discontinuitySet = Set<int>.of(discontinuityIndices);
    var start = 0;
    var minX = samples.first.x, maxX = samples.first.x;
    var minZ = samples.first.z, maxZ = samples.first.z;
    for (var i = 1; i < samples.length; i++) {
      final sample = samples[i];
      if (discontinuitySet.contains(i)) {
        _addSegment(samples, start, i - 1, null, segments);
        start = i;
        minX = maxX = sample.x;
        minZ = maxZ = sample.z;
        continue;
      }
      minX = min(minX, sample.x);
      maxX = max(maxX, sample.x);
      minZ = min(minZ, sample.z);
      maxZ = max(maxZ, sample.z);
      final dx = maxX - minX, dz = maxZ - minZ;
      final reason = sample.manualSegmentBoundary
          ? SeamSegmentReason.manual
          : i - start >= _minSamplesForAutoSplit &&
                dx * dx + dz * dz >=
                    _horizontalRangeThreshold * _horizontalRangeThreshold
          ? SeamSegmentReason.horizontalRange
          : null;
      if (reason == null) continue;
      // 打点只在真正分开运动时切分：打点落在段首采样上（同有效时间、
      // 同高度——记录开始→暂停→打点→恢复爬升时，暂停期打点被移到最后
      // 有效采样，恰好与段首重合）会切出 0 秒 0 米的空手动段。空手动段
      // 从报告丢弃，且打点不切分——并入后续段；打点注记保留在曲线的
      // 真实采样上（见 [_addSegment] 的空段过滤）。
      if (reason == SeamSegmentReason.manual &&
          _isEmptySegment(samples[start], sample)) {
        continue;
      }
      _addSegment(samples, start, i, reason, segments);
      start = i;
      minX = maxX = sample.x;
      minZ = maxZ = sample.z;
    }
    _addSegment(samples, start, samples.length - 1, null, segments);
    return segments;
  }

  /// 空段：无有效时长且无高度变化（首末采样的有效时间与高度一致）。
  /// 这样的段不含任何运动信息，报告不保留。
  static bool _isEmptySegment(
    SeamPositionSample start,
    SeamPositionSample end,
  ) => end.activeElapsed == start.activeElapsed && end.height == start.height;

  static void _addSegment(
    List<SeamPositionSample> samples,
    int start,
    int end,
    SeamSegmentReason? reason,
    List<SeamMotionSegment> segments,
  ) {
    if (start < 0 || end <= start || end >= samples.length) return;
    // 空段过滤：无有效时长且无高度变化的段不进报告（收尾段与断流段
    // 同样适用）；打点注记由曲线层的打点采样保留。
    if (_isEmptySegment(samples[start], samples[end])) return;
    segments.add(_segment(samples[start], samples[end], reason));
  }

  static SeamMotionSegment _segment(
    SeamPositionSample a,
    SeamPositionSample b,
    SeamSegmentReason? reason,
  ) => SeamMotionSegment(
    a.activeElapsed,
    b.activeElapsed,
    a.x,
    a.height,
    a.z,
    b.x,
    b.height,
    b.z,
    reason,
  );
}
