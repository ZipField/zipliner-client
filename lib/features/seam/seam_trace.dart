import 'dart:math' as math;

const seamRestThreshold = Duration(seconds: 5);
const _resumedSampleDuration = Duration(seconds: 1);
const _recentWindow = Duration(minutes: 1);

typedef SeamPoint = ({
  Duration elapsed,
  double height,
  double? recentSpeed,
  bool marked,
  bool gap,
});

/// The clock commits time at each change in height. An unfinished flat
/// interval is provisional until it reaches the rest threshold.
class SeamTrace {
  SeamTrace(DateTime time, double height)
    : _lastChange = time,
      _height = height,
      _points = [
        (
          elapsed: Duration.zero,
          height: height,
          recentSpeed: null,
          marked: false,
          gap: false,
        ),
      ];

  DateTime _lastChange;
  double _height;
  Duration _committed = Duration.zero;
  bool _suspended = false;
  final List<SeamPoint> _points;
  List<SeamPoint>? _snapshot;

  List<SeamPoint> get points => _snapshot ??= List.unmodifiable(_points);

  bool get suspended => _suspended;
  double get height => _height;

  bool resting(DateTime now) =>
      !_suspended && now.difference(_lastChange) >= seamRestThreshold;

  Duration elapsed(DateTime now) {
    final pending = now.difference(_lastChange);
    return _committed +
        (!_suspended && pending > Duration.zero && pending < seamRestThreshold
            ? pending
            : Duration.zero);
  }

  void record(DateTime time, double height) {
    if (time.isBefore(_lastChange)) return;
    if (_suspended) {
      _lastChange = time;
      _suspended = false;
      // Retain the same progress across a gap in coordinate updates.
      // Subsequent changes are measured from the first new reading.
      _height = height;
      _distanceOffset = _points.last.height + _distanceOffset - height;
      _append(gap: true);
    } else if (height != _height) {
      final interval = time.difference(_lastChange);
      // The first changed sample after a rest represents one update interval.
      _committed += interval >= seamRestThreshold
          ? _resumedSampleDuration
          : interval;
      _lastChange = time;
      _height = height;
      _append();
    }
  }

  // Height remains absolute in the chart. Speeds use a separate cumulative
  // distance so a change during a coordinate outage cannot inflate them.
  double _distanceOffset = 0;
  late final List<double> _progress = [_points.first.height];

  void _append({bool gap = false}) {
    _snapshot = null;
    _points.add((
      elapsed: _committed,
      height: _height,
      recentSpeed: _averageAt(
        _committed,
        _height + _distanceOffset,
        window: _recentWindow,
      ),
      marked: false,
      gap: gap,
    ));
    _progress.add(_height + _distanceOffset);
  }

  void suspend(DateTime now, DateTime lastObserved) {
    if (_suspended) return;
    _committed = resting(now) ? _committed : elapsed(lastObserved);
    _suspended = true;
    if (_points.last.elapsed < _committed) _append();
  }

  List<SeamPoint> finish(DateTime now) {
    final end = elapsed(now);
    if (end == _points.last.elapsed) return points;
    return List.unmodifiable([
      ..._points,
      if (end > _points.last.elapsed)
        (
          elapsed: end,
          height: _height,
          recentSpeed: recentSpeed(now),
          marked: false,
          gap: false,
        ),
    ]);
  }

  void mark() {
    _snapshot = null;
    _points.last = (
      elapsed: _points.last.elapsed,
      height: _height,
      recentSpeed: _points.last.recentSpeed,
      marked: true,
      gap: _points.last.gap,
    );
  }

  double? recentSpeed(DateTime now) => average(now, window: _recentWindow);

  double? average(DateTime now, {Duration? window}) =>
      _averageAt(elapsed(now), _progress.last, window: window);

  double? _averageAt(Duration time, double progress, {Duration? window}) {
    final end = time.inMicroseconds;
    final start = window == null ? 0 : math.max(0, end - window.inMicroseconds);
    if (start == end) return null;
    if (start == 0) return (progress - _progress.first) * 1e6 / end;

    // Find the last point at or before the window boundary, then interpolate.
    var low = 0;
    var high = _points.length;
    while (low + 1 < high) {
      final mid = (low + high) ~/ 2;
      if (_points[mid].elapsed.inMicroseconds <= start) {
        low = mid;
      } else {
        high = mid;
      }
    }
    var baseline = _progress[low];
    final left = _points[low].elapsed.inMicroseconds;
    if (start > left) {
      final hasRight = high < _points.length;
      final right = hasRight ? _points[high].elapsed.inMicroseconds : end;
      final rightProgress = hasRight ? _progress[high] : progress;
      baseline += (rightProgress - baseline) * (start - left) / (right - left);
    }
    return (progress - baseline) * 1e6 / (end - start);
  }
}
