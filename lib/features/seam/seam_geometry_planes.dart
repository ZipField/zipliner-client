import 'dart:math' as math;

import 'seam_geometry_config.dart';
import 'seam_geometry_math.dart';
import 'seam_geometry_types.dart';

/// 双平面拟合的内点距离阈值（米）。
const planeInlierDistance = 0.02;

/// 双平面拟合：RANSAC 初值 + 交替指派重拟合。任一面退化返回 null。
///
/// 近并行两面（大开口浅缝）会被单一倾斜平面同时吸收（两簇都落在该平面
/// 的内点带宽内），第二个平面的 RANSAC 无点可用。此时按第一平面内点的
/// 面内最弱主方向做双峰切分，把两簇面拆开重拟合，再进入交替指派。
///
/// [relaxed] 为 true 时（缝段最终拟合的轴线候选入口）面内展开检查从
/// 初始化门槛移到优化后的置信条件：弱第二面（真实记录的第二面展开可以
/// 只有 0.003 m²）先进入联合优化，由优化后的质量决定去留；默认 false
/// 时保持原来的严格门槛（流式残差校验与换缝判据要求两面都可信）。
TwoPlaneFit? fitTwoPlanes(
  List<List<double>> points,
  int seed, {
  bool relaxed = false,
}) {
  final first = ransacPlane(points, seed, requirePlanar: !relaxed);
  if (first == null) return null;
  final remaining = <List<double>>[
    for (var k = 0; k < points.length; k++)
      if (!first.inliers.contains(k)) points[k],
  ];
  final initialSecond = ransacPlane(
    remaining,
    seed + 1,
    requirePlanar: !relaxed,
  );
  SeamPlane plane1 = first;
  SeamPlane secondPlane;
  if (initialSecond == null) {
    final split = splitBimodalInliers(points, first);
    if (split == null) return null;
    plane1 = refitPlane(points, split.$1);
    secondPlane = refitPlane(points, split.$2);
  } else {
    secondPlane = initialSecond;
  }
  var inliers1 = plane1.inliers;
  var inliers2 = secondPlane.inliers;
  for (var round = 0; round < SeamGeometryConfig.alternationRounds; round++) {
    inliers1 = <int>[];
    inliers2 = <int>[];
    for (var k = 0; k < points.length; k++) {
      final d1 = pointPlaneDistance(points[k], plane1.centroid, plane1.normal);
      final d2 = pointPlaneDistance(
        points[k],
        secondPlane.centroid,
        secondPlane.normal,
      );
      if (d1 <= planeInlierDistance && d1 <= d2) {
        inliers1.add(k);
      } else if (d2 <= planeInlierDistance) {
        inliers2.add(k);
      }
    }
    if (inliers1.length < SeamGeometryConfig.minFacePoints ||
        inliers2.length < SeamGeometryConfig.minFacePoints) {
      return null;
    }
    plane1 = refitPlane(points, inliers1);
    secondPlane = refitPlane(points, inliers2);
  }
  if (relaxed) {
    // 置信条件（优化后）：两面各自共面且面内展开达到置信下限。
    if (!isPlaneConfident(points, inliers1) ||
        !isPlaneConfident(points, inliers2)) {
      return null;
    }
  } else if (!isPlanar(points, inliers1) || !isPlanar(points, inliers2)) {
    return null;
  }
  return TwoPlaneFit(
    first: plane1,
    second: secondPlane,
    inliersFirst: inliers1,
    inliersSecond: inliers2,
  );
}

/// 平面内点呈两簇平行条带（近并行两面被同一平面吸收）时按分离方向切成
/// 两组下标；否则返回 null。分离方向在面内做一维扫描、取「簇间距²/簇内
/// 方差」最大者：条带沿爬行方向细长且投影互相重叠，仅用 PCA 次方向会
/// 被采样相关性带偏而切错。
(List<int>, List<int>)? splitBimodalInliers(
  List<List<double>> points,
  SeamPlane plane,
) {
  final covariance = covariance3d(points, plane.inliers);
  if (covariance == null) return null;
  final eigen = eigenDecomposition3d(covariance);
  final dominant = eigen[0].$2;
  final middle = eigen[1].$2;
  (List<int>, List<int>)? best;
  var bestScore = 0.0;
  for (var step = 0; step < 18; step++) {
    final theta = step * 10 * math.pi / 180;
    final dir = [
      middle[0] * math.cos(theta) + dominant[0] * math.sin(theta),
      middle[1] * math.cos(theta) + dominant[1] * math.sin(theta),
      middle[2] * math.cos(theta) + dominant[2] * math.sin(theta),
    ];
    final split = bestGapSplit(points, plane.inliers, dir);
    if (split == null) continue;
    if (split.$3 > bestScore) {
      bestScore = split.$3;
      best = (split.$1, split.$2);
    }
  }
  return best;
}

