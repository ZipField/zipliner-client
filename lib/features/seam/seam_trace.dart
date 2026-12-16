import 'dart:math' as math;

const seamPauseThreshold = Duration(seconds: 5);
const _resumedSampleDuration = Duration(seconds: 1);
const _recentWindow = Duration(minutes: 1);

typedef SeamPoint = ({
  Duration elapsed,
  double height,
  double? recentClimbRate,
  bool marked,
  bool gap,
});

/// 速度序列：只含高度变化点（记录起点 + 每次高度变化/断流恢复）。
/// 手动打点只是曲线/分段注记（平坦延伸），本类型没有打点写入通道——
/// 「速度序列只含高度变化点」由构造保证而非约定：唯一写入方法是
/// [append]，仅由 [SeamTrace._append]（高度变化/断流恢复）调用，
/// [SeamTrace.mark] 触不到它。近一分钟均速在窗口边界处的插值因此只看
/// 高度变化点，打点不改变运动数据、有效时间与均速。
final class _HeightChangeSeries {
  _HeightChangeSeries(double initialHeight)
    : _points = [(elapsed: Duration.zero, height: initialHeight)];

  final List<({Duration elapsed, double height})> _points;

  ({Duration elapsed, double height}) get first => _points.first;
  ({Duration elapsed, double height}) get last => _points.last;

  /// 唯一写入通道：仅由高度变化（含断流恢复的高度重置）调用。
  void append(Duration elapsed, double height) =>
      _points.add((elapsed: elapsed, height: height));

  /// [time] 处、以 [progress] 为当前进度的平均爬升速度（可选窗口）。
  double? averageAt(Duration time, double progress, {Duration? window}) {
    final end = time.inMicroseconds;
    final start = window == null ? 0 : math.max(0, end - window.inMicroseconds);
    if (start == end) return null;
    if (start == 0) {
      return (progress - _points.first.height) * 1e6 / end;
    }

    // Find the last height change at or before the window boundary, then
    // interpolate. 序列只含高度变化点：曲线打点（平坦延伸）不参与插值，
    // 窗口边界落在一打点上时与无打点的同轨迹完全一致。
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
    var baseline = _points[low].height;
    final left = _points[low].elapsed.inMicroseconds;
    if (start > left) {
      final hasRight = high < _points.length;
      final right = hasRight ? _points[high].elapsed.inMicroseconds : end;
      final rightProgress = hasRight ? _points[high].height : progress;
      baseline += (rightProgress - baseline) * (start - left) / (right - left);
    }
    return (progress - baseline) * 1e6 / (end - start);
  }
}

/// The clock commits time at each change in height. An unfinished flat
/// interval is provisional until it reaches the pause threshold.
class SeamTrace {
  SeamTrace(DateTime time, double height)
    : _lastChange = time,
      _height = height,
      _points = [
        (
          elapsed: Duration.zero,
          height: height,
          recentClimbRate: null,
          marked: false,
          gap: false,
        ),
      ],
      _speedSamples = _HeightChangeSeries(height);

  DateTime _lastChange;
  double _height;
  Duration _committedElapsed = Duration.zero;
  bool _suspended = false;
  final List<SeamPoint> _points;
  List<SeamPoint>? _snapshot;
  final _HeightChangeSeries _speedSamples;

  List<SeamPoint> get points => _snapshot ??= List.unmodifiable(_points);

  bool get suspended => _suspended;
  double get height => _height;

  /// 已提交的有效时长（最后高度变化时刻）：曲线终点、有效时长与均速
  /// 共用同一口径，暂停/尾部停滞不计入。
  Duration get committedElapsed => _committedElapsed;

  bool isPaused(DateTime now) =>
      !_suspended && now.difference(_lastChange) >= seamPauseThreshold;

  Duration elapsed(DateTime now) {
    final pending = now.difference(_lastChange);
    return _committedElapsed +
        (!_suspended && pending > Duration.zero && pending < seamPauseThreshold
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
      _heightOffset = _points.last.height + _heightOffset - height;
      _append(gap: true);
    } else if (height != _height) {
      final interval = time.difference(_lastChange);
      // The first changed sample after a rest represents one update interval.
      // 暂停达成（间隔达到阈值）：停顿段整体裁掉，未提交的打点移回最后
      // 已提交点（与采样层的打点迁移同一口径），恢复只计 1 秒。
      if (interval >= seamPauseThreshold) _dropProvisionalMark();
      _committedElapsed += interval >= seamPauseThreshold
          ? _resumedSampleDuration
          : interval;
      _lastChange = time;
      _height = height;
      _append();
    }
  }

  // Height remains absolute in the chart. Speeds use a separate cumulative
  // height offset so a change during a coordinate outage cannot inflate them.
  // 速度序列只含高度变化点：手动打点只是曲线/分段注记（平坦延伸），不进入
  // 本序列——见 [_HeightChangeSeries]（打点没有写入该序列的通道）。
  double _heightOffset = 0;

