import 'dart:collection';

import 'seam_analyzer.dart';
import 'seam_geometry.dart';
import 'seam_trace.dart';

/// 已确认采样的构造器：事件方法在曲线时钟推进之后调用，把提交后的有效
/// 时钟交给构造器。实时路径按时钟构造采样（时间戳来自曲线时钟，与曲线、
/// 均速同一口径）；导入重放原样传回导出行（时间戳逐字节保持）。
typedef SeamSampleBuilder = SeamPositionSample Function(
  Duration committedElapsed,
);

/// 一次岩缝记录的状态机：已确认采样、暂存、封口、断流下标与曲线的唯一
/// 维护者。实时记录（时钟/坐标事件）与导入重放（采样行事件）调用同一组
/// 事件方法——每项业务事实只有一处维护：
///
///  - 已确认采样 [_samples]：只经 [_appendSample] 写入（时间戳单调）；
///  - 暂存 [_staged]：只在 [stalled] 暂存，在 [heightChanged]/[mark] 确认，
///    在 [recoverGap]/[pauseReached]/[finish] 丢弃；
///  - 封口 [_sealedCount]：只在 [_seal] 前进（永不回退）；
///  - 断流下标 [_discontinuityIndices]：只在 [recoverGap] 追加；
///  - 坠落/跳跃基线 [_stopBaselineIndices]：只在 [_appendSample] 增量维护、
///    在 [recoverGap] 重建、在 [_discardStalledSamples] 裁剪（见
///    [stopBaseline]）；
///  - 曲线（点/速度序列/已提交时长/高度偏移）：全部封闭在 [SeamTrace]，
///    本类只经事件方法驱动，不接触其内部字段。
class SeamRecordingSession {
  SeamRecordingSession({
    required DateTime at,
    required double height,
    required SeamPositionSample firstSample,
  }) : _trace = SeamTrace(at, height) {
    _appendSample(firstSample);
    _seal();
  }

  final SeamTrace _trace;
  final List<SeamPositionSample> _samples = [];
  final List<SeamPositionSample> _staged = [];
  final List<int> _discontinuityIndices = [];

  /// 坠落/跳跃基线（见 [stopBaseline]）：当前段内高度变化采样的下标，
  /// 按追加顺序保存，最多保留 [SeamStopDetector.windowSize] 条——判定只
  /// 看最近这么多个高度变化，增量维护把每次坐标的开销从 O(段长) 降到
  /// O(窗口)。下标指向 [_samples]（断流重置与暂停裁剪时同步维护）。
  final List<int> _stopBaselineIndices = [];

  /// 当前基线段在 [_samples] 中的起点下标：0（记录开始）或最后一次断流
  /// 的首采样下标。段首采样无条件入基线（与旧的全量重算同一口径）。
  int _stopBaselineStart = 0;

  int _sealedCount = 0;

  double get height => _trace.height;
  bool get suspended => _trace.suspended;
  bool isPaused(DateTime now) => _trace.isPaused(now);
  Duration elapsed(DateTime now) => _trace.elapsed(now);
  Duration get committedElapsed => _trace.committedElapsed;
  double? recentClimbRate(DateTime now) => _trace.recentClimbRate(now);
  double? averageClimbRate(DateTime now, {Duration? window}) =>
      _trace.averageClimbRate(now, window: window);
  List<SeamPoint> get points => _trace.points;

  /// 已确认采样（只读视图）：曲线/几何/分段/导出的唯一数据源。返回底层
  /// 列表的不可修改视图（零拷贝）——ETA 等高频读取不复制整条记录；视图
  /// 随记录实时反映后续追加/裁剪，调用方不得缓存后假设其不变。
  List<SeamPositionSample> get samples => UnmodifiableListView(_samples);

  /// 断流下标（只读视图）：断流后首个采样的下标。
  List<int> get discontinuityIndices =>
      List.unmodifiable(_discontinuityIndices);

