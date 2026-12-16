import 'dart:math' as math;

import 'package:zipliner_client/features/seam/seam_analyzer.dart';

import 'seam_geometry_config.dart';
import 'seam_geometry_math.dart';
import 'seam_geometry_planes.dart';
import 'seam_geometry_points.dart';
import 'seam_geometry_rules.dart';
import 'seam_geometry_stability.dart';
import 'seam_geometry_types.dart';

/// 对一个缝段（可由多个范围合并而成）做完整拟合，返回最优模型候选；
/// 轴线不可信，或候选的任何一面 ≤45°（平台，面无效）时返回 null——
/// 缝线倾角本身没有 45° 下限。
///
/// [directionSuspects] 是流式切分阶段被方向启发式排除的嫌疑样本：先用
/// 未排除点拟合岩壁模型，嫌疑样本垂距在
/// [SeamGeometryConfig.residualThreshold] 内的回纳（正常的两面间横向摆
/// 动），仍偏离的保持排除（真离群/换缝）。复核先于最少采样门槛执行，
/// 门槛按回纳后的最终有效采样数判定——否则剩余点不足时提前退出，岩壁
/// 模型无从拟合、嫌疑永不复核。
///
/// [probe] 非空时收集各候选的诊断（见 [SeamSegmentProbe]），只读不写
/// 拟合状态，不影响选择。
SeamFitCandidate? fitSegmentRanges(
  List<SeamPositionSample> samples,
  List<int> effective,
  List<(int, int)> ranges,
  Set<int> excluded, [
  Set<int> directionSuspects = const {},
  SeamSegmentProbe? probe,
]) {
  if (ranges.isEmpty) {
    probe?.note = 'ranges empty';
    return null;
  }
  var fitExcluded = excluded;
  var pts = pointsInRanges(
    samples,
    effective,
    ranges,
    fitExcluded,
    ranges.first.$1,
  );
  var timesInSeconds = elapsedInSeconds(
    samples,
    effective,
    ranges,
    fitExcluded,
  );
  // ---- 方向嫌疑复核（打断「严进→无模型→方向排除→更难进」的恶性循环）----
  // 无岩壁模型时被方向启发式排除的样本多为两面间正常横向摆动：按剩余
  // 点拟合出的岩壁模型复核，垂距达标的回纳参与拟合。复核必须先于下面
  // 的最少采样门槛：18 条中 4 条被误判（正常横向摆动）时剩余 14 < 15，
  // 若先过门槛会在此提前退出——岩壁模型无从拟合、嫌疑永不复核，浅缝
  // 大横向摆动整段漏检。门槛按复核回纳后的最终有效采样数执行。
  final pendingSuspects = {
    for (final k in directionSuspects)
      if (excluded.contains(k)) k,
  };
  if (pendingSuspects.isNotEmpty) {
    final reincluded = reincludeDirectionSuspects(
      samples,
      effective,
      ranges,
      pts,
      pendingSuspects,
    );
    if (reincluded.isNotEmpty) {
      fitExcluded = {...excluded}..removeAll(reincluded);
      pts = pointsInRanges(
        samples,
        effective,
        ranges,
        fitExcluded,
        ranges.first.$1,
      );
      timesInSeconds = elapsedInSeconds(
        samples,
        effective,
        ranges,
        fitExcluded,
      );
    }
  }

  if (pts.length < SeamGeometryConfig.minSegmentSamples) {
    // 采样不足（打点切出的短段 / 离群剔除后剩余不足）：记录实际有效采样
    // 数与结构化原因——「未拟合」的机器可读原因不能只靠文案区分。
    // effectiveSamples 是嫌疑复核后的最终有效采样数。
    probe
      ?..effectiveSamples = pts.length
      ..reason = SeamSegmentSkipReason.insufficientSamples
      ..note = 'samples ${pts.length}<${SeamGeometryConfig.minSegmentSamples}';
    return null;
  }
  probe?.effectiveSamples = pts.length;

  // ---- 轴线候选：两壁交线为主，时间趋势兜底 ----
  final axes = <(List<double>, String)>[];
  // 入口一（两壁交线，主）：双壁证据充分（两面联合拟合成功、法向叉积
  // 足够）时交线即缝轴——它由两面几何直接决定，不受爬升分量大小影响。
  // 弱第二面也进入联合优化（展开检查只在优化后作置信条件），好坏由下
  // 一节的实际残差竞争决定。
  final walls = fitTwoPlanes(pts, ranges.first.$1, relaxed: true);
  if (walls != null) {
    final cross = cross3(
      walls.first.normal.toList(),
      walls.second.normal.toList(),
    );
    // 交线轴入口保留 [SeamGeometryConfig.minAxisCross] 门槛：近平行两面
    // （浅开口）的法向叉积方向误差被 1/sin(夹角) 放大，倾斜截面会把表观
    // 开口放大（实测 0.5° 平行墙被放大到 1.5°），把平行缝误判成浅 V。
    // 浅开口的交点由截面路径（[intersect2d] 的平行退化下限 + 两面可分
    // 辨性）判定。
    if (norm3(cross) >= SeamGeometryConfig.minAxisCross) {
      axes.add((normalized3(cross), 'wallsCross'));
    }
  }
  // 入口二（时间趋势，兜底）：坐标随时间的整体变化（Theil–Sen）估计
  // 爬升方向；浅缝的空间 PCA 第一主分量可能是横向，不能直接用。轴线偏
  // 出两面时截面被斜切、开口失真，实际残差会让位于交线轴。
  final trend = estimateTrendByElapsed(pts, timesInSeconds);
  if (trend != null) {
    axes.add((trend, 'timeTrend'));
  }
  // 入口三（共面轨迹法向）：极慢浅缝的爬升分量极小，两面轨迹共面、点云
  // 被单一平面吸收，两面本身无法从点云分辨；两面方向都与缝轴垂直时该平
  // 面法向即缝轴。面内须呈两条成 V 的相交射线（排除单面墙与贴死缝）。
  final planar = ransacPlane(pts, ranges.first.$1 + 2);
  if (planar != null &&
      planar.inliers.length >=
          pts.length * SeamGeometryConfig.minInlierFraction &&
      hasTwoFaceStructure(planar, pts, ranges.first.$1)) {
    axes.add((planar.normal.toList(), 'planarNormal'));
  }
  if (axes.isEmpty) {
    probe?.note = 'no axis candidate';
    return null;
  }

  // ---- 模型竞争，全局择优 ----
  SeamFitCandidate? best;
  // 双壁证据直接成候选：两平面联合拟合的结果本身就是完整的双面模型
  // （交线为轴、法向定面坡度与夹角），不经过截面 V 形搜索——小子集、
  // 弱第二面下比 2D 射线搜索稳健得多，与各轴线候选按实际残差同台竞争。
  if (walls != null) {
    final direct = fitDualPlanesCandidate(
      pts,
      walls,
      probe: probe?.beginCandidate(
        axis: 'wallsCross',
        model: 'dualDirect',
        fitType: SeamFitType.dualFace,
      ),
    );
    if (direct != null) {
      best = direct;
    }
  } else {
    probe
        ?.beginCandidate(
          axis: 'wallsCross',
          model: 'dualDirect',
          fitType: SeamFitType.dualFace,
        )
        .reject('two-plane fit failed');
  }
  for (final (raw, axisSource) in axes) {
    // 轴线规范化为朝上（攀爬方向），左右判定与截面基依赖此约定。
    final axis = raw[1] < 0 ? [-raw[0], -raw[1], -raw[2]] : raw;
    final candidate = fitCrossSection(
      pts,
      axis,
      ranges.first.$1,
      probe: probe,
      axisTag: axisSource,
    );
    if (candidate == null) continue;
    if (best == null || candidate.score > best.score) {
      best = candidate;
    }
  }
  if (best == null) {
    probe?.note = 'no candidate passed gates';
    return null;
  }
  if (probe != null) {
    for (final entry in probe.candidates) {
      if (identical(entry.result, best)) {
        entry.selected = true;
      }
    }
  }
  return best;
}

