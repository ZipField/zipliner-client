import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:zipliner_client/features/position/application/position_monitor.dart';
import 'package:zipliner_client/l10n/app_locale.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

import 'seam_analyzer.dart';
import 'seam_geometry.dart';
import 'seam_session.dart';
import 'seam_trace.dart';

/// 汇总条目种类（业务枚举）：记录里只存枚举与业务数据，界面按当前语言
/// 渲染标签与数值——语言切换后旧记录的汇总也跟随新语言。
enum SeamSummaryMetric {
  startHeight,
  endHeight,
  remainingHeight,
  eta,
  stopReason,
  effectiveDuration,
  recentSpeed,
  averageSpeed;

  String label(AppStrings strings) => switch (this) {
    startHeight => strings.metricStartHeight,
    endHeight => strings.metricEndHeight,
    remainingHeight => strings.metricRemainingHeight,
    eta => strings.metricEta,
    stopReason => strings.metricStopReason,
    effectiveDuration => strings.metricEffectiveDuration,
    recentSpeed => strings.metricRecentSpeed,
    averageSpeed => strings.metricAverageSpeed,
  };
}

/// 一条汇总：指标种类 + 业务数据（double 高度/速度、Duration 时长、
/// [SeamStopReason] 原因；速度可为 null 表示暂无数据）。不存翻译文案
/// （见 [SeamSummaryMetric]）。
typedef SeamSummaryEntry = ({SeamSummaryMetric metric, Object? value});

/// 岩缝记录控制器：把坐标监视器的事件（坐标到达/断流/计时器）翻译成
/// [SeamRecordingSession] 的记录事件并驱动界面。采样、暂存、封口、断流
/// 下标与曲线的全部业务状态都在会话里维护；本类只持有监视器同步状态
/// （角色/地图/版本号）与呈现结果（曲线/汇总/分段/岩缝属性）。
class SeamRecorder extends ChangeNotifier with LocaleAware {
  SeamRecorder(
    this.monitor, {
    AppStrings? strings,
    AppLocale? locale,
    this.preparation = const Duration(seconds: 3),
  }) : strings = strings ?? locale?.strings ?? const AppStringsZh() {
    monitor.addListener(_update);
    subscribeLocale(locale);
  }

  /// 当前语言文案；订阅统一文案状态后跟随语言偏好变化。
  @override
  AppStrings strings;

  /// 开始记录前的准备时长，期间等待第一帧实时坐标。
  final Duration preparation;

  /// 导出格式的版本号；结构变化时递增。
  static const exportVersion = 1;

  /// 采样时间戳（距记录开始的微秒数）的合法上限：DateTime 可表示的
  /// ±8.64e15 微秒范围。超出即视为无效数据，解析阶段整体拒绝。
  static const _maxTimestampUs = 8640000000000000;

  static const _freshFor = Duration(seconds: 12);
  final PositionMonitor monitor;

  /// 记录会话：采样/暂存/封口/断流下标/曲线的唯一维护者。实时路径经
  /// [_update] 送入时钟事件，导入路径经 [importSnapshot] 重放采样行
  /// 事件——两条路径调用同一组事件方法。
  SeamRecordingSession? _session;

  Timer? _timer;
  String? _role;
  String? _map;
  int? _lastRevision;
  DateTime? _lastObserved;
  DateTime? _preparationEnds;
  double? _target;
  double? _direction;

  List<SeamPoint>? _chart;
  List<SeamSummaryEntry> _summary = const [];
  List<SeamMotionSegment> _segments = const [];
  List<SeamGeometryPoint> _geometry = const [];

  List<SeamPoint>? get chart => _chart;
  List<SeamSummaryEntry> get summary => _summary;
  List<SeamMotionSegment> get segments => _segments;
  List<SeamGeometryPoint> get geometry => _geometry;