  /// 坠落/跳跃检测的基线序列：最后一次断流（或记录开始）以来的高度变化
  /// 采样，最多保留最近 [SeamStopDetector.windowSize] 条（判定窗口）。
  /// 断流重连处基线重建——断流期间的高度变化不可见（可能已换缝、被接住
  /// 或掉出缝），跨断口比较断流前后的高度会把换缝/掉出缝误判成失控的
  /// 坠落/跳跃，判定只看重连之后的采样。
  ///
  /// 增量维护（每次高度变化 O(1)、断流重建 O(1)、暂停裁剪 O(窗口)）：
  /// 每次坐标事件读取本基线不再重算整段（旧实现每次从断流点重算，长记录
  /// 是 O(n²) 累计）。语义与全量重算一致：段首采样无条件入列，其后高度
  /// 变化的采样入列；判定输入 = 全量基线的最后 [SeamStopDetector
  /// .windowSize] 条（[SeamStopDetector] 只用这个窗口）。
  List<SeamPositionSample> get stopBaseline =>
      UnmodifiableListView<SeamPositionSample>([
        for (final i in _stopBaselineIndices) _samples[i],
      ]);

  /// 断流恢复：暂存采样按暂停处理丢弃；恢复记录不依赖高度变化——同高度
  /// 重连也必须清除暂停态，否则暂停期间无法打点、横向坐标不记录，且首次
  /// 真实高度变化会被误当作恢复基线。断流：记录下一段的起点下标，水平
  /// 波动累计在新段重置；坠落/跳跃基线随断流重建（见 [stopBaseline]）。
  /// 实时路径在挂起后调用（[suspend] 已挂起，此处幂等）；导入重放由
  /// 断流行直接驱动，在此先挂起再恢复。
  void recoverGap(DateTime at, double height, SeamSampleBuilder sample) {
    _trace.suspend();
    _staged.clear();
    _trace.record(at, height);
    _discontinuityIndices.add(_samples.length);
    // 坠落/跳跃基线随断流重建：清空旧段，重连采样成为新段首（无条件
    // 入列，见 [_appendSample]）。
    _stopBaselineStart = _samples.length;
    _stopBaselineIndices.clear();
    _appendSample(sample(_trace.elapsed(at)));
    _seal();
  }

  /// 高度变化提交：暂停已达成则停顿期（高度未变）提前确认的采样整体
  /// 丢弃（<5s 恢复则一并确认并计入有效时间），再立即确认本次采样——
  /// 时间戳不回退；最后封口。
  void heightChanged(DateTime at, double height, SeamSampleBuilder sample) {
    if (_trace.isPaused(at)) {
      _discardStalledSamples();
    } else {
      _confirmStaged();
    }
    _staged.clear();
    _trace.record(at, height);
    _appendSample(sample(_trace.elapsed(at)));
    _seal();
  }

  /// 高度未变的采样：未达暂停阈值时暂存（按当前有效时钟计时），高度
  /// 变化时一并确认；达到暂停阈值则不记录（暂停期间不记录）。
  void stalled(DateTime at, SeamSampleBuilder sample) {
    if (_trace.isPaused(at)) return;
    _staged.add(sample(_trace.elapsed(at)));
  }

