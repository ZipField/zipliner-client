import 'dart:math' as math;

import 'package:zipliner_client/features/seam/seam_analyzer.dart';

import 'seam_geometry_candidates.dart';
import 'seam_geometry_config.dart';
import 'seam_geometry_math.dart';
import 'seam_geometry_planes.dart';
import 'seam_geometry_points.dart';
import 'seam_geometry_types.dart';

/// 缝段切分（流式 + 回溯合并）：手动打点必切；有可信岩壁模型时按几何
/// 残差（垂距 + 沿面跑出已观测面区）判定偏离、方向只作辅助，模型不可信
/// 时才用方向；偏离持续超过 [SeamGeometryConfig.deviationDuration] 且偏离
/// 区间自身可稳定拟合时切新段（或超过 [SeamGeometryConfig.maxDeviationDuration]
/// 兜底切分）；偏离期间样本记为离群，回到原缝几何则前后合并（离群点不
/// 参与拟合）。方向启发式排出的样本同时记入「方向嫌疑」集合——它们多为
/// 此正常的横向摆动，段内拟合出岩壁模型后按几何复核回纳（见
/// [reincludeDirectionSuspects]），不再永久丢失。
/// 返回各段（有效起点, 有效终点, 离群有效下标集合, 方向嫌疑有效下标集合）。
List<SegmentSpan> detectSegments(
  List<SeamPositionSample> samples,
  List<int> effective,
) {
  final segments = <SegmentSpan>[];
  var start = 0;
  var sumX = 0.0, sumY = 0.0, sumZ = 0.0;
  var directionCount = 0;
  var lagStart = 0;
  var deviationStart = -1;
  var lastDeviationFitAttempt = -1;
  var deviationStable = false;
  var planes = SegmentPlanes(null, null);
  var lastPlaneAttempt = -1;
  final excluded = <int>{};
  // 方向启发式标记的嫌疑样本（无岩壁模型时的方向偏离）：待模型建立后复核。
  final directionSuspects = <int>{};
  // 已确认贴缝的有效采样（相对段首）：残差除垂直偏离外还要看沿墙面
  // 跑出已观测面区的位移——无限平面对沿面移动不敏感。
  final trail = <List<double>>[];

  void close(int end) {
    segments.add(
      SegmentSpan(
        ranges: [(start, end)],
        excluded: Set<int>.of(excluded),
        suspects: Set<int>.of(directionSuspects),
      ),
    );
    excluded.clear();
    directionSuspects.clear();
    start = end;
    sumX = 0;
    sumY = 0;
    sumZ = 0;
    directionCount = 0;
    lagStart = end;
    deviationStart = -1;
    lastDeviationFitAttempt = -1;
    deviationStable = false;
    planes = const SegmentPlanes(null, null);
    lastPlaneAttempt = -1;
    trail.clear();
  }

  for (var k = 0; k < effective.length; k++) {
    final i = effective[k];
    final sample = samples[i];
    final center = sample.activeElapsed;
    while (lagStart < k &&
        samples[effective[lagStart]].activeElapsed <
            center - SeamGeometryConfig.directionLag) {
      lagStart++;
    }

    // 攀爬方向偏离检测：过去 10 秒位移方向 vs 段内累计位移方向。参考方向
    // 用原始位移累加（两面间跳跃的正反分量相互抵消）；按单位向量累加会被
    // 宽 V 两面交替贴合的 ±分量带偏。
    var directionDeviating = false;
    final from = samples[effective[lagStart]];
    final dx = sample.x - from.x;
    final dy = sample.height - from.height;
    final dz = sample.z - from.z;
    final displacement = math.sqrt(dx * dx + dy * dy + dz * dz);
    final windowLongEnough =
        samples[effective[lagStart]].activeElapsed <
        center - SeamGeometryConfig.minDirectionWindow;
    if (k > start) {
      final prev = samples[effective[k - 1]];
      sumX += sample.x - prev.x;
      sumY += sample.height - prev.height;
      sumZ += sample.z - prev.z;
      directionCount++;
    }
    if (displacement >= SeamGeometryConfig.minDirectionLength &&
        windowLongEnough) {
      final ux = dx / displacement;
      final uy = dy / displacement;
      final uz = dz / displacement;
      final norm = math.sqrt(sumX * sumX + sumY * sumY + sumZ * sumZ);
      if (norm >= 1e-9 &&
          directionCount >= SeamGeometryConfig.minDirectionSamples) {
        final cosAngle = (sumX * ux + sumY * uy + sumZ * uz) / norm;
        final angle = math.acos(cosAngle.clamp(-1.0, 1.0)) * 180 / math.pi;
        directionDeviating = angle > SeamGeometryConfig.directionSplitDegrees;
      }
    }

    // 残差偏离检测：采样到当前段两面拟合平面的距离。
    var residualDeviating = false;
    var trailDeviating = false;
    final first = planes.first;
    final second = planes.second;
    final relative = [
      sample.x - samples[effective[start]].x,
      sample.height - samples[effective[start]].height,
      sample.z - samples[effective[start]].z,
    ];
    if (first != null && second != null) {
      final d1 = pointPlaneDistance(relative, first.centroid, first.normal);
      final d2 = pointPlaneDistance(relative, second.centroid, second.normal);
      residualDeviating =
          math.min(d1, d2) > SeamGeometryConfig.residualThreshold;
      // 沿墙面走出已观测面区：垂距小但投影离已确认贴缝轨迹远。
      // 距离按「垂距 + 面内到轨迹投影的距离」合成，宽 V 两面间跳跃
      // （垂距 0、换面）不会被误判。
      if (!residualDeviating && trail.isNotEmpty) {
        trailDeviating =
            math.min(
              regionDistance(relative, first, trail),
              regionDistance(relative, second, trail),
            ) >
            SeamGeometryConfig.residualThreshold;
      }
    }

    // 已有可信岩壁模型时按几何残差判定偏离；方向只作辅助（模型不可信
    // 时才用方向）。0.002 m/s 极慢浅缝横向找缝时位移方向可能近乎纯横向，
    // 不能据此判为换缝。
    final hasWallModel = first != null && second != null;
    final deviating = hasWallModel
        ? (residualDeviating || trailDeviating)
        : directionDeviating;
    if (deviating) {
      if (deviationStart < 0) {
        deviationStart = k;
        deviationStable = false;
      }
      final deviationSpan =
          center - samples[effective[deviationStart]].activeElapsed;
      if (!deviationStable &&
          k - deviationStart >= SeamGeometryConfig.deviationFitSamples &&
          k - lastDeviationFitAttempt >=
              SeamGeometryConfig.deviationFitSamples) {
        lastDeviationFitAttempt = k;
        // 偏离区间自身能否稳定拟合另一套几何（换缝判据）。
        deviationStable =
            fitTwoPlanes(
              relativePoints(samples, effective, deviationStart, k + 1),
              deviationStart,
            ) !=
            null;
      }
      if (deviationSpan >= SeamGeometryConfig.deviationDuration &&
              deviationStable ||
          deviationSpan >= SeamGeometryConfig.maxDeviationDuration) {
        close(deviationStart);
        continue;
      }
      excluded.add(k);
      if (!hasWallModel) {
        // 方向启发式（尚无岩壁模型）排出的样本记为嫌疑：正常横向摆动
        // 常被误判，待岩壁模型建立后复核回纳，不永久排除。
        directionSuspects.add(k);
      }
    } else {
      if (deviationStart >= 0) {
        // 回到原缝几何：偏离区间按离群合并回原段（不参与拟合）。
        for (var j = deviationStart; j < k; j++) {
          excluded.add(j);
          if (!hasWallModel) directionSuspects.add(j);
        }
        deviationStart = -1;
        deviationStable = false;
      }
      trail.add(relative);
      if (trail.length > 400) {
        trail.removeAt(0);
      }
    }

    // 维护当前段拟合几何（供残差校验）：攒够 minPlaneFitSamples 即首次
    // 拟合，之后每隔 planeRefreshInterval 重拟合；离群点不参与。
    if (k - start + 1 >= SeamGeometryConfig.minPlaneFitSamples &&
        (lastPlaneAttempt < start ||
            k - lastPlaneAttempt >= SeamGeometryConfig.planeRefreshInterval)) {
      lastPlaneAttempt = k;
      planes = fitSegmentPlanes(samples, effective, start, k + 1, excluded);
    }

    if (sample.manualSegmentBoundary && k > start) close(k);
  }
  segments.add(
    SegmentSpan(
      ranges: [(start, effective.length)],
      excluded: Set<int>.of(excluded),
      suspects: Set<int>.of(directionSuspects),
    ),
  );
  return segments;
}

