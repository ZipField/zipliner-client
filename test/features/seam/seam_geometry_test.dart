import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/features/seam/seam_analyzer.dart';
import 'package:zipliner_client/features/seam/seam_geometry.dart';
import 'package:zipliner_client/features/seam/seam_geometry_candidates.dart';
import 'package:zipliner_client/features/seam/seam_geometry_segmentation.dart';
import 'package:zipliner_client/features/seam/seam_geometry_types.dart'
    show SeamSegmentProbe;
import 'package:zipliner_client/features/seam/seam_session.dart';

final origin = DateTime.utc(2026);

List<double> _normalize(List<double> v) {
  final length = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
  return [v[0] / length, v[1] / length, v[2] / length];
}

List<double> _cross(List<double> a, List<double> b) => [
  a[1] * b[2] - a[2] * b[1],
  a[2] * b[0] - a[0] * b[2],
  a[0] * b[1] - a[1] * b[0],
];

/// 向 [out] 追加一段直缝攀爬采样：两面沿 [seam]，面 1 含方向 [faceA]，面 2
/// 的方向是 [faceA] 绕缝线旋转 [openingAngleRad]，采样交替贴两面
/// （[singleFace] 时只贴面 1），碰撞半径 [radius]，每 [spacingMs] 一条，
/// 沿缝爬升 [climb]/采样，面上横向摆动 [wiggle]。[markAt] 为段内第几条打点；
/// [excursionAt]/[excursionCount] 模拟短暂落到别处再回来。
void _appendClimb(
  List<SeamPositionSample> out, {
  required List<double> seam,
  required List<double> faceA,
  required double openingAngleRad,
  required int count,
  int startMs = 0,
  int spacingMs = 1000,
  double climb = 0.1,
  double wiggle = 0.15,
  double radius = 0.3,
  double traverse = 0,
  double traverseRate = 0,
  int markAt = -1,
  bool singleFace = false,
  int excursionAt = -1,
  int excursionCount = 0,
  double excursionOffset = 1.0,
}) {
  final s = _normalize(seam);
  final a = _normalize(faceA);
  final n1 = _normalize(_cross(s, a));
  final b = [
    a[0] * math.cos(openingAngleRad) + n1[0] * math.sin(openingAngleRad),
    a[1] * math.cos(openingAngleRad) + n1[1] * math.sin(openingAngleRad),
    a[2] * math.cos(openingAngleRad) + n1[2] * math.sin(openingAngleRad),
  ];
  final n2 = _normalize(_cross(b, s));
  for (var i = 0; i < count; i++) {
    final global = out.length;
    final t = global * climb;
    final even = global.isEven;
    // 玩家沿面位置：距顶点 traverse（两面向外），叠加横向摆动与横向匀速
    // 移动（traverseRate：模拟浅缝横向找缝）。
    final w = traverse + traverseRate * i + wiggle * math.sin(global * 0.9);
    final faceDir = singleFace ? a : (even ? a : b);
    final normal = singleFace ? n1 : (even ? n1 : n2);
    var x = t * s[0] + w * faceDir[0] + radius * normal[0];
    var y = t * s[1] + w * faceDir[1] + radius * normal[1];
    var z = t * s[2] + w * faceDir[2] + radius * normal[2];
    final inExcursion =
        excursionAt >= 0 &&
        i >= excursionAt &&
        i < excursionAt + excursionCount;
    if (inExcursion) {
      x += excursionOffset;
      z += excursionOffset * 0.5;
    }
    out.add(
      SeamPositionSample(
        Duration(milliseconds: startMs + spacingMs * i),
        x,
        y,
        z,
        manualSegmentBoundary: i == markAt,
      ),
    );
  }
}

/// 贴死缝：角色楔在缝底，坐标沿缝线成一条线，截面内几乎不动。
void _appendDeadTight(
  List<SeamPositionSample> out, {
  required int count,
  int startMs = 0,
  int spacingMs = 1000,
  double climb = 0.1,
}) {
  for (var i = 0; i < count; i++) {
    final global = out.length;
    out.add(
      SeamPositionSample(
        Duration(milliseconds: startMs + spacingMs * i),
        0.01 * math.sin(global * 1.7),
        global * climb,
        0.01 * math.cos(global * 1.3),
      ),
    );
  }
}

double _slopeOf(List<double> normal) =>
    math.acos(normal[1].abs().clamp(0.0, 1.0)) * 180 / math.pi;

/// 浅缝（开口 120°）采样：前 [climbCount] 条沿缝爬升，横向沿缓弧形移动
/// （周期远长于方向滞后窗口）——两面各自的点因此在面上二维展开、岩壁
/// 模型可辨，而横移对「滞后窗口位移」与「段内累计位移」同向，方向启发
/// 式不误判爬升段。其后 [wobbleCount] 条停爬、每条沿面再横移 0.3 m：
/// 垂距≈0 的正常横向找缝（点始终贴合两面岩壁、复核可回纳），但位移方
/// 向偏离累计方向，被方向启发式误判为方向嫌疑。
List<SeamPositionSample> _shallowSeamWithLateralWobble({
  int climbCount = 14,
  int wobbleCount = 4,
  int spacingMs = 4000,
}) {
  final seam = _normalize([0, 1, 0]);
  final faceA = _normalize([1, 0, 0]);
  final n1 = _normalize(_cross(seam, faceA));
  const phi = 120 * math.pi / 180;
  final faceB = [
    faceA[0] * math.cos(phi) + n1[0] * math.sin(phi),
    faceA[1] * math.cos(phi) + n1[1] * math.sin(phi),
    faceA[2] * math.cos(phi) + n1[2] * math.sin(phi),
  ];
  final n2 = _normalize(_cross(faceB, seam));
  final samples = <SeamPositionSample>[];
  var climb = 0.0;
  for (var i = 0; i < climbCount + wobbleCount; i++) {
    if (i < climbCount) {
      climb += 0.15;
    }
    final lateral = i < climbCount ? 0.0 : 0.3 * (i - climbCount + 1);
    final w = 0.4 * math.sin(0.15 * i) + lateral;
    final faceDir = i.isEven ? faceA : faceB;
    final normal = i.isEven ? n1 : n2;
    samples.add(
      SeamPositionSample(
        Duration(milliseconds: spacingMs * i),
        climb * seam[0] + w * faceDir[0] + 0.3 * normal[0],
        climb * seam[1] + w * faceDir[1] + 0.3 * normal[1],
        climb * seam[2] + w * faceDir[2] + 0.3 * normal[2],
      ),
    );
  }
  return samples;
}

/// 从第 [start] 条起追加 [count] 条持续向外漂移的采样（逐条远离岩壁
/// 1.5 m、不回返）：方向启发式逐条判为方向偏离剔除，且垂距远超复核
/// 阈值（0.5 m）、复核不可回纳——真正的采样不足场景。
void _appendDriftAway(
  List<SeamPositionSample> out, {
  required int start,
  required int count,
  int spacingMs = 4000,
  double climb = 0.8,
}) {
  for (var i = start; i < start + count; i++) {
    final drift = 1.5 * (i - start + 1);
    out.add(
      SeamPositionSample(
        Duration(milliseconds: spacingMs * i),
        drift,
        climb * i,
        0.5 * drift,
      ),
    );
  }
}