/// 采样到段内岩壁模型（相对段首坐标）的最小垂距：优先两壁模型，无两壁
/// 时退回单平面（两面拟合不成时仍能复核明显贴合的嫌疑样本）。
double sampleWallDistance(
  SeamPositionSample sample,
  SeamPositionSample origin,
  TwoPlaneFit? walls,
  SeamPlane? plane,
) {
  final p = [
    sample.x - origin.x,
    sample.height - origin.height,
    sample.z - origin.z,
  ];
  final pair = walls;
  if (pair != null) {
    return math.min(
      pointPlaneDistance(p, pair.first.centroid, pair.first.normal),
      pointPlaneDistance(p, pair.second.centroid, pair.second.normal),
    );
  }
  final single = plane;
  if (single != null) {
    return pointPlaneDistance(p, single.centroid, single.normal);
  }
  return double.infinity;
}

/// 方向嫌疑复核（回纳）：无岩壁模型时被方向启发式排除的样本多为两面间
/// 正常横向摆动——按剩余点（[pts]）拟合出的岩壁模型复核，垂距在
/// [SeamGeometryConfig.residualThreshold] 内的回纳参与拟合。返回应回纳的
/// 嫌疑样本下标集合（可能为空；岩壁模型拟合不出时为空）。流式切分阶段
/// 的嫌疑标记见 [detectSegments]；复核在段拟合入口执行，故与本文件同处。
Set<int> reincludeDirectionSuspects(
  List<SeamPositionSample> samples,
  List<int> effective,
  List<(int, int)> ranges,
  List<List<double>> pts,
  Set<int> pendingSuspects,
) {
  final origin = samples[effective[ranges.first.$1]];
  final judgeWalls = fitTwoPlanes(pts, ranges.first.$1, relaxed: true);
  final judgePlane = judgeWalls == null
      ? ransacPlane(pts, ranges.first.$1, requirePlanar: false)
      : null;
  if (judgeWalls == null && judgePlane == null) {
    return {};
  }
  return {
    for (final k in pendingSuspects)
      if (sampleWallDistance(
            samples[effective[k]],
            origin,
            judgeWalls,
            judgePlane,
          ) <=
          SeamGeometryConfig.residualThreshold)
        k,
  };
}

