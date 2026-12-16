import 'dart:math' as math;

import 'seam_geometry_config.dart';
import 'seam_geometry_math.dart';

/// 缝段几何的拟合方式。
enum SeamFitType {
  /// 双面模型：左右面倾角、缝夹角、缝倾角齐全。
  dualFace,

  /// 单面模型（点按缝）：只有面倾角与缝倾角估计，无左右面与夹角。
  singleFace,

  /// 贴死缝（截面共线）：只有缝倾角估计。
  axisOnly,

  /// 未拟合（采样不足或缝倾角低于平台阈值）。
  unavailable,
}

/// 一个时间点的岩缝属性；任何一项退化时为 null，图上线条在该处断开。
/// 同一条缝的几何属性全程恒定，值按缝段全局拟合后整段为常数。
/// [SeamFitType.singleFace] 段来自单面模型：faceInclinationDeg 是「岩壁坡度」、
/// seamInclinationDeg 是「爬升方向坡度估计」，无左右面与夹角。
/// 两个夹角都用补角定义（数值越大缝越深）：
/// - seamDihedralAngleDeg：两面内部二面角的补角，由统一朝向人物侧的完整
///   XYZ 法向量计算；
/// - seamPlanViewAngleDeg：水平截面开口角的补角——法向量去掉 Y 分量重新
///   归一化后计算；轴线竖直时两者相等。
typedef SeamGeometryPoint = ({
  Duration elapsed,
  double? leftFaceInclinationDeg,
  double? rightFaceInclinationDeg,
  double? faceInclinationDeg,
  double? seamDihedralAngleDeg,
  double? seamPlanViewAngleDeg,
  double? seamInclinationDeg,
  SeamFitType fitType,
});

/// 拟合出的平面：质心、单位法向量与内点下标。
class SeamPlane {
  const SeamPlane(this.centroid, this.normal, this.inliers);

  final Vec3 centroid;
  final Vec3 normal;
  final List<int> inliers;
}

/// 流式切分时维护的当前段双平面拟合（相对段首坐标）；任一面失败为 null。
class SegmentPlanes {
  const SegmentPlanes(this.first, this.second);

  final SeamPlane? first;
  final SeamPlane? second;
}

/// 截面内的直线（点 + 单位方向）；V 形拟合的射线。
class SeamLine2d {
  const SeamLine2d(this.point, this.dir);

  final Vec2 point;
  final Vec2 dir;
}

/// 双平面联合拟合结果：两面与各自的内点下标。
class TwoPlaneFit {
  const TwoPlaneFit({
    required this.first,
    required this.second,
    required this.inliersFirst,
    required this.inliersSecond,
  });

  final SeamPlane first;
  final SeamPlane second;
  final List<int> inliersFirst;
  final List<int> inliersSecond;
}

/// 截面内双射线联合拟合结果：两条线、两侧内点与是否近平行
/// （近平行 = 无顶点，射线按内点平均投影定向）。
class VShapeFit {
  const VShapeFit({
    required this.lineA,
    required this.lineB,
    required this.inliersA,
    required this.inliersB,
    required this.parallel,
  });

  final SeamLine2d lineA;
  final SeamLine2d lineB;
  final List<int> inliersA;
  final List<int> inliersB;
  final bool parallel;
}

/// 一个缝段：一段或多段有效下标范围 + 离群/方向嫌疑样本集合。
class SegmentSpan {
  SegmentSpan({
    required this.ranges,
    required this.excluded,
    required this.suspects,
  });

  final List<(int, int)> ranges;
  final Set<int> excluded;
  final Set<int> suspects;
}

/// 一个轴线候选下的模型拟合结果与竞争得分。
class SeamFitCandidate {
  const SeamFitCandidate({
    required this.fitType,
    this.leftFaceInclinationDeg,
    this.rightFaceInclinationDeg,
    this.faceInclinationDeg,
    this.seamDihedralAngleDeg,
    this.seamPlanViewAngleDeg,
    required this.seamInclinationDeg,
    required this.score,
    required this.coverage,
  });

  final SeamFitType fitType;
  final double? leftFaceInclinationDeg;
  final double? rightFaceInclinationDeg;
  final double? faceInclinationDeg;
  final double? seamDihedralAngleDeg;
  final double? seamPlanViewAngleDeg;
  final double seamInclinationDeg;
  final double score;
  final double coverage;
}

