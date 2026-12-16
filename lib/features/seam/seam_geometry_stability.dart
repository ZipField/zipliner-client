import 'dart:math' as math;

import 'seam_geometry_config.dart';
import 'seam_geometry_math.dart';
import 'seam_geometry_planes.dart';
import 'seam_geometry_rules.dart';
import 'seam_geometry_types.dart';

/// 两侧证据是否反复出现：把段时间均分三段，两侧各自至少在两段出现。
/// 双壁直接候选与截面 V 形候选共用的同一口径（下标即点云序号，段内均匀
/// 分三桶）。
bool bothSidesRecurInTime(
  int pointCount,
  List<int> sideLeft,
  List<int> sideRight,
) {
  bool recurs(List<int> side) {
    final present = <int>{};
    for (final k in side) {
      final bin = (k * 3 ~/ math.max(1, pointCount)).clamp(0, 2);
      present.add(bin);
    }
    return present.length >= 2;
  }

  return recurs(sideLeft) && recurs(sideRight);
}

/// 双壁直接候选的时间稳定性检查（带原因）：把两面的截面迹线当作两条射线
/// （与 2D 路径同一口径），复用 [twoFaceStabilityIssue] 的「覆盖率 + 指派
/// 重拟 + 一致性」检查——防止几何随时间变化的双面拟合被直接候选放行。
/// 稳定返回 null，不稳定返回原因。
String? dualPlaneStabilityIssue(
  List<List<double>> pts2d,
  List<double> axis,
  List<double> e1,
  List<double> e2,
  SeamPlane plane1,
  SeamPlane plane2,
  List<int> inliers1,
  List<int> inliers2,
  List<double> vertex2d,
) {
  // 面在截面上的迹线方向 = axis × n（面内方向），过面质心的投影。
  SeamLine2d traceOf(SeamPlane plane, List<int> inliers) {
    final normal = plane.normal.toList();
    final centroid = plane.centroid.toList();
    final across = cross3(axis, normal);
    var dir = [dot3(across, e1), dot3(across, e2)];
    final length = norm2(dir);
    dir = length < 1e-9 ? dir : [dir[0] / length, dir[1] / length];
    final line = SeamLine2d(
      Vec2(dot3(centroid, e1), dot3(centroid, e2)),
      Vec2.fromList(dir),
    );
    return orientRay(line, vertex2d, pts2d, inliers);
  }

  return twoFaceStabilityIssue(
    pts2d,
    axis,
    e1,
    e2,
    traceOf(plane1, inliers1),
    traceOf(plane2, inliers2),
    inliers1,
    inliers2,
  );
}