/// 双壁直接候选：由两平面联合拟合的结果还原全部四项属性。
///
/// 轴线 = 两面法向的交线方向；缝倾角 = 轴线与水平面夹角；两面坡度 = 各
/// 自法向的倾角；岩缝夹角 = 统一朝向玩家一侧（V 内）后两面法向的夹角
/// （= 180° − 截面开口角）。左右面按截面内「玩家均值 → 顶点」的朝向判定，
/// 与 2D 截面候选同一约定。结构门禁（交线强度、两面置信、覆盖率）挡住
/// 单面/贴死/近共面的误拟合，模型取舍仍由实际残差竞争决定。
SeamFitCandidate? fitDualPlanesCandidate(
  List<List<double>> pts,
  TwoPlaneFit walls, {
  SeamCandidateProbe? probe,
}) {
  final plane1 = walls.first;
  final plane2 = walls.second;
  final inliers1 = walls.inliersFirst;
  final inliers2 = walls.inliersSecond;
  if (inliers1.length < SeamGeometryConfig.minSidePoints ||
      inliers2.length < SeamGeometryConfig.minSidePoints) {
    probe
      ?..gate('sidePoints>=${SeamGeometryConfig.minSidePoints}', false)
      ..reject(
        'side points ${inliers1.length}/${inliers2.length}'
        '<${SeamGeometryConfig.minSidePoints}',
      );
    return null;
  }
  probe?.gate('sidePoints>=${SeamGeometryConfig.minSidePoints}', true);
  final normal1 = plane1.normal.toList();
  final normal2 = plane2.normal.toList();
  final cross = cross3(normal1, normal2);
  if (norm3(cross) < SeamGeometryConfig.minAxisCross) {
    probe
      ?..gate('axisCross>=${SeamGeometryConfig.minAxisCross}', false)
      ..reject(
        'axis cross ${norm3(cross).toStringAsFixed(3)}'
        '<${SeamGeometryConfig.minAxisCross}',
      ); // 近共面/近平行：交线不可信
    return null;
  }
  probe?.gate('axisCross>=${SeamGeometryConfig.minAxisCross}', true);
  var axis = normalized3(cross);
  if (axis[1] < 0) axis = [-axis[0], -axis[1], -axis[2]];
  final axisInclinationDeg = seamAxisInclinationDeg(axis);
  // 缝线倾角没有 45° 下限（产品裁定按面判定；两面陡壁可以形成很浅的
  // 缝线），面倾角门槛由[fitSegmentRanges]对最终候选统一执行。

  // 截面基与顶点（缝线在截面上的投影），用于左右判定。
  final basis = sectionBasis(axis);
  if (basis == null) {
    probe
      ?..gate('sectionBasis', false)
      ..reject('section basis degenerate (axis parallel to reference)');
    return null;
  }
  probe?.gate('sectionBasis', true);
  final (e1, e2) = basis;
  final vertex2d = seamVertex2d(plane1, plane2, e1, e2);
  if (vertex2d == null) {
    probe
      ?..gate('sectionVertex', false)
      ..reject('section vertex unresolved (near-parallel planes)');
    return null;
  }
  probe?.gate('sectionVertex', true);
  final pts2d = [
    for (final p in pts) [dot3(p, e1), dot3(p, e2)],
  ];

  // 玩家位置 = 截面点云均值（V 内），朝向 = 指向顶点；左 = 上(轴线) × 朝向。
  var meanU = 0.0, meanV = 0.0;
  for (final p in pts2d) {
    meanU += p[0];
    meanV += p[1];
  }
  meanU /= pts2d.length;
  meanV /= pts2d.length;
  final facing2d = [vertex2d[0] - meanU, vertex2d[1] - meanV];
  if (norm2(facing2d) < 1e-6) {
    probe
      ?..gate('facing', false)
      ..reject('player facing unresolved (mean at vertex)');
    return null;
  }
  probe?.gate('facing', true);
  final left2d = [-facing2d[1], facing2d[0]];
  final dirA = meanDirectionFromVertex2d(pts2d, vertex2d, inliers1);
  final dirB = meanDirectionFromVertex2d(pts2d, vertex2d, inliers2);
  var sideLeft = inliers1;
  var sideRight = inliers2;
  var normalLeft = normal1;
  var normalRight = normal2;
  if (dot2(dirB, left2d) > dot2(dirA, left2d)) {
    sideLeft = inliers2;
    sideRight = inliers1;
    normalLeft = normal2;
    normalRight = normal1;
  }

  // 法向统一朝向玩家一侧（V 内）；两个夹角由朝向后的法向量计算。
  var mean3d = [0.0, 0.0, 0.0];
  for (final p in pts) {
    mean3d[0] += p[0];
    mean3d[1] += p[1];
    mean3d[2] += p[2];
  }
  mean3d = scaled3(mean3d, 1 / pts.length);
  final oriented1 = normalToward(plane1, mean3d);
  final oriented2 = normalToward(plane2, mean3d);
  final (dihedralDeg, planViewDeg) = seamAnglesFromNormals(
    oriented1,
    oriented2,
  );
  // 面倾角门槛：任何一面 ≤45° 即平台（产品裁定按面判定），该候选无效。
  final faceLeft = faceInclinationDeg(normalLeft);
  final faceRight = faceInclinationDeg(normalRight);
  if (!isFaceSeamable(faceLeft) || !isFaceSeamable(faceRight)) {
    probe
      ?..gate('face>${SeamGeometryConfig.minFaceInclinationDeg}°', false)
      ..reject(
        'face ${math.min(faceLeft, faceRight).toStringAsFixed(1)}°'
        '≤${SeamGeometryConfig.minFaceInclinationDeg}°',
      );
    return null;
  }
  probe?.gate('face>${SeamGeometryConfig.minFaceInclinationDeg}°', true);

  final coverage = (inliers1.length + inliers2.length) / pts.length;
  probe
    ?..coverage = coverage
    ..gate(
      'coverage>=${SeamGeometryConfig.minInlierFraction}',
      hasSufficientCoverage(coverage),
    );
  if (!hasSufficientCoverage(coverage)) {
    probe?.reject(
      'coverage ${coverage.toStringAsFixed(3)}'
      '<${SeamGeometryConfig.minInlierFraction}',
    );
    return null;
  }
  // 时间稳定性门：与 2D 路径同一口径（覆盖率 + 指派重拟 + 一致性），
  // 否则几何随时间变化的双面拟合会被直接候选放行。
  final stabilityIssue = dualPlaneStabilityIssue(
    pts2d,
    axis,
    e1,
    e2,
    plane1,
    plane2,
    inliers1,
    inliers2,
    vertex2d,
  );
  probe
    ?..stable = (stabilityIssue == null)
    ..gate('stable', stabilityIssue == null);
  if (stabilityIssue != null) {
    probe?.reject('unstable: $stabilityIssue');
    return null;
  }
  final residual = robustTwoPlaneLoss(pts, plane1, plane2);
  final spread = math.min(
    alongAxisSpread(pts, axis, inliers1),
    alongAxisSpread(pts, axis, inliers2),
  );
  final timeOk = bothSidesRecurInTime(pts.length, sideLeft, sideRight);
  probe
    ?..residual = residual
    ..timeRecur = timeOk;
  final score =
      coverage * 3 +
      residualScore(residual) +
      spreadScore(spread) +
      (timeOk ? 1.0 : 0.0);
  probe?.score = score;
  final candidate = SeamFitCandidate(
    fitType: SeamFitType.dualFace,
    leftFaceInclinationDeg: faceLeft,
    rightFaceInclinationDeg: faceRight,
    seamDihedralAngleDeg: dihedralDeg,
    seamPlanViewAngleDeg: planViewDeg,
    seamInclinationDeg: axisInclinationDeg,
    score: score,
    coverage: coverage,
  );
  probe?.result = candidate;
  return candidate;
}

/// 由统一朝向人物侧的两面法向量计算两个夹角（均为开口角的补角，数值
/// 越大缝越深）：二面角用法向量的完整 XYZ 夹角；俯视角把法向量去掉 Y
/// 分量重新归一化后计算（水平截面开口角的补角）。轴线竖直时两面法向
/// 本就水平，两者相等。
(double, double) seamAnglesFromNormals(
  List<double> normalLeft,
  List<double> normalRight,
) {
  final dihedral = radiansToDegrees(
    math.acos(dot3(normalLeft, normalRight).clamp(-1.0, 1.0)),
  );
  final leftH = horizontalized(normalLeft);
  final rightH = horizontalized(normalRight);
  final planView = leftH == null || rightH == null
      ? dihedral
      : radiansToDegrees(math.acos(dot3(leftH, rightH).clamp(-1.0, 1.0)));
  return (dihedral, planView);
}

/// 法向量去掉 Y 分量重新归一化（水平投影）；法向量近竖直（水平面）
/// 时投影退化，返回 null。
List<double>? horizontalized(List<double> normal) {
  final horizontal = [normal[0], 0.0, normal[2]];
  final length = norm3(horizontal);
  if (length < 1e-6) return null;
  return [horizontal[0] / length, 0.0, horizontal[2] / length];
}

/// 缝线（两面交线）在截面（过原点、法向 [axis]，基 [e1]/[e2]）上的投影
/// 点：解 2×2 线性方程组 n_i·p = n_i·c_i。行列式 = (n1×n2)·axis，交线
/// 强度达标时非零。
List<double>? seamVertex2d(
  SeamPlane plane1,
  SeamPlane plane2,
  List<double> e1,
  List<double> e2,
) {
  final normal1 = plane1.normal.toList();
  final normal2 = plane2.normal.toList();
  final centroid1 = plane1.centroid.toList();
  final centroid2 = plane2.centroid.toList();
  final a11 = dot3(normal1, e1);
  final a12 = dot3(normal1, e2);
  final a21 = dot3(normal2, e1);
  final a22 = dot3(normal2, e2);
  final det = a11 * a22 - a12 * a21;
  if (det.abs() < 1e-9) return null;
  final b1 = dot3(normal1, centroid1);
  final b2 = dot3(normal2, centroid2);
  return [(b1 * a22 - b2 * a12) / det, (a11 * b2 - a21 * b1) / det];
}