// ---- 诊断（fitWithDiagnostics 的可选输出，见 [SeamFitResult]） ----

/// 整段未拟合的结构化原因：[SeamSegmentDiagnostic.note] 的机器可读版本。
/// 人类可读文案（note）不是 API 承诺，测试与调用方应断言本枚举而非文案。
enum SeamSegmentSkipReason {
  /// 有效采样数低于 [SeamGeometryConfig.minSegmentSamples]，整段不拟合。
  insufficientSamples,
}

/// 一个候选模型在段拟合中的诊断快照。
class SeamCandidateDiagnostic {
  const SeamCandidateDiagnostic({
    required this.axis,
    required this.model,
    required this.fitType,
    required this.selected,
    required this.rejectionReason,
    required this.coverage,
    required this.residual,
    required this.score,
    required this.stable,
    required this.timeRecur,
    required this.gates,
  });

  /// 轴线来源：wallsCross（两壁交线）/ timeTrend（时间趋势）/
  /// planarNormal（共面轨迹法向）。
  final String axis;

  /// 模型：dualDirect（双壁直接）/ dualV（截面 V 形）/ dualParallel
  /// （近平行两面）/ single（单面）/ axisOnly（贴死缝直线）。
  final String model;
  final SeamFitType fitType;

  /// 是否成为该段的最终结果。
  final bool selected;

  /// 被门槛拒绝的原因（如 'coverage 0.55<0.7'、'unstable: dihedral drift
  /// 12.3°>10.0'、'face 42.1°≤45°'）；通过全部门槛但在评分竞争中落败时
  /// 为 null（此时 [selected] 为 false）。
  final String? rejectionReason;
  final double? coverage;

  /// 稳健残差（m）。
  final double? residual;
  final double? score;

  /// 重采样稳定性；不参与该模型稳定性检查时为 null。
  final bool? stable;

  /// 两侧证据是否在时间上反复出现；不参与该检查时为 null。
  final bool? timeRecur;

  /// 每个门槛的通过情况（门槛名 → 是否通过）。
  final Map<String, bool> gates;
}

/// 一个缝段的拟合诊断。
class SeamSegmentDiagnostic {
  const SeamSegmentDiagnostic({
    required this.ranges,
    required this.originalRanges,
    required this.effectiveSamples,
    required this.candidates,
    required this.fitType,
    required this.note,
    this.reason,
  });

  /// 段内有效下标范围（相对所在段的局部下标）。
  final List<(int, int)> ranges;

  /// 对应的原始采样下标范围（整条记录的绝对下标，已含断流分段偏移）。
  final List<(int, int)> originalRanges;

  /// 参与拟合的有效采样数。
  final int effectiveSamples;

  /// 本次段拟合中评估过的全部候选（含被拒与落败的）。
  final List<SeamCandidateDiagnostic> candidates;

  /// 选中的模型；null = 整段未拟合。
  final SeamFitType? fitType;

  /// 整段未拟合的原因；拟合成功时为 null。
  final String? note;

  /// 整段未拟合的结构化原因（见 [SeamSegmentSkipReason]）；拟合成功时
  /// 为 null。文案（[note]）会变，机器可读原因不变。
  final SeamSegmentSkipReason? reason;
}

/// [SeamGeometryFitter.fitWithDiagnostics] 的返回值：拟合结果 + 每段的
/// 候选诊断（供日志/调试 UI 使用；选择行为与 [SeamGeometryFitter.fit]
/// 完全一致）。
class SeamFitResult {
  const SeamFitResult({required this.points, required this.diagnostics});

  final List<SeamGeometryPoint> points;
  final List<SeamSegmentDiagnostic> diagnostics;
}

/// 段拟合的诊断收集器（[SeamGeometryFitter.fitWithDiagnostics] 内部使用；
/// 公开仅为跨文件传参，业务代码无需直接使用）。
class SeamSegmentProbe {
  final List<SeamCandidateProbe> candidates = [];

  /// 参与拟合的有效采样数。
  int effectiveSamples = 0;

  /// 整段未拟合原因（拟合成功时为 null）。
  String? note;

  /// 整段未拟合的结构化原因（见 [SeamSegmentSkipReason]；拟合成功时为
  /// null）。与 [SeamSegmentDiagnostic.reason] 同口径。
  SeamSegmentSkipReason? reason;