  void _append({bool gap = false}) {
    assert(
      _points.last.elapsed <= _committedElapsed,
      '曲线点时间倒退：${_points.last.elapsed} > $_committedElapsed',
    );
    _snapshot = null;
    _points.add((
      elapsed: _committedElapsed,
      height: _height,
      recentClimbRate: _speedSamples.averageAt(
        _committedElapsed,
        _height + _heightOffset,
        window: _recentWindow,
      ),
      marked: false,
      gap: gap,
    ));
    _speedSamples.append(_committedElapsed, _height + _heightOffset);
  }

  /// 断流挂起：有效时钟停在最后一次高度变化——断流期间的停滞未经高度
  /// 变化确认，不计入有效时长（与暂停、手动停止同一口径，均速不被稀释，
  /// 20s 爬 2m 后断流仍是 20s / 0.1，而不是 22s / 0.0909）。断点在恢复
  /// 记录时由 [record] 的 gap 采样补上，挂起本身不延长有效时间。
  void suspend() {
    if (_suspended) return;
    // 断流挂起：有效时钟停在最后一次高度变化——未提交的打点移回该时刻
    // （与采样层的打点迁移同一口径，曲线不落在已丢弃的停顿段上）。
    _dropProvisionalMark();
    _suspended = true;
  }

  List<SeamPoint> finish(DateTime now) {
    // 曲线终点按最后高度变化时间计：手动停止时的尾部停滞只是暂定值，
    // 不计入（与均速、有效时长、再导入一致，停止前 3s 停滞不把 20s 变 23s）。
    // 未提交的打点同样移回最后已提交点（与采样层的打点迁移同一口径）。
    // 返回曲线的最后一点与已提交时长同刻：终点 = committedElapsed。
    _dropProvisionalMark();
    final end = _committedElapsed;
    if (end <= _points.last.elapsed) return points;
    return List.unmodifiable([
      ..._points,
      (
        elapsed: end,
        height: _height,
        recentClimbRate: recentClimbRate(now),
        marked: false,
        gap: false,
      ),
    ]);
  }

  /// 打点：时间取按下时刻的有效时间——与分段报告、导出 JSON 的打点采样
  /// 同一时刻（曲线、分段、导出三处同一打点时间）。高度未变时按下时刻在
  /// 最后已提交点之后：曲线追加打点（平坦延伸），该点尚未提交——停顿段
  /// 最终被丢弃（暂停达成/断流挂起/手动停止）时由 [_dropProvisionalMark]
  /// 把打点移回最后已提交点。打点只注记曲线，不写速度序列（唯一写入
  /// 通道是 [_HeightChangeSeries.append]，仅由 [_append] 调用）。
  void mark(DateTime now) {
    _snapshot = null;
    final effective = elapsed(now);
    final last = _points.last;
    if (effective <= last.elapsed) {
      _points.last = (
        elapsed: last.elapsed,
        height: _height,
        recentClimbRate: last.recentClimbRate,
        marked: true,
        gap: last.gap,
      );
      return;
    }
    _points.add((
      elapsed: effective,
      height: _height,
      recentClimbRate: last.recentClimbRate,
      marked: true,
      gap: false,
    ));
  }

  /// 丢弃未提交的打点（暂停达成/断流挂起/手动停止把停顿段裁掉时）：
  /// 打点移回最后已提交点——打点时间不落在已丢弃的停顿段上，曲线与
  /// 分段/导出保持同一时刻。只移除最后已提交点之后的点（仅打点会产生）。
  /// 速度序列不含打点，无需裁剪。
  void _dropProvisionalMark() {
    var hasMark = false;
    while (_points.length > 1 && _points.last.elapsed > _committedElapsed) {
      hasMark |= _points.last.marked;
      _points.removeLast();
    }
    if (!hasMark) return;
    _snapshot = null;
    final last = _points.last;
    _points.last = (
      elapsed: last.elapsed,
      height: last.height,
      recentClimbRate: last.recentClimbRate,
      marked: true,
      gap: last.gap,
    );
  }

  /// 暂停阈值达成（实时，无需等待高度变化/断流/停止）：把未提交的打点
  /// 移回最后已提交点——曲线立即与有效时间一致，不延伸到停滞段。
  /// 与 [record] 的暂停达成、[suspend]、[finish] 同一口径。
  void relocateProvisionalMark() => _dropProvisionalMark();

  double? recentClimbRate(DateTime now) =>
      averageClimbRate(now, window: _recentWindow);

  /// 平均速度按最后高度变化时间计：暂停/休息不稀释均速
  /// （20s 爬 2m + 停 3s → 0.1 而不是 0.087）。
  double? averageClimbRate(DateTime now, {Duration? window}) => _speedSamples
      .averageAt(_committedElapsed, _speedSamples.last.height, window: window);
}