/// 采样到墙面「已观测区」的距离：垂距为主信号，面内到贴缝轨迹投影的
/// 最近距离按半权计入。无限平面对沿面移动不敏感，轨迹补上这一维；但
/// 沿同一面墙的横向移动（横向找缝，垂距≈0）是同一缝上的正常动作，不
/// 应仅因沿面距离超过垂距阈值就判偏离——只有垂距本身显著、或沿面距离
/// 远超观测区（≥2 倍阈值）时才计为偏离。
double regionDistance(
  List<double> p,
  SeamPlane plane,
  List<List<double>> trail,
) {
  final centroid = plane.centroid.toList();
  final normal = plane.normal.toList();
  final offset = sub3(p, centroid);
  final along = dot3(offset, normal);
  final foot = sub3(p, scaled3(normal, along));
  var dIn = double.infinity;
  for (final q in trail) {
    final qAlong = dot3(sub3(q, centroid), normal);
    final proj = sub3(q, scaled3(normal, qAlong));
    final d = norm3(sub3(foot, proj));
    if (d < dIn) dIn = d;
  }
  final lateral = dIn * SeamGeometryConfig.alongWallWeight;
  return math.sqrt(along * along + lateral * lateral);
}

/// 流式残差校验用的当前段双平面拟合；失败返回空平面。
SegmentPlanes fitSegmentPlanes(
  List<SeamPositionSample> samples,
  List<int> effective,
  int start,
  int end,
  Set<int> excluded,
) {
  final pts = relativePoints(samples, effective, start, end, excluded);
  final fit = fitTwoPlanes(pts, start);
  if (fit == null) return const SegmentPlanes(null, null);
  return SegmentPlanes(fit.first, fit.second);
}