  /// 打点：曲线注记 + 打点采样。打点只切分段/注记曲线，不进入速度序列
  /// （[SeamTrace.mark] 没有速度副作用——打点不改运动数据、有效时间与
  /// 均速）。[sample] 为实时按下时要写入的打点样本；导入重放中打点样本
  /// 已随高度变化/断流行写入采样流时传 null，只补曲线注记。
  void mark(DateTime at, SeamSampleBuilder? sample) {
    if (sample != null) {
      final last = _samples.isEmpty ? null : _samples.last;
      // 连续打点去重：上一次打点仍是最末采样（尚未被新的高度变化/断流
      // 推进）时，本次按下不产生新分段——曲线（trace.mark）与打点采样
      // 同一条件、同一顺序记录，双击在曲线/分段/导出/再导入中都只有
      // 一个打点。
      if (last != null && last.manualSegmentBoundary) return;
    }
    _trace.mark(at);
    if (sample == null) return;
    final paused = _trace.isPaused(at);
    if (!paused) {
      // 打点保留：暂存采样先确认（时间戳早于打点，落在最后一个有效时间
      // 点前）。停顿未满 5 秒时打点正常确认；若停顿最终达成暂停，这些
      // 采样随暂停丢弃、打点移到最后有效时间（见 [_discardStalledSamples]）。
      _confirmStaged();
    }
    if (paused && _samples.isNotEmpty) {
      // 暂停期间打点：暂存采样仍按暂停丢弃、不回写（否则已丢弃的采样会
      // 重新写回，打点时间戳早于它们，导出无法通过导入的时间戳校验）；
      // 打点落在最后一个已提交采样的时间上，坐标同样取该采样的完整
      // XYZ——当前坐标可能是暂停期间的位置（横向移动），写进历史会把
      // 长距离移动压缩到一个时间戳上，违反暂停修剪规则并污染拟合。
      // 打点已在最后有效时间上：封口，后续暂停回退不丢弃它。
      final last = _samples.last;
      _appendSample(
        SeamPositionSample(
          last.activeElapsed,
          last.x,
          last.height,
          last.z,
          manualSegmentBoundary: true,
        ),
      );
      _seal();
    } else {
      _appendSample(sample(_trace.elapsed(at)));
    }
  }

  /// 暂停阈值达成（实时）：立即把停顿期采样与暂定打点裁剪到最后有效
  /// 时间——曲线/分段/导出实时与有效时长、均速同口径，不等恢复/断流/
  /// 停止。与 [heightChanged] 的暂停达成、[suspend]、[finish] 同一口径；
  /// 重复执行是空操作。
  void pauseReached() {
    _discardStalledSamples();
    _staged.clear();
    _seal();
    _trace.relocateProvisionalMark();
  }

  /// 断流挂起：有效时钟停在最后一次高度变化——断流期的停滞未经高度
  /// 变化确认，不计入有效时长（与暂停、手动停止同一口径，均速不被
  /// 稀释）。停顿期提前确认的采样与打点整体裁剪到最后有效时间上：
  /// 重连后的采样按已提交时钟打戳，保留停滞采样会出现时间戳倒退，
  /// 导出无法再导入。
  void suspend() {
    _discardStalledSamples();
    _trace.suspend();
  }

  /// 结束记录：丢弃暂存、把停顿期（高度未变）提前确认的采样裁剪到最后
  /// 有效高度变化时间——无论是否达到 5 秒暂停阈值（<5s 的停顿 + 打点 +
  /// 立即停止若不裁剪，曲线/汇总按最后高度变化时间而导出/拟合带停顿期
  /// 采样，口径分裂）。之后重放曲线、分段与岩缝属性：曲线终点 = 已提交
  /// 有效时长（尾部停滞不计）。
  ({
    List<SeamPoint> chart,
    List<SeamMotionSegment> segments,
    List<SeamGeometryPoint> geometry,
  })
  finish(DateTime at) {
    _staged.clear();
    _discardStalledSamples();
    final chart = _trace.finish(at);
    final segments =
        SeamMotionAnalyzer.buildReport(
          _samples,
          discontinuityIndices: _discontinuityIndices,
        )?.segments ??
        const [];
    final geometry = SeamGeometryFitter.fit(
      _samples,
      discontinuityIndices: _discontinuityIndices,
    );
    return (chart: chart, segments: segments, geometry: geometry);
  }

  /// 从导出的采样行重放一次记录：每一行是一个事件——断流恢复、高度
  /// 变化提交、打点、停滞暂存——与实时路径共用同一组事件方法。导入的
  /// 采样行即事件序列：时间戳不回退已在解析阶段校验，行上的 mark 标志
  /// 驱动打点事件。
  factory SeamRecordingSession.replay(
    List<SeamPositionSample> samples,
    List<int> discontinuityIndices,
  ) {
    DateTime at(SeamPositionSample sample) =>
        DateTime.fromMicrosecondsSinceEpoch(
          sample.activeElapsed.inMicroseconds,
        );
    final first = samples.first;
    final session = SeamRecordingSession(
      at: at(first),
      height: first.height,
      firstSample: first,
    );
    final gaps = Set<int>.of(discontinuityIndices);
    for (var i = 1; i < samples.length; i++) {
      final row = samples[i];
      final time = at(row);
      if (gaps.contains(i)) {
        session.recoverGap(time, row.height, (_) => row);
        if (row.manualSegmentBoundary) session.mark(time, null);
      } else if (row.height != session.height) {
        session.heightChanged(time, row.height, (_) => row);
        if (row.manualSegmentBoundary) session.mark(time, null);
      } else if (row.manualSegmentBoundary) {
        session.mark(time, (_) => row);
      } else {
        session.stalled(time, (_) => row);
      }
    }
    return session;
  }

