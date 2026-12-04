import 'dart:math';

class SeamHeightSample {
  const SeamHeightSample(
    this.timestamp,
    this.x,
    this.height,
    this.z, {
    this.manualBreak = false,
  });

  final DateTime timestamp;
  final double x;
  final double height;
  final double z;

  /// 用户按了“打点”，报告在此处强制分段。
  final bool manualBreak;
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
  ) : distance = (endHeight - startHeight).abs(),
      duration = endTime.difference(startTime);

  final DateTime startTime;
  final DateTime endTime;
  final double startX;
  final double startHeight;
  final double startZ;
  final double endX;
  final double endHeight;
  final double endZ;
  final String? reason;
  final double distance;
  final Duration duration;

  double get seconds => duration.inMicroseconds / 1e6;

  double get speed => seconds > 0 ? distance / seconds : 0;
}

typedef SeamMotionEstimate = ({
  double remainingHeight,
  double estimatedSpeed,
  Duration? remainingTime,
});

class SeamMotionReport {
  const SeamMotionReport({
    required this.start,
    required this.end,
    required this.totalDistance,
    required this.totalDuration,
    required this.averageSpeed,
    required this.segments,
  });

  final SeamHeightSample start;
  final SeamHeightSample end;
  final double totalDistance;
  final Duration totalDuration;
  final double averageSpeed;
  final List<SeamMotionSegment> segments;
}

/// Estimates progress along the chosen height direction from live samples.
abstract final class SeamMotionAnalyzer {
  static const _minSpeed = 0.0015;
  static const _estimateWindow = Duration(seconds: 15);
  static const _minObservation = Duration(seconds: 2);

  static const _xzRangeBreak = 0.45;
  static const _xzBreakMinSamples = 3;

  static bool reached(double height, double target, double direction) =>
      (target - height) * direction <= 0.02;

  static SeamMotionEstimate analyze(
    List<SeamHeightSample> samples,
    double targetHeight,
    double direction,
  ) {
    final end = samples.last;
    final remaining = max(0.0, (targetHeight - end.height) * direction);
    var start = end;
    for (var i = samples.length - 1; i > 0; i--) {
      if (samples[i].manualBreak) break;
      final earlier = samples[i - 1];
      if (end.timestamp.difference(earlier.timestamp) > _estimateWindow) break;
      if ((samples[i].x - earlier.x).abs() >= _xzRangeBreak ||
          (samples[i].z - earlier.z).abs() >= _xzRangeBreak ||
          samples[i].timestamp.difference(earlier.timestamp) >
              const Duration(seconds: 12)) {
        break;
      }
      start = earlier;
    }
    final elapsed = end.timestamp.difference(start.timestamp);
    final speed = elapsed < _minObservation
        ? 0.0
        : (end.height - start.height) *
              direction /
              (elapsed.inMicroseconds / Duration.microsecondsPerSecond);
    final seconds = remaining / speed;
    return (
      remainingHeight: remaining,
      estimatedSpeed: max(0.0, speed),
      remainingTime:
          speed < _minSpeed || seconds > const Duration(days: 7).inSeconds
          ? null
          : Duration(seconds: seconds.ceil()),
    );
  }

  static SeamMotionReport? buildReport(List<SeamHeightSample> samples) {
    if (samples.isEmpty) return null;
    final first = samples.first;
    final last = samples.last;
    final duration = last.timestamp.difference(first.timestamp);
    final distance = (last.height - first.height).abs();
    final seconds = duration.inMicroseconds / 1e6;
    return SeamMotionReport(
      start: first,
      end: last,
      totalDistance: distance,
      totalDuration: duration,
      averageSpeed: seconds > 0 ? distance / seconds : 0,
      segments: _reportSegments(samples),
    );
  }

  static List<SeamMotionSegment> _reportSegments(
    List<SeamHeightSample> samples,
  ) {
    final segments = <SeamMotionSegment>[];
    if (samples.length < 2) return segments;
    var start = 0;
    var minX = samples.first.x, maxX = samples.first.x;
    var minZ = samples.first.z, maxZ = samples.first.z;
    for (var i = 1; i < samples.length; i++) {
      final sample = samples[i];
      minX = min(minX, sample.x);
      maxX = max(maxX, sample.x);
      minZ = min(minZ, sample.z);
      maxZ = max(maxZ, sample.z);
      final dx = maxX - minX, dz = maxZ - minZ;
      final reason = sample.manualBreak
          ? '手动打点'
          : i - start >= _xzBreakMinSamples &&
                dx * dx + dz * dz >= _xzRangeBreak * _xzRangeBreak
          ? 'XZ 波动'
          : null;
      if (reason == null) continue;
      _addSegment(samples, start, i, reason, segments);
      start = i;
      minX = maxX = sample.x;
      minZ = maxZ = sample.z;
    }
    _addSegment(samples, start, samples.length - 1, null, segments);
    return segments;
  }

  static void _addSegment(
    List<SeamHeightSample> samples,
    int start,
    int end,
    String? reason,
    List<SeamMotionSegment> segments,
  ) {
    if (start < 0 || end <= start || end >= samples.length) return;
    segments.add(_segment(samples[start], samples[end], reason));
  }

  static SeamMotionSegment _segment(
    SeamHeightSample a,
    SeamHeightSample b,
    String? reason,
  ) => SeamMotionSegment(
    a.timestamp,
    b.timestamp,
    a.x,
    a.height,
    a.z,
    b.x,
    b.height,
    b.z,
    reason,
  );
}