/// 法向统一朝向 [target] 一侧后的单位法向量。
List<double> normalToward(SeamPlane plane, List<double> target) {
  final centroid = plane.centroid.toList();
  final normal = plane.normal.toList();
  final d = dot3(sub3(target, centroid), normal);
  return d >= 0 ? normal : scaled3(normal, -1.0);
}

/// 截面内点相对顶点的平均方向（单位向量）。
List<double> meanDirectionFromVertex2d(
  List<List<double>> pts2d,
  List<double> vertex,
  List<int> inliers,
) {
  var u = 0.0, v = 0.0;
  for (final k in inliers) {
    u += pts2d[k][0] - vertex[0];
    v += pts2d[k][1] - vertex[1];
  }
  final length = math.sqrt(u * u + v * v);
  if (length < 1e-9) return [1.0, 0.0];
  return [u / length, v / length];
}

/// 全点稳健残差（双平面模型）：每点到最近平面的距离截断后取均值。
double robustTwoPlaneLoss(
  List<List<double>> pts,
  SeamPlane plane1,
  SeamPlane plane2,
) {
  var total = 0.0;
  for (final p in pts) {
    final d = math.min(
      pointPlaneDistance(p, plane1.centroid, plane1.normal),
      pointPlaneDistance(p, plane2.centroid, plane2.normal),
    );
    total += math.min(d, SeamGeometryConfig.inlierDistance);
  }
  return total / math.max(1, pts.length);
}

/// 侧内点沿轴线方向的展开（方差）。
double alongAxisSpread(
  List<List<double>> pts,
  List<double> axis,
  List<int> inliers,
) {
  var mean = 0.0;
  for (final k in inliers) {
    mean += dot3(pts[k], axis);
  }
  mean /= math.max(1, inliers.length);
  var variance = 0.0;
  for (final k in inliers) {
    final along = dot3(pts[k], axis);
    variance += (along - mean) * (along - mean);
  }
  return variance / math.max(1, inliers.length);
}

/// 共面点云的面内结构是否为两条成 V 的相交射线（极慢浅缝的两面轨迹）。
/// 单面墙的面内只有一条轨迹线（或与摆动带近平行），贴死缝集中一点，
/// 都不满足。
bool hasTwoFaceStructure(SeamPlane plane, List<List<double>> points, int seed) {
  final inliers = plane.inliers;
  if (inliers.length < 2 * SeamGeometryConfig.minSidePoints) return false;
  final basis = sectionBasis(plane.normal.toList());
  if (basis == null) return false;
  final (e1, e2) = basis;
  final pts2d = [
    for (final k in inliers) [dot3(points[k], e1), dot3(points[k], e2)],
  ];
  final v = fitV2d(pts2d, seed);
  if (v == null || v.parallel) return false;
  final angle = radiansToDegrees(
    math.acos(v.lineA.dir.dot(v.lineB.dir).clamp(-1.0, 1.0)),
  );
  return angle >= 30 && angle <= 150;
}

/// 坐标随时间的整体变化方向（Theil–Sen 稳健斜率）。无位移返回 null。
/// 最小二乘会被横向摆动在有限窗口内的线性漂移带偏（摆动与采样序号相关），
/// 成对斜率中位数对这种漂移稳健。成对斜率按实际时间戳差计——采样去重、
/// 离群剔除与暂停后，采样序号不再近似等于时间。
List<double>? estimateTrendByElapsed(
  List<List<double>> pts,
  List<double> timesInSeconds,
) {
  if (pts.length < 2) return null;
  // 子采样控制 O(n²) 成对斜率的规模。
  const maxSamples = 160;
  final step = pts.length <= maxSamples ? 1 : (pts.length / maxSamples).ceil();
  final idx = <int>[for (var k = 0; k < pts.length; k += step) k];
  if (idx.last != pts.length - 1) idx.add(pts.length - 1);
  final slopes = List.generate(3, (_) => <double>[]);
  for (var a = 0; a < idx.length; a++) {
    for (var b = a + 1; b < idx.length; b++) {
      final dt = timesInSeconds[idx[b]] - timesInSeconds[idx[a]];
      if (dt <= 0) continue;
      for (var c = 0; c < 3; c++) {
        slopes[c].add((pts[idx[b]][c] - pts[idx[a]][c]) / dt);
      }
    }
  }
  // 全部采样同一时间戳（dt 全为 0）时没有任何成对斜率，方向不可估计。
  if (slopes[0].isEmpty) return null;
  final direction = [for (var c = 0; c < 3; c++) medianOf(slopes[c])];
  if (norm3(direction) < 1e-9) return null;
  return normalized3(direction);
}

/// 把坐标投影到垂直于 [axis] 的截面，分类点云并拟合模型，返回最优候选。
SeamFitCandidate? fitCrossSection(
  List<List<double>> pts,
  List<double> axis,
  int seed, {
  SeamSegmentProbe? probe,
  required String axisTag,
}) {
  // 截面正交基：e1 取参考方向在截面内的投影（参考方向与轴线近平时换
  // 备用方向），e2 = axis × e1，保证 e1 × e2 = axis（右手系）。
  final basis = sectionBasis(axis);
  if (basis == null) return null;
  final (e1, e2) = basis;
  final pts2d = [
    for (final p in pts) [dot3(p, e1), dot3(p, e2)],
  ];

  // 双面 V 形联合拟合：实际尝试后再按可信度判断，不做 PCA 预过滤——
  // 开口越大的浅缝 λ2/λ1 越小，预过滤会把最好的双面缝滤掉。
  final v = fitV2d(pts2d, seed);
  final candidates = <SeamFitCandidate>[];
  if (v != null) {
    final candidate = v.parallel
        ? fitParallelFaces(
            pts,
            pts2d,
            axis,
            e1,
            e2,
            v.lineA,
            v.lineB,
            v.inliersA,
            v.inliersB,
            seed,
            probe: probe?.beginCandidate(
              axis: axisTag,
              model: 'dualParallel',
              fitType: SeamFitType.dualFace,
            ),
          )
        : fitIntersectingFaces(
            pts,
            pts2d,
            axis,
            e1,
            e2,
            v.lineA,
            v.lineB,
            v.inliersA,
            v.inliersB,
            seed,
            probe: probe?.beginCandidate(
              axis: axisTag,
              model: 'dualV',
              fitType: SeamFitType.dualFace,
            ),
          );
    if (candidate != null) candidates.add(candidate);
  } else {
    probe
        ?.beginCandidate(
          axis: axisTag,
          model: 'dualV',
          fitType: SeamFitType.dualFace,
        )
        .reject('no two-line structure (RANSAC)');
  }
  // 单平面与直线模型同台公平竞争（都实际拟合、都用实际残差评分）。
  final single = fitSinglePlane(
    pts,
    axis,
    seed,
    probe: probe?.beginCandidate(
      axis: axisTag,
      model: 'single',
      fitType: SeamFitType.singleFace,
    ),
  );
  if (single != null) candidates.add(single);
  final line = fitAxisOnly(
    pts2d,
    axis,
    probe: probe?.beginCandidate(
      axis: axisTag,
      model: 'axisOnly',
      fitType: SeamFitType.axisOnly,
    ),
  );
  if (line != null) candidates.add(line);
  if (candidates.isEmpty) return null;
  var best = candidates.first;
  for (final candidate in candidates.skip(1)) {
    if (candidate.score > best.score) best = candidate;
  }
  return best;
}

