import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/features/seam/seam_analyzer.dart';

SeamPositionSample sample(int seconds, double height) =>
    SeamPositionSample(Duration(seconds: seconds), 0, height, 0);

/// 打点采样：暂停期打点被移到最后有效采样上——与段首同时间、同高度。
SeamPositionSample marked(int seconds, double height) => SeamPositionSample(
  Duration(seconds: seconds),
  0,
  height,
  0,
  manualSegmentBoundary: true,
);

void main() {
  test('只按朝目标方向的净进度估算，到达时允许跨过目标', () {
    final ascent = SeamMotionAnalyzer.analyze(
      [sample(0, 100), sample(5, 101)],
      102,
      1,
    );
    final retreat = SeamMotionAnalyzer.analyze(
      [sample(0, 101), sample(5, 100)],
      102,
      1,
    );
    expect(ascent.remainingTime, const Duration(seconds: 5));
    expect(retreat.remainingTime, isNull);
    expect(SeamMotionAnalyzer.reached(102.1, 102, 1), isTrue);
    expect(SeamMotionAnalyzer.reached(99.9, 100, -1), isTrue);
  });

  test('断流后的新坐标不把离线这段位移算进实时估算', () {
    final estimate = SeamMotionAnalyzer.analyze(
      [sample(0, 100), sample(20, 110)],
      115,
      1,
    );
    expect(estimate.remainingTime, isNull);
    expect(estimate.remainingHeight, 5);
  });

  test('估算窗口不跨断流：断流前后的高度差与断流耗时都不进入估算', () {
    final estimate = SeamMotionAnalyzer.analyze(
      [
        sample(0, 100),
        sample(1, 101),
        // 断流后首个采样（下标 2）：断流期间已换缝，高度跳到 110。
        sample(2, 110),
        sample(3, 111),
        sample(4, 112),
      ],
      115,
      1,
      discontinuityIndices: [2],
    );
    // 窗口只取断流后的采样：有效时间 2 秒爬 2 米 → 剩余 3 米 = 3 秒。
    expect(estimate.climbRate, closeTo(1.0, 1e-9));
    expect(estimate.remainingTime, const Duration(seconds: 3));
  });

  group('SeamStopDetector', () {
    test('两采样间隔下降超过 3 米判定为坠落', () {
      expect(
        SeamStopDetector.stopReason([
          sample(0, 100),
          sample(1, 100.1),
          sample(2, 100.2),
          sample(3, 96.9),
        ]),
        SeamStopReason.falling,
      );
      // 恰好 3 米不属于“超过”。
      expect(
        SeamStopDetector.stopReason([
          sample(0, 100),
          sample(1, 100.1),
          sample(2, 97.0),
        ]),
        isNull,
      );
    });

    test('窗口内先升后降各超过 0.5 米判定为跳跃', () {
      expect(
        SeamStopDetector.stopReason([
          sample(0, 100),
          sample(1, 100.2),
          sample(2, 100.9),
          sample(3, 100.3),
          sample(4, 99.8),
        ]),
        SeamStopReason.jumping,
      );
    });

    test('先降后升不是跳跃', () {
      expect(
        SeamStopDetector.stopReason([
          sample(0, 100),
          sample(1, 99.8),
          sample(2, 99.1),
          sample(3, 99.7),
          sample(4, 100.4),
        ]),
        isNull,
      );
    });

    test('0.5 米以内的抖动与正常蹭缝不触发', () {
      final jittered = <SeamPositionSample>[
        for (var i = 0; i < 12; i++)
          sample(i, 100 + i * 0.05 + (i % 4 - 1.5) * 0.15),
      ];
      expect(SeamStopDetector.stopReason(jittered), isNull);
    });

    test('沿壁受控下降不是坠落也不是跳跃', () {
      final descent = <SeamPositionSample>[
        for (var i = 0; i < 10; i++) sample(i, 100 - i * 0.4),
      ];
      expect(SeamStopDetector.stopReason(descent), isNull);
    });

    test('只检查最近 5 个采样', () {
      expect(
        SeamStopDetector.stopReason([
          sample(0, 100),
          sample(1, 100.2),
          sample(2, 100.9),
          sample(3, 100.3),
          sample(4, 99.8),
          sample(5, 100.0),
          sample(6, 100.1),
          sample(7, 100.0),
        ]),
        isNull,
      );
    });

    test('采样不足 3 条时不判定', () {
      expect(
        SeamStopDetector.stopReason([sample(0, 100), sample(1, 90)]),
        isNull,
      );
    });
  });

  group('分段报告', () {
    test('记录开始即暂停：暂停期打点不产生空手动段', () {
      // 记录开始（无高度变化）→ 暂停 → 打点（移到最后有效采样上）→ 恢复
      // 爬升：打点采样与段首同时间同高度，分段若只看采样下标会切出
      // 0 秒 0 米的空手动段。现语义：空手动段从报告丢弃，打点不切分
      // （并入后续段）；打点注记保留在曲线的真实采样上。
      final report = SeamMotionAnalyzer.buildReport([
        sample(0, 100),
        marked(0, 100),
        sample(1, 102),
      ]);
      expect(report, isNotNull);
      expect(report!.segments, hasLength(1));
      expect(report.segments.single.reason, isNull);
      expect(report.segments.single.startHeight, 100);
      expect(report.segments.single.endHeight, 102);
      expect(report.segments.single.startTime, Duration.zero);
      expect(report.segments.single.endTime, const Duration(seconds: 1));
    });

    test('打点后立即停止且无任何移动：报告不含空段', () {
      // 空段过滤对收尾段同样生效：整段记录没有有效时长与高度变化时
      // 报告没有段（打点注记仍在曲线上）。
      final report = SeamMotionAnalyzer.buildReport([
        sample(0, 100),
        marked(0, 100),
      ]);
      expect(report, isNotNull);
      expect(report!.segments, isEmpty);
    });

    test('打点有真实跨度时照常切分', () {
      // 打点落在最后有效采样上但段首更早（爬升过）：手动段有有效时长
      // 与高度变化，照常切分——空段过滤不吞掉真实打点分段。
      final report = SeamMotionAnalyzer.buildReport([
        sample(0, 100),
        sample(1, 101),
        marked(1, 101),
        sample(2, 102),
      ]);
      final manual = report!.segments
          .where((segment) => segment.reason == SeamSegmentReason.manual)
          .toList();
      expect(manual, hasLength(1));
      expect(manual.single.endHeight, 101);
      expect(report.segments.last.startHeight, 101);
      expect(report.segments.last.endHeight, 102);
    });

    test('零时长但高度变化的手动段保留（空段需同时缺时长与高度变化）', () {
      // 同刻打点且高度跳变（如导入数据）：段非空，照常保留与切分。
      final report = SeamMotionAnalyzer.buildReport([
        sample(0, 100),
        marked(0, 103),
        sample(1, 104),
      ]);
      final manual = report!.segments
          .where((segment) => segment.reason == SeamSegmentReason.manual)
          .toList();
      expect(manual, hasLength(1));
      expect(manual.single.absoluteHeightChange, 3);
      expect(report.segments.last.startHeight, 103);
      expect(report.segments.last.endHeight, 104);
    });
  });
}