/// 回溯合并：强制切分（>15s）后回到原缝的段重新识别并合并——
/// A→B(20s)→A 合并为一段 A，B 独立。判据：两段拟合几何一致（四项属性
/// 差 ≤2°）且互为残差小（空间位置相同）；方向相同但位置不同的两条缝
/// 不合并。手动打点切分优先级最高：跨打点的段永不合并（用户的打点意
/// 图就是把两段分开分析，即使两段几何一致）。
void mergeSegments(
  List<SeamPositionSample> samples,
  List<int> effective,
  List<SegmentSpan> segs,
) {
  var changed = true;
  while (changed) {
    changed = false;
    for (var i = 0; i < segs.length && !changed; i++) {
      for (var j = i + 1; j < segs.length && !changed; j++) {
        if (markBetween(samples, effective, segs[i], segs[j])) {
          continue;
        }
        if (!belongsToSameSeam(samples, effective, segs[i], segs[j])) {
          continue;
        }
        final ranges = [...segs[i].ranges, ...segs[j].ranges]
          ..sort((a, b) => a.$1.compareTo(b.$1));
        segs[i] = SegmentSpan(
          ranges: ranges,
          excluded: {...segs[i].excluded, ...segs[j].excluded},
          suspects: {...segs[i].suspects, ...segs[j].suspects},
        );
        segs.removeAt(j);
        changed = true;
      }
    }
  }
}