  SeamCandidateProbe beginCandidate({
    required String axis,
    required String model,
    required SeamFitType fitType,
  }) {
    final probe = SeamCandidateProbe(
      axis: axis,
      model: model,
      fitType: fitType,
    );
    candidates.add(probe);
    return probe;
  }
}

/// 单个候选模型的诊断收集器（候选拟合函数逐步填充，见
/// [SeamCandidateDiagnostic]）。
class SeamCandidateProbe {
  SeamCandidateProbe({
    required this.axis,
    required this.model,
    required this.fitType,
  });

  final String axis;
  final String model;
  final SeamFitType fitType;

  /// 门槛名 → 是否通过。
  final Map<String, bool> gates = {};
  double? coverage;
  double? residual;
  double? score;
  bool? stable;
  bool? timeRecur;
  String? rejectionReason;
  bool selected = false;

  /// 该候选返回的拟合结果（用于选中标记的同一性比对）。
  SeamFitCandidate? result;

  void gate(String name, bool passed) => gates[name] = passed;

  /// 记录拒绝原因（保留首个）。
  void reject(String reason) => rejectionReason ??= reason;

  SeamCandidateDiagnostic freeze() => SeamCandidateDiagnostic(
    axis: axis,
    model: model,
    fitType: fitType,
    selected: selected,
    rejectionReason: rejectionReason,
    coverage: coverage,
    residual: residual,
    score: score,
    stable: stable,
    timeRecur: timeRecur,
    gates: Map.of(gates),
  );
}

// ---- 截面 2D 直线运算（V 形拟合与稳定性检查共用） ----

/// 截面正交基：e1 取参考方向在截面内的投影（参考方向与轴线近平时换
/// 备用方向），e2 = axis × e1，保证 e1 × e2 = axis（右手系）。
/// 轴线与参考方向共线（退化）时返回 null。
(List<double> e1, List<double> e2)? sectionBasis(List<double> axis) {
  var reference = [0.0, 1.0, 0.0];
  if (axis[1].abs() > 0.9) reference = [1.0, 0.0, 0.0];
  var e1 = sub3(reference, scaled3(axis, dot3(reference, axis)));
  if (norm3(e1) < 1e-6) return null;
  e1 = normalized3(e1);
  final e2 = normalized3(cross3(axis, e1));
  return (e1, e2);
}

SeamLine2d? lineThrough(List<double> a, List<double> b) {
  final du = b[0] - a[0];
  final dv = b[1] - a[1];
  final length = math.sqrt(du * du + dv * dv);
  if (length < 1e-6) return null;
  return SeamLine2d(Vec2(a[0], a[1]), Vec2(du / length, dv / length));
}

List<int> lineInliers(List<List<double>> pts, SeamLine2d line, double epsilon) {
  final inliers = <int>[];
  for (var k = 0; k < pts.length; k++) {
    if (lineDistance(pts[k], line) <= epsilon) inliers.add(k);
  }
  return inliers;
}

double lineDistance(List<double> p, SeamLine2d line) {
  final dx = p[0] - line.point.x;
  final dv = p[1] - line.point.y;
  // 二维叉积 = 点到直线的有符号距离 × |dir|（dir 单位）。
  return (dx * line.dir.y - dv * line.dir.x).abs();
}

/// [indices] 内的点到 [line] 的最大距离（两面可分辨性检查用）。
double maxLineDistance(
  List<List<double>> pts,
  List<int> indices,
  SeamLine2d line,
) {
  var max = 0.0;
  for (final k in indices) {
    final d = lineDistance(pts[k], line);
    if (d > max) max = d;
  }
  return max;
}

double rayDistance(List<double> p, SeamLine2d ray) {
  final dx = p[0] - ray.point.x;
  final dv = p[1] - ray.point.y;
  final along = dx * ray.dir.x + dv * ray.dir.y;
  if (along >= 0) {
    return (dx * ray.dir.y - dv * ray.dir.x).abs();
  }
  return math.sqrt(dx * dx + dv * dv); // 顶点以外：到端点距离
}

SeamLine2d? refitLine2d(List<List<double>> pts, List<int> inliers) {
  if (inliers.length < 2) return null;
  var mu = 0.0, mv = 0.0;
  for (final k in inliers) {
    mu += pts[k][0];
    mv += pts[k][1];
  }
  mu /= inliers.length;
  mv /= inliers.length;
  var uu = 0.0, vv = 0.0, uv = 0.0;
  for (final k in inliers) {
    final du = pts[k][0] - mu;
    final dv = pts[k][1] - mv;
    uu += du * du;
    vv += dv * dv;
    uv += du * dv;
  }
  final theta = 0.5 * math.atan2(2 * uv, uu - vv);
  return SeamLine2d(Vec2(mu, mv), Vec2(math.cos(theta), math.sin(theta)));
}

