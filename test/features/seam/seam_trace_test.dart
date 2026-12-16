import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/features/seam/seam_trace.dart';

void main() {
  final origin = DateTime.utc(2026);
  DateTime at(int seconds) => origin.add(Duration(seconds: seconds));

  test('four seconds of unchanged height stay in the active clock', () {
    final trace = SeamTrace(at(0), 10)..record(at(1), 11);
    trace.record(at(4), 11);
    trace.record(at(5), 12);

    expect(trace.elapsed(at(5)), const Duration(seconds: 5));
    expect(trace.averageClimbRate(at(5)), closeTo(0.4, 1e-8));
  });

  test('the next change after rest adds one second and updates the trace', () {
    final trace = SeamTrace(at(0), 10)..record(at(1), 11);
    expect(trace.elapsed(at(5)), const Duration(seconds: 5));
    expect(trace.isPaused(at(6)), isTrue);
    expect(trace.elapsed(at(6)), const Duration(seconds: 1));

    trace.record(at(10), 12);
    expect(trace.points.last.elapsed, const Duration(seconds: 2));
    expect(trace.points.last.height, 12);
    trace.record(at(12), 14);
    expect(trace.finish(at(17)).last.elapsed, const Duration(seconds: 4));
    expect(trace.averageClimbRate(at(17)), 1);
  });

  test('a change exactly five seconds later counts as one resumed sample', () {
    final trace = SeamTrace(at(0), 10)..record(at(5), 11);
    expect(trace.elapsed(at(5)), const Duration(seconds: 1));
  });

  test('the recent average uses the last minute of effective time', () {
    final trace = SeamTrace(at(0), 0);
    for (var second = 1; second <= 30; second++) {
      trace.record(at(second), second.toDouble());
    }
    trace.record(at(40), 30);
    for (var second = 41; second <= 110; second++) {
      trace.record(at(second), 30.0 + (second - 40) * 2);
    }

    expect(trace.elapsed(at(110)), const Duration(seconds: 100));
    expect(trace.averageClimbRate(at(110)), closeTo(170 / 100, 1e-8));
    expect(
      trace.averageClimbRate(at(110), window: const Duration(minutes: 1)),
      2,
    );
    final first = trace.points.firstWhere(
      (point) => point.elapsed == const Duration(seconds: 30),
    );
    final afterRest = trace.points.firstWhere(
      (point) => point.elapsed == const Duration(seconds: 31),
    );
    final rolling = trace.points.firstWhere(
      (point) => point.elapsed == const Duration(seconds: 61),
    );
    expect(first.recentClimbRate, 1);
    expect(afterRest.recentClimbRate, closeTo(32 / 31, 1e-8));
    expect(rolling.recentClimbRate, closeTo(91 / 60, 1e-8));
    expect(trace.points.last.recentClimbRate, trace.recentClimbRate(at(110)));
    expect(
      trace.finish(at(112)).last.recentClimbRate,
      trace.recentClimbRate(at(112)),
    );
  });

  test(
    'a loss of coordinates does not restore rest or count a height jump',
    () {
      final trace = SeamTrace(at(0), 10)..record(at(1), 11);
      trace.suspend();
      expect(trace.elapsed(at(7)), const Duration(seconds: 1));
      trace
        ..record(at(15), 90)
        ..record(at(17), 92);

      expect(trace.finish(at(17)).any((point) => point.gap), isTrue);
      expect(trace.averageClimbRate(at(17)), 1);
      expect(trace.points.last.recentClimbRate, 1);
    },
  );

  test('a stream stall does not dilute the average or extend the clock', () {
    // 20 秒爬 2 米 → 停滞 2 秒（高度未变）→ 断流：有效时钟停在最后一次
    // 高度变化（20s）、均速 0.1。挂起不推进有效时间（旧实现推进到 22s，
    // 均速被稀释成 0.0909）。
    final trace = SeamTrace(at(0), 0);
    for (var second = 1; second <= 20; second++) {
      trace.record(at(second), second * 0.1);
    }
    trace.suspend();
    expect(trace.committedElapsed, const Duration(seconds: 20));
    expect(trace.elapsed(at(22)), const Duration(seconds: 20));
    expect(trace.averageClimbRate(at(22)), closeTo(0.1, 1e-9));
    expect(trace.averageClimbRate(at(60)), closeTo(0.1, 1e-9));

    // 重连后同高度：记录断点，时钟仍不前进。
    trace.record(at(30), 2.0);
    expect(trace.points.last.gap, isTrue);
    expect(trace.committedElapsed, const Duration(seconds: 20));
    expect(trace.averageClimbRate(at(30)), closeTo(0.1, 1e-9));

    // 重连后的真实高度变化才推进时钟（恢复采样计 1 秒）。
    trace.record(at(31), 2.1);
    expect(trace.committedElapsed, const Duration(seconds: 21));
    expect(trace.averageClimbRate(at(31)), closeTo(0.1, 1e-9));
  });

  test('average speed is measured against the last height change', () {
    // 20 秒爬 2 米后停顿 3 秒：均速按最后高度变化时间计，停顿不稀释。
    final trace = SeamTrace(at(0), 0);
    for (var second = 1; second <= 20; second++) {
      trace.record(at(second), second * 0.1);
    }
    expect(trace.averageClimbRate(at(23)), closeTo(0.1, 1e-9));
    expect(trace.averageClimbRate(at(60)), closeTo(0.1, 1e-9));
  });

  test('finish ends the curve at the committed clock, not the tail stall', () {
    // 20 秒爬升后停 3 秒手动停止：曲线终点 = 20s（最后高度变化），
    // 不追加暂定期尾点；再导入口径一致。
    final trace = SeamTrace(at(0), 0);
    for (var second = 1; second <= 20; second++) {
      trace.record(at(second), second * 0.1);
    }
    expect(trace.committedElapsed, const Duration(seconds: 20));
    final finished = trace.finish(at(23));
    expect(finished.last.elapsed, const Duration(seconds: 20));
    expect(finished, hasLength(21));
    // 暂停（≥5s）后停止同样按已提交时间收尾。
    expect(trace.finish(at(60)).last.elapsed, const Duration(seconds: 20));
  });

  test(
    'mark lands on the effective time of the press and survives a commit',
    () {
      // 20s 高度变化 → 23s 停滞打点（高度未变）→ 24s 变化：曲线打点在 23s
      // （按下时刻的有效时间，与分段/导出的打点采样同一时刻），停滞段提交
      // 后保持不动。
      final trace = SeamTrace(at(0), 0);
      for (var second = 1; second <= 20; second++) {
        trace.record(at(second), second * 0.1);
      }
      trace.mark(at(23));
      final marked = trace.points.where((point) => point.marked).toList();
      expect(marked, hasLength(1));
      expect(marked.single.elapsed, const Duration(seconds: 23));
      // 打点在曲线上是平坦延伸（高度未变）。
      expect(marked.single.height, closeTo(2.0, 1e-9));

      trace.record(at(24), 2.1);
      expect(
        trace.points.where((point) => point.marked).single.elapsed,
        const Duration(seconds: 23),
      );
      expect(trace.committedElapsed, const Duration(seconds: 24));
      expect(trace.points.last.elapsed, const Duration(seconds: 24));
      // 曲线按时间单调。
      for (var i = 1; i < trace.points.length; i++) {
        expect(
          trace.points[i].elapsed,
          greaterThanOrEqualTo(trace.points[i - 1].elapsed),
        );
      }
      expect(trace.finish(at(30)).last.elapsed, const Duration(seconds: 24));
    },
  );

  test('a finalized pause moves an uncommitted mark to the last commit', () {
    // 20s 变化 → 23s 打点（停滞未提交）→ 25s 变化（暂停达成，间隔 ≥5s）：
    // 打点移回最后已提交点 20s，与采样层迁移同一口径；恢复只计 1 秒。
    final trace = SeamTrace(at(0), 0);
    for (var second = 1; second <= 20; second++) {
      trace.record(at(second), second * 0.1);
    }
    trace.mark(at(23));
    expect(
      trace.points.where((point) => point.marked).single.elapsed,
      const Duration(seconds: 23),
    );
    trace.record(at(25), 2.1);
    expect(trace.committedElapsed, const Duration(seconds: 21));
    expect(
      trace.points.where((point) => point.marked).single.elapsed,
      const Duration(seconds: 20),
    );
    expect(trace.points.last.elapsed, const Duration(seconds: 21));
  });

  test('a stream stall moves an uncommitted mark to the last commit', () {
    final trace = SeamTrace(at(0), 0);
    for (var second = 1; second <= 20; second++) {
      trace.record(at(second), second * 0.1);
    }
    trace.mark(at(23));
    trace.suspend();
    expect(
      trace.points.where((point) => point.marked).single.elapsed,
      const Duration(seconds: 20),
    );
    expect(trace.points.last.elapsed, const Duration(seconds: 20));
    expect(trace.committedElapsed, const Duration(seconds: 20));
    // 重连后曲线不回退：断点在已提交时刻，下次变化只计 1 秒。
    trace.record(at(30), 2.1);
    expect(trace.points.last.elapsed, const Duration(seconds: 20));
    expect(trace.points.last.gap, isTrue);
    trace.record(at(31), 2.2);
    expect(trace.points.last.elapsed, const Duration(seconds: 21));
  });

  test('a manual stop moves an uncommitted mark to the last commit', () {
    // 20s 变化 → 23s 打点 → 立即手动停止：曲线打点与终点都在 20s
    // （与有效时长、导出同一口径）。
    final trace = SeamTrace(at(0), 0);
    for (var second = 1; second <= 20; second++) {
      trace.record(at(second), second * 0.1);
    }
    trace.mark(at(23));
    final finished = trace.finish(at(23));
    expect(
      finished.where((point) => point.marked).single.elapsed,
      const Duration(seconds: 20),
    );
    expect(finished.last.elapsed, const Duration(seconds: 20));
    expect(finished, hasLength(21));
  });

  test('a mark while paused lands on the last committed point', () {
    // 暂停期间（≥5s 无变化）打点：有效时间停在最后高度变化，打点在 20s。
    final trace = SeamTrace(at(0), 0);
    for (var second = 1; second <= 20; second++) {
      trace.record(at(second), second * 0.1);
    }
    expect(trace.isPaused(at(26)), isTrue);
    trace.mark(at(26));
    expect(
      trace.points.where((point) => point.marked).single.elapsed,
      const Duration(seconds: 20),
    );
    expect(trace.points, hasLength(21));
  });

  SeamTrace trajectory({required bool marked}) {
    // 20s/100.00 → 23s 打点（高度未变）→ 24s/100.04 → 逐秒爬到 82s。
    final trace = SeamTrace(at(0), 99.0);
    for (var second = 1; second <= 20; second++) {
      trace.record(at(second), 99 + second * 0.05);
    }
    if (marked) trace.mark(at(23));
    trace.record(at(24), 100.04);
    for (var second = 25; second <= 82; second++) {
      trace.record(at(second), 100.04 + (second - 24) * 0.02);
    }
    return trace;
  }

  test('a mark does not change the recent-minute or overall averages', () {
    // 打点只是曲线/分段注记，不进入速度序列：同一轨迹在 23s 打点前后，
    // 近一分钟均速与全程均速完全一致。旧实现打点进入速度序列，60s 窗口
    // 边界（22s）的插值由 100.02（20s→24s 线性）变成打点的 100.00，
    // 近一分钟均速 0.0163 被抬高到 0.0167。
    final withMark = trajectory(marked: true);
    final withoutMark = trajectory(marked: false);
    expect(
      withMark.recentClimbRate(at(82)),
      withoutMark.recentClimbRate(at(82)),
    );
    expect(withMark.recentClimbRate(at(82)), closeTo(1.18 / 60, 1e-9));
    expect(
      withMark.averageClimbRate(at(82)),
      withoutMark.averageClimbRate(at(82)),
    );
    expect(withMark.averageClimbRate(at(82)), closeTo(2.2 / 82, 1e-9));
    // 曲线上各点的近一分钟均速同样与无打点轨迹一致（按未打点序列对齐；
    // 旧实现 60s 窗口边界插值落到打点上，62s 之后的点逐点偏离）。
    final markedPoints = withMark.points
        .where((point) => !point.marked)
        .toList();
    final plainPoints = withoutMark.points.toList();
    expect(markedPoints, hasLength(plainPoints.length));
    for (var i = 0; i < plainPoints.length; i++) {
      expect(
        markedPoints[i].recentClimbRate,
        plainPoints[i].recentClimbRate,
        reason: 'point $i',
      );
    }
  });

  test('a mark stays on the curve as a flat annotation only', () {
    // 打点仍在曲线上（23s 平坦延伸、高度未变），只是不进入速度序列。
    final trace = trajectory(marked: true);
    final marked = trace.points.where((point) => point.marked).toList();
    expect(marked, hasLength(1));
    expect(marked.single.elapsed, const Duration(seconds: 23));
    expect(marked.single.height, closeTo(100.0, 1e-9));
    // 打点不改变曲线的高度变化序列：除打点外与无打点轨迹逐点一致。
    final withoutMark = trajectory(marked: false).points
        .where((point) => !point.marked)
        .toList();
    final withMark = trace.points.where((point) => !point.marked).toList();
    expect(withMark, hasLength(withoutMark.length));
    for (var i = 0; i < withoutMark.length; i++) {
      expect(withMark[i].elapsed, withoutMark[i].elapsed, reason: 'point $i');
      expect(withMark[i].height, withoutMark[i].height, reason: 'point $i');
    }
  });
}