/// 两段之间是否存在手动打点采样：打点必切段（打点采样总在某段的段
/// 首），因此按两段排序后的范围检查跨段间隙（含段边界）即可覆盖全部
/// 情形——包括两段不相邻、中间隔着其他段的多打点链。
bool markBetween(
  List<SeamPositionSample> samples,
  List<int> effective,
  SegmentSpan a,
  SegmentSpan b,
) {
  final ordered = <(int, int, bool)>[
    for (final r in a.ranges) (r.$1, r.$2, true),
    for (final r in b.ranges) (r.$1, r.$2, false),
  ]..sort((x, y) => x.$1.compareTo(y.$1));
  for (var k = 1; k < ordered.length; k++) {
    if (ordered[k - 1].$3 == ordered[k].$3) continue;
    // 相邻且属于不同段的范围：间隙 [前一段终点, 后一段起点] 内的打点
    // 都算跨打点（打点采样作为后一段的段首落在边界上）。
    for (var e = ordered[k - 1].$2; e <= ordered[k].$1; e++) {
      if (samples[effective[e]].manualSegmentBoundary) return true;
    }
  }
  return false;
}

bool belongsToSameSeam(
  List<SeamPositionSample> samples,
  List<int> effective,
  SegmentSpan a,
  SegmentSpan b,
) {
  final fitA = fitSegmentRanges(
    samples,
    effective,
    a.ranges,
    a.excluded,
    a.suspects,
  );
  final fitB = fitSegmentRanges(
    samples,
    effective,
    b.ranges,
    b.excluded,
    b.suspects,
  );
  if (fitA == null || fitB == null) return false;
  bool close(double? x, double? y) =>
      x == null ? y == null : y != null && (x - y).abs() <= 2.0;
  if (!close(fitA.leftFaceInclinationDeg, fitB.leftFaceInclinationDeg) ||
      !close(fitA.rightFaceInclinationDeg, fitB.rightFaceInclinationDeg) ||
      !close(fitA.faceInclinationDeg, fitB.faceInclinationDeg) ||
      !close(fitA.seamDihedralAngleDeg, fitB.seamDihedralAngleDeg) ||
      !close(fitA.seamPlanViewAngleDeg, fitB.seamPlanViewAngleDeg) ||
      !close(fitA.seamInclinationDeg, fitB.seamInclinationDeg)) {
    return false;
  }
  // 空间位置校验：b 段采样到 a 段岩壁模型的残差小（同缝应小；方向相同
  // 但位置不同的两条缝残差大）。
  final ptsA = pointsInRanges(
    samples,
    effective,
    a.ranges,
    a.excluded,
    a.ranges.first.$1,
  );
  final ptsB = pointsInRanges(
    samples,
    effective,
    b.ranges,
    b.excluded,
    a.ranges.first.$1,
  );
  final walls = fitTwoPlanes(ptsA, a.ranges.first.$1);
  if (walls != null) {
    var total = 0.0;
    for (final p in ptsB) {
      final d1 = pointPlaneDistance(
        p,
        walls.first.centroid,
        walls.first.normal,
      );
      final d2 = pointPlaneDistance(
        p,
        walls.second.centroid,
        walls.second.normal,
      );
      total += math.min(d1, d2) * math.min(d1, d2);
    }
    return math.sqrt(total / math.max(1, ptsB.length)) <=
        SeamGeometryConfig.residualThreshold;
  }
  final plane = ransacPlane(ptsA, a.ranges.first.$1);
  if (plane == null) return false;
  var total = 0.0;
  for (final p in ptsB) {
    final d = pointPlaneDistance(p, plane.centroid, plane.normal);
    total += d * d;
  }
  return math.sqrt(total / math.max(1, ptsB.length)) <=
      SeamGeometryConfig.residualThreshold;
}