List<double>? intersect2d(SeamLine2d a, SeamLine2d b) {
  final cross = a.dir.x * b.dir.y - a.dir.y * b.dir.x;
  // 平行退化下限（[SeamGeometryConfig.nearParallelCross2d]，叉积≈正弦，
  // 0.035 ≈ 2.01°）：低于它两条线与平行不可区分——截面迹线方向的重拟合
  // 噪声约 0.5–1.5°，近平行走确认平行路径（两面平行输出夹角 0°）。高于
  // 它时不再用旧的 0.1（≈5.74°）硬阈值把浅开口一律拒之门外——交点是
  // 否可信改由下游的两侧采样分离度（仅近平行候选，见
  // [fitIntersectingFaces]）、拟合残差与重拟合稳定性共同判定；退化情形
  // 自然回退单面/直线模型。
  if (cross.abs() < SeamGeometryConfig.nearParallelCross2d) return null;
  final dx = b.point.x - a.point.x;
  final dv = b.point.y - a.point.y;
  final t = (dx * b.dir.y - dv * b.dir.x) / cross;
  return [a.point.x + t * a.dir.x, a.point.y + t * a.dir.y];
}

SeamLine2d orientRay(
  SeamLine2d line,
  List<double> vertex,
  List<List<double>> pts,
  List<int> inliers,
) {
  var sum = 0.0;
  for (final k in inliers) {
    sum +=
        (pts[k][0] - vertex[0]) * line.dir.x +
        (pts[k][1] - vertex[1]) * line.dir.y;
  }
  final sign = sum >= 0 ? 1.0 : -1.0;
  return SeamLine2d(
    Vec2.fromList(vertex),
    Vec2(line.dir.x * sign, line.dir.y * sign),
  );
}

/// 近平行两面：无顶点（在无穷远），按内点平均投影定向。
SeamLine2d orientLineByInliers(
  SeamLine2d line,
  List<List<double>> pts,
  List<int> inliers,
) {
  var sum = 0.0;
  for (final k in inliers) {
    sum +=
        (pts[k][0] - line.point.x) * line.dir.x +
        (pts[k][1] - line.point.y) * line.dir.y;
  }
  final sign = sum >= 0 ? 1.0 : -1.0;
  return SeamLine2d(line.point, Vec2(line.dir.x * sign, line.dir.y * sign));
}

/// 侧内点沿射线方向的展开（方差）。
double alongRaySpread(
  List<List<double>> pts,
  SeamLine2d ray,
  List<int> inliers,
) {
  var mean = 0.0;
  for (final k in inliers) {
    mean +=
        (pts[k][0] - ray.point.x) * ray.dir.x +
        (pts[k][1] - ray.point.y) * ray.dir.y;
  }
  mean /= math.max(1, inliers.length);
  var variance = 0.0;
  for (final k in inliers) {
    final along =
        (pts[k][0] - ray.point.x) * ray.dir.x +
        (pts[k][1] - ray.point.y) * ray.dir.y;
    variance += (along - mean) * (along - mean);
  }
  return variance / math.max(1, inliers.length);
}

/// 截面内点相对射线端点的平均方向（单位向量）。
List<double> meanDirectionFromVertex(
  List<List<double>> pts,
  SeamLine2d ray,
  List<int> inliers,
) {
  var u = 0.0, v = 0.0;
  for (final k in inliers) {
    u += pts[k][0] - ray.point.x;
    v += pts[k][1] - ray.point.y;
  }
  final length = math.sqrt(u * u + v * v);
  if (length < 1e-9) return ray.dir.toList();
  return [u / length, v / length];
}

/// 截面射线方向映射回三维后的面法向量。
List<double> rayNormal3d(
  SeamLine2d ray,
  List<double> axis,
  List<double> e1,
  List<double> e2,
) {
  final ray3d = normalized3([
    ray.dir.x * e1[0] + ray.dir.y * e2[0],
    ray.dir.x * e1[1] + ray.dir.y * e2[1],
    ray.dir.x * e1[2] + ray.dir.y * e2[2],
  ]);
  return normalized3(cross3(axis, ray3d));
}
