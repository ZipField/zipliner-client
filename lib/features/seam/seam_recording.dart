import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:zipliner_client/features/position/application/position_monitor.dart';

import 'seam_analyzer.dart';
import 'seam_trace.dart';

typedef SeamMetric = ({String label, String value});

class SeamRecording extends ChangeNotifier {
  SeamRecording(this.monitor) {
    monitor.addListener(_update);
  }

  static const _freshFor = Duration(seconds: 12);
  final PositionMonitor monitor;
  SeamTrace? _trace;
  final List<SeamHeightSample> _samples = [];
  final List<SeamMotionSegment> _closedSegments = [];
  double? get targetHeight => _target;
  bool get hasLivePosition => _live(DateTime.now());
  bool get canMark => recording && !_trace!.suspended;
  Timer? _timer;
  String? _role;
  String? _map;
  int? _lastRevision;
  DateTime? _lastObserved;
  DateTime? _preparationEnds;
  double? _target;
  double? _direction;

  List<SeamPoint>? chart;
  List<SeamPoint>? get heightHistory => recording ? _trace!.points : chart;
  List<SeamMetric> summary = const [];
  List<SeamMotionSegment> segments = const [];
  bool get active => _timer != null;
  bool get recording => active && _trace != null;
  bool get canStart => !active && _live(DateTime.now());

  bool _live(DateTime now) {
    final observed = monitor.positionReceivedAt;
    return monitor.isConnected &&
        monitor.position?.y.isFinite == true &&
        observed != null &&
        now.difference(observed) <= _freshFor;
  }

  void start(double? target) {
    if (!canStart) return;
    _target = target;
    _direction = null;
    _trace = null;
    _samples.clear();
    _closedSegments.clear();
    chart = null;
    summary = const [];
    segments = const [];
    _role = monitor.activeRole?.key;
    _map = monitor.mapId;
    _preparationEnds = DateTime.now().add(const Duration(seconds: 3));
    _timer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _update(),
    );
    notifyListeners();
  }

  void _update() {
    if (!active) return;
    final now = DateTime.now();
    final live =
        _live(now) &&
        monitor.activeRole?.key == _role &&
        (monitor.mapId == _map || _map == null);
    final trace = _trace;
    if (live) {
      _map ??= monitor.mapId;
      final observed = monitor.positionReceivedAt!;
      final height = monitor.position!.y;
      if (trace == null && !now.isBefore(_preparationEnds!)) {
        _trace = SeamTrace(now, height);
        _direction = _target != null && _target! < height ? -1 : 1;
        _lastRevision = monitor.positionRevision;
        _lastObserved = now;
        _addSample(Duration.zero);
      } else if (trace != null && _lastRevision != monitor.positionRevision) {
        if (observed.isBefore(_lastObserved!)) return;
        final hadGap = trace.suspended;
        final changed = height != trace.height;
        trace.record(observed, height);
        if (hadGap) {
          _closedSegments.addAll(_currentSegments);
          _samples.clear();
        }
        if (changed || hadGap) _addSample(trace.elapsed(observed));
        _lastRevision = monitor.positionRevision;
        _lastObserved = observed;
      }
    } else if (trace != null) {
      trace.suspend(now, _lastObserved!);
    }
    notifyListeners();
  }

  void _addSample(Duration elapsed) {
    final p = monitor.position!;
    // Segment timings use the same clock as the chart and the averages.
    final time = DateTime.fromMicrosecondsSinceEpoch(elapsed.inMicroseconds);
    _samples.add(SeamHeightSample(time, p.x, p.y, p.z));
  }

  void mark() {
    if (!canMark) return;
    _trace!.mark();
    final sample = _samples.last;
    _samples[_samples.length - 1] = SeamHeightSample(
      sample.timestamp,
      sample.x,
      sample.height,
      sample.z,
      manualBreak: true,
    );
    notifyListeners();
  }

  List<SeamMotionSegment> get _currentSegments =>
      SeamMotionAnalyzer.buildReport(_samples)?.segments ?? const [];

  void stop() {
    if (!active) return;
    _update();
    final now = DateTime.now();
    final trace = _trace;
    if (trace != null) {
      chart = trace.finish(now);
      segments = [..._closedSegments, ..._currentSegments];
      summary = [
        (label: '起始高度', value: formatHeight(chart!.first.height)),
        (label: '结束高度', value: formatHeight(trace.height)),
        ..._timingMetrics(trace, now),
      ];
    }
    _timer?.cancel();
    _timer = null;
    notifyListeners();
  }

  String get status {
    if (!active) return hasLivePosition ? '可以开始记录' : '请先在「坐标」页连接角色';
    final now = DateTime.now();
    final trace = _trace;
    if (trace == null) {
      final remaining = _preparationEnds!.difference(now).inMilliseconds;
      return remaining > 0 ? '${(remaining / 1000).ceil()} 秒后开始记录' : '等待实时坐标';
    }
    if (trace.suspended) return '等待实时坐标';
    return trace.resting(now) ? '休息中' : '记录中';
  }

  List<SeamMetric> get liveMetrics {
    final trace = _trace;
    if (!recording || trace == null) return const [];
    final now = DateTime.now();
    return [
      ..._timingMetrics(trace, now),
      if (_remainingHeight(trace) case final height?)
        (label: '剩余高度', value: formatHeight(height)),
      if (_eta(trace, now) case final eta?) (label: '预计剩余时间', value: eta),
    ];
  }

  List<String> get readout {
    if (!active) return const [];
    final trace = _trace;
    if (trace == null) return [status];
    final now = DateTime.now();
    final height = _remainingHeight(trace);
    return [
      '$status · ${formatDuration(trace.elapsed(now))}',
      if (height != null) '剩余高度 ${formatHeight(height)}',
      '近 1 分钟均速 ${_recentSpeed(trace, now)}',
      '全程均速 ${_speed(trace.average(now))}',
    ];
  }

  List<SeamMetric> _timingMetrics(SeamTrace trace, DateTime now) => [
    (label: '有效时长', value: formatDuration(trace.elapsed(now))),
    (label: '近 1 分钟均速', value: _recentSpeed(trace, now)),
    (label: '全程均速', value: _speed(trace.average(now))),
  ];

  double? _remainingHeight(SeamTrace trace) =>
      _target == null || trace.suspended
      ? null
      : ((_target! - trace.height) * _direction!).clamp(0, double.infinity);

  String? _eta(SeamTrace trace, DateTime now) {
    if (_target == null || trace.suspended || trace.resting(now)) return null;
    final remaining = SeamMotionAnalyzer.analyze(
      _samples,
      _target!,
      _direction!,
    ).remainingTime;
    return remaining == null || remaining == Duration.zero
        ? null
        : formatDuration(remaining);
  }

  static String formatHeight(double value) => '${value.toStringAsFixed(3)} 米';

  static String _recentSpeed(SeamTrace trace, DateTime now) =>
      _speed(trace.recentSpeed(now));
  static String _speed(double? value) =>
      value == null ? '— 米/秒' : '${value.toStringAsFixed(3)} 米/秒';

  static String formatDuration(Duration duration) {
    final seconds = duration.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _timer?.cancel();
    monitor.removeListener(_update);
    super.dispose();
  }
}