  /// 写入一条已确认采样：时间戳单调不回退（导出可再导入的前提）。
  /// 坠落/跳跃基线同步增量维护：段首采样无条件入列，其后仅高度变化的
  /// 采样入列（与旧的全量重算同一口径）；窗口满时淘汰最旧的一条。
  void _appendSample(SeamPositionSample sample) {
    assert(
      _samples.isEmpty || sample.activeElapsed >= _samples.last.activeElapsed,
      '采样时间戳回退：${sample.activeElapsed} < ${_samples.last.activeElapsed}',
    );
    if (_samples.length == _stopBaselineStart ||
        sample.height != _samples.last.height) {
      _stopBaselineIndices.add(_samples.length);
      if (_stopBaselineIndices.length > SeamStopDetector.windowSize) {
        _stopBaselineIndices.removeAt(0);
      }
    }
    _samples.add(sample);
  }

  /// 封口：[0, _sealedCount) 的采样时间戳落在最后一次已提交高度变化及
  /// 之前（永不回退）；[_sealedCount, _) 是停顿期间（高度未变）提前确认
  /// 的采样——停顿未满 5 秒且随后恢复则随之封口，暂停最终达成则整体
  /// 丢弃（打点移到最后一个有效时间上），否则这些采样会落在回退后的
  /// 有效时间之后，导出时间戳倒退、坐标污染拟合。
  void _seal() {
    _sealedCount = _samples.length;
  }

  /// 暂存采样确认（高度恢复/手动打点时调用）：暂存采样的时间戳不早于
  /// 最末已确认采样（暂存只发生在其后），确认后仍保持单调。
  void _confirmStaged() {
    if (_staged.isEmpty) return;
    assert(
      _samples.isEmpty ||
          _staged.first.activeElapsed >= _samples.last.activeElapsed,
      '暂存采样时间戳回退：${_staged.first.activeElapsed} < '
      '${_samples.last.activeElapsed}',
    );
    for (final sample in _staged) {
      _appendSample(sample);
    }
    _staged.clear();
  }

  /// 丢弃停顿期（高度未变）提前确认的采样：暂停达成、断流挂起与手动
  /// 停止都不把停顿期计入有效时间，这些采样的时间戳落在最后有效时间之后
  /// ——保留会让导出时间戳倒退（再导入被拒）、坐标污染几何拟合。期间的
  /// 手动打点移到最后一个有效采样上（时间与完整 XYZ 一致），保持打点
  /// 分段语义。
  void _discardStalledSamples() {
    if (_sealedCount >= _samples.length) return;
    var hasMark = false;
    for (var i = _sealedCount; i < _samples.length; i++) {
      if (_samples[i].manualSegmentBoundary) hasMark = true;
    }
    _samples.removeRange(_sealedCount, _samples.length);
    // 被裁剪的采样从基线移除（下标递增，落在被裁区间内的条目都在尾部）；
    // 保留的条目下标不变（裁剪只删后缀）。迁移过来的打点采样与最后有效
    // 采样同高，不会重新入列。
    while (_stopBaselineIndices.isNotEmpty &&
        _stopBaselineIndices.last >= _sealedCount) {
      _stopBaselineIndices.removeLast();
    }
    if (hasMark &&
        _samples.isNotEmpty &&
        !_samples.last.manualSegmentBoundary) {
      final valid = _samples.last;
      _appendSample(
        SeamPositionSample(
          valid.activeElapsed,
          valid.x,
          valid.height,
          valid.z,
          manualSegmentBoundary: true,
        ),
      );
    }
  }
}