  /// 记录被自动结束（坠落/跳跃）的原因；开始新记录后清除。
  SeamStopReason? _stopReason;
  SeamStopReason? get stopReason => _stopReason;
  bool get active => _timer != null;
  bool get recording => active && _session != null;
  bool get canStart => !active && _live(DateTime.now());
  double? get targetHeight => _target;
  bool get hasLivePosition => _live(DateTime.now());
  bool get canMark => recording && !_session!.suspended;
  List<SeamPoint>? get heightHistory => recording ? _session!.points : _chart;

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
    _session = null;
    _stopReason = null;
    _chart = null;
    _summary = const [];
    _segments = const [];
    _geometry = const [];
    _role = monitor.activeRole?.key;
    _map = monitor.mapId;
    _preparationEnds = DateTime.now().add(preparation);
    _timer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _update(),
    );
    notifyListeners();
  }

  /// 时钟/坐标事件入口：把监视器状态翻译成会话事件——坐标到达
  /// （断流恢复/高度变化提交/停滞暂存）、暂停阈值达成、断流挂起。
  void _update() {
    if (!active) return;
    final now = DateTime.now();
    final live =
        _live(now) &&
        monitor.activeRole?.key == _role &&
        (monitor.mapId == _map || _map == null);
    final session = _session;
    if (live) {
      _map ??= monitor.mapId;
      final observed = monitor.positionReceivedAt!;
      final height = monitor.position!.y;
      if (session == null && !now.isBefore(_preparationEnds!)) {
        _openSession(now, height);
      } else if (session != null && _lastRevision != monitor.positionRevision) {
        if (observed.isBefore(_lastObserved!)) return;
        _recordPosition(observed, height);
        _lastRevision = monitor.positionRevision;
        _lastObserved = observed;
        final reason = SeamStopDetector.stopReason(_session!.stopBaseline);
        if (reason != null) {
          // 坠落或跳跃属于失控移动：立即结束本次记录，并标注原因。
          stop(reason: reason);
          return;
        }
      }
      if (session != null && session.isPaused(now)) {
        // 暂停阈值达成（实时）：立即把停顿期采样与暂定打点裁剪到最后
        // 有效时间——曲线/分段/导出实时与有效时长、均速同口径，不等
        // 恢复/断流/停止（旧实现曲线在暂停期间仍延伸到停滞段的打点上，
        // 直到恢复/挂起/停止才裁剪）。与 [SeamRecordingSession
        // .heightChanged] 的暂停达成、suspend、stop 同一口径；重复执行
        // 是空操作。
        session.pauseReached();
      }
    } else if (session != null) {
      // 断流挂起：有效时钟停在最后一次高度变化——断流期的停滞未经高度
      // 变化确认，不计入有效时长（与暂停、手动停止同一口径，均速不被
      // 稀释）。停顿期提前确认的采样与打点整体裁剪到最后有效时间上：
      // 重连后的采样按已提交时钟打戳，保留停滞采样会出现时间戳倒退，
      // 导出无法再导入。
      session.suspend();
    }
    notifyListeners();
  }

  /// 准备期结束后的首个实时坐标：创建会话（首条采样 + 封口）并确定
  /// 攀爬方向与监视器同步基线。
  void _openSession(DateTime now, double height) {
    final position = monitor.position!;
    _session = SeamRecordingSession(
      at: now,
      height: height,
      firstSample: SeamPositionSample(
        Duration.zero,
        position.x,
        position.y,
        position.z,
      ),
    );
    _direction = _target != null && _target! < height ? -1 : 1;
    _lastRevision = monitor.positionRevision;
    _lastObserved = now;
  }

  /// 一条新坐标到达：按会话状态分派为断流恢复/高度变化提交/停滞暂存。
  void _recordPosition(DateTime observed, double height) {
    final session = _session!;
    if (session.suspended) {
      session.recoverGap(observed, height, _clockedSample);
    } else if (height != session.height) {
      session.heightChanged(observed, height, _clockedSample);
    } else {
      session.stalled(observed, _clockedSample);
    }
  }

  /// 实时采样构造器：时间戳由会话在曲线时钟推进后给出（与曲线、均速
  /// 同一口径），坐标取当前监视器位置。
  SeamPositionSample _clockedSample(Duration elapsed) {
    final position = monitor.position!;
    // Segment timings use the same clock as the chart and the averages.
    return SeamPositionSample(elapsed, position.x, position.y, position.z);
  }

  void mark() {
    if (!canMark) return;
    final position = monitor.position;
    if (position == null) return;
    // 打点时间 = 按下时刻的有效时间：曲线（trace.mark）与打点采样用
    // 同一 now，曲线/分段/导出三处同一时刻；连续打点去重与暂停期打点
    // 规则都在会话的 mark 事件里（与导入重放共用）。
    _session!.mark(
      DateTime.now(),
      (elapsed) => SeamPositionSample(
        elapsed,
        position.x,
        position.y,
        position.z,
        manualSegmentBoundary: true,
      ),
    );
    notifyListeners();
  }

  /// 结束记录。[reason] 传入时表示由坠落/跳跃检测自动结束，界面会标注原因。
  void stop({SeamStopReason? reason}) {
    if (!active) return;
    _stopReason = reason;
    _update();
    final session = _session;
    if (session != null) {
      // 手动停止：丢弃最后一次高度变化后的暂存采样；停顿期提前确认的
      // 采样裁剪到最后有效时间——曲线/汇总/导出/拟合统一按最后有效高度
      // 变化时间（与导入重放的收尾同一口径，见会话的 finish）。
      final now = DateTime.now();
      final outcome = session.finish(now);
      _chart = outcome.chart;
      _segments = outcome.segments;
      _geometry = outcome.geometry;
      _summary = _summaryFor(now, outcome.chart, reason: reason);
    }
    _timer?.cancel();
    _timer = null;
    notifyListeners();
  }

  /// 导出本次记录的全部采样与打点（JSON；含版本号与断流下标便于还原）。
  /// 打点既在采样行上带 mark 标志（精确还原），也单列时间戳便于查看。
  /// `t` 是采样距记录开始的活跃微秒数（导出格式保持不变）。
  Map<String, dynamic> exportSnapshot() {
    final session = _session;
    final samples = session?.samples ?? const <SeamPositionSample>[];
    final gaps = session?.discontinuityIndices ?? const <int>[];
    return {
      'version': exportVersion,
      'samples': [
        for (final sample in samples)
          {
            't': sample.activeElapsed.inMicroseconds,
            'x': sample.x,
            'y': sample.height,
            'z': sample.z,
            if (sample.manualSegmentBoundary) 'mark': true,
          },
      ],
      'marks': [
        for (final sample in samples)
          if (sample.manualSegmentBoundary) sample.activeElapsed.inMicroseconds,
      ],
      'gaps': [...gaps],
    };
  }

  /// 导入此前导出的坐标数据：恢复采样与打点，重放曲线、分段与岩缝属性，
  /// 等同重新播放该记录。返回是否成功；失败时保持原状。
  bool importSnapshot(Map<String, dynamic> data) {
    if (active) return false;
    try {
      final version = data['version'];
      if (version is! int || version < 1 || version > exportVersion) {
        return false;
      }
      final rows = data['samples'];
      if (rows is! List || rows.isEmpty) return false;
      final samples = <SeamPositionSample>[];
      Duration? previous;
      for (final row in rows) {
        if (row is! Map) return false;
        final tNum = row['t'];
        final x = (row['x'] as num?)?.toDouble();
        final y = (row['y'] as num?)?.toDouble();
        final z = (row['z'] as num?)?.toDouble();
        if (tNum is! num || !_isIntegerNum(tNum)) return false;
        if (x == null || y == null || z == null) return false;
        // 时间戳须为非负整数、不倒退且落在 DateTime 可表示的范围内
        // （±8.64e15 微秒）；坐标必须是有限数值。VM 的 DateTime 超范围
        // 并不抛 RangeError（静默截断），必须在此显式拒绝，否则无效数据
        // 会被当作导入成功。
        final t = tNum.toInt();
        if (t < 0 || t > _maxTimestampUs) return false;
        if (!x.isFinite || !y.isFinite || !z.isFinite) return false;
        final elapsed = Duration(microseconds: t);
        if (previous != null && elapsed < previous) return false;
        previous = elapsed;
        samples.add(SeamPositionSample(elapsed, x, y, z));
      }
      // 断流下标须为整数、递增且不重复，并落在采样范围内。
      final discontinuityIndices = <int>[];
      for (final gap in (data['gaps'] as List? ?? const [])) {
        if (gap is! num || !_isIntegerNum(gap)) return false;
        final index = gap.toInt();
        if (index <= 0 || index >= samples.length) return false;
        discontinuityIndices.add(index);
      }
      for (var i = 1; i < discontinuityIndices.length; i++) {
        if (discontinuityIndices[i] <= discontinuityIndices[i - 1]) {
          return false;
        }
      }
      // 打点以采样行上的 mark 标志为准（时间戳在同步采样下可能重合）。
      for (var i = 0; i < samples.length; i++) {
        if (!((rows[i] as Map)['mark'] == true)) continue;
        samples[i] = SeamPositionSample(
          samples[i].activeElapsed,
          samples[i].x,
          samples[i].height,
          samples[i].z,
          manualSegmentBoundary: true,
        );
      }
      _applyImported(samples, discontinuityIndices);
      return true;
    } catch (_) {
      return false;
    }
  }

  static bool _isIntegerNum(num value) =>
      value is int || value == value.truncateToDouble();

  /// 导入重放：采样行即事件序列，经 [SeamRecordingSession.replay] 走与
  /// 实时记录同一组事件方法（断流恢复/高度变化提交/打点/停滞暂存）。
  /// 导入原子性：先在临时会话上完成全部重放（曲线、分段、几何、汇总），
  /// 任何一步失败都不会动到现有字段；全部成功后才整体替换。时间戳超出
  /// DateTime 范围的无效数据已在解析阶段拒绝（VM 的 DateTime 超范围不
  /// 抛错，见 [_maxTimestampUs]），这里防的是其余重放失败。
  void _applyImported(
    List<SeamPositionSample> samples,
    List<int> discontinuityIndices,
  ) {
    DateTime at(SeamPositionSample sample) =>
        DateTime.fromMicrosecondsSinceEpoch(
          sample.activeElapsed.inMicroseconds,
        );
    final session = SeamRecordingSession.replay(samples, discontinuityIndices);
    final end = at(samples.last);
    final outcome = session.finish(end);
    _session = session;
    _stopReason = null;
    _chart = outcome.chart;
    _segments = outcome.segments;
    _geometry = outcome.geometry;
    _summary = _summaryFor(end, outcome.chart);
    notifyListeners();
  }

  String get status {
    if (!active) {
      final reason = _stopReason;
      if (reason != null) return reason.label(strings);
      return hasLivePosition
          ? strings.seamStatusReady
          : strings.seamStatusConnectFirst;
    }
    final now = DateTime.now();
    final session = _session;
    if (session == null) {
      final remaining = _preparationEnds!.difference(now).inMilliseconds;
      return remaining > 0
          ? strings.seamStatusStartIn((remaining / 1000).ceil())
          : strings.seamStatusWaiting;
    }
    if (session.suspended) return strings.seamStatusWaiting;
    return session.isPaused(now)
        ? strings.seamStatusResting
        : strings.seamStatusRecording;
  }

  List<SeamSummaryEntry> get liveMetrics {
    final session = _session;
    if (!recording || session == null) return const [];
    final now = DateTime.now();
    return [
      ..._timingMetrics(now),
      if (_remainingHeight(session) case final height?)
        (metric: SeamSummaryMetric.remainingHeight, value: height),
      if (_estimatedTimeRemaining(session, now) case final eta?)
        (metric: SeamSummaryMetric.eta, value: eta),
    ];
  }

  List<String> get readout {
    if (!active) return const [];
    final session = _session;
    if (session == null) return [status];
    final now = DateTime.now();
    final height = _remainingHeight(session);
    return [
      '$status · ${formatDuration(session.elapsed(now))}',
      if (height != null) strings.readoutRemainingHeight(formatHeight(height)),
      strings.readoutRecentSpeed(_speed(session.recentClimbRate(now))),
      strings.readoutAverageSpeed(_speed(session.averageClimbRate(now))),
    ];
  }

  List<SeamSummaryEntry> _summaryFor(
    DateTime at,
    List<SeamPoint> chart, {
    SeamStopReason? reason,
  }) => [
    (metric: SeamSummaryMetric.startHeight, value: chart.first.height),
    (metric: SeamSummaryMetric.endHeight, value: _session!.height),
    if (reason != null) (metric: SeamSummaryMetric.stopReason, value: reason),
    ..._timingMetrics(at),
  ];

  List<SeamSummaryEntry> _timingMetrics(DateTime now) => [
    // 有效时长按最后高度变化时间计（与均速、曲线终点、再导入一致）：
    // 20s 爬升 + 停 3s 手动停止 → 20s 而不是 23s。
    (
      metric: SeamSummaryMetric.effectiveDuration,
      value: _session!.committedElapsed,
    ),
    (
      metric: SeamSummaryMetric.recentSpeed,
      value: _session!.recentClimbRate(now),
    ),
    (
      metric: SeamSummaryMetric.averageSpeed,
      value: _session!.averageClimbRate(now),
    ),
  ];

  double? _remainingHeight(SeamRecordingSession session) =>
      _target == null || session.suspended
      ? null
      : ((_target! - session.height) * _direction!).clamp(0, double.infinity);

  String? _estimatedTimeRemaining(SeamRecordingSession session, DateTime now) {
    if (_target == null || session.suspended || session.isPaused(now)) {
      return null;
    }
    final remaining = SeamMotionAnalyzer.analyze(
      session.samples,
      _target!,
      _direction!,
      discontinuityIndices: session.discontinuityIndices,
    ).remainingTime;
    return remaining == null || remaining == Duration.zero
        ? null
        : formatDuration(remaining);
  }

  String formatHeight(double value) => strings.formatHeight(value);

  String _speed(double? value) => strings.formatSpeed(value);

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
