import 'package:zipliner_client/features/seam/seam_analyzer.dart';
import 'package:zipliner_client/shared/logging/app_log.dart';

import 'seam_geometry_candidates.dart';
import 'seam_geometry_config.dart';
import 'seam_geometry_segmentation.dart';
import 'seam_geometry_types.dart';

export 'seam_geometry_types.dart'
    show
        SeamCandidateDiagnostic,
        SeamFitResult,
        SeamFitType,
        SeamGeometryPoint,
        SeamSegmentDiagnostic,
        SeamSegmentSkipReason;

/// 从记录坐标拟合岩缝两面产状与缝线产状（第三版：截面 V 形联合拟合）。
///
/// 流程：按断流切分记录（断流前后的采样各自独立拟合，见 [fit]）→
/// 坐标去重（连续完全相同的休息期采样不参与）→ 流式切成缝段（打点
/// 必切；方向或对当前段模型的残差持续偏离才切；短暂偏离作为离群合并回
/// 原段，不参与拟合）→ 每段估计轴线（时间趋势 / 两壁交线两入口竞争）→
/// 坐标投影到垂直于轴线的截面 → 点云分类（双面展开 / 单线 / 集中一点）→
/// 双面 V 形联合拟合（顶点 + 左右射线，最小化各点到最近射线的距离，允许
/// 两侧不均衡、坡度不同、离群、碰撞体积平行偏移、不要求抵达顶点）→ 与
/// 单面、直线模型按覆盖率/残差/两侧独立展开/时间分布/重采样稳定性/复杂度
/// 竞争择优。段内四条线为常数。
///
/// 角度定义：两面坡度 = 面与水平面夹角；岩缝夹角 = 180° − 垂直于轴线
/// 截面的开口角（两面平行→0°，垂直→90°，开口 60° 的锐角 V→显示 120°）；
/// 岩缝坡度 = 轴线与水平面夹角。左右面 = 玩家在缝外面向缝底时的左右。
/// 终末地 45° 以下是平台：拟合出的任何一面 ≤45° 即按平台处理（该候选
/// 无效、不画）；缝线倾角本身没有 45° 下限（两面 84.5°/69.1° 的陡壁可以
/// 形成 42.06° 的缝线，仍可蹭）。
///
/// 实现按职责拆分（本文件只保留编排入口）：
/// - [SeamGeometryConfig]：调参常数；
/// - `seam_geometry_math.dart`：Vec2/Vec3 与向量/矩阵运算；
/// - `seam_geometry_types.dart`：几何类型、截面直线运算与诊断 schema；
/// - `seam_geometry_rules.dart`：面倾角/覆盖率等共享产品规则；
/// - `seam_geometry_points.dart`：记录采样 → 截面点云提取；
/// - `seam_geometry_planes.dart`：3D 平面 RANSAC 拟合；
/// - `seam_geometry_segmentation.dart`：流式切分/回溯合并/离群回纳；
/// - `seam_geometry_candidates.dart`：轴线候选与各模型候选拟合；
/// - `seam_geometry_stability.dart`：重采样稳定性与评分。
abstract final class SeamGeometryFitter {
  /// 拟合整条记录。[discontinuityIndices] 是断流后首个采样的下标：断流
  /// 把记录切成多段，各段独立拟合——断流期间可能已换缝，断流前后的坐标
  /// 不连续，混在一起拟合会互相污染（换缝场景不混合）；同缝的断流也会
  /// 分开拟合，两段各自得到该缝的同一组属性。
  ///
  /// 需要各段候选诊断（覆盖率/残差/稳定性/逐门槛通过情况/拒绝原因）时用
  /// [fitWithDiagnostics]：选择行为与本方法完全一致。
  static List<SeamGeometryPoint> fit(
    List<SeamPositionSample> samples, {
    List<int> discontinuityIndices = const [],
  }) =>
      _fitAll(samples, discontinuityIndices, collectDiagnostics: false).points;

  /// [fit] 的诊断版：拟合结果与 [fit] 完全一致，另收集每个缝段的候选
  /// 诊断（见 [SeamFitResult.diagnostics]），供日志/调试 UI 使用。
  static SeamFitResult fitWithDiagnostics(
    List<SeamPositionSample> samples, {
    List<int> discontinuityIndices = const [],
  }) => _fitAll(samples, discontinuityIndices, collectDiagnostics: true);

  static SeamFitResult _fitAll(
    List<SeamPositionSample> samples,
    List<int> discontinuityIndices, {
    required bool collectDiagnostics,
  }) {
    final diagnostics = collectDiagnostics ? <SeamSegmentDiagnostic>[] : null;
    final result = List<SeamGeometryPoint>.generate(
      samples.length,
      (i) => _unavailablePoint(samples[i]),
    );
    final gaps = Set<int>.of(discontinuityIndices);
    var start = 0;
    for (var i = 1; i <= samples.length; i++) {
      if (i < samples.length && !gaps.contains(i)) continue;
      // 段 [start, i)：断流后首个采样 i 属于下一段。
      if (i > start) {
        final runResult = _fitRun(
          samples.sublist(start, i),
          diagnostics,
          sampleOffset: start,
        );
        for (var j = 0; j < runResult.length; j++) {
          result[start + j] = runResult[j];
        }
      }
      start = i;
    }
    return SeamFitResult(points: result, diagnostics: diagnostics ?? const []);
  }