/// 双面 V 形候选：由截面两射线还原三维面，计算四项属性与竞争得分。
SeamFitCandidate? fitIntersectingFaces(
  List<List<double>> pts,
  List<List<double>> pts2d,
  List<double> axis,
  List<double> e1,
  List<double> e2,
  SeamLine2d lineA,
  SeamLine2d lineB,
  List<int> sideA,
  List<int> sideB,
  int seed, {
  SeamCandidateProbe? probe,
}) {
  if (sideA.length < SeamGeometryConfig.minSidePoints ||
      sideB.length < SeamGeometryConfig.minSidePoints) {
    probe
      ?..gate('sidePoints>=${SeamGeometryConfig.minSidePoints}', false)
      ..reject(
        'side points ${sideA.length}/${sideB.length}'
        '<${SeamGeometryConfig.minSidePoints}',
      );
    return null;
  }
  probe?.gate('sidePoints>=${SeamGeometryConfig.minSidePoints}', true);
  // 每侧沿射线的展开（方差）。
  final spreadA = alongRaySpread(pts2d, lineA, sideA);
  final spreadB = alongRaySpread(pts2d, lineB, sideB);
  if (spreadA < SeamGeometryConfig.minSideSpreadConfidence ||
      spreadB < SeamGeometryConfig.minSideSpreadConfidence) {
    probe
      ?..gate(
        'sideSpread>=${SeamGeometryConfig.minSideSpreadConfidence}',
        false,
      )
      ..reject(
        'side spread ${math.min(spreadA, spreadB).toStringAsFixed(4)}'
        '<${SeamGeometryConfig.minSideSpreadConfidence}',
      );
    return null;
  }
  probe?.gate(
    'sideSpread>=${SeamGeometryConfig.minSideSpreadConfidence}',
    true,
  );
  // 两面可分辨性：两条重合/交叠的迹线是单面或贴死缝，不是两面。该
  // 检查只用于「窄开口」候选（定向后两射线同向、夹角小于
  // [SeamGeometryConfig.nearParallelRayAngleDeg]——交点落在数据区外远处，
  // 交点位置误差被 1/sin(开口) 放大）：此时仅当两条迹线在数据区内确有
  // 结构性分离才可信。宽开口（两射线反向或夹角大）的交点落在数据区内
  // 或附近，由几何直接确定，不再要求沿墙 0.1/sin(θ) 的分离（3° 开口需
  // 要 1.9m、5° 需要1.15m，对正常缝过苛）——改由残差、覆盖率与重拟合
  // 稳定性判定。
  final rayAngleDeg = radiansToDegrees(
    math.acos(lineA.dir.dot(lineB.dir).clamp(-1.0, 1.0)),
  );
  final separationApplies =
      rayAngleDeg < SeamGeometryConfig.nearParallelRayAngleDeg;
  final separationOk =
      !separationApplies ||
      (maxLineDistance(pts2d, sideA, lineB) >=
              SeamGeometryConfig.minParallelSeparation &&
          maxLineDistance(pts2d, sideB, lineA) >=
              SeamGeometryConfig.minParallelSeparation);
  probe?.gate(
    'separation>=${SeamGeometryConfig.minParallelSeparation}',
    separationOk,
  );
  if (!separationOk) {
    probe?.reject(
      'parallel separation '
      '${math.min(maxLineDistance(pts2d, sideA, lineB), maxLineDistance(pts2d, sideB, lineA)).toStringAsFixed(3)}'
      '<${SeamGeometryConfig.minParallelSeparation}',
    );
    return null;
  }

  // 射线方向映射回三维：面 = span{axis, ray3d}，法向量 = axis × ray3d。
  final rayA3d = normalized3([
    lineA.dir.x * e1[0] + lineA.dir.y * e2[0],
    lineA.dir.x * e1[1] + lineA.dir.y * e2[1],
    lineA.dir.x * e1[2] + lineA.dir.y * e2[2],
  ]);
  final rayB3d = normalized3([
    lineB.dir.x * e1[0] + lineB.dir.y * e2[0],
    lineB.dir.x * e1[1] + lineB.dir.y * e2[1],
    lineB.dir.x * e1[2] + lineB.dir.y * e2[2],
  ]);
  final normalA = normalized3(cross3(axis, rayA3d));
  final normalB = normalized3(cross3(axis, rayB3d));
  final inclinationA = faceInclinationDeg(normalA);
  final inclinationB = faceInclinationDeg(normalB);
  // 面倾角门槛：任何一面 ≤45° 即平台（产品裁定按面判定），该候选无效。
  if (!isFaceSeamable(inclinationA) || !isFaceSeamable(inclinationB)) {
    probe
      ?..gate('face>${SeamGeometryConfig.minFaceInclinationDeg}°', false)
      ..reject(
        'face ${math.min(inclinationA, inclinationB).toStringAsFixed(1)}°'
        '≤${SeamGeometryConfig.minFaceInclinationDeg}°',
      );
    return null;
  }
  probe?.gate('face>${SeamGeometryConfig.minFaceInclinationDeg}°', true);

  // 缝倾角 = 轴线与水平面夹角。
  final axisInclinationDeg = seamAxisInclinationDeg(axis);

  // 玩家位置 = 截面点云均值（位于 V 内），朝向 = 指向顶点；左 = 上(轴线) × 朝向。
  var meanU = 0.0, meanV = 0.0;
  for (final p in pts2d) {
    meanU += p[0];
    meanV += p[1];
  }
  meanU /= pts2d.length;
  meanV /= pts2d.length;
  final facing2d = [lineA.point.x - meanU, lineA.point.y - meanV];
  if (norm2(facing2d) < 1e-6) {
    probe
      ?..gate('facing', false)
      ..reject('player facing unresolved (mean at vertex)');
    return null;
  }
  probe?.gate('facing', true);
  // 左方向在截面内 = 上(轴线) × 朝向：axis × (fu·e1 + fv·e2)
  //   = fu·e2 − fv·e1 → 截面坐标 (−fv, fu)。
  final left2d = [-facing2d[1], facing2d[0]];
  // 每侧内点相对顶点的平均方向，与左方向比较定左右。
  final dirA = meanDirectionFromVertex(pts2d, lineA, sideA);
  final dirB = meanDirectionFromVertex(pts2d, lineB, sideB);
  var inclinationLeft = inclinationA;
  var inclinationRight = inclinationB;
  var sideLeft = sideA;
  var sideRight = sideB;
  if (dot2(dirB, left2d) > dot2(dirA, left2d)) {
    inclinationLeft = inclinationB;
    inclinationRight = inclinationA;
    sideLeft = sideB;
    sideRight = sideA;
  }

  final coverage = (sideA.length + sideB.length) / pts.length;
  probe
    ?..coverage = coverage
    ..gate(
      'coverage>=${SeamGeometryConfig.minInlierFraction}',
      hasSufficientCoverage(coverage),
    );
  // 两个夹角由统一朝向人物侧的两面法向量计算（补角定义，数值越大缝
  // 越深）：法向量 = axis × ray，朝向按「顶点 → 玩家均值」定符号。
  final vertex2d = intersect2d(lineA, lineB);
  var mean3d = [0.0, 0.0, 0.0];
  for (final p in pts) {
    mean3d[0] += p[0];
    mean3d[1] += p[1];
    mean3d[2] += p[2];
  }
  mean3d = scaled3(mean3d, 1 / pts.length);
  final normalLeft = orientedTowardPlayer(normalA, vertex2d, mean3d, e1, e2);
  final normalRight = orientedTowardPlayer(normalB, vertex2d, mean3d, e1, e2);
  final (dihedralDeg, planViewDeg) = seamAnglesFromNormals(
    normalLeft,
    normalRight,
  );
  // 稳健残差：全部截面点到最近射线的距离截断后取均值。模型选择由实际
  // 残差决定——离群墙的点既不被无限放大（截断）也不被无视（仍计入），
  // 贴合多数点的模型胜出。
  final residual = robustTwoRayLoss(pts2d, lineA, lineB);
  final timeOk = bothSidesRecurInTime(pts2d.length, sideLeft, sideRight);
  probe?.timeRecur = timeOk;
  final stabilityIssue = twoFaceStabilityIssue(
    pts2d,
    axis,
    e1,
    e2,
    lineA,
    lineB,
    sideA,
    sideB,
  );
  probe
    ?..stable = (stabilityIssue == null)
    ..gate('stable', stabilityIssue == null);
  // 双面可信度硬门禁：覆盖率/稳定性不达标不得作为最终结果返回（防止
  // 点按缝被硬拟合成双面）。
  if (!hasSufficientCoverage(coverage)) {
    probe?.reject(
      'coverage ${coverage.toStringAsFixed(3)}'
      '<${SeamGeometryConfig.minInlierFraction}',
    );
    return null;
  }
  if (stabilityIssue != null) {
    probe?.reject('unstable: $stabilityIssue');
    return null;
  }

  probe?.residual = residual;
  final score =
      coverage * 3 +
      residualScore(residual) +
      spreadScore(math.min(spreadA, spreadB)) +
      (timeOk ? 1.0 : 0.0);
  probe?.score = score;
  final candidate = SeamFitCandidate(
    fitType: SeamFitType.dualFace,
    leftFaceInclinationDeg: inclinationLeft,
    rightFaceInclinationDeg: inclinationRight,
    seamDihedralAngleDeg: dihedralDeg,
    seamPlanViewAngleDeg: planViewDeg,
    seamInclinationDeg: axisInclinationDeg,
    score: score,
    coverage: coverage,
  );
  probe?.result = candidate;
  return candidate;
}