/// 两面坡度与左右指派无关地校验。
void _expectFaceSlopes(
  SeamGeometryPoint point,
  double first,
  double second, {
  double tolerance = 0.5,
}) {
  final slopes = {
    point.leftFaceInclinationDeg!,
    point.rightFaceInclinationDeg!,
  };
  expect(slopes, contains(closeTo(first, tolerance)));
  expect(slopes, contains(closeTo(second, tolerance)));
}

/// 整条记录五条线全程恒定（同一条缝的几何属性不应跳变）。
void _expectConstant(List<SeamGeometryPoint> geometry) {
  final first = geometry.first;
  for (final point in geometry) {
    expect(
      point.leftFaceInclinationDeg,
      first.leftFaceInclinationDeg == null
          ? isNull
          : closeTo(first.leftFaceInclinationDeg!, 0.01),
    );
    expect(
      point.rightFaceInclinationDeg,
      first.rightFaceInclinationDeg == null
          ? isNull
          : closeTo(first.rightFaceInclinationDeg!, 0.01),
    );
    expect(
      point.seamDihedralAngleDeg,
      first.seamDihedralAngleDeg == null
          ? isNull
          : closeTo(first.seamDihedralAngleDeg!, 0.01),
    );
    expect(
      point.seamPlanViewAngleDeg,
      first.seamPlanViewAngleDeg == null
          ? isNull
          : closeTo(first.seamPlanViewAngleDeg!, 0.01),
    );
    expect(
      point.seamInclinationDeg,
      first.seamInclinationDeg == null
          ? isNull
          : closeTo(first.seamInclinationDeg!, 0.01),
    );
  }
}

