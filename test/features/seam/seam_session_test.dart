import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/features/seam/seam_analyzer.dart';
import 'package:zipliner_client/features/seam/seam_session.dart';

final origin = DateTime.utc(2026);

/// 旧实现的全量重算口径：从最后一次断流（或记录开始）重扫全部采样，
/// 段首无条件入列、其后仅高度变化入列。作为 A/B 对照的参照实现——
/// 从公开只读视图（samples / discontinuityIndices）重建。
List<SeamPositionSample> legacyStopBaseline(SeamRecordingSession session) {
  final samples = session.samples.toList();
  final gaps = session.discontinuityIndices;
  final start = gaps.isEmpty ? 0 : gaps.last;
  return [
    for (var i = start; i < samples.length; i++)
      if (i == start || samples[i].height != samples[i - 1].height) samples[i],
  ];
}

/// 增量维护的基线与全量重算的判定窗口逐条对齐：基线本身等于全量基线
/// 的最后 windowSize 条，坠落/跳跃判定结果一致。
void expectBaselineEquivalent(SeamRecordingSession session, int step) {
  final legacy = legacyStopBaseline(session);
  final window = SeamStopDetector.windowSize;
  final expected = legacy.length <= window
      ? legacy
      : legacy.sublist(legacy.length - window);
  expect(
    session.stopBaseline,
    expected,
    reason: 'step $step：增量基线与全量重算的判定窗口不一致',
  );
  expect(
    SeamStopDetector.stopReason(session.stopBaseline),
    SeamStopDetector.stopReason(legacy),
    reason: 'step $step：坠落/跳跃判定与全量重算不一致',
  );
}

SeamPositionSample _sample(Duration elapsed, double x, double height) =>
    SeamPositionSample(elapsed, x, height, 0);

/// 打点采样：与真实记录路径一致（seam_recording 的 mark 构造采样时带
/// manualSegmentBoundary: true）——打点是手动分段边界，不是普通采样。
SeamPositionSample _markSample(Duration elapsed, double x, double height) =>
    SeamPositionSample(elapsed, x, height, 0, manualSegmentBoundary: true);