/// 把面法向量定向到玩家一侧：顶点 → 玩家均值方向与法向量同号则不动，
/// 否则取反。顶点不可得（近平行，交点在无穷远）时法向量不定向——倾角
/// 与由法向量计算的夹角在近平行下本就不依赖定向。
List<double> orientedTowardPlayer(
  List<double> normal,
  List<double>? vertex2d,
  List<double> playerMean,
  List<double> e1,
  List<double> e2,
) {
  if (vertex2d == null) return normal;
  final vertex3d = [
    vertex2d[0] * e1[0] + vertex2d[1] * e2[0],
    vertex2d[0] * e1[1] + vertex2d[1] * e2[1],
    vertex2d[0] * e1[2] + vertex2d[1] * e2[2],
  ];
  final toPlayer = sub3(playerMean, vertex3d);
  if (norm3(toPlayer) < 1e-9) return normal;
  return dot3(normal, toPlayer) >= 0 ? normal : scaled3(normal, -1.0);
}

/// 近平行两面候选：两线近平行但可确认是两面（有分离度）→ 夹角 0°。
SeamFitCandidate? fitParallelFaces(
  List<List<double>> pts,
  List<List<double>> pts2d,
  List<double> axis,
  List<double> e1,
  List<double> e2,
  SeamLine2d lineA,
  SeamLine2d lineB,
  List<int> sideA,
  List<int> sideB,
  int seed, {
  SeamCandidateProbe? probe,
}) {
  if (sideA.length < SeamGeometryConfig.minSidePoints ||
      sideB.length < SeamGeometryConfig.minSidePoints) {
    probe
      ?..gate('sidePoints>=${SeamGeometryConfig.minSidePoints}', false)
      ..reject(
        'side points ${sideA.length}/${sideB.length}'
        '<${SeamGeometryConfig.minSidePoints}',
      );
    return null;
  }
  probe?.gate('sidePoints>=${SeamGeometryConfig.minSidePoints}', true);
  // 两线须有分离度才确认是两面（同一条线是单面/贴死缝，不在此列）。
  final separation = lineDistance(lineB.point.toList(), lineA);
  if (separation < SeamGeometryConfig.minParallelSeparation) {
    probe
      ?..gate('separation>=${SeamGeometryConfig.minParallelSeparation}', false)
      ..reject(
        'parallel separation ${separation.toStringAsFixed(3)}'
        '<${SeamGeometryConfig.minParallelSeparation}',
      );
    return null;
  }
  probe?.gate('separation>=${SeamGeometryConfig.minParallelSeparation}', true);
  final coverage = (sideA.length + sideB.length) / pts.length;
  probe
    ?..coverage = coverage
    ..gate(
      'coverage>=${SeamGeometryConfig.minInlierFraction}',
      hasSufficientCoverage(coverage),
    );
  if (!hasSufficientCoverage(coverage)) {
    probe?.reject(
      'coverage ${coverage.toStringAsFixed(3)}'
      '<${SeamGeometryConfig.minInlierFraction}',
    );
    return null;
  }
  // 双面可信度硬门禁：重采样稳定性不达标不得作为最终结果返回。
  final stabilityIssue = twoFaceStabilityIssue(
    pts2d,
    axis,
    e1,
    e2,
    lineA,
    lineB,
    sideA,
    sideB,
  );
  probe
    ?..stable = (stabilityIssue == null)
    ..gate('stable', stabilityIssue == null);
  if (stabilityIssue != null) {
    probe?.reject('unstable: $stabilityIssue');
    return null;
  }
  // 射线方向映射回三维：两面近平行，法向量几乎同向，坡度取各自射线。
  final normalA = rayNormal3d(lineA, axis, e1, e2);
  final normalB = rayNormal3d(lineB, axis, e1, e2);
  final inclinationLeft = faceInclinationDeg(normalA);
  final inclinationRight = faceInclinationDeg(normalB);
  // 面倾角门槛：任何一面 ≤45° 即平台（产品裁定按面判定），该候选无效。
  if (!isFaceSeamable(inclinationLeft) || !isFaceSeamable(inclinationRight)) {
    probe
      ?..gate('face>${SeamGeometryConfig.minFaceInclinationDeg}°', false)
      ..reject(
        'face ${math.min(inclinationLeft, inclinationRight).toStringAsFixed(1)}°'
        '≤${SeamGeometryConfig.minFaceInclinationDeg}°',
      );
    return null;
  }
  probe?.gate('face>${SeamGeometryConfig.minFaceInclinationDeg}°', true);
  // 近平行两面：开口 180°，两个夹角（开口的补角）均为 0°。
  const seamDihedralAngleDeg = 0.0;
  const seamPlanViewAngleDeg = 0.0;
  final axisInclinationDeg = seamAxisInclinationDeg(axis);
  final residual = robustTwoRayLoss(pts2d, lineA, lineB);
  probe?.residual = residual;
  final score = coverage * 3 + residualScore(residual) + 0.5;
  probe?.score = score;
  final candidate = SeamFitCandidate(
    fitType: SeamFitType.dualFace,
    leftFaceInclinationDeg: inclinationLeft,
    rightFaceInclinationDeg: inclinationRight,
    seamDihedralAngleDeg: seamDihedralAngleDeg,
    seamPlanViewAngleDeg: seamPlanViewAngleDeg,
    seamInclinationDeg: axisInclinationDeg,
    score: score,
    coverage: coverage,
  );
  probe?.result = candidate;
  return candidate;
}

