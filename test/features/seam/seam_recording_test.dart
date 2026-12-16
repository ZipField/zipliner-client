import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/features/accounts/storage/token_store.dart';
import 'package:zipliner_client/features/position/application/position_monitor.dart';
import 'package:zipliner_client/features/seam/seam_analyzer.dart';
import 'package:zipliner_client/features/seam/seam_recording.dart';
import 'package:zipliner_client/integrations/skland/skland_client.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

import '../../support/fake_adapter.dart';
import '../../support/position_fakes.dart';

/// 连接好的监视器 + 零准备时长的记录器；测试里 push 即产生采样。
class _Harness {
  _Harness() {
    monitor = PositionMonitor(
      client: SklandClient(dio: dio),
      tokens: TokenRepository(MemoryTokenStore(const [token])),
      socketFactory: () => socket,
    );
  }

  final socket = FakeSocket();
  final dio = Dio(
    BaseOptions(responseType: ResponseType.plain, validateStatus: (_) => true),
  )..httpClientAdapter = FakeAdapter(sklandResponder);
  late final PositionMonitor monitor;
  late final SeamRecorder seam = SeamRecorder(
    monitor,
    preparation: Duration.zero,
  );

  Future<void> connect() async {
    final run = monitor.start();
    await pumpUntil(() => monitor.isConnected);
    socket.push(0, 100, 0);
    await pumpUntil(() => monitor.position != null);
    seam.start(null);
    // 第一条推送创建 trace 与首个采样。
    socket.push(0, 100, 0);
    await pumpUntil(() => seam.recording);
    _run = run;
  }

  Future<void>? _run;

  Future<void> dispose() async {
    seam.stop();
    monitor.dispose();
    await _run;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('打点在按下的时刻切分段', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    harness.socket.push(0, 102, 0);
    seam.mark();
    harness.socket.push(0, 103, 0);
    harness.socket.push(0, 104, 0);
    seam.stop();

    final manual = seam.segments
        .where((segment) => segment.reason == SeamSegmentReason.manual)
        .toList();
    expect(manual, hasLength(1));
    // 打点时的高度是 102：分段在打点采样处切开。
    expect(manual.single.endHeight, 102);
    expect(seam.segments.first.endHeight, 102);
    expect(seam.segments.last.startHeight, 102);
    expect(seam.segments.last.endHeight, 104);
    await harness.dispose();
  });