void main() {
  test('普通缝（摆动贴两面）：岩缝夹角=180°−开口角，四线恒定', () {
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 40,
      spacingMs: 400,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    expect(geometry, hasLength(samples.length));
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    _expectFaceSlopes(middle, 90, 90);
    // 岩缝夹角 = 垂直于轴线截面的开口角：90° 缝显示 90°。
    expect(middle.seamDihedralAngleDeg!, closeTo(90, 1.5));
    expect(middle.seamInclinationDeg!, closeTo(90, 1.5));
  });

  test('倾斜 V 形：开口角、两面坡度与缝线坡度恢复，全程恒定', () {
    final seam = _normalize([0.2, 1, 0.3]);
    final faceA = _normalize(_cross(seam, [1, 0, 0]));
    const openingAngleRad = 70 * math.pi / 180;
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: seam,
      faceA: faceA,
      openingAngleRad: openingAngleRad,
      count: 40,
      spacingMs: 400,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];

    // 期望值由已知法向量直接算出。
    final n1 = _normalize(_cross(seam, faceA));
    final b = [
      faceA[0] * math.cos(openingAngleRad) + n1[0] * math.sin(openingAngleRad),
      faceA[1] * math.cos(openingAngleRad) + n1[1] * math.sin(openingAngleRad),
      faceA[2] * math.cos(openingAngleRad) + n1[2] * math.sin(openingAngleRad),
    ];
    final n2 = _normalize(_cross(b, seam));
    _expectFaceSlopes(middle, _slopeOf(n1), _slopeOf(n2));
    // 岩缝夹角 = 180° − 截面开口角：开口 70° 显示 110°。
    expect(middle.seamDihedralAngleDeg!, closeTo(110, 1.5));
    final expectedInclination =
        math.atan2(seam[1], math.sqrt(seam[0] * seam[0] + seam[2] * seam[2])) *
        180 /
        math.pi;
    expect(middle.seamInclinationDeg!, closeTo(expectedInclination, 0.5));
  });

  test('浅缝（开口 120°、横向摆动大）：仍出双面四线', () {
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 120 * math.pi / 180,
      count: 60,
      spacingMs: 1000,
      wiggle: 0.4,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    _expectFaceSlopes(middle, 90, 90);
    expect(middle.seamDihedralAngleDeg!, closeTo(60, 1.5));
    expect(middle.seamInclinationDeg!, closeTo(90, 1.5));
  });

  test('极慢浅缝（1 Hz、0.002 m/s 爬升+10 秒 0.5 米横向找缝）：不切段', () {
    // 10 秒窗口内爬升 0.02 m、横移 0.5 m → 位移方向偏离爬升方向 87.7°：
    // 有可信岩壁模型时按残差判定，方向偏离不得切段或排除。
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 120 * math.pi / 180,
      count: 60,
      spacingMs: 1000,
      climb: 0.002,
      traverseRate: 0.05,
      wiggle: 0.03,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    // 极端浅缝（爬升:横移 = 1:25）下共面轨迹法向带几度爬升泄漏，两面坡度
    // 允许 5° 误差；结构性要求（双面、不切段、夹角/坡度恢复）不变。
    _expectFaceSlopes(middle, 90, 90, tolerance: 5);
    expect(middle.seamDihedralAngleDeg!, closeTo(60, 5));
    expect(middle.seamInclinationDeg!, closeTo(90, 5));
  });

  test('间歇攀爬间横向移动：不切段，缝属性恒定', () {
    // 1 Hz：爬 15 条 → 高度不变沿面横移 4 条（<5s 暂存期）→ 再爬 15 条。
    final seam = _normalize([0, 1, 0]);
    final a = _normalize([1, 0, 0]);
    final n1 = _normalize(_cross(seam, a));
    final b = _normalize([
      a[0] * math.cos(math.pi / 2) + n1[0] * math.sin(math.pi / 2),
      a[1] * math.cos(math.pi / 2) + n1[1] * math.sin(math.pi / 2),
      a[2] * math.cos(math.pi / 2) + n1[2] * math.sin(math.pi / 2),
    ]);
    final n2 = _normalize(_cross(b, seam));
    final samples = <SeamPositionSample>[];
    var climb = 0.0;
    var lateral = 0.0;
    for (var i = 0; i < 34; i++) {
      if (i < 15 || i >= 19) climb += 0.1;
      if (i >= 15 && i < 19) lateral += 0.125;
      final w = lateral + 0.15 * math.sin(i * 0.9);
      final faceDir = i.isEven ? a : b;
      final normal = i.isEven ? n1 : n2;
      samples.add(
        SeamPositionSample(
          Duration(seconds: i),
          climb * seam[0] + w * faceDir[0] + 0.3 * normal[0],
          climb * seam[1] + w * faceDir[1] + 0.3 * normal[1],
          climb * seam[2] + w * faceDir[2] + 0.3 * normal[2],
        ),
      );
    }
    final geometry = SeamGeometryFitter.fit(samples);
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.seamDihedralAngleDeg!, closeTo(90, 1.5));
    expect(middle.seamInclinationDeg!, closeTo(90, 1.5));
  });

  test('回溯合并：A→B(>15s)→A 重新识别并合并早先的 A', () {
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 40,
      startMs: 0,
    );
    _appendClimb(
      samples,
      seam: _normalize([0.64, 0.77, 0]),
      faceA: [0, 0, 1],
      openingAngleRad: 70 * math.pi / 180,
      count: 20,
      startMs: 40000,
    );
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 40,
      startMs: 60000,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    expect(geometry, hasLength(100));
    // A 的两段合并为同一段：首尾 A 采样的五项属性来自同一次拟合，完全一致。
    for (final index in [0, 39, 60, 99]) {
      expect(
        geometry[index].leftFaceInclinationDeg,
        geometry[0].leftFaceInclinationDeg,
      );
      expect(
        geometry[index].rightFaceInclinationDeg,
        geometry[0].rightFaceInclinationDeg,
      );
      expect(
        geometry[index].seamDihedralAngleDeg,
        geometry[0].seamDihedralAngleDeg,
      );
      expect(
        geometry[index].seamPlanViewAngleDeg,
        geometry[0].seamPlanViewAngleDeg,
      );
      expect(
        geometry[index].seamInclinationDeg,
        geometry[0].seamInclinationDeg,
      );
    }
    expect(geometry[0].seamDihedralAngleDeg!, closeTo(90, 1.5));
    expect(geometry[0].seamInclinationDeg!, closeTo(90, 1.5));
    // B 段独立：不被并入 A，也不被 A 的拟合污染。
    expect(
      geometry[50].seamDihedralAngleDeg,
      isNot(geometry[0].seamDihedralAngleDeg),
    );
  });

  test('回溯合并不跨手动打点：A→打点→A 保持两段', () {
    // 两段几何几乎一致（相差 1.5°，仍在无打点时的合并容差内）、中间只有
    // 手动打点：打点切分优先级最高，即使两段互为同缝也不得合并——用户
    // 的打点意图是分开分析。
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 40,
      startMs: 0,
      markAt: 39,
    );
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 91.5 * math.pi / 180,
      count: 40,
      startMs: 40000,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    expect(geometry, hasLength(80));
    // 未合并：打点两侧各自拟合（90° 与 88.5° 两种显示值；若被合并，
    // 整条记录会是同一次拟合、数值完全一致）。
    expect(geometry[0].seamDihedralAngleDeg!, closeTo(90, 0.8));
    expect(geometry[70].seamDihedralAngleDeg!, closeTo(88.5, 0.8));
    // 两段各自恒定。
    _expectConstant(geometry.sublist(0, 39));
    _expectConstant(geometry.sublist(39));
  });

  test('开口随时间变化（显示 120→60）不得作为稳定双面结果返回', () {
    // 前半开口 60°（显示 120）、后半开口 120°（显示 60）：整段拟合会锁死
    // 在其中一半的几何上，重采样比较必须识破（折叠到 [0,90] 的旧比较会把
    // 两者误判为一致）。不稳定结果不得作为最终结果。
    final samples = <SeamPositionSample>[];
    final seam = _normalize([0, 1, 0]);
    final faceA = _normalize([1, 0, 0]);
    final n1 = _normalize(_cross(seam, faceA));
    for (var i = 0; i < 80; i++) {
      final openingDeg = i < 40 ? 60.0 : 120.0;
      final phi = openingDeg * math.pi / 180;
      final faceB = [
        faceA[0] * math.cos(phi) + n1[0] * math.sin(phi),
        faceA[1] * math.cos(phi) + n1[1] * math.sin(phi),
        faceA[2] * math.cos(phi) + n1[2] * math.sin(phi),
      ];
      final n2 = _normalize(_cross(faceB, seam));
      final t = i * 0.1;
      final w = 0.1 + 0.15 * math.sin(i * 0.9);
      final faceDir = i.isEven ? faceA : faceB;
      final normal = i.isEven ? n1 : n2;
      samples.add(
        SeamPositionSample(
          Duration(seconds: i),
          t * seam[0] + w * faceDir[0] + 0.3 * normal[0],
          t * seam[1] + w * faceDir[1] + 0.3 * normal[1],
          t * seam[2] + w * faceDir[2] + 0.3 * normal[2],
        ),
      );
    }
    final geometry = SeamGeometryFitter.fit(samples);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, isNot(SeamFitType.dualFace));
  });

  test('开口稳定的双面缝不受新稳定性门影响（防误杀）', () {
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 120 * math.pi / 180,
      count: 80,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    expect(middle.seamDihedralAngleDeg!, closeTo(60, 2.0));
  });

  test('近平行双墙（开口 >174.26°、有分离度）：确认两面输出夹角 0°', () {
    // 竖直平行夹缝：两面 x=±0.15（碰撞半径 0.3），玩家交替贴两面。
    final samples = <SeamPositionSample>[];
    for (var i = 0; i < 40; i++) {
      samples.add(
        SeamPositionSample(
          Duration(milliseconds: 1000 * i),
          (i.isEven ? 0.15 : -0.15) + 0.02 * math.sin(i * 1.3),
          0.1 * i,
          0.15 * math.sin(i * 0.9),
        ),
      );
    }
    final geometry = SeamGeometryFitter.fit(samples);
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    expect(middle.seamDihedralAngleDeg!, closeTo(0, 0.5));
    expect(middle.seamInclinationDeg!, closeTo(90, 1.5));
  });

  test('近平行不可确认（开口 179°、分离不足）：退回单面结果', () {
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 179 * math.pi / 180,
      count: 40,
      spacingMs: 400,
      traverse: 0.6,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.singleFace);
    expect(middle.faceInclinationDeg, isNotNull);
    expect(middle.rightFaceInclinationDeg, isNull);
    expect(middle.seamDihedralAngleDeg, isNull);
    expect(middle.seamPlanViewAngleDeg, isNull);
    expect(middle.seamInclinationDeg!, closeTo(90, 1.5));
  });

  test('两面近并行（开口 170°）：夹角显示 10°', () {
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 170 * math.pi / 180,
      count: 40,
      spacingMs: 400,
      traverse: 0.6,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    expect(middle.seamDihedralAngleDeg!, closeTo(10, 1.5));
  });

  test('点按缝（只贴一面）：岩壁坡度+爬升方向坡度估计，无夹角', () {
    final seam = _normalize([0.2, 1, 0.3]);
    final faceA = _normalize(_cross(seam, [1, 0, 0]));
    final n1 = _normalize(_cross(seam, faceA));
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: seam,
      faceA: faceA,
      openingAngleRad: 70 * math.pi / 180,
      count: 40,
      spacingMs: 500,
      singleFace: true,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.singleFace);
    expect(middle.faceInclinationDeg!, closeTo(_slopeOf(n1), 0.5));
    expect(middle.rightFaceInclinationDeg, isNull);
    expect(middle.seamDihedralAngleDeg, isNull);
    expect(middle.seamPlanViewAngleDeg, isNull);
    final expectedInclination =
        math.atan2(seam[1], math.sqrt(seam[0] * seam[0] + seam[2] * seam[2])) *
        180 /
        math.pi;
    expect(middle.seamInclinationDeg!, closeTo(expectedInclination, 0.5));
  });

  test('贴死缝（直线）：仅爬升方向坡度估计', () {
    final samples = <SeamPositionSample>[];
    _appendDeadTight(samples, count: 40, spacingMs: 500);
    final geometry = SeamGeometryFitter.fit(samples);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.axisOnly);
    expect(middle.leftFaceInclinationDeg, isNull);
    expect(middle.rightFaceInclinationDeg, isNull);
    expect(middle.faceInclinationDeg, isNull);
    expect(middle.seamDihedralAngleDeg, isNull);
    expect(middle.seamPlanViewAngleDeg, isNull);
    expect(middle.seamInclinationDeg!, closeTo(90, 1.5));
  });

  test('一条直缝蹭 3 分钟：四条线全程常数无跳变', () {
    final seam = _normalize([0.2, 1, 0.3]);
    final faceA = _normalize(_cross(seam, [1, 0, 0]));
    const openingAngleRad = 70 * math.pi / 180;
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: seam,
      faceA: faceA,
      openingAngleRad: openingAngleRad,
      count: 180,
      spacingMs: 1000,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    expect(geometry, hasLength(180));
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.seamDihedralAngleDeg!, closeTo(110, 1.5));
    expect(middle.seamInclinationDeg!, closeTo(70.17, 1.0));
  });

  test('手动打点切两段：各段恒定、段间允许不同（方向不变）', () {
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 60,
      startMs: 0,
      markAt: 59,
    );
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 60 * math.pi / 180,
      count: 60,
      startMs: 60000,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    expect(geometry, hasLength(120));
    _expectConstant(geometry.sublist(0, 59));
    _expectConstant(geometry.sublist(59));
    expect(geometry[0].seamDihedralAngleDeg!, closeTo(90, 1.5));
    expect(geometry[59].seamDihedralAngleDeg!, closeTo(120, 2.5));
  });

  test('持续换缝（无打点）：及时切两段', () {
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 60,
      startMs: 0,
    );
    _appendClimb(
      samples,
      seam: _normalize([0.64, 0.77, 0]),
      faceA: [0, 0, 1],
      openingAngleRad: 70 * math.pi / 180,
      count: 60,
      startMs: 60000,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    bool same(SeamGeometryPoint a, SeamGeometryPoint b) =>
        a.leftFaceInclinationDeg == b.leftFaceInclinationDeg &&
        a.rightFaceInclinationDeg == b.rightFaceInclinationDeg &&
        a.seamDihedralAngleDeg == b.seamDihedralAngleDeg &&
        a.seamPlanViewAngleDeg == b.seamPlanViewAngleDeg &&
        a.seamInclinationDeg == b.seamInclinationDeg;
    var split = -1;
    for (var i = 1; i < geometry.length; i++) {
      if (!same(geometry[i], geometry[i - 1])) {
        split = i;
        break;
      }
    }
    expect(split, greaterThan(0));
    expect(split, lessThan(75));
    expect(split, greaterThanOrEqualTo(55));
    _expectConstant(geometry.sublist(0, split));
    _expectConstant(geometry.sublist(split));
  });

  test('断流两侧独立拟合：断流前后的采样不混合', () {
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 60,
      startMs: 0,
    );
    const gapIndex = 60;
    // 断流期间换到另一条缝：面方向与开口都不同。
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [0, 0, 1],
      openingAngleRad: 120 * math.pi / 180,
      count: 60,
      startMs: 60000,
    );
    final geometry = SeamGeometryFitter.fit(
      samples,
      discontinuityIndices: [gapIndex],
    );
    // 断流前后各自独立拟合：与单独拟合两段逐点一致（不跨断口混合）。
    final firstFit = SeamGeometryFitter.fit(samples.sublist(0, gapIndex));
    final secondFit = SeamGeometryFitter.fit(samples.sublist(gapIndex));
    bool same(SeamGeometryPoint a, SeamGeometryPoint b) =>
        a.fitType == b.fitType &&
        a.leftFaceInclinationDeg == b.leftFaceInclinationDeg &&
        a.rightFaceInclinationDeg == b.rightFaceInclinationDeg &&
        a.faceInclinationDeg == b.faceInclinationDeg &&
        a.seamDihedralAngleDeg == b.seamDihedralAngleDeg &&
        a.seamPlanViewAngleDeg == b.seamPlanViewAngleDeg &&
        a.seamInclinationDeg == b.seamInclinationDeg;
    for (var i = 0; i < samples.length; i++) {
      final standalone = i < gapIndex ? firstFit[i] : secondFit[i - gapIndex];
      expect(same(geometry[i], standalone), isTrue, reason: '采样 $i');
    }
    // 换缝场景：两段各自恢复自己的几何（开口 90° → 夹角 90°，120° → 60°）。
    expect(geometry[0].fitType, SeamFitType.dualFace);
    expect(geometry[gapIndex].fitType, SeamFitType.dualFace);
    expect(geometry[0].seamDihedralAngleDeg!, closeTo(90, 1.5));
    expect(geometry[gapIndex].seamDihedralAngleDeg!, closeTo(60, 2.5));
  });

  test('诊断 originalRanges 用整条记录的绝对下标（断流分段加回偏移）', () {
    // 两段记录：第一段 100 条完全相同的采样（有效采样 < 15，不拟合），
    // 断流后第二段 80 条可拟合的攀爬采样。第二段的 originalRanges 必须
    // 是绝对下标 [100, 180)——旧实现漏加段偏移，把重连段报成 [0, 80)。
    final samples = <SeamPositionSample>[
      for (var i = 0; i < 100; i++)
        SeamPositionSample(Duration(milliseconds: 400 * i), 0, 100.0, 0),
    ];
    const gapIndex = 100;
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 80,
      startMs: 400 * gapIndex,
    );
    final result = SeamGeometryFitter.fitWithDiagnostics(
      samples,
      discontinuityIndices: [gapIndex],
    );
    expect(result.points, hasLength(samples.length));
    expect(result.diagnostics, hasLength(2));

    // 第一段：有效采样不足，未拟合，诊断带结构化原因与绝对范围。
    // （断言机器可读原因，不断言人类可读文案——文案不是 API 承诺。）
    final shortRun = result.diagnostics[0];
    expect(shortRun.reason, SeamSegmentSkipReason.insufficientSamples);
    expect(shortRun.note, isNotNull);
    expect(shortRun.fitType, isNull);
    expect(shortRun.candidates, isEmpty);
    expect(shortRun.originalRanges, [(0, gapIndex)]);
    // 第一段的拟合点仍是 unavailable 占位。
    expect(
      result.points
          .sublist(0, gapIndex)
          .every((point) => point.fitType == SeamFitType.unavailable),
      isTrue,
    );

    // 第二段：originalRanges 为绝对下标 [100, 180)。
    final fittedRun = result.diagnostics[1];
    expect(fittedRun.note, isNull);
    expect(fittedRun.fitType, SeamFitType.dualFace);
    expect(fittedRun.originalRanges, [(gapIndex, samples.length)]);
    // 第二段全部采样由拟合覆盖（绝对下标语义的自洽校验）。
    for (var i = gapIndex; i < result.points.length; i++) {
      expect(
        result.points[i].fitType,
        isNot(SeamFitType.unavailable),
        reason: '采样 $i 应被拟合覆盖',
      );
    }
  });

  test('打点切出的短段：诊断带 insufficientSamples 原因与实际有效采样数', () {
    // 40 条有效采样被中间打点切成 30+10：第二段只有 10 条（< 15），未拟合。
    // 跳过原因必须是结构化的 insufficientSamples（而非只有人类可读文案），
    // effectiveSamples 必须是实际有效采样数 10（而非 0）。
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 40,
      markAt: 30,
    );
    final result = SeamGeometryFitter.fitWithDiagnostics(samples);
    expect(result.diagnostics, hasLength(2));
    // 第一段 30 条：正常拟合，无跳过原因。
    expect(result.diagnostics[0].fitType, SeamFitType.dualFace);
    expect(result.diagnostics[0].reason, isNull);
    // 第二段 10 条：未拟合，结构化原因 + 实际有效采样数。
    final shortRun = result.diagnostics[1];
    expect(shortRun.reason, SeamSegmentSkipReason.insufficientSamples);
    expect(shortRun.effectiveSamples, 10);
    expect(shortRun.fitType, isNull);
    expect(shortRun.note, isNotNull);
    expect(shortRun.originalRanges, [(30, samples.length)]);
    // 第二段采样仍是 unavailable 占位。
    expect(
      result.points
          .sublist(30)
          .every((point) => point.fitType == SeamFitType.unavailable),
      isTrue,
    );
  });

  test('离群剔除后采样不足：诊断带 insufficientSamples 原因与实际有效采样数', () {
    // 18 条采样中 4 条因持续外漂被方向启发式逐条剔除（不回返，离墙
    // 1.5 m 起逐条更远）：嫌疑复核先于 15 条门槛执行，但 4 条垂距远超
    // 复核阈值（0.5 m）、无可回纳者——复核后仍 14 条 < 15，整段未拟合。
    // 诊断必须带结构化原因与复核后的实际有效采样数 14：门槛作用于复核
    // 回纳后的最终有效采样数（对比：贴墙的横向摆动嫌疑会被回纳、拟合
    // 照常进行，见下方浅缝横向摆动用例）。
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 14,
      spacingMs: 4000,
      climb: 0.8,
    );
    _appendDriftAway(samples, start: 14, count: 4);
    final result = SeamGeometryFitter.fitWithDiagnostics(samples);
    expect(result.diagnostics, hasLength(1));
    final shortRun = result.diagnostics.single;
    expect(shortRun.reason, SeamSegmentSkipReason.insufficientSamples);
    expect(shortRun.effectiveSamples, 14);
    expect(shortRun.fitType, isNull);
    expect(shortRun.note, isNotNull);
    // 全部采样仍是 unavailable 占位。
    expect(
      result.points.every((point) => point.fitType == SeamFitType.unavailable),
      isTrue,
    );
  });

  test('浅缝横向摆动被方向误判（18 条 4 嫌疑）：复核回纳后拟合照常进行', () {
    // 18 条浅缝采样（开口 120°），后 4 条停爬、沿两面横向找缝（垂距≈0
    // 的正常横向摆动）：无岩壁模型（< 20 条不建流式模型）时方向启发式
    // 把这 4 条记为方向嫌疑并剔除，剩余 14 < 15——旧实现在此先过最少
    // 采样门槛提前退出，岩壁模型无从拟合、嫌疑永不复核，浅缝大横向摆
    // 动整段漏检。复核先于门槛：14 条拟合出岩壁模型 → 4 条贴墙嫌疑垂距
    // 达标回纳 → 18 条有效 → 双面拟合照常进行。
    final samples = _shallowSeamWithLateralWobble();
    final result = SeamGeometryFitter.fitWithDiagnostics(samples);
    expect(result.diagnostics, hasLength(1));
    final segment = result.diagnostics.single;
    // 不再以 insufficientSamples 提前退出：嫌疑回纳后 18 条有效。
    expect(segment.reason, isNull);
    expect(segment.effectiveSamples, 18);
    expect(segment.fitType, SeamFitType.dualFace);
    for (var i = 0; i < result.points.length; i++) {
      expect(
        result.points[i].fitType,
        isNot(SeamFitType.unavailable),
        reason: '采样 $i 应被拟合覆盖',
      );
    }
    final middle = result.points[result.points.length ~/ 2];
    expect(middle.seamDihedralAngleDeg!, closeTo(60, 2.0));
    expect(middle.seamInclinationDeg!, closeTo(90, 1.5));
  });

  test('方向嫌疑复核先于 15 条门槛（单元）：贴墙嫌疑回纳后继续拟合', () {
    // 直接调用 fitSegmentRanges 并手工标记方向嫌疑（不依赖方向启发式的
    // 具体判定），确定性地固定顺序契约：复核（岩壁拟合 + 回纳）先于 15
    // 条门槛，门槛按回纳后的最终有效采样数执行。14 条剩余 + 4 条贴墙
    // 嫌疑 → 回纳后 18 条 → 拟合照常（旧顺序在此返回 null）。
    final samples = _shallowSeamWithLateralWobble();
    const suspects = {14, 15, 16, 17};
    final probe = SeamSegmentProbe();
    final candidate = fitSegmentRanges(
      samples,
      [for (var i = 0; i < samples.length; i++) i],
      [(0, samples.length)],
      {...suspects},
      {...suspects},
      probe,
    );
    expect(candidate, isNotNull);
    expect(candidate!.fitType, SeamFitType.dualFace);
    expect(candidate.seamDihedralAngleDeg!, closeTo(60, 2.0));
    expect(probe.effectiveSamples, 18);
    expect(probe.reason, isNull);
  });

  test('方向嫌疑复核先于 15 条门槛（单元）：真离群不回纳，按复核后计数退出', () {
    // 同为 18 条、4 条嫌疑，但嫌疑持续外漂（离墙 ≥1.5 m，垂距远超复核
    // 阈值）：复核不回纳，复核后 14 < 15 仍以 insufficientSamples 退出，
    // effectiveSamples 为复核后的 14——门槛作用于最终有效采样数。
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 14,
      spacingMs: 4000,
      climb: 0.8,
    );
    _appendDriftAway(samples, start: 14, count: 4);
    const suspects = {14, 15, 16, 17};
    final probe = SeamSegmentProbe();
    final candidate = fitSegmentRanges(
      samples,
      [for (var i = 0; i < samples.length; i++) i],
      [(0, samples.length)],
      {...suspects},
      {...suspects},
      probe,
    );
    expect(candidate, isNull);
    expect(probe.reason, SeamSegmentSkipReason.insufficientSamples);
    expect(probe.effectiveSamples, 14);
  });

  test('真实记录管线浅缝（开口 165°、1 Hz、0.002 m/s 爬升+大幅横向摆动）：不裁剪、嫌疑回纳、双面 15°', () {
    // 审计缺口：上面的复核顺序用例（4s 采样、停爬横移 16s）只验证了段内
    // 拟合顺序——真实记录里高度 5 秒不变即达暂停阈值，停爬期的停滞采样
    // 会被整体裁剪，该场景不会出现在真实记录中。本用例按真实记录语义
    // 产生坐标：1 Hz 更新、爬升持续（0.002 m/s，每条坐标高度都变化 →
    // 逐条经 heightChanged 提交、永不暂存/裁剪）、浅缝开口 165°（显示
    // 15°）、叠加大幅横向摆动（真实记录的浅缝+横向场景：流式方向启发
    // 式会记嫌疑）。坐标经 SeamRecordingSession（实时记录同一状态机）
    // 提交、stop 时拟合：60 条全部保留（时间戳保持 1 Hz）、方向嫌疑全
    // 部复核回纳、双面四线恢复且全程恒定。
    const count = 60;
    final seam = _normalize([0, 1, 0]);
    final faceA = _normalize([1, 0, 0]);
    final n1 = _normalize(_cross(seam, faceA));
    const phi = 165 * math.pi / 180;
    final faceB = [
      faceA[0] * math.cos(phi) + n1[0] * math.sin(phi),
      faceA[1] * math.cos(phi) + n1[1] * math.sin(phi),
      faceA[2] * math.cos(phi) + n1[2] * math.sin(phi),
    ];
    final n2 = _normalize(_cross(faceB, seam));
    // 玩家位置：沿缝爬升 0.002 m/s（高度逐秒变化），沿当前贴合面横向
    // 摆动 ±0.4 m（周期约 42 s，远长于方向滞后窗口），碰撞半径 0.3。
    List<double> positionAt(int i) {
      final w = 0.4 * math.sin(i * 0.15);
      final faceDir = i.isEven ? faceA : faceB;
      final normal = i.isEven ? n1 : n2;
      return [
        i * 0.002 * seam[0] + w * faceDir[0] + 0.3 * normal[0],
        i * 0.002 * seam[1] + w * faceDir[1] + 0.3 * normal[1],
        i * 0.002 * seam[2] + w * faceDir[2] + 0.3 * normal[2],
      ];
    }

    final first = positionAt(0);
    final session = SeamRecordingSession(
      at: origin,
      height: first[1],
      firstSample: SeamPositionSample(
        Duration.zero,
        first[0],
        first[1],
        first[2],
      ),
    );
    // 实时路径的分派（SeamRecorder._recordPosition）：高度变化提交、
    // 高度未变暂存。爬升持续 → 每条坐标都走 heightChanged。
    var stalledUpdates = 0;
    for (var i = 1; i < count; i++) {
      final clock = origin.add(Duration(seconds: i));
      final p = positionAt(i);
      if (p[1] != session.height) {
        session.heightChanged(
          clock,
          p[1],
          (elapsed) => SeamPositionSample(elapsed, p[0], p[1], p[2]),
        );
      } else {
        stalledUpdates++;
        session.stalled(
          clock,
          (elapsed) => SeamPositionSample(elapsed, p[0], p[1], p[2]),
        );
      }
    }
    expect(stalledUpdates, 0, reason: '爬升持续：每条坐标高度都变化');
    // 停止记录：与 SeamRecorder.stop 同一口径（finish 裁剪尾部停滞并拟合）。
    final outcome = session.finish(origin.add(Duration(seconds: count)));
    final geometry = outcome.geometry;
    // 真实管线第一层断言：无停滞裁剪——60 条采样全部保留、时间戳保持
    // 1 Hz（0..59 秒），拟合覆盖全部采样。
    expect(session.samples, hasLength(count));
    for (var i = 0; i < session.samples.length; i++) {
      expect(session.samples[i].activeElapsed, Duration(seconds: i));
    }
    expect(geometry, hasLength(count));
    for (var i = 0; i < geometry.length; i++) {
      expect(
        geometry[i].fitType,
        isNot(SeamFitType.unavailable),
        reason: '采样 $i 应被拟合覆盖',
      );
    }
    // 流式切分：大幅横向摆动被方向启发式记为嫌疑（单段、不切段）；
    // 复核先于门槛：嫌疑全部回纳后 60 条有效（无永久排除）。
    final effective = <int>[0];
    for (var i = 1; i < session.samples.length; i++) {
      final prev = session.samples[effective.last];
      final cur = session.samples[i];
      if (cur.x != prev.x || cur.height != prev.height || cur.z != prev.z) {
        effective.add(i);
      }
    }
    expect(effective, hasLength(count));
    final segments = detectSegments(session.samples, effective);
    expect(segments, hasLength(1));
    expect(segments.single.ranges, [(0, count)]);
    expect(
      segments.single.suspects,
      isNotEmpty,
      reason: '大幅横向摆动应触发方向嫌疑（复核才有对象）',
    );
    final result = SeamGeometryFitter.fitWithDiagnostics(session.samples);
    expect(result.diagnostics, hasLength(1));
    expect(result.diagnostics.single.reason, isNull);
    expect(
      result.diagnostics.single.effectiveSamples,
      count,
      reason: '嫌疑复核应回纳全部方向嫌疑',
    );
    // 浅缝几何：开口 165° → 显示夹角 15°；缝线竖直、两面垂直。
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    _expectConstant(geometry);
    _expectFaceSlopes(middle, 90, 90);
    expect(middle.seamDihedralAngleDeg!, closeTo(15, 0.5));
    expect(middle.seamPlanViewAngleDeg!, closeTo(15, 0.5));
    expect(middle.seamInclinationDeg!, closeTo(90, 0.5));
  });

  test('短暂漂移回来：不切段，离群不污染拟合', () {
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 60,
      startMs: 0,
    );
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 2,
      startMs: 60000,
      excursionAt: 0,
      excursionCount: 2,
    );
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: math.pi / 2,
      count: 58,
      startMs: 62000,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    expect(geometry, hasLength(120));
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.seamDihedralAngleDeg!, closeTo(90, 1.5));
    expect(middle.seamInclinationDeg!, closeTo(90, 1.5));
  });

  test('面倾角 ≤45°（平台）不画', () {
    // 产品裁定：45° 台阶按「面」判定。缝线 31°、其中一面 ~31°（≤45°，
    // 可站立）——该面是平台，整段无效不画。缝线本身没有 45° 下限（见
    // 42.06° 缝线的用例）。
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: _normalize([1, 0.6, 0]),
      faceA: [0, 0, 1],
      openingAngleRad: 60 * math.pi / 180,
      count: 40,
      spacingMs: 400,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    expect(
      geometry.every(
        (point) =>
            point.fitType == SeamFitType.unavailable &&
            point.leftFaceInclinationDeg == null &&
            point.rightFaceInclinationDeg == null &&
            point.faceInclinationDeg == null &&
            point.seamDihedralAngleDeg == null &&
            point.seamPlanViewAngleDeg == null &&
            point.seamInclinationDeg == null,
      ),
      isTrue,
    );
  });

  test('42.06° 缝线（两面 84.5°/69.1°）：双面结果，缝线无 45° 下限', () {
    // 产品裁定：45° 以下看面不看线。两面 84.5°/69.1° 的陡壁可以形成
    // 42.06° 的缝线（真实记录：开口 21.3°）——缝线倾角低于 45° 照常输出
    // 双面四线，两面都 >45°。
    const beta = 42.06 * math.pi / 180;
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [math.cos(beta), math.sin(beta), 0],
      faceA: _normalize([0.664329, -0.73626, -0.128796]),
      openingAngleRad: 21.3 * math.pi / 180,
      count: 60,
      spacingMs: 1000,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    _expectFaceSlopes(middle, 84.5, 69.1, tolerance: 1.0);
    for (final slope in [
      middle.leftFaceInclinationDeg!,
      middle.rightFaceInclinationDeg!,
    ]) {
      expect(slope, greaterThan(45.0));
    }
    expect(middle.seamInclinationDeg!, closeTo(42.06, 0.5));
    expect(middle.seamDihedralAngleDeg!, closeTo(158.7, 2.0));
  });

  test('采样太少不拟合', () {
    final samples = <SeamPositionSample>[
      for (var i = 0; i < 10; i++)
        SeamPositionSample(Duration(milliseconds: 400 * i), 0, i * 0.1, 0),
    ];
    final geometry = SeamGeometryFitter.fit(samples);
    expect(geometry, hasLength(10));
    expect(
      geometry.every(
        (point) =>
            point.fitType == SeamFitType.unavailable &&
            point.leftFaceInclinationDeg == null &&
            point.rightFaceInclinationDeg == null &&
            point.faceInclinationDeg == null &&
            point.seamDihedralAngleDeg == null &&
            point.seamPlanViewAngleDeg == null &&
            point.seamInclinationDeg == null,
      ),
      isTrue,
    );
  });

  test('双面最少采样：15–19 条也能通过双面拟合与稳定性', () {
    // 旧稳定性检查要求前后半段各自独立拟合整 V（每半至少 2×5 条），段有
    // 效采样 15–19 条时永远无法满足（双面实际下限 20）；按整段指派重拟
    // 后 15 条起即可验证。
    for (final count in [15, 17, 19]) {
      final samples = <SeamPositionSample>[];
      _appendClimb(
        samples,
        seam: [0, 1, 0],
        faceA: [1, 0, 0],
        openingAngleRad: 70 * math.pi / 180,
        count: count,
      );
      final geometry = SeamGeometryFitter.fit(samples);
      final middle = geometry[geometry.length ~/ 2];
      expect(middle.fitType, SeamFitType.dualFace, reason: 'count=$count');
      _expectFaceSlopes(middle, 90, 90, tolerance: 1.0);
      expect(
        middle.seamDihedralAngleDeg!,
        closeTo(110, 2.0),
        reason: 'count=$count',
      );
    }
  });

  test('双面两面点数不均衡（2:1）不降低有效双面', () {
    // 玩家 2/3 时间贴面 A、1/3 贴面 B：两面点数 12/6（≥ 每面 5 条），
    // 前后半段与分散子采样里两面都有代表，双面结果不应被降级。
    final samples = <SeamPositionSample>[];
    final seam = _normalize([0, 1, 0]);
    final faceA = _normalize([1, 0, 0]);
    final n1 = _normalize(_cross(seam, faceA));
    const phi = 70 * math.pi / 180;
    final faceB = [
      faceA[0] * math.cos(phi) + n1[0] * math.sin(phi),
      faceA[1] * math.cos(phi) + n1[1] * math.sin(phi),
      faceA[2] * math.cos(phi) + n1[2] * math.sin(phi),
    ];
    final n2 = _normalize(_cross(faceB, seam));
    for (var i = 0; i < 18; i++) {
      final t = i * 0.1;
      final w = 0.15 * math.sin(i * 0.9);
      // AAB AAB…：面 A 占 2/3。
      final onFaceA = i % 3 != 2;
      final faceDir = onFaceA ? faceA : faceB;
      final normal = onFaceA ? n1 : n2;
      samples.add(
        SeamPositionSample(
          Duration(seconds: i),
          t * seam[0] + w * faceDir[0] + 0.3 * normal[0],
          t * seam[1] + w * faceDir[1] + 0.3 * normal[1],
          t * seam[2] + w * faceDir[2] + 0.3 * normal[2],
        ),
      );
    }
    final geometry = SeamGeometryFitter.fit(samples);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    _expectFaceSlopes(middle, 90, 90, tolerance: 1.0);
    expect(middle.seamDihedralAngleDeg!, closeTo(110, 2.0));
  });

  test('极慢浅缝沿墙大步横移：不切段，双面结果保持', () {
    // 1 Hz、0.002 m/s 爬升 + 横向找缝（与既有极慢浅缝场景同参数），第 30
    // 条沿墙再一次性横移 0.8 米（垂距≈0）：沿同一面墙的横向移动不是换缝，
    // 不得切段或丢弃后半段。
    final samples = <SeamPositionSample>[];
    final seam = _normalize([0, 1, 0]);
    final faceA = _normalize([1, 0, 0]);
    final n1 = _normalize(_cross(seam, faceA));
    const phi = 120 * math.pi / 180;
    final faceB = [
      faceA[0] * math.cos(phi) + n1[0] * math.sin(phi),
      faceA[1] * math.cos(phi) + n1[1] * math.sin(phi),
      faceA[2] * math.cos(phi) + n1[2] * math.sin(phi),
    ];
    final n2 = _normalize(_cross(faceB, seam));
    var lateral = 0.0;
    for (var i = 0; i < 60; i++) {
      final t = i * 0.002;
      if (i == 30) lateral += 0.8;
      final w = lateral + 0.05 * i + 0.03 * math.sin(i * 0.9);
      final faceDir = i.isEven ? faceA : faceB;
      final normal = i.isEven ? n1 : n2;
      samples.add(
        SeamPositionSample(
          Duration(seconds: i),
          t * seam[0] + w * faceDir[0] + 0.3 * normal[0],
          t * seam[1] + w * faceDir[1] + 0.3 * normal[1],
          t * seam[2] + w * faceDir[2] + 0.3 * normal[2],
        ),
      );
    }
    final geometry = SeamGeometryFitter.fit(samples);
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    expect(middle.seamDihedralAngleDeg!, closeTo(60, 5));
    expect(middle.seamInclinationDeg!, closeTo(90, 5));
  });

  test('极窄深缝（开口 3°）：分离/残差充分时输出交点与夹角≈177°', () {
    // 开口 3° 的窄深缝（两面几乎平行、夹角极小）：截面两迹线夹角 3°
    // （叉积≈正弦 0.052，高于 2D 平行退化下限 0.035≈2.01°）。交点可信
    // 度由两侧采样分离度、残差与重拟合稳定性判定：数据充分时输出交点
    // （显示 180°−3°=177°）。
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 3 * math.pi / 180,
      count: 60,
      spacingMs: 1000,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    expect(middle.seamDihedralAngleDeg!, closeTo(177, 2.0));
    expect(middle.seamPlanViewAngleDeg!, closeTo(177, 2.0));
    _expectFaceSlopes(middle, 90, 90);
    expect(middle.seamInclinationDeg!, closeTo(90, 1.5));
  });

  test('极浅开口（约 177°）：输出交点与夹角≈3°', () {
    // 浅缝：两面几乎贴合（开口约 177°），显示夹角 = 180°−177° ≈ 3°。
    // 横向找缝（traverse）把两面迹线在数据区内分开，交点落在数据附近、
    // 定向稳定；窄深缝（开口 3°→显示 177°）由上一条用例覆盖。
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 177 * math.pi / 180,
      count: 60,
      spacingMs: 1000,
      traverse: 0.6,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    expect(middle.seamDihedralAngleDeg!, closeTo(3, 1.0));
    expect(middle.seamPlanViewAngleDeg!, closeTo(3, 1.0));
    _expectFaceSlopes(middle, 90, 90);
    expect(middle.seamInclinationDeg!, closeTo(90, 1.5));
  });

  test('窄开口 5°：中等展开下交点可用，输出夹角≈175°', () {
    // 窄开口候选（定向射线夹角 < 30°）要求两面可分辨（分离度），碰撞
    // 半径已把两面迹线分开约 0.6 m——中等沿面展开下交点照常可用。
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 5 * math.pi / 180,
      count: 60,
      spacingMs: 1000,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    _expectConstant(geometry);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    expect(middle.seamDihedralAngleDeg!, closeTo(175, 2.0));
    _expectFaceSlopes(middle, 90, 90);
    expect(middle.seamInclinationDeg!, closeTo(90, 1.5));
  });

  test('窄开口不可分辨（贴近顶点）：回退非双面结果', () {
    // 开口 3° 且碰撞半径极小（两面迹线几乎重合，分离度 < 0.1 m）：交点
    // 不可信，回退单面/直线/无拟合，不硬凑双面交点。
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 3 * math.pi / 180,
      count: 40,
      spacingMs: 1000,
      radius: 0.03,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, isNot(SeamFitType.dualFace));
    expect(middle.seamDihedralAngleDeg, isNull);
    expect(middle.seamPlanViewAngleDeg, isNull);
  });

  test('极浅开口退化（沿面无展开）：回退非双面结果', () {
    // 开口同样 3°，但沿面几乎无移动（展开低于置信下限）：交点
    // 不可信，回退单面/直线模型，不硬凑双面交点。
    final samples = <SeamPositionSample>[];
    _appendClimb(
      samples,
      seam: [0, 1, 0],
      faceA: [1, 0, 0],
      openingAngleRad: 3 * math.pi / 180,
      count: 40,
      spacingMs: 1000,
      wiggle: 0.02,
    );
    final geometry = SeamGeometryFitter.fit(samples);
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, isNot(SeamFitType.dualFace));
    expect(middle.seamDihedralAngleDeg, isNull);
    expect(middle.seamPlanViewAngleDeg, isNull);
  });

  test('真实深缝记录回归：五项输出、稳定性与方向嫌疑样本回纳', () {
    final samples = _loadWallShuffleFixture(
      'wall-shuffle-20261214-110808.json',
    );
    expect(samples, hasLength(66));
    final geometry = SeamGeometryFitter.fit(samples);
    expect(geometry, hasLength(samples.length));
    // 全部采样都由拟合段覆盖：方向启发式曾把 21 个正常横向摆动采样
    // （含 40.89s 处 0.3m 的大摆动）永久排除、尾段 62-65 整段丢失；
    // 现在嫌疑样本对照岩壁模型复核回纳，66 个采样全部有值。
    for (var i = 0; i < geometry.length; i++) {
      expect(
        geometry[i].fitType,
        isNot(SeamFitType.unavailable),
        reason: '采样 $i 应被某个拟合段覆盖',
      );
    }
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    // 独立三维两平面拟合（66 采样）：二面角 48.3°（开口 131.7°）、俯视角
    // 48.8°、两面 78.2°/82.3°、缝倾角 78.2°；单平面拟合 RMS 差 14.7 倍。
    expect(middle.seamDihedralAngleDeg!, closeTo(48.3, 0.5));
    expect(middle.seamPlanViewAngleDeg!, closeTo(48.8, 0.5));
    final slopes = {
      middle.leftFaceInclinationDeg!,
      middle.rightFaceInclinationDeg!,
    };
    expect(slopes, contains(closeTo(78.2, 0.5)));
    expect(slopes, contains(closeTo(82.3, 1.0)));
    expect(middle.seamInclinationDeg!, closeTo(78.2, 0.5));

    // 稳定性（1 Hz 采样充分）：前/后半段与偶/奇重采样各自重拟合，
    // 夹角与整段拟合的波动 ≤0.5°（独立拟合 48.28/48.52、48.29/48.30）。
    double angleOf(List<SeamPositionSample> part) {
      final fit = SeamGeometryFitter.fit(part);
      final mid = fit[fit.length ~/ 2];
      expect(mid.seamDihedralAngleDeg, isNotNull, reason: '子集应能独立拟合');
      return mid.seamDihedralAngleDeg!;
    }

    final full = middle.seamDihedralAngleDeg!;
    expect(angleOf(samples.sublist(0, 33)), closeTo(full, 0.5));
    expect(angleOf(samples.sublist(33)), closeTo(full, 0.5));
    expect(
      angleOf([for (var i = 0; i < samples.length; i += 2) samples[i]]),
      closeTo(full, 0.5),
    );
    expect(
      angleOf([for (var i = 1; i < samples.length; i += 2) samples[i]]),
      closeTo(full, 0.5),
    );
  });

  test('真实 56.5° 缝记录回归：小展开双面不被展开门槛否决', () {
    // 第二条真实记录（wall-shuffle-20261214-223343）：58 条有效采样、
    // 两面 24/34 条，较小面沿射线展开 0.0011 m²（低于旧的 0.002 硬门槛）。
    // 独立两平面拟合 RMS 2.77mm、覆盖完全——无歧义的双面拟合，展开门槛
    // 只作为置信项（minSideSpreadConfidence 下限 + 评分），不再一票否决。
    // 稳定性五组在小子样下测不出方向时记为「不可测」而非不稳定。
    final samples = _loadWallShuffleFixture(
      'wall-shuffle-20261214-223343.json',
    );
    expect(samples, hasLength(59));
    final geometry = SeamGeometryFitter.fit(samples);
    expect(geometry, hasLength(samples.length));
    for (var i = 0; i < geometry.length; i++) {
      expect(
        geometry[i].fitType,
        isNot(SeamFitType.unavailable),
        reason: '采样 $i 应被某个拟合段覆盖',
      );
    }
    final middle = geometry[geometry.length ~/ 2];
    expect(middle.fitType, SeamFitType.dualFace);
    // 独立拟合（交替重拟合收敛解 54.8°、单遍 RANSAC 56.6–56.9°）：客户端
    // 收敛在 55.0° 附近；俯视角 55.8°、两面 78.5°/82.2°、缝倾角 78.4°。
    expect(middle.seamDihedralAngleDeg!, closeTo(55.0, 1.0));
    expect(middle.seamPlanViewAngleDeg!, closeTo(55.8, 1.0));
    final slopes = {
      middle.leftFaceInclinationDeg!,
      middle.rightFaceInclinationDeg!,
    };
    expect(slopes, contains(closeTo(78.5, 1.0)));
    expect(slopes, contains(closeTo(82.2, 1.0)));
    expect(middle.seamInclinationDeg!, closeTo(78.4, 0.5));

    // 稳定性：偶/奇重采样各自重拟合，夹角与整段拟合一致（±3°）。
    double angleOf(List<SeamPositionSample> part) {
      final fit = SeamGeometryFitter.fit(part);
      final mid = fit[fit.length ~/ 2];
      expect(mid.seamDihedralAngleDeg, isNotNull, reason: '子集应能独立拟合');
      return mid.seamDihedralAngleDeg!;
    }

    final full = middle.seamDihedralAngleDeg!;
    expect(
      angleOf([for (var i = 0; i < samples.length; i += 2) samples[i]]),
      closeTo(full, 3.0),
    );
    expect(
      angleOf([for (var i = 1; i < samples.length; i += 2) samples[i]]),
      closeTo(full, 3.0),
    );
  });
}

/// 加载真实深缝记录回归夹具（Zipliner Client 导出，1 Hz）。
List<SeamPositionSample> _loadWallShuffleFixture(String name) {
  final file = File('test/features/seam/fixtures/$name');
  final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  return [
    for (final raw in (data['samples'] as List<dynamic>))
      SeamPositionSample(
        Duration(microseconds: (raw['t'] as num).toInt()),
        (raw['x'] as num).toDouble(),
        (raw['y'] as num).toDouble(),
        (raw['z'] as num).toDouble(),
      ),
  ];
}