  /// 未拟合（采样不足或候选无效）时的占位结果。
  static SeamGeometryPoint _unavailablePoint(SeamPositionSample sample) => (
    elapsed: sample.activeElapsed,
    leftFaceInclinationDeg: null,
    rightFaceInclinationDeg: null,
    faceInclinationDeg: null,
    seamDihedralAngleDeg: null,
    seamPlanViewAngleDeg: null,
    seamInclinationDeg: null,
    fitType: SeamFitType.unavailable,
  );

  /// 拟合一段连续（无断流）的采样。[sampleOffset] 是该段首采样在整条
  /// 记录中的绝对下标（段内下标都是相对段首的局部下标，诊断的
  /// originalRanges 换算回绝对下标时加它）。[diagnostics] 非空时收集各
  /// 段诊断。
  static List<SeamGeometryPoint> _fitRun(
    List<SeamPositionSample> samples,
    List<SeamSegmentDiagnostic>? diagnostics, {
    required int sampleOffset,
  }) {
    // 连续完全相同的坐标只保留一条有效采样（打点采样始终保留）：
    // 休息期重复推送不参与拟合与分段。
    final effective = <int>[0];
    for (var i = 1; i < samples.length; i++) {
      final prev = samples[effective.last];
      final cur = samples[i];
      if (cur.manualSegmentBoundary ||
          cur.x != prev.x ||
          cur.height != prev.height ||
          cur.z != prev.z) {
        effective.add(i);
      }
    }
    var result = List<SeamGeometryPoint>.generate(
      samples.length,
      (i) => _unavailablePoint(samples[i]),
    );
    if (effective.length < SeamGeometryConfig.minSegmentSamples) {
      // 整段采样不足，未拟合：记录诊断原因（绝对下标覆盖整段）。
      diagnostics?.add(
        SeamSegmentDiagnostic(
          ranges: [(0, effective.length)],
          originalRanges: [(sampleOffset, sampleOffset + samples.length)],
          effectiveSamples: effective.length,
          candidates: const [],
          fitType: null,
          reason: SeamSegmentSkipReason.insufficientSamples,
          note: 'samples < ${SeamGeometryConfig.minSegmentSamples}, not fitted',
        ),
      );
      return result;
    }
    final segs = detectSegments(samples, effective);
    // 回溯合并：强制切分后回到原缝的段重新识别并合并（A→B→A 合并为一段）。
    mergeSegments(samples, effective, segs);
    final summaries = <String>[];
    final report = diagnostics;
    for (final span in segs) {
      final probe = report == null ? null : SeamSegmentProbe();
      final values = fitSegmentRanges(
        samples,
        effective,
        span.ranges,
        span.excluded,
        span.suspects,
        probe,
      );
      if (report != null && probe != null) {
        final originalRanges = <(int, int)>[
          for (final (s, e) in span.ranges)
            (
              sampleOffset + effective[s],
              sampleOffset +
                  (e < effective.length ? effective[e] : samples.length),
            ),
        ];
        report.add(
          SeamSegmentDiagnostic(
            ranges: span.ranges,
            originalRanges: originalRanges,
            effectiveSamples: probe.effectiveSamples,
            candidates: [for (final entry in probe.candidates) entry.freeze()],
            fitType: values?.fitType,
            note: values == null ? (probe.note ?? 'unavailable') : probe.note,
            reason: values == null ? probe.reason : null,
          ),
        );
      }
      summaries.add(
        values == null
            ? 'unavailable'
            : '${values.fitType.name}'
                  '/dihedral=${values.seamDihedralAngleDeg?.toStringAsFixed(0) ?? "-"}'
                  '/planView=${values.seamPlanViewAngleDeg?.toStringAsFixed(0) ?? "-"}'
                  '/incl=${values.seamInclinationDeg.toStringAsFixed(0)}',
      );
      if (values == null) continue;
      for (final (start, end) in span.ranges) {
        // 有效段 [start, end) 覆盖原始下标 [effective[start], effective[end])
        //（段尾之后的同坐标重复采样也属于该段）。
        final originalEnd = end < effective.length
            ? effective[end]
            : samples.length;
        for (var i = effective[start]; i < originalEnd; i++) {
          result[i] = (
            elapsed: result[i].elapsed,
            leftFaceInclinationDeg: values.leftFaceInclinationDeg,
            rightFaceInclinationDeg: values.rightFaceInclinationDeg,
            faceInclinationDeg: values.faceInclinationDeg,
            seamDihedralAngleDeg: values.seamDihedralAngleDeg,
            seamPlanViewAngleDeg: values.seamPlanViewAngleDeg,
            seamInclinationDeg: values.seamInclinationDeg,
            fitType: values.fitType,
          );
        }
      }
    }
    // 拟合结果摘要（诊断用，一次拟合一行）。
    AppLog.instance.info(
      '岩缝拟合 samples=${samples.length} effective=${effective.length} '
      'segments=${segs.length} $summaries',
    );
    return result;
  }
}