/// 重采样稳定性检查（带原因）：稳定返回 null，不稳定返回原因描述。
///
/// 以整段拟合的两面指派为参照，在多个子采样（前后半段 + 步长分散的三组）
/// 内分别重拟两条射线，比较显示夹角与两侧坡度；任何可用比较超出容差即
/// 不稳定。
///
/// 子采样按整段指派重拟（而非各自独立拟合整 V）：独立拟合要求每个子
/// 采样至少 2×minSidePoints 条采样，段有效采样 15–19 条时永远无法满足
/// （双面实际下限变成 20）；按指派重拟后 15 条起即可验证，两面点数不
/// 均衡、前半段只贴一面时也不会误判。前后半段的互相比较保留为额外的
/// 时间变化检测。
String? twoFaceStabilityIssue(
  List<List<double>> pts,
  List<double> axis,
  List<double> e1,
  List<double> e2,
  SeamLine2d refA,
  SeamLine2d refB,
  List<int> sideA,
  List<int> sideB,
) {
  if (pts.length < SeamGeometryConfig.minSegmentSamples) {
    return 'samples ${pts.length}<${SeamGeometryConfig.minSegmentSamples}';
  }
  final sideSetA = Set<int>.of(sideA);
  final sideSetB = Set<int>.of(sideB);
  final half = pts.length ~/ 2;
  final groups = <List<int>>[
    // 前后两半：时间变化检测（两半可重拟时须互相一致）。
    [for (var k = 0; k < half; k++) k],
    [for (var k = half; k < pts.length; k++) k],
    // 步长分散的三组：每组都覆盖整段时间，两面都有代表。
    for (var offset = 0; offset < 3; offset++)
      [for (var k = offset; k < pts.length; k += 3) k],
  ];
  (SeamLine2d, SeamLine2d)? front;
  (SeamLine2d, SeamLine2d)? back;
  var comparisons = 0;
  var unmeasurable = 0;
  for (var g = 0; g < groups.length; g++) {
    final group = groups[g];
    // 覆盖率门：组内被两面指派的点占比过低 = 整段拟合未覆盖该时间组
    // （如前半的另一面被整段拟合锁死排除）——不能只重拟剩下一面就当作
    // 「只贴一面」通过。「前半只贴一面」的合法情形该面的点全在指派集
    // 内，覆盖率为 1.0，不受影响。
    final inA = <int>[
      for (final k in group)
        if (sideSetA.contains(k)) k,
    ];
    final inB = <int>[
      for (final k in group)
        if (sideSetB.contains(k)) k,
    ];
    final assigned = inA.length + inB.length;
    if (!hasSufficientCoverage(assigned / math.max(1, group.length))) {
      return 'group $g coverage '
          '${(assigned / math.max(1, group.length)).toStringAsFixed(2)}'
          '<${SeamGeometryConfig.minInlierFraction}';
    }
    if (inA.length < 2 || inB.length < 2) {
      // 该组确实只贴一面（另一面没有代表点）：无法局部验证，跳过。
      continue;
    }
    final refit = refitPairFromIndices(pts, inA, inB);
    if (refit == null) {
      // 两面都有代表点但无法定向（结构上的拟合失败）。若组内还有未指派
      // 的点，说明整段拟合未覆盖该组、剩余面也无法验证——不稳定（保守
      // 拒绝，不给「跳过」留口子）；若全部点都已指派，则只是该半段沿
      // 面移动太小、方向不可测（合法的小移动半段），跳过。
      if (assigned < group.length) {
        return 'group $g refit failed with '
            '${group.length - assigned} unassigned points';
      }
      continue;
    }
    // 两侧沿射线展开都不足（方向不可测的小子样）：无法局部验证，但小
    // 展开本身不是几何变化的证据——展开门槛在候选置信里（见
    // [fitIntersectingFaces]），这里记为不可测并跳过，不算不稳定。
    if (alongRaySpread(pts, refit.$1, inA) < SeamGeometryConfig.minSideSpread &&
        alongRaySpread(pts, refit.$2, inB) < SeamGeometryConfig.minSideSpread) {
      unmeasurable++;
      continue;
    }
    final issue = twoFaceAgreesIssue(
      refit.$1,
      refit.$2,
      refA,
      refB,
      axis,
      e1,
      e2,
    );
    if (issue != null) {
      return 'group $g: $issue';
    }
    comparisons++;
    if (g == 0) front = refit;
    if (g == 1) back = refit;
  }
  // 没有任何一组能比较且没有一组不可测（各组都只贴一面）时才保守拒绝；
  // 各组都因展开不足不可测时，小展开不是不稳定的证据——拟合质量由候选
  // 的覆盖率/残差/展开置信门把守（真实浅缝记录的五组都可能测不出方向，
  // 但两平面 RMS 2.77mm 的拟合是无歧义的）。
  if (comparisons == 0 && unmeasurable == 0) {
    return 'no comparable or measurable subsample group';
  }
  // 前后两半互相比较（时间变化检测）：几何随时间变化在此暴露。
  if (front != null && back != null) {
    final issue = twoFaceAgreesIssue(
      front.$1,
      front.$2,
      back.$1,
      back.$2,
      axis,
      e1,
      e2,
    );
    if (issue != null) {
      return 'front/back halves: $issue';
    }
  }
  return null;
}

/// 两组双射线拟合是否一致（带原因）：显示夹角与两侧面倾角（排序后配对）
/// 都在容差内。一致返回 null，不一致返回原因。
String? twoFaceAgreesIssue(
  SeamLine2d aA,
  SeamLine2d aB,
  SeamLine2d bA,
  SeamLine2d bB,
  List<double> axis,
  List<double> e1,
  List<double> e2,
) {
  final angleA = displayedSeamAngleDeg(aA, aB);
  final angleB = displayedSeamAngleDeg(bA, bB);
  final angleDrift = (angleA - angleB).abs();
  if (angleDrift > SeamGeometryConfig.angleStabilityDegrees) {
    return 'dihedral drift ${angleDrift.toStringAsFixed(1)}°>'
        '${SeamGeometryConfig.angleStabilityDegrees}';
  }
  final inclA = faceInclinationsSorted(aA, aB, axis, e1, e2);
  final inclB = faceInclinationsSorted(bA, bB, axis, e1, e2);
  final drift0 = (inclA[0] - inclB[0]).abs();
  final drift1 = (inclA[1] - inclB[1]).abs();
  if (drift0 > SeamGeometryConfig.inclinationToleranceDeg ||
      drift1 > SeamGeometryConfig.inclinationToleranceDeg) {
    return 'face slope drift ${math.max(drift0, drift1).toStringAsFixed(1)}°>'
        '${SeamGeometryConfig.inclinationToleranceDeg}';
  }
  return null;
}