/// 单平面候选：角色所贴的局部墙面（点按缝），输出岩壁坡度与爬升方向
/// 坡度估计；用实际残差评分。单面无左右之分，岩壁坡度放在
/// faceInclinationDeg，不占用左面字段。
SeamFitCandidate? fitSinglePlane(
  List<List<double>> pts,
  List<double> axis,
  int seed, {
  SeamCandidateProbe? probe,
}) {
  final plane = ransacPlane(pts, seed);
  if (plane == null) {
    probe
      ?..gate('planeFit', false)
      ..reject('no plane found (RANSAC)');
    return null;
  }
  probe?.gate('planeFit', true);
  final coverage = plane.inliers.length / pts.length;
  probe
    ?..coverage = coverage
    ..gate(
      'coverage>=${SeamGeometryConfig.minInlierFraction}',
      hasSufficientCoverage(coverage),
    );
  if (!hasSufficientCoverage(coverage)) {
    probe?.reject(
      'coverage ${coverage.toStringAsFixed(3)}'
      '<${SeamGeometryConfig.minInlierFraction}',
    );
    return null;
  }
  // 稳健残差：全部点到平面距离截断后取均值——另一面墙的点作为离群被
  // 截断计入，单面模型不再靠「只看自己内点」的残差与双面模型竞争。
  final residual = robustPlaneLoss(pts, plane);
  final faceIncl = faceInclinationDeg(plane.normal.toList());
  // 面倾角门槛：所贴的墙 ≤45° 即平台（产品裁定按面判定），不是缝。
  if (!isFaceSeamable(faceIncl)) {
    probe
      ?..gate('face>${SeamGeometryConfig.minFaceInclinationDeg}°', false)
      ..reject(
        'face ${faceIncl.toStringAsFixed(1)}°'
        '≤${SeamGeometryConfig.minFaceInclinationDeg}°',
      );
    return null;
  }
  probe?.gate('face>${SeamGeometryConfig.minFaceInclinationDeg}°', true);
  final axisInclinationDeg = seamAxisInclinationDeg(axis);
  final stable = isPlaneFitStable(pts, seed);
  probe
    ?..residual = residual
    ..stable = stable;
  final score =
      coverage * 3 +
      residualScore(residual) +
      0.5 +
      (stable ? 1.0 : 0.0) -
      0.15;
  probe?.score = score;
  final candidate = SeamFitCandidate(
    fitType: SeamFitType.singleFace,
    faceInclinationDeg: faceIncl,
    seamInclinationDeg: axisInclinationDeg,
    score: score,
    coverage: coverage,
  );
  probe?.result = candidate;
  return candidate;
}

/// 直线候选：截面内点共线（贴死缝），只能给爬升方向坡度估计。
SeamFitCandidate? fitAxisOnly(
  List<List<double>> pts2d,
  List<double> axis, {
  SeamCandidateProbe? probe,
}) {
  final eigen = eigenDecomposition2d(covariance2d(pts2d));
  final lambda1 = eigen.first.$1;
  final lambda2 = eigen[1].$1;
  final ratio = lambda2 / math.max(1e-12, lambda1);
  // 截面内共线（贴死缝）或集中一点（截面不动）都走直线模型。
  final lineSpreadOk =
      !(ratio > SeamGeometryConfig.lineSpreadFraction &&
          lambda1 >= SeamGeometryConfig.minCrossSectionSpread);
  probe?.gate('lineSpread', lineSpreadOk);
  if (!lineSpreadOk) {
    probe?.reject(
      'λ2/λ1 ${ratio.toStringAsFixed(4)}'
      '>${SeamGeometryConfig.lineSpreadFraction} and λ1 '
      '${lambda1.toStringAsFixed(4)}>=${SeamGeometryConfig.minCrossSectionSpread}',
    );
    return null;
  }
  final axisInclinationDeg = seamAxisInclinationDeg(axis);
  // 轴线单独拟合不判平台（产品裁定）：贴死缝的墙面倾角未知，不按缝线
  // 倾角否决。
  final score =
      1.0 +
      (lambda1 < SeamGeometryConfig.minCrossSectionSpread
          ? 0.5
          : 1 - ratio / SeamGeometryConfig.lineSpreadFraction);
  probe
    ?..score = score
    ..coverage = 0;
  final candidate = SeamFitCandidate(
    fitType: SeamFitType.axisOnly,
    seamInclinationDeg: axisInclinationDeg,
    score: score,
    coverage: 0,
  );
  probe?.result = candidate;
  return candidate;
}