void main() {
  test('坠落基线增量维护与全量重算等价（A/B：事件序列逐步对齐）', () {
    final random = math.Random(20261214);
    var clock = origin;
    var height = 100.0;
    var x = 0.0;
    final session = SeamRecordingSession(
      at: clock,
      height: height,
      firstSample: _sample(Duration.zero, x, height),
    );
    expectBaselineEquivalent(session, 0);
    for (var step = 1; step <= 400; step++) {
      clock = clock.add(Duration(milliseconds: 300 + random.nextInt(400)));
      final roll = random.nextInt(100);
      if (roll < 55) {
        // 高度变化：小幅攀爬抖动 + 偶发大幅升降（覆盖坠落/跳跃幅值）。
        height += (random.nextDouble() - 0.45) * 2.0;
        x += random.nextDouble() * 0.2;
        session.heightChanged(
          clock,
          height,
          (elapsed) => _sample(elapsed, x, height),
        );
      } else if (roll < 85) {
        // 停滞：高度不变（暂存，随后随高度变化一并确认）。
        x += random.nextDouble() * 0.1;
        session.stalled(clock, (elapsed) => _sample(elapsed, x, height));
      } else if (roll < 92) {
        // 断流：挂起后重连（高度任意，模拟换缝/掉出缝）——基线重建。
        session.suspend();
        clock = clock.add(const Duration(seconds: 13));
        height += (random.nextDouble() - 0.5) * 8.0;
        x += random.nextDouble();
        session.recoverGap(
          clock,
          height,
          (elapsed) => _sample(elapsed, x, height),
        );
      } else if (roll < 97) {
        // 打点：停滞期打点确认暂存、暂停期打点迁移（两条路径都随机覆盖）。
        // 打点采样带手动分段标志（与真实记录逻辑一致），连续打点去重与
        // 暂停裁剪迁移才按真实规则生效。
        session.mark(clock, (elapsed) => _markSample(elapsed, x, height));
      } else {
        // 暂停达成：时钟推过阈值后触发，再恢复爬升（裁剪路径）。
        clock = clock.add(const Duration(seconds: 6));
        session.pauseReached();
        clock = clock.add(const Duration(milliseconds: 500));
        height += 0.1;
        session.heightChanged(
          clock,
          height,
          (elapsed) => _sample(elapsed, x, height),
        );
      }
      expectBaselineEquivalent(session, step);
    }
  });

  test('断流重连重建基线：跨断口高度差与重连后的坠落判定与全量重算一致', () {
    var clock = origin;
    final session = SeamRecordingSession(
      at: clock,
      height: 100,
      firstSample: _sample(Duration.zero, 0, 100),
    );
    void push(Duration step, double height) {
      clock = clock.add(step);
      session.heightChanged(
        clock,
        height,
        (elapsed) => _sample(elapsed, 0, height),
      );
    }

    // 断流前爬升，随后断流重连到低 3.5 米处（换缝/掉出缝）。
    push(const Duration(seconds: 1), 100.1);
    push(const Duration(seconds: 1), 100.2);
    push(const Duration(seconds: 1), 103.0);
    session.suspend();
    clock = clock.add(const Duration(seconds: 13));
    session.recoverGap(clock, 99.5, (elapsed) => _sample(elapsed, 0.4, 99.5));
    // 跨断口的高度差不判定坠落：基线已重建。
    expectBaselineEquivalent(session, 0);
    expect(SeamStopDetector.stopReason(session.stopBaseline), isNull);
    // 重连后的真实坠落仍被判定（新段内的采样进入基线）。
    push(const Duration(seconds: 1), 99.6);
    push(const Duration(seconds: 1), 99.7);
    push(const Duration(seconds: 1), 96.0);
    expectBaselineEquivalent(session, 1);
    expect(
      SeamStopDetector.stopReason(session.stopBaseline),
      SeamStopReason.falling,
    );
  });

  test('暂停裁剪把停顿期采样从基线移除：与全量重算一致', () {
    var clock = origin;
    final session = SeamRecordingSession(
      at: clock,
      height: 100,
      firstSample: _sample(Duration.zero, 0, 100),
    );
    // 爬升 2 条，随后停滞（高度不变）越过后暂停达成。
    clock = clock.add(const Duration(seconds: 1));
    session.heightChanged(
      clock,
      100.1,
      (elapsed) => _sample(elapsed, 0, 100.1),
    );
    clock = clock.add(const Duration(seconds: 1));
    session.heightChanged(
      clock,
      100.2,
      (elapsed) => _sample(elapsed, 0, 100.2),
    );
    for (var i = 0; i < 6; i++) {
      clock = clock.add(const Duration(seconds: 1));
      session.stalled(clock, (elapsed) => _sample(elapsed, 0.1 * i, 100.2));
    }
    expectBaselineEquivalent(session, 0);
    clock = clock.add(const Duration(seconds: 6));
    session.pauseReached();
    expectBaselineEquivalent(session, 1);
    // 暂停达成后基线不含被裁剪的停滞期采样：仍是三条高度变化采样
    //（起始 + 100.1 + 100.2），停滞期同高采样从未提交、不入基线。
    expect(
      [for (final s in session.stopBaseline) s.height],
      [100.0, 100.1, 100.2],
    );
    // 恢复爬升后基线继续增量维护。
    clock = clock.add(const Duration(milliseconds: 500));
    session.heightChanged(clock, 101, (elapsed) => _sample(elapsed, 0, 101));
    expectBaselineEquivalent(session, 2);
    expect(session.stopBaseline.last.height, 101);
  });

  test('长记录（1200+ 采样）：每条坐标的基线与采样读取开销有界', () {
    const count = 1200;
    var clock = origin;
    final session = SeamRecordingSession(
      at: clock,
      height: 100,
      firstSample: _sample(Duration.zero, 0, 100),
    );
    for (var i = 1; i <= count; i++) {
      clock = clock.add(const Duration(milliseconds: 500));
      final height = 100 + i * 0.1;
      session.heightChanged(
        clock,
        height,
        (elapsed) => _sample(elapsed, 0, height),
      );
      // 实时路径在每条坐标后读取基线（坠落/跳跃检测）与采样视图（ETA）。
      // 增量维护下基线始终是判定窗口（≤ windowSize 条）：旧实现每条坐标
      // 从段首重算并整表复制，长度随记录无界增长。
      expect(
        session.stopBaseline.length,
        lessThanOrEqualTo(SeamStopDetector.windowSize),
        reason: '坐标 $i：基线应封顶在判定窗口',
      );
      session.samples.length;
      // 判定结果与全量重算逐步等价（A/B 对照，长记录下同样成立）。
      expectBaselineEquivalent(session, i);
    }
    expect(session.samples, hasLength(count + 1));
    expect(session.stopBaseline, hasLength(SeamStopDetector.windowSize));
    // 语义不因长记录改变：末尾一条 3 米以上的坠落仍被判定。
    clock = clock.add(const Duration(milliseconds: 500));
    session.heightChanged(clock, 80.0, (elapsed) => _sample(elapsed, 0, 80.0));
    expect(
      SeamStopDetector.stopReason(session.stopBaseline),
      SeamStopReason.falling,
    );
  });

  test('samples 是底层列表的不可修改视图：读取零拷贝、实时反映追加', () {
    final session = SeamRecordingSession(
      at: origin,
      height: 100,
      firstSample: _sample(Duration.zero, 0, 100),
    );
    final view = session.samples;
    expect(view, hasLength(1));
    // 不可修改：外部不能增删改。
    expect(
      () => view.add(_sample(const Duration(seconds: 1), 0, 101)),
      throwsUnsupportedError,
    );
    expect(() => view.removeAt(0), throwsUnsupportedError);
    expect(() => view.clear(), throwsUnsupportedError);
    // 视图实时反映后续追加（不是读取时刻的快照副本）。
    session.heightChanged(
      origin.add(const Duration(seconds: 1)),
      101,
      (elapsed) => _sample(elapsed, 0, 101),
    );
    expect(view, hasLength(2));
    expect(identical(view.last, session.samples.last), isTrue);
    // 高频读取不复制整条记录：视图指向同一底层列表。
    expect(identical(session.samples.first, view.first), isTrue);
  });
}