/// 显示夹角（180° − 截面开口角）：截面射线已按内点定向时直接可得；
/// 近平行两面（顶点在无穷远、射线定向不可靠）开口 0°/180° 等价，按
/// 0° 计——下限与 [intersect2d] 同一口径
/// （[SeamGeometryConfig.nearParallelCross2d]），3° 候选在此按 177° 计
/// 而不是 0°。不能折叠到 [0,90]——那会把显示 60° 与 120° 误判为一致。
double displayedSeamAngleDeg(SeamLine2d a, SeamLine2d b) {
  final cross = (a.dir.x * b.dir.y - a.dir.y * b.dir.x).abs();
  if (cross < SeamGeometryConfig.nearParallelCross2d) return 0;
  return 180 - radiansToDegrees(math.acos(a.dir.dot(b.dir).clamp(-1.0, 1.0)));
}

/// 两侧面倾角（排序后返回：左右指派互换等价，只比数值不比标签；只比
/// 较大侧会漏掉另一面的变化，如 85/60 对 85/80）。
List<double> faceInclinationsSorted(
  SeamLine2d a,
  SeamLine2d b,
  List<double> axis,
  List<double> e1,
  List<double> e2,
) {
  final inclinations = [
    faceInclinationDeg(rayNormal3d(a, axis, e1, e2)),
    faceInclinationDeg(rayNormal3d(b, axis, e1, e2)),
  ]..sort();
  return inclinations;
}

/// 用整段拟合的两面指派在子采样内重拟两条射线（有顶点时按内点定向）；
/// 某一面点过少时返回 null。沿线展开不足不再在此否决——展开是置信项
/// （见 [fitIntersectingFaces] 与 [twoFaceStabilityIssue] 的不可测分支），
/// 不是一票否决。
(SeamLine2d, SeamLine2d)? refitPairFromIndices(
  List<List<double>> pts,
  List<int> inA,
  List<int> inB,
) {
  if (inA.length < 2 || inB.length < 2) return null;
  var lineA = refitLine2d(pts, inA);
  var lineB = refitLine2d(pts, inB);
  if (lineA == null || lineB == null) return null;
  final vertex = intersect2d(lineA, lineB);
  if (vertex != null) {
    lineA = orientRay(lineA, vertex, pts, inA);
    lineB = orientRay(lineB, vertex, pts, inB);
  }
  return (lineA, lineB);
}

/// 单平面模型的重采样稳定性：前后两半各自 RANSAC 重拟，面倾角波动在
/// 容差内视为稳定。
bool isPlaneFitStable(List<List<double>> pts, int seed) {
  final half = pts.length ~/ 2;
  if (half < SeamGeometryConfig.minFacePoints) return true;
  final a = ransacPlane(pts.sublist(0, half), seed + 7);
  final b = ransacPlane(pts.sublist(half), seed + 13);
  if (a == null || b == null) return false;
  return (faceInclinationDeg(a.normal.toList()) -
              faceInclinationDeg(b.normal.toList()))
          .abs() <=
      SeamGeometryConfig.inclinationToleranceDeg;
}

/// 残差评分：稳健残差（m）归一到 [0,1]，越贴近满分越高。
double residualScore(double rms) =>
    (1 - rms / math.max(1e-9, SeamGeometryConfig.inlierDistance)).clamp(
      0.0,
      1.0,
    );

/// 展开评分：沿射线展开（m²，方差）归一到 [0,1]，作为置信项。
double spreadScore(double variance) =>
    (variance / math.max(1e-9, SeamGeometryConfig.minSideSpread * 4)).clamp(
      0.0,
      1.0,
    );