// ---- 2D V 形联合拟合 ----

/// 截面内双射线联合拟合：RANSAC 找两条直线 → 顶点 = 交线 → 射线定向 →
/// 交替指派-重拟。评分用 MSAC 式软计数（内点越近满分越高）：并列的内点
/// 数下，紧贴两簇的真 V 解会胜过把离群点硬拉进来的退化平行线对。
VShapeFit? fitV2d(List<List<double>> pts, int seed) {
  final random = math.Random(seed);
  SeamLine2d? first;
  SeamLine2d? second;
  var firstInliers = <int>[];
  var secondInliers = <int>[];
  var bestScore = -1.0;
  for (var iter = 0; iter < SeamGeometryConfig.ransacIterations; iter++) {
    final i0 = random.nextInt(pts.length);
    var i1 = random.nextInt(pts.length);
    while (i1 == i0) {
      i1 = random.nextInt(pts.length);
    }
    final line = lineThrough(pts[i0], pts[i1]);
    if (line == null) continue;
    final inliers = lineInliers(pts, line, SeamGeometryConfig.inlierDistance);
    if (inliers.length < SeamGeometryConfig.minSidePoints) continue;
    final candidate1 = refitLine2d(pts, inliers) ?? line;
    final remaining = <int>[
      for (var k = 0; k < pts.length; k++)
        if (!inliers.contains(k)) k,
    ];
    if (remaining.length < SeamGeometryConfig.minSidePoints) continue;
    SeamLine2d? best2;
    var best2Inliers = <int>[];
    var best2Count = 0;
    for (var iter2 = 0; iter2 < 12; iter2++) {
      final j0 = remaining[random.nextInt(remaining.length)];
      var j1 = remaining[random.nextInt(remaining.length)];
      while (j1 == j0) {
        j1 = random.nextInt(remaining.length);
      }
      final line2 = lineThrough(pts[j0], pts[j1]);
      if (line2 == null) continue;
      final inliers2 = <int>[
        for (final k in remaining)
          if (lineDistance(pts[k], line2) <= SeamGeometryConfig.inlierDistance)
            k,
      ];
      if (inliers2.length > best2Count) {
        best2Count = inliers2.length;
        best2Inliers = inliers2;
        best2 = refitLine2d(pts, inliers2) ?? line2;
      }
    }
    if (best2 == null || best2Count < SeamGeometryConfig.minSidePoints) {
      continue;
    }
    final score = pairScore(pts, candidate1, best2);
    if (score > bestScore) {
      bestScore = score;
      first = candidate1;
      second = best2;
      firstInliers = inliers;
      secondInliers = best2Inliers;
    }
  }
  if (first == null || second == null) return null;

  var lineA = first;
  var lineB = second;
  var inliersA = firstInliers;
  var inliersB = secondInliers;
  // 交替指派可能收敛到更差的局部解（离群点把线拉斜）：全程保留软计数
  // 最高的 (线, 内点) 组合，退化轮次不覆盖已有最优解。
  var bestA = lineA;
  var bestB = lineB;
  var bestInliersA = inliersA;
  var bestInliersB = inliersB;
  var bestFinalScore = bestScore;
  for (var round = 0; round < SeamGeometryConfig.alternationRounds; round++) {
    // 按最近直线指派（顶点之后的点用射线距离会被当成离群，故统一用
    // 直线距离；射线只用于最终定向与左右判定）。
    inliersA = <int>[];
    inliersB = <int>[];
    for (var k = 0; k < pts.length; k++) {
      final dA = lineDistance(pts[k], lineA);
      final dB = lineDistance(pts[k], lineB);
      if (dA <= SeamGeometryConfig.inlierDistance && dA <= dB) {
        inliersA.add(k);
      } else if (dB <= SeamGeometryConfig.inlierDistance) {
        inliersB.add(k);
      }
    }
    if (inliersA.length < SeamGeometryConfig.minSidePoints ||
        inliersB.length < SeamGeometryConfig.minSidePoints) {
      break;
    }
    lineA = refitLine2d(pts, inliersA) ?? lineA;
    lineB = refitLine2d(pts, inliersB) ?? lineB;
    final score = pairScore(pts, lineA, lineB);
    if (score > bestFinalScore) {
      bestFinalScore = score;
      bestA = lineA;
      bestB = lineB;
      bestInliersA = inliersA;
      bestInliersB = inliersB;
    }
  }
  lineA = bestA;
  lineB = bestB;
  inliersA = bestInliersA;
  inliersB = bestInliersB;
  final vertex = intersect2d(lineA, lineB);
  if (vertex == null) {
    // 近平行两面：射线方向按内点平均投影定向（顶点在无穷远）。
    lineA = orientLineByInliers(lineA, pts, inliersA);
    lineB = orientLineByInliers(lineB, pts, inliersB);
    return VShapeFit(
      lineA: lineA,
      lineB: lineB,
      inliersA: inliersA,
      inliersB: inliersB,
      parallel: true,
    );
  }
  lineA = orientRay(lineA, vertex, pts, inliersA);
  lineB = orientRay(lineB, vertex, pts, inliersB);
  return VShapeFit(
    lineA: lineA,
    lineB: lineB,
    inliersA: inliersA,
    inliersB: inliersB,
    parallel: false,
  );
}

/// 两线模型的 MSAC 软计数：每个点到较近直线的距离越近得分越高。
double pairScore(List<List<double>> pts, SeamLine2d a, SeamLine2d b) {
  var sum = 0.0;
  for (var k = 0; k < pts.length; k++) {
    final d = math.min(lineDistance(pts[k], a), lineDistance(pts[k], b));
    if (d <= SeamGeometryConfig.inlierDistance) {
      sum += 1 - d / SeamGeometryConfig.inlierDistance;
    }
  }
  return sum;
}

/// 全点稳健残差（双射线模型）：每点到最近射线的距离截断在
/// [SeamGeometryConfig.inlierDistance] 内取均值。离群墙的点既不被无限
/// 放大（截断）也不被无视（仍计入），模型选择由实际残差决定。
double robustTwoRayLoss(List<List<double>> pts, SeamLine2d a, SeamLine2d b) {
  var total = 0.0;
  for (final p in pts) {
    final d = math.min(rayDistance(p, a), rayDistance(p, b));
    total += math.min(d, SeamGeometryConfig.inlierDistance);
  }
  return total / math.max(1, pts.length);
}

/// 全点稳健残差（单平面模型）：每点到平面距离截断后取均值。
double robustPlaneLoss(List<List<double>> pts, SeamPlane plane) {
  var total = 0.0;
  for (final p in pts) {
    total += math.min(
      pointPlaneDistance(p, plane.centroid, plane.normal),
      SeamGeometryConfig.inlierDistance,
    );
  }
  return total / math.max(1, pts.length);
}