/// 沿 [dir] 投影后按最大间隙切分；返回 (侧 0, 侧 1, 簇间/簇内分离度)。
(List<int>, List<int>, double)? bestGapSplit(
  List<List<double>> points,
  List<int> inliers,
  List<double> dir,
) {
  final ordered = inliers.toList()
    ..sort((a, b) => dot3(points[a], dir).compareTo(dot3(points[b], dir)));
  final projections = [for (final k in ordered) dot3(points[k], dir)];
  var gapIndex = -1;
  var gap = 0.0;
  for (var i = 1; i < projections.length; i++) {
    final width = projections[i] - projections[i - 1];
    if (width > gap) {
      gap = width;
      gapIndex = i;
    }
  }
  if (gapIndex < 0 || gap < 0.25) return null;
  final side0 = ordered.sublist(0, gapIndex).toList();
  final side1 = ordered.sublist(gapIndex).toList();
  if (side0.length < SeamGeometryConfig.minFacePoints ||
      side1.length < SeamGeometryConfig.minFacePoints) {
    return null;
  }

  double meanOf(List<int> side) {
    var mean = 0.0;
    for (final k in side) {
      mean += dot3(points[k], dir);
    }
    return mean / side.length;
  }

  double varianceOf(List<int> side, double mean) {
    var variance = 0.0;
    for (final k in side) {
      final d = dot3(points[k], dir) - mean;
      variance += d * d;
    }
    return variance / side.length;
  }

  final mean0 = meanOf(side0);
  final mean1 = meanOf(side1);
  final separation = (mean1 - mean0) * (mean1 - mean0);
  final within = varianceOf(side0, mean0) + varianceOf(side1, mean1) + 1e-12;
  return (side0, side1, separation / within);
}

/// 内点集是否足够展开且共面。
bool isPlanar(List<List<double>> points, List<int> inliers) {
  final covariance = covariance3d(points, inliers);
  if (covariance == null) return false;
  final eigen = eigenDecomposition3d(covariance);
  final smallest = eigen.last;
  final middle = eigen[1];
  if (middle.$1 < SeamGeometryConfig.minPlaneSpread) {
    return false; // 面内展开不足
  }
  if (smallest.$1 > 0.5 * middle.$1) {
    return false; // 不共面
  }
  return true;
}

/// 优化后的两面置信条件：各自共面且面内展开达到置信下限（低于
/// [isPlanar] 的严格门槛——弱第二面允许进入联合优化，这里只挡退化面）。
bool isPlaneConfident(List<List<double>> points, List<int> inliers) {
  final covariance = covariance3d(points, inliers);
  if (covariance == null) return false;
  final eigen = eigenDecomposition3d(covariance);
  final smallest = eigen.last;
  final middle = eigen[1];
  if (middle.$1 < SeamGeometryConfig.minPlaneSpreadConfidence) {
    return false; // 面内展开不足
  }
  if (smallest.$1 > 0.5 * middle.$1) {
    return false; // 不共面
  }
  return true;
}

/// RANSAC 找出点集中最贴合的平面（MSAC 软计数：内点越多、越贴近分越
/// 高），再对内点做最小二乘重拟合。纯内点数会被「同时吸住两条平行轨迹
/// 的倾斜平面」赢走（极浅缝两面轨迹共面），软计数让紧贴单一面的精确解
/// 胜出。[requirePlanar] 为 false 时跳过展开/共面门槛（两面联合拟合的
/// 弱第二面入口，质量由优化后的置信条件把关）。
SeamPlane? ransacPlane(
  List<List<double>> points,
  int seed, {
  bool requirePlanar = true,
}) {
  if (points.length < SeamGeometryConfig.minFacePoints) return null;
  final random = math.Random(seed);
  SeamPlane? best;
  var bestScore = -1.0;
  for (var iter = 0; iter < SeamGeometryConfig.ransacIterations; iter++) {
    final i0 = random.nextInt(points.length);
    var i1 = random.nextInt(points.length);
    while (i1 == i0) {
      i1 = random.nextInt(points.length);
    }
    var i2 = random.nextInt(points.length);
    while (i2 == i0 || i2 == i1) {
      i2 = random.nextInt(points.length);
    }
    final a = points[i0];
    final u = sub3(points[i1], a);
    final v = sub3(points[i2], a);
    final normal = cross3(u, v);
    final length = norm3(normal);
    if (length < 1e-6) continue;
    final unit = [normal[0] / length, normal[1] / length, normal[2] / length];
    final origin = Vec3.fromList(a);
    final unitDirection = Vec3.fromList(unit);
    final inliers = <int>[];
    var score = 0.0;
    for (var k = 0; k < points.length; k++) {
      final d = pointPlaneDistance(points[k], origin, unitDirection);
      if (d <= planeInlierDistance) {
        inliers.add(k);
        score += 1 - d / planeInlierDistance;
      }
    }
    if (score > bestScore) {
      bestScore = score;
      best = SeamPlane(Vec3.zero, Vec3.fromList(unit), inliers);
    }
  }
  if (best == null || best.inliers.length < SeamGeometryConfig.minFacePoints) {
    return null;
  }
  if (requirePlanar && !isPlanar(points, best.inliers)) return null;
  return refitPlane(points, best.inliers);
}

/// 对内点做最小二乘平面重拟合（质心 + 协方差最小特征向量）。
SeamPlane refitPlane(List<List<double>> points, List<int> inliers) {
  final covariance = covariance3d(points, inliers)!;
  var cx = 0.0, cy = 0.0, cz = 0.0;
  for (final k in inliers) {
    cx += points[k][0];
    cy += points[k][1];
    cz += points[k][2];
  }
  final count = inliers.length;
  final eigen = eigenDecomposition3d(covariance);
  return SeamPlane(
    Vec3(cx / count, cy / count, cz / count),
    Vec3.fromList(eigen.last.$2),
    inliers,
  );
}
