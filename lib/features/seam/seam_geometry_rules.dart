import 'dart:math' as math;

import 'seam_geometry_config.dart';
import 'seam_geometry_math.dart';

/// 面倾角：面与水平面的夹角（法向量 Y 分量的反余弦）。
double faceInclinationDeg(List<double> normal) =>
    radiansToDegrees(math.acos(normal[1].abs().clamp(0.0, 1.0)));

/// 面倾角产品规则：45° 与以下是可站立的平台，不是墙——拟合出的任何一面
/// ≤45° 即按平台处理（该面无效、该候选不画）；缝线倾角本身没有 45° 下限
/// （两面 84.5°/69.1° 的陡壁可以形成 42.06° 的缝线，仍可蹭）。轴线单独
/// 拟合（贴死缝）不按轴判平台：墙面倾角未知。
bool isFaceSeamable(double faceInclinationDeg) =>
    faceInclinationDeg > SeamGeometryConfig.minFaceInclinationDeg;

/// 覆盖率门槛：内点合计占段内有效采样的最低比例（双面为两侧内点之和，
/// 单面为单面内点）。
bool hasSufficientCoverage(double coverage) =>
    coverage >= SeamGeometryConfig.minInlierFraction;

/// 缝线倾角：轴线与水平面夹角。
double seamAxisInclinationDeg(List<double> axis) =>
    radiansToDegrees(math.asin(axis[1].abs().clamp(0.0, 1.0)));