  test('高度未变化时打点同样切分', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    // 尚无任何高度变化，只有起始采样。稍等再打点：打点落在起始采样之后
    // 的有效时间上——与段首同刻按下（零有效时长且零高度变化）会被分段
    // 报告视为空段丢弃（见 seam_analyzer 的空段语义），这里固定测试的
    // 「高度未变化仍切分」意图，不依赖时钟刻度。
    await Future<void>.delayed(const Duration(milliseconds: 50));
    seam.mark();
    harness.socket.push(0, 101, 0);
    harness.socket.push(0, 102, 0);
    seam.stop();

    expect(seam.segments, hasLength(2));
    expect(seam.segments.first.reason, SeamSegmentReason.manual);
    expect(seam.segments.first.endHeight, 100);
    expect(seam.segments.last.startHeight, 100);
    expect(seam.segments.last.endHeight, 102);
    await harness.dispose();
  });

  test('连续打点不产生空段', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    seam.mark();
    seam.mark();
    harness.socket.push(0, 102, 0);
    seam.stop();

    final manual = seam.segments
        .where((segment) => segment.reason == SeamSegmentReason.manual)
        .toList();
    expect(manual, hasLength(1));
    await harness.dispose();
  });

  test('两采样间隔坠落超过 3 米结束记录并标注原因', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 100.1, 0);
    harness.socket.push(0, 100.2, 0);
    // 100.2 → 96.9 相隔一个采样下降 3.3 米。
    harness.socket.push(0, 96.9, 0);

    expect(seam.active, isFalse);
    expect(seam.recording, isFalse);
    expect(seam.chart, isNotNull);
    expect(seam.summary, isNotEmpty);
    expect(seam.segments, isNotEmpty);
    expect(seam.stopReason, SeamStopReason.falling);
    expect(seam.status, const AppStringsZh().seamStoppedFalling);
    expect(
      seam.summary.any((entry) => entry.metric == SeamSummaryMetric.stopReason),
      isTrue,
    );
    await harness.dispose();
  });

  test('先升后降的跳跃结束记录并标注原因', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    for (final height in [100.2, 100.9, 100.3, 99.8]) {
      harness.socket.push(0, height, 0);
    }

    expect(seam.active, isFalse);
    expect(seam.chart, isNotNull);
    expect(seam.segments, isNotEmpty);
    expect(seam.stopReason, SeamStopReason.jumping);
    expect(seam.status, const AppStringsZh().seamStoppedJumping);
    await harness.dispose();
  });

  test('手动停止不带原因', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    seam.stop();

    expect(seam.active, isFalse);
    expect(seam.stopReason, isNull);
    expect(seam.status, const AppStringsZh().seamStatusReady);
    await harness.dispose();
  });

  test('XZ 波动自动切分不与手动打点混用标签', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    // 水平漂移：x 每次加 1.5，累计超过 5 米阈值后触发自动切分。
    for (var i = 1; i <= 6; i++) {
      harness.socket.push(i * 1.5, 100 + i * 0.05, 0);
    }
    seam.stop();

    final auto = seam.segments
        .where((segment) => segment.reason == SeamSegmentReason.horizontalRange)
        .toList();
    expect(auto, isNotEmpty);
    for (final segment in seam.segments) {
      if (segment.reason != null) {
        expect(segment.reason, isNot(SeamSegmentReason.manual));
      }
    }
    await harness.dispose();
  });

  test('带 0.5 米以下抖动的正常蹭缝不结束', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    for (var i = 0; i < 15; i++) {
      harness.socket.push(i * 0.05, 100 + i * 0.05 + (i % 4 - 1.5) * 0.15, 0);
    }

    expect(seam.active, isTrue);
    expect(seam.recording, isTrue);
    await harness.dispose();
  });

  test('沿壁受控下降不结束记录', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    for (var i = 0; i < 15; i++) {
      harness.socket.push(0, 100 - i * 0.4, 0);
    }

    expect(seam.active, isTrue);
    await harness.dispose();
  });

  test('停止后可以重新开始新的记录', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 100.1, 0);
    harness.socket.push(0, 100.2, 0);
    harness.socket.push(0, 96.9, 0);
    expect(seam.active, isFalse);

    harness.socket.push(0, 96.9, 0);
    seam.start(null);
    harness.socket.push(0, 97, 0);
    expect(seam.active, isTrue);
    expect(seam.recording, isTrue);
    expect(seam.stopReason, isNull);
    await harness.dispose();
  });

  test('导出/导入往返：采样、打点、分段、曲线与岩缝属性一致', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    harness.socket.push(0, 102, 0);
    seam.mark();
    harness.socket.push(1, 103, 0);
    harness.socket.push(2, 104, 0);
    seam.stop();

    final snapshot = seam.exportSnapshot();
    expect(snapshot['version'], SeamRecorder.exportVersion);
    final restored = SeamRecorder(harness.monitor, preparation: Duration.zero);
    expect(restored.importSnapshot(snapshot), isTrue);
    expect(restored.active, isFalse);
    expect(restored.stopReason, isNull);

    // 重放曲线是原曲线的前缀（实时停止多一个收尾点）。
    expect(restored.chart!.length, lessThanOrEqualTo(seam.chart!.length));
    for (var i = 0; i < restored.chart!.length; i++) {
      expect(restored.chart![i].elapsed, seam.chart![i].elapsed);
      expect(restored.chart![i].height, seam.chart![i].height);
      expect(
        restored.chart![i].marked,
        seam.chart![i].marked,
        reason:
            'point $i: restored=${restored.chart![i]} live=${seam.chart![i]}',
      );
    }
    // 分段一致。
    expect(restored.segments.length, seam.segments.length);
    for (var i = 0; i < seam.segments.length; i++) {
      expect(restored.segments[i].startHeight, seam.segments[i].startHeight);
      expect(restored.segments[i].endHeight, seam.segments[i].endHeight);
      expect(restored.segments[i].reason, seam.segments[i].reason);
    }
    // 岩缝属性逐点一致（拟合按采样与确定性的种子）。
    expect(restored.geometry.length, seam.geometry.length);
    for (var i = 0; i < seam.geometry.length; i++) {
      expect(
        restored.geometry[i].leftFaceInclinationDeg,
        seam.geometry[i].leftFaceInclinationDeg,
      );
      expect(
        restored.geometry[i].rightFaceInclinationDeg,
        seam.geometry[i].rightFaceInclinationDeg,
      );
      expect(
        restored.geometry[i].seamDihedralAngleDeg,
        seam.geometry[i].seamDihedralAngleDeg,
      );
      expect(
        restored.geometry[i].seamPlanViewAngleDeg,
        seam.geometry[i].seamPlanViewAngleDeg,
      );
      expect(
        restored.geometry[i].seamInclinationDeg,
        seam.geometry[i].seamInclinationDeg,
      );
    }
    // 汇总与结果视图照常。
    expect(restored.summary, isNotEmpty);
    expect(restored.segments, isNotEmpty);
    restored.dispose();
    await harness.dispose();
  });

  test('导入含断流的记录：曲线带断点、分段在断流处切开', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    seam.stop();
    expect(
      seam.importSnapshot({
        'version': 1,
        'samples': [
          {'t': 0, 'x': 0.0, 'y': 100.0, 'z': 0.0},
          {'t': 1000000, 'x': 0.0, 'y': 101.0, 'z': 0.0},
          {'t': 2000000, 'x': 0.0, 'y': 102.0, 'z': 0.0, 'mark': true},
          {'t': 30000000, 'x': 0.0, 'y': 103.0, 'z': 0.0},
          {'t': 31000000, 'x': 0.0, 'y': 104.0, 'z': 0.0},
        ],
        'marks': [2000000],
        'gaps': [3],
      }),
      isTrue,
    );
    expect(seam.chart!.any((point) => point.gap), isTrue);
    expect(seam.segments, hasLength(2));
    expect(seam.segments.first.reason, SeamSegmentReason.manual);
    expect(seam.segments.first.endHeight, 102);
    expect(seam.segments.last.startHeight, 103);
    expect(seam.segments.last.endHeight, 104);
    await harness.dispose();
  });

  test('导入拒绝无效数据并保持原状', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    seam.stop();
    final before = seam.chart;

    expect(seam.importSnapshot({'version': 2}), isFalse);
    expect(seam.importSnapshot({'version': 1}), isFalse);
    expect(
      seam.importSnapshot({
        'version': 1,
        'samples': [
          {'t': 0, 'x': 0.0},
        ],
      }),
      isFalse,
    );
    expect(seam.chart, same(before));
    await harness.dispose();
  });

  test('导入校验：时间戳非负整数不倒退、坐标有限、断流下标合法', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    seam.stop();
    List<Map<String, Object>> rows([
      int t = 0,
      double x = 0.0,
      double y = 100.0,
      double z = 0.0,
    ]) => [
      {'t': t, 'x': x, 'y': y, 'z': z},
      {'t': t + 1000000, 'x': x, 'y': y + 1, 'z': z},
    ];
    bool import(List<Map<String, Object>> samples, [List<Object>? gaps]) =>
        seam.importSnapshot({'version': 1, 'samples': samples, 'gaps': ?gaps});

    // 时间戳为负。
    expect(
      import([
        {'t': -1, 'x': 0.0, 'y': 100.0, 'z': 0.0},
      ]),
      isFalse,
    );
    // 时间戳倒退。
    expect(
      import([
        {'t': 2000000, 'x': 0.0, 'y': 100.0, 'z': 0.0},
        {'t': 1000000, 'x': 0.0, 'y': 101.0, 'z': 0.0},
      ]),
      isFalse,
    );
    // 时间戳非整数。
    expect(
      import([
        {'t': 0.5, 'x': 0.0, 'y': 100.0, 'z': 0.0},
      ]),
      isFalse,
    );
    // 坐标非有限值。
    expect(
      import([
        {'t': 0, 'x': double.nan, 'y': 100.0, 'z': 0.0},
      ]),
      isFalse,
    );
    expect(
      import([
        {'t': 0, 'x': 0.0, 'y': double.infinity, 'z': 0.0},
      ]),
      isFalse,
    );
    // 断流下标越界 / 重复 / 非整数 / 非数字。
    expect(import(rows(), [5]), isFalse);
    expect(import(rows(), [0]), isFalse);
    expect(import(rows(0, 0, 100), [1, 1]), isFalse);
    expect(import(rows(), [1.5]), isFalse);
    expect(import(rows(), ['1']), isFalse);
    // 合法数据仍可导入。
    expect(import(rows(), [1]), isTrue);
    await harness.dispose();
  });

  test('暂存采样：高度在 5 秒内恢复则一并确认并计入有效时间', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    // 高度不变约 2 秒：坐标持续推送，全部暂存。
    for (var i = 1; i <= 8; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      harness.socket.push(i * 0.1, 101, 0);
    }
    harness.socket.push(0, 102, 0);
    seam.stop();
    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    // 暂存采样已确认：高度 101 的采样远不止高度变化那一条。
    expect(samples.where((s) => s['y'] == 101).length, greaterThan(4));
    // 时间戳不回退。
    int tAt(int index) => (samples[index]['t'] as int);
    for (var i = 1; i < samples.length; i++) {
      expect(tAt(i), greaterThanOrEqualTo(tAt(i - 1)));
    }
    // 暂存期计入有效时间：首尾时间差 ≥ 2 秒。
    expect(tAt(samples.length - 1) - tAt(0), greaterThanOrEqualTo(2000000));
    // 曲线/几何/导出同一批有效采样。
    expect(seam.geometry, hasLength(samples.length));
    await harness.dispose();
  });

  test('暂停：达到 5 秒丢弃暂存，期间不记录，恢复只计 1 秒', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    // 高度不变 6 秒：前 5 秒暂存、之后进入暂停；恢复高度时暂存全部丢弃。
    for (var i = 1; i <= 24; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      harness.socket.push(i * 0.05, 101, 0);
    }
    harness.socket.push(0, 102, 0);
    seam.stop();
    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    // 暂存已丢弃：高度 101 只有高度变化那一条（暂停期间无记录）。
    expect(samples.where((s) => s['y'] == 101), hasLength(1));
    // 恢复按既有 1 秒规则：101 → 102 的有效间隔为 1 秒（而非 6 秒）。
    final at101 = samples.firstWhere((s) => s['y'] == 101)['t'] as int;
    final at102 = samples.firstWhere((s) => s['y'] == 102)['t'] as int;
    expect(at102 - at101, 1000000);
    await harness.dispose();
  });

  test('手动停止丢弃最后一次高度变化后的暂存采样', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    harness.socket.push(0.1, 101, 0);
    seam.stop();
    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    expect(samples.where((s) => s['y'] == 101), hasLength(1));
    await harness.dispose();
  });

  test('暂停期间打点落在最后一个有效时间点上', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    for (var i = 1; i <= 24; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      harness.socket.push(i * 0.05, 101, 0);
    }
    seam.mark();
    seam.stop();
    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    final mark = samples.firstWhere((s) => s['mark'] == true);
    // 与暂停前已知的高度变化采样比较（不能用 lastWhere：打点采样本身的
    // 高度也是 101，会自己比自己）。
    final prePause = samples.firstWhere((s) => s['y'] == 101);
    expect(mark['t'], prePause['t']);
    expect(mark['y'], prePause['y']);
    // 打点引用最后一个有效采样的完整 XYZ：暂停期间当前坐标可能已横向
    // 漂移（x = 24×0.05），写进历史会把长距离移动压缩到一个时间戳上。
    expect(mark['x'], prePause['x']);
    expect(mark['z'], prePause['z']);
    // 暂存采样不回写：高度 101 只有暂停前那条 + 打点那条。
    expect(samples.where((s) => s['y'] == 101), hasLength(2));
    // 时间戳不回退（打点早于暂存采样会破坏单调性、导出无法再导入）。
    int tAt(int index) => (samples[index]['t'] as int);
    for (var i = 1; i < samples.length; i++) {
      expect(tAt(i), greaterThanOrEqualTo(tAt(i - 1)));
    }
    // 打点分段照常生效。
    expect(
      seam.segments.where(
        (segment) => segment.reason == SeamSegmentReason.manual,
      ),
      hasLength(1),
    );
    await harness.dispose();
  });

  test('记录开始即暂停：暂停期打点不产生空段，恢复爬升后报告无空手动段', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    // 记录开始后无任何高度变化，直接停滞越过暂停阈值（5 秒）。
    for (var i = 1; i <= 24; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      harness.socket.push(i * 0.05, 100, 0);
    }
    expect(seam.status, const AppStringsZh().seamStatusResting);
    // 暂停期间打点：打点移到最后有效采样（起始采样）的时间与坐标上。
    seam.mark();
    // 恢复爬升后停止。
    harness.socket.push(0, 102, 0);
    seam.stop();

    // 报告没有空段（0 有效时长且 0 高度变化），也没有空手动段——
    // 打点与段首重合时切出的是空段，现语义丢弃且不切分。
    expect(
      seam.segments.where(
        (segment) => segment.reason == SeamSegmentReason.manual,
      ),
      isEmpty,
    );
    for (final segment in seam.segments) {
      expect(
        segment.duration == Duration.zero && segment.absoluteHeightChange == 0,
        isFalse,
        reason: '报告出现空段：$segment',
      );
    }
    expect(seam.segments, hasLength(1));
    expect(seam.segments.single.startHeight, 100);
    expect(seam.segments.single.endHeight, 102);
    expect(seam.segments.single.reason, isNull);
    expect(seam.segments.single.duration, const Duration(seconds: 1));
    // 打点注记保留：导出与曲线都有打点，且落在真实采样（起始采样）上。
    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    expect(samples.where((s) => s['mark'] == true), hasLength(1));
    final mark = samples.firstWhere((s) => s['mark'] == true);
    expect(mark['t'], samples.first['t']);
    expect(mark['y'], 100);
    expect(seam.chart!.where((p) => p.marked), hasLength(1));
    expect(seam.chart!.firstWhere((p) => p.marked).elapsed, Duration.zero);
    // 再导入：重放分段与实时一致（仍无空段）。
    final restored = SeamRecorder(harness.monitor, preparation: Duration.zero);
    expect(restored.importSnapshot(seam.exportSnapshot()), isTrue);
    expect(restored.segments, hasLength(1));
    expect(restored.segments.single.endHeight, 102);
    restored.dispose();
    await harness.dispose();
  });

  test('断流恢复：同高度重连也清除暂停态（可打点、记录横向坐标）', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    final strings = const AppStringsZh();
    harness.socket.push(0, 101, 0);
    // 模拟坐标断流：把最后接收时间拨回 13 秒前，等一个计时器周期进入暂停。
    harness.monitor.positionReceivedAt = DateTime.now().subtract(
      const Duration(seconds: 13),
    );
    await pumpUntil(() => seam.status == strings.seamStatusWaiting);
    expect(seam.canMark, isFalse);
    // 同高度重连：坐标恢复但高度不变。
    harness.socket.push(0.4, 101, 0);
    await pumpUntil(() => seam.canMark);
    // 暂停态已清除；断流点记为新段起点（曲线带断点）。
    expect(seam.status, isNot(strings.seamStatusWaiting));
    expect(seam.heightHistory!.last.gap, isTrue);
    // 横向坐标被记录（同高度重连的采样不丢）。
    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    expect(samples.last['x'], closeTo(0.4, 1e-9));
    // 打点恢复可用。
    seam.mark();
    expect(
      (seam.exportSnapshot()['samples'] as List)
          .cast<Map<dynamic, dynamic>>()
          .where((s) => s['mark'] == true),
      hasLength(1),
    );
    // 首次真实高度变化按正常恢复计：与重连间隔约 1.2 秒计入有效时长。
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    harness.socket.push(0, 102, 0);
    seam.stop();
    final duration =
        seam.summary
                .firstWhere(
                  (entry) =>
                      entry.metric == SeamSummaryMetric.effectiveDuration,
                )
                .value
            as Duration;
    expect(duration.inSeconds, greaterThanOrEqualTo(1));
    await harness.dispose();
  });

  test('手动停止：曲线终点与有效时长按最后高度变化计（尾部停滞不计）', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    // 连续高度变化（约 20 条 × 30ms），随后 3 秒无变化再手动停止。
    for (var i = 1; i <= 20; i++) {
      harness.socket.push(0, 100 + i * 0.1, 0);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    await Future<void>.delayed(const Duration(seconds: 3));
    seam.stop();
    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    final committedUs = (samples.last['t'] as int);
    // 有效时长 = 最后已提交采样的时间（不含停止前的 3 秒停滞）。
    final duration =
        seam.summary
                .firstWhere(
                  (entry) =>
                      entry.metric == SeamSummaryMetric.effectiveDuration,
                )
                .value
            as Duration;
    expect(
      SeamRecorder.formatDuration(duration),
      SeamRecorder.formatDuration(Duration(microseconds: committedUs)),
    );
    // 曲线终点同样按最后高度变化计：最后一点的时间 = 最后已提交采样时间。
    expect(seam.chart!.last.elapsed, Duration(microseconds: committedUs));
    // 再导入后有效时长一致（重放口径相同）。
    final restored = SeamRecorder(harness.monitor, preparation: Duration.zero);
    expect(restored.importSnapshot(seam.exportSnapshot()), isTrue);
    expect(
      restored.summary
              .firstWhere(
                (entry) => entry.metric == SeamSummaryMetric.effectiveDuration,
              )
              .value
          as Duration,
      duration,
    );
    restored.dispose();
    await harness.dispose();
  });

  test('停顿未满 5 秒打点确认暂存；暂停达成后打点移到最后有效时间', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    // 停顿约 2 秒（<5s）：坐标持续推送、暂存；打点确认暂存（此刻未暂停）。
    for (var i = 1; i <= 8; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      harness.socket.push(i * 0.1, 101, 0);
    }
    seam.mark();
    // 停顿继续超过 5 秒后高度变化：暂停达成，停顿期确认的采样整体丢弃。
    for (var i = 9; i <= 21; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      harness.socket.push(i * 0.1, 101, 0);
    }
    harness.socket.push(0, 102, 0);
    seam.stop();
    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    // 导出时间戳单调不回退（旧实现：打点确认的停顿期采样留在导出里，
    // 暂停回退后出现 23s→21s 的倒退，再导入被拒）。
    int tAt(int index) => samples[index]['t'] as int;
    for (var i = 1; i < samples.length; i++) {
      expect(tAt(i), greaterThanOrEqualTo(tAt(i - 1)), reason: '采样 $i 时间戳倒退');
    }
    // 停顿期采样已丢弃：高度 101 只剩暂停前那条 + 移过来的打点。
    final at101 = samples.where((s) => s['y'] == 101).toList();
    expect(at101, hasLength(2));
    // 打点移到最后一个有效时间上，坐标取该采样的完整 XYZ（停顿期坐标
    // 丢弃，不把横向移动压缩到一个时间戳上）。
    final mark = samples.firstWhere((s) => s['mark'] == true);
    expect(mark['t'], at101.first['t']);
    expect(mark['x'], at101.first['x']);
    expect(mark['y'], at101.first['y']);
    expect(mark['z'], at101.first['z']);
    // 曲线打点同样移到最后有效时间（与导出同一时刻，旧实现留在停滞段）。
    final markedPoint = seam.chart!.firstWhere((p) => p.marked);
    expect(markedPoint.elapsed, Duration(microseconds: mark['t'] as int));
    // 暂停恢复只计 1 秒：102 采样在最后有效时间 +1s，无其他停顿期时间戳。
    final at102 = samples.firstWhere((s) => s['y'] == 102);
    expect((at102['t'] as int) - (at101.first['t'] as int), 1000000);
    expect(samples, hasLength(4));
    // 导出可通过自带的时间戳校验、可再导入。
    final restored = SeamRecorder(harness.monitor, preparation: Duration.zero);
    expect(restored.importSnapshot(seam.exportSnapshot()), isTrue);
    expect(
      (restored.exportSnapshot()['samples'] as List)
          .cast<Map<dynamic, dynamic>>()
          .where((s) => s['mark'] == true),
      hasLength(1),
    );
    restored.dispose();
    await harness.dispose();
  });

  test('停滞期打点：曲线/分段/导出同一时刻', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    // 连续高度变化（约 20 条 × 30ms）→ 约 2 秒停滞（高度不变、采样暂存）→
    // 打点（按下时刻的有效时间 = 最后变化 + 停滞）→ 高度恢复变化（停滞段
    // 提交）。曲线打点、打点采样（分段/导出）必须同一时刻——旧实现曲线
    // 打点落在最后高度变化时刻，与分段/导出的按下时刻分裂。
    for (var i = 1; i <= 20; i++) {
      harness.socket.push(0, 100 + i * 0.1, 0);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    for (var i = 1; i <= 8; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      harness.socket.push(i * 0.1, 102.0, 0);
    }
    seam.mark();
    harness.socket.push(0, 103, 0);
    seam.stop();

    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    final markSample = samples.firstWhere((s) => s['mark'] == true);
    final markedPoint = seam.chart!.firstWhere((p) => p.marked);
    // 曲线打点 = 导出打点采样时间。
    expect(markedPoint.elapsed, Duration(microseconds: markSample['t'] as int));
    // 打点落在停滞段（晚于最后高度变化），不是变化时刻。
    final changePoint = seam.chart!.lastWhere(
      (p) => p.height == 102.0 && !p.marked,
    );
    expect(markedPoint.elapsed, greaterThan(changePoint.elapsed));
    // 分段边界与曲线打点同一时刻。
    final manual = seam.segments
        .where((segment) => segment.reason == SeamSegmentReason.manual)
        .toList();
    expect(manual, hasLength(1));
    expect(manual.single.endTime, markedPoint.elapsed);
    expect(seam.segments.last.startTime, markedPoint.elapsed);
    // 时间戳单调（打点不早于暂存采样）。
    int tAt(int index) => samples[index]['t'] as int;
    for (var i = 1; i < samples.length; i++) {
      expect(tAt(i), greaterThanOrEqualTo(tAt(i - 1)));
    }
    // 再导入：重放曲线的打点与实时一致（重放打点取采样有效时间）。
    final restored = SeamRecorder(harness.monitor, preparation: Duration.zero);
    expect(restored.importSnapshot(seam.exportSnapshot()), isTrue);
    final restoredMarked = restored.chart!.firstWhere((p) => p.marked);
    expect(restoredMarked.elapsed, markedPoint.elapsed);
    restored.dispose();
    await harness.dispose();
  });

  test('导入重放阶段失败：报告失败且原记录保持原状', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    harness.socket.push(0, 102, 0);
    seam.stop();
    final exportBefore = seam.exportSnapshot();
    final chartBefore = seam.chart;
    final geometryBefore = seam.geometry;
    final summaryBefore = seam.summary;
    // 时间戳超出 DateTime 范围（> ±8.64e15 μs）：整数/单调校验通过，
    // 重放转换时才抛 RangeError——导入必须整体失败且不动原记录。
    expect(
      seam.importSnapshot({
        'version': 1,
        'samples': [
          {'t': 0, 'x': 0.0, 'y': 100.0, 'z': 0.0},
          {'t': 9000000000000000, 'x': 0.0, 'y': 101.0, 'z': 0.0},
        ],
      }),
      isFalse,
    );
    // 原记录完整：导出采样、曲线、几何与汇总均未被部分覆盖。
    expect(seam.exportSnapshot()['samples'], exportBefore['samples']);
    expect(seam.chart, same(chartBefore));
    expect(seam.geometry, same(geometryBefore));
    expect(seam.summary, same(summaryBefore));
    // 失败后仍可正常导入合法数据。
    expect(seam.importSnapshot(exportBefore), isTrue);
    await harness.dispose();
  });

  test('短停顿打点后立即停止：曲线/汇总/导出/拟合按同一口径裁剪', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    // 连续高度变化（约 20 条 × 30ms）→ <5s 停顿（坐标持续推送、高度不变、
    // 采样暂存）→ 打点（确认暂存采样）→ 再停顿后立即手动停止（未达暂停
    // 阈值）。停止须把停顿期确认的采样裁剪到最后有效高度变化时间——否则
    // 曲线/汇总按 20s 口径而导出/拟合带停顿期采样，口径分裂。
    for (var i = 1; i <= 20; i++) {
      harness.socket.push(0, 100 + i * 0.1, 0);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    for (var i = 1; i <= 4; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      harness.socket.push(i * 0.1, 102.0, 0);
    }
    seam.mark();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    seam.stop();
    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    // 停顿期确认的采样已裁剪：高度 102 只有最后变化那条 + 移过来的打点。
    final at102 = samples.where((s) => s['y'] == 102.0).toList();
    expect(at102, hasLength(2));
    // 打点落在最后一个有效采样上（时间与完整 XYZ 一致）。
    final mark = samples.firstWhere((s) => s['mark'] == true);
    expect(mark['t'], at102.first['t']);
    expect(mark['x'], at102.first['x']);
    expect(mark['y'], at102.first['y']);
    expect(mark['z'], at102.first['z']);
    // 导出时间戳单调不回退。
    int tAt(int index) => samples[index]['t'] as int;
    for (var i = 1; i < samples.length; i++) {
      expect(tAt(i), greaterThanOrEqualTo(tAt(i - 1)), reason: '采样 $i 时间戳倒退');
    }
    // 汇总有效时长与曲线终点 = 最后有效采样时间（停顿期不计）。
    final duration =
        seam.summary
                .firstWhere(
                  (entry) =>
                      entry.metric == SeamSummaryMetric.effectiveDuration,
                )
                .value
            as Duration;
    expect(
      SeamRecorder.formatDuration(duration),
      SeamRecorder.formatDuration(
        Duration(microseconds: tAt(samples.length - 1)),
      ),
    );
    expect(
      seam.chart!.last.elapsed,
      Duration(microseconds: tAt(samples.length - 1)),
    );
    // 拟合用同一批有效采样。
    expect(seam.geometry, hasLength(samples.length));
    // 再导入后有效时长一致（重放口径相同）。
    final restored = SeamRecorder(harness.monitor, preparation: Duration.zero);
    expect(restored.importSnapshot(seam.exportSnapshot()), isTrue);
    expect(
      restored.summary
              .firstWhere(
                (entry) => entry.metric == SeamSummaryMetric.effectiveDuration,
              )
              .value
          as Duration,
      duration,
    );
    restored.dispose();
    await harness.dispose();
  });

  test('语言切换后汇总与分段原因按新语言渲染', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    harness.socket.push(0, 102, 0);
    seam.mark();
    harness.socket.push(0, 103, 0);
    seam.stop();
    // 记录只存业务枚举与数据：按任意语言渲染都成立（旧实现存翻译文案，
    // 语言切换后旧记录仍显示录制时的语言）。
    expect(
      seam.summary.first.metric.label(const AppStringsEn()),
      const AppStringsEn().metricStartHeight,
    );
    expect(
      seam.summary.first.metric.label(const AppStringsZh()),
      const AppStringsZh().metricStartHeight,
    );
    final manual = seam.segments
        .where((segment) => segment.reason == SeamSegmentReason.manual)
        .toList();
    expect(manual, hasLength(1));
    expect(
      manual.single.reason!.label(const AppStringsEn()),
      const AppStringsEn().seamMarkManual,
    );
    expect(
      manual.single.reason!.label(const AppStringsZh()),
      const AppStringsZh().seamMarkManual,
    );
    // 语言切换流程（更新 strings + 通知）后，枚举不变、可按新语言渲染。
    seam.strings = const AppStringsEn();
    seam.notifyStringsChanged();
    expect(
      seam.summary.first.metric.label(seam.strings),
      const AppStringsEn().metricStartHeight,
    );
    await harness.dispose();
  });

  test('断流重连重建坠落基线：跨断口的高度差不结束记录', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    final strings = const AppStringsZh();
    harness.socket.push(0, 100.1, 0);
    harness.socket.push(0, 100.2, 0);
    harness.socket.push(0, 103.0, 0);
    // 模拟坐标断流。
    harness.monitor.positionReceivedAt = DateTime.now().subtract(
      const Duration(seconds: 13),
    );
    await pumpUntil(() => seam.status == strings.seamStatusWaiting);
    // 重连时高度比断流前低 3.5 米（断流期间掉出缝/换缝）：基线已重建，
    // 跨断口的高度差不判定坠落，记录继续。
    harness.socket.push(0.4, 99.5, 0);
    await pumpUntil(() => seam.canMark);
    expect(seam.active, isTrue);
    expect(seam.recording, isTrue);
    expect(seam.stopReason, isNull);
    // 重连之后的真实坠落仍会被判定。
    harness.socket.push(0, 99.6, 0);
    harness.socket.push(0, 99.7, 0);
    harness.socket.push(0, 96.0, 0);
    expect(seam.active, isFalse);
    expect(seam.stopReason, SeamStopReason.falling);
    await harness.dispose();
  });

  test('断流前短暂停顿：实时与再导入的有效时长/均速一致', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    final strings = const AppStringsZh();
    // 连续高度变化（约 10 条 × 30ms）。
    for (var i = 1; i <= 10; i++) {
      harness.socket.push(0, 100 + i * 0.1, 0);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    // 停顿约 2 秒（<5 秒）：坐标持续推送、高度不变、采样暂存。
    for (var i = 1; i <= 8; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      harness.socket.push(i * 0.1, 101.0, 0);
    }
    // 停顿未达暂停阈值时断流：挂起把有效时钟停在最后高度变化时刻，
    // 停滞时间（未经高度变化确认）不计入有效时长。
    harness.monitor.positionReceivedAt = DateTime.now().subtract(
      const Duration(seconds: 13),
    );
    await pumpUntil(() => seam.status == strings.seamStatusWaiting);
    // 同高度重连后手动停止。
    harness.socket.push(0.4, 101.0, 0);
    await pumpUntil(() => seam.canMark);
    seam.stop();

    Duration liveDuration() =>
        seam.summary
                .firstWhere(
                  (entry) =>
                      entry.metric == SeamSummaryMetric.effectiveDuration,
                )
                .value
            as Duration;
    double liveAverage() =>
        seam.summary
                .firstWhere(
                  (entry) => entry.metric == SeamSummaryMetric.averageSpeed,
                )
                .value
            as double;
    final duration = liveDuration();
    final average = liveAverage();

    // 再导入：挂起按重连采样的时间重建，有效时长与均速和实时一致。
    final restored = SeamRecorder(harness.monitor, preparation: Duration.zero);
    expect(restored.importSnapshot(seam.exportSnapshot()), isTrue);
    expect(
      restored.summary
              .firstWhere(
                (entry) => entry.metric == SeamSummaryMetric.effectiveDuration,
              )
              .value
          as Duration,
      duration,
    );
    expect(
      restored.summary
              .firstWhere(
                (entry) => entry.metric == SeamSummaryMetric.averageSpeed,
              )
              .value
          as double,
      closeTo(average, 1e-12),
    );
    restored.dispose();
    await harness.dispose();
  });

  test('断流停滞不稀释均速：重连与直接停止都按最后高度变化计', () async {
    // 连续高度变化 → <5 秒停滞（高度不变、坐标持续推送、采样暂存）→
    // 断流：(a) 重连后停止、(b) 直接停止。两条路径的有效时长与均速都
    // 按最后高度变化时间计（停滞未经高度变化确认，不计入），实时与
    // 再导入一致（旧实现把挂起推进到最后观测时刻，均速被稀释）。
    Future<(_Harness, Duration)> record({required bool reconnect}) async {
      final harness = _Harness();
      await harness.connect();
      final seam = harness.seam;
      for (var i = 1; i <= 10; i++) {
        harness.socket.push(0, 100 + i * 0.1, 0);
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      // 爬升结束时的有效时钟（最后高度变化时刻）。
      final climbClock = seam.heightHistory!.last.elapsed;
      // 停滞约 2 秒：坐标持续推送、高度不变、采样暂存。
      for (var i = 1; i <= 8; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        harness.socket.push(i * 0.1, 101.0, 0);
      }
      // 断流：拨回最后接收时间，等一个计时器周期挂起。
      harness.monitor.positionReceivedAt = DateTime.now().subtract(
        const Duration(seconds: 13),
      );
      await pumpUntil(
        () => seam.status == const AppStringsZh().seamStatusWaiting,
      );
      if (reconnect) {
        harness.socket.push(0.4, 101.0, 0);
        await pumpUntil(() => seam.canMark);
      }
      seam.stop();
      return (harness, climbClock);
    }

    for (final reconnect in const [true, false]) {
      final (harness, climbClock) = await record(reconnect: reconnect);
      final seam = harness.seam;
      final duration =
          seam.summary
                  .firstWhere(
                    (entry) =>
                        entry.metric == SeamSummaryMetric.effectiveDuration,
                  )
                  .value
              as Duration;
      final average =
          seam.summary
                  .firstWhere(
                    (entry) => entry.metric == SeamSummaryMetric.averageSpeed,
                  )
                  .value
              as double;

      // 断流停滞不计入有效时长：与爬升结束时（最后高度变化）同一时钟。
      expect(duration, climbClock, reason: 'reconnect=$reconnect');
      // 均速 = 爬升高度 / 有效时长，不被停滞稀释。
      expect(
        average,
        closeTo(1.0e6 / climbClock.inMicroseconds, 1e-9),
        reason: 'reconnect=$reconnect',
      );
      // 曲线终点同一口径。
      expect(
        seam.chart!.last.elapsed,
        climbClock,
        reason: 'reconnect=$reconnect',
      );

      // 实时 = 再导入：重放挂起按同一口径重建。
      final restored = SeamRecorder(
        harness.monitor,
        preparation: Duration.zero,
      );
      expect(restored.importSnapshot(seam.exportSnapshot()), isTrue);
      expect(
        restored.summary
                .firstWhere(
                  (entry) =>
                      entry.metric == SeamSummaryMetric.effectiveDuration,
                )
                .value
            as Duration,
        duration,
      );
      expect(
        restored.summary
                .firstWhere(
                  (entry) => entry.metric == SeamSummaryMetric.averageSpeed,
                )
                .value
            as double,
        closeTo(average, 1e-12),
      );
      restored.dispose();
      await harness.dispose();
    }
  });

  test('连续打点去重：曲线/分段/导出/再导入都只有一个打点', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    harness.socket.push(0, 101, 0);
    seam.mark();
    // 双击（期间无坐标更新）：两次按下只产生一个打点——曲线、分段、导出
    // 同一条件去重。旧实现曲线先记、采样后判重，双击在曲线上出现两个
    // 打点而导出只有一个，再导入即丢失一个。
    await Future<void>.delayed(const Duration(milliseconds: 30));
    seam.mark();
    harness.socket.push(0, 102, 0);
    seam.stop();

    expect(seam.chart!.where((p) => p.marked), hasLength(1));
    expect(
      seam.segments.where(
        (segment) => segment.reason == SeamSegmentReason.manual,
      ),
      hasLength(1),
    );
    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    expect(samples.where((s) => s['mark'] == true), hasLength(1));
    // 曲线打点与导出打点采样同一时刻。
    expect(
      seam.chart!.firstWhere((p) => p.marked).elapsed,
      Duration(
        microseconds: samples.firstWhere((s) => s['mark'] == true)['t'] as int,
      ),
    );
    // 再导入复现同一个打点（曲线与实时一致）。
    final restored = SeamRecorder(harness.monitor, preparation: Duration.zero);
    expect(restored.importSnapshot(seam.exportSnapshot()), isTrue);
    expect(restored.chart!.where((p) => p.marked), hasLength(1));
    expect(
      restored.chart!.firstWhere((p) => p.marked).elapsed,
      seam.chart!.firstWhere((p) => p.marked).elapsed,
    );
    restored.dispose();
    await harness.dispose();
  });

  test('暂停阈值达成：曲线立即裁剪到有效时间，打点在最后有效时间', () async {
    final harness = _Harness();
    await harness.connect();
    final seam = harness.seam;
    final strings = const AppStringsZh();
    harness.socket.push(0, 101, 0);
    // 停顿约 2 秒（<5s）：采样暂存；打点确认暂存，曲线暂定打点落在停滞段。
    for (var i = 1; i <= 8; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      harness.socket.push(i * 0.1, 101, 0);
    }
    seam.mark();
    expect(seam.heightHistory!.last.marked, isTrue);
    expect(
      seam.heightHistory!.last.elapsed,
      greaterThan(seam.heightHistory!.lastWhere((p) => !p.marked).elapsed),
    );
    // 停顿越过 5 秒阈值（状态进入休息中）：曲线立即裁剪到最后有效时间，
    // 不等恢复/断流/停止——旧实现曲线在暂停期间仍延伸到 23s 打点上。
    for (var i = 9; i <= 30; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      harness.socket.push(i * 0.1, 101, 0);
      if (seam.status == strings.seamStatusResting) break;
    }
    expect(seam.status, strings.seamStatusResting);

    final samples = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    // 停顿期采样已实时丢弃：只剩起始、101 变化与移到有效时间的打点。
    expect(samples, hasLength(3));
    final at101 = samples.firstWhere((s) => s['y'] == 101);
    final mark = samples.firstWhere((s) => s['mark'] == true);
    expect(mark['t'], at101['t']);
    expect(mark['x'], at101['x']);
    expect(mark['z'], at101['z']);
    // 曲线终点 = 最后有效时间（无停滞段延伸），打点在同一时刻。
    expect(
      seam.heightHistory!.last.elapsed,
      Duration(microseconds: at101['t'] as int),
    );
    expect(seam.heightHistory!.last.marked, isTrue);
    expect(seam.heightHistory!.where((p) => p.marked), hasLength(1));
    // 有效时长实时与曲线终点同口径。
    final duration =
        seam.liveMetrics
                .firstWhere(
                  (e) => e.metric == SeamSummaryMetric.effectiveDuration,
                )
                .value
            as Duration;
    expect(duration, Duration(microseconds: at101['t'] as int));

    // 恢复高度变化：暂停达成路径，恢复只计 1 秒，打点保留在最后有效时间。
    harness.socket.push(0, 102, 0);
    seam.stop();
    final after = (seam.exportSnapshot()['samples'] as List)
        .cast<Map<dynamic, dynamic>>();
    expect(after, hasLength(4));
    final at102 = after.firstWhere((s) => s['y'] == 102);
    expect((at102['t'] as int) - (at101['t'] as int), 1000000);
    final restored = SeamRecorder(harness.monitor, preparation: Duration.zero);
    expect(restored.importSnapshot(seam.exportSnapshot()), isTrue);
    expect(
      restored.chart!.firstWhere((p) => p.marked).elapsed,
      seam.chart!.firstWhere((p) => p.marked).elapsed,
    );
    restored.dispose();
    await harness.dispose();
  });
}
