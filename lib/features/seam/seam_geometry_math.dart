import 'dart:math' as math;

import 'seam_geometry_config.dart';

/// 不可变二维向量（截面几何）。
class Vec2 {
  const Vec2(this.x, this.y);

  factory Vec2.fromList(List<double> v) => Vec2(v[0], v[1]);

  final double x;
  final double y;

  Vec2 operator -() => Vec2(-x, -y);

  Vec2 operator +(Vec2 o) => Vec2(x + o.x, y + o.y);

  Vec2 operator -(Vec2 o) => Vec2(x - o.x, y - o.y);

  Vec2 operator *(double f) => Vec2(x * f, y * f);

  double dot(Vec2 o) => x * o.x + y * o.y;

  double get norm => math.sqrt(x * x + y * y);

  /// 归一化；零向量与原始实现同口径（除以模长，不特判）。
  Vec2 get normalized {
    final n = norm;
    return Vec2(x / n, y / n);
  }

  List<double> toList() => [x, y];

  @override
  String toString() => '($x,$y)';
}

/// 不可变三维向量（岩壁法向量、缝轴线等几何方向）。
class Vec3 {
  const Vec3(this.x, this.y, this.z);

  static const Vec3 zero = Vec3(0.0, 0.0, 0.0);

  factory Vec3.fromList(List<double> v) => Vec3(v[0], v[1], v[2]);

  final double x;
  final double y;
  final double z;

  Vec3 operator -() => Vec3(-x, -y, -z);

  Vec3 operator +(Vec3 o) => Vec3(x + o.x, y + o.y, z + o.z);

  Vec3 operator -(Vec3 o) => Vec3(x - o.x, y - o.y, z - o.z);

  Vec3 operator *(double f) => Vec3(x * f, y * f, z * f);

  double dot(Vec3 o) => x * o.x + y * o.y + z * o.z;

  Vec3 cross(Vec3 o) =>
      Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);

  double get norm => math.sqrt(x * x + y * y + z * z);

  /// 归一化；零向量与原始实现同口径（除以模长，不特判）。
  Vec3 get normalized {
    final n = norm;
    return Vec3(x / n, y / n, z / n);
  }

  List<double> toList() => [x, y, z];

  @override
  String toString() => '($x,$y,$z)';
}

// ---- 点云上的向量运算（与原始实现的运算顺序逐项一致） ----

/// 三维向量归一化（零向量不特判，与原始实现同口径）。
List<double> normalized3(List<double> v) {
  final length = norm3(v);
  return [v[0] / length, v[1] / length, v[2] / length];
}

List<double> sub3(List<double> a, List<double> b) => [
  a[0] - b[0],
  a[1] - b[1],
  a[2] - b[2],
];

List<double> scaled3(List<double> v, double factor) => [
  v[0] * factor,
  v[1] * factor,
  v[2] * factor,
];

double dot3(List<double> a, List<double> b) =>
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

double dot2(List<double> a, List<double> b) => a[0] * b[0] + a[1] * b[1];

List<double> cross3(List<double> a, List<double> b) => [
  a[1] * b[2] - a[2] * b[1],
  a[2] * b[0] - a[0] * b[2],
  a[0] * b[1] - a[1] * b[0],
];

double norm3(List<double> v) =>
    math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);

double norm2(List<double> v) => math.sqrt(v[0] * v[0] + v[1] * v[1]);

/// 点到平面（[origin]，单位法向 [unit]）的距离。
double pointPlaneDistance(List<double> p, Vec3 origin, Vec3 unit) =>
    ((p[0] - origin.x) * unit.x +
            (p[1] - origin.y) * unit.y +
            (p[2] - origin.z) * unit.z)
        .abs();

double radiansToDegrees(double radians) => radians * 180 / math.pi;

double medianOf(List<double> values) {
  values.sort();
  final count = values.length;
  if (count.isEven) {
    return (values[count ~/ 2 - 1] + values[count ~/ 2]) / 2;
  }
  return values[count ~/ 2];
}

/// 点云的 2×2 协方差矩阵（截面点云 PCA 用）。
List<List<double>> covariance2d(List<List<double>> pts) {
  var mu = 0.0, mv = 0.0;
  for (final p in pts) {
    mu += p[0];
    mv += p[1];
  }
  mu /= pts.length;
  mv /= pts.length;
  var uu = 0.0, vv = 0.0, uv = 0.0;
  for (final p in pts) {
    final du = p[0] - mu;
    final dv = p[1] - mv;
    uu += du * du;
    vv += dv * dv;
    uv += du * dv;
  }
  final n = pts.length;
  return [
    [uu / n, uv / n],
    [uv / n, vv / n],
  ];
}

/// 内点集的 3×3 协方差矩阵；内点不足（<[minFacePoints]）返回 null。
List<List<double>>? covariance3d(List<List<double>> points, List<int> inliers) {
  var cx = 0.0, cy = 0.0, cz = 0.0;
  for (final k in inliers) {
    cx += points[k][0];
    cy += points[k][1];
    cz += points[k][2];
  }
  final count = inliers.length;
  if (count < SeamGeometryConfig.minFacePoints) return null;
  cx /= count;
  cy /= count;
  cz /= count;
  final covariance = List.generate(3, (_) => List<double>.filled(3, 0.0));
  for (final k in inliers) {
    final dx = points[k][0] - cx;
    final dy = points[k][1] - cy;
    final dz = points[k][2] - cz;
    covariance[0][0] += dx * dx;
    covariance[0][1] += dx * dy;
    covariance[0][2] += dx * dz;
    covariance[1][1] += dy * dy;
    covariance[1][2] += dy * dz;
    covariance[2][2] += dz * dz;
  }
  for (var r = 0; r < 3; r++) {
    for (var c = 0; c < 3; c++) {
      covariance[r][c] /= count;
    }
  }
  covariance[1][0] = covariance[0][1];
  covariance[2][0] = covariance[0][2];
  covariance[2][1] = covariance[1][2];
  return covariance;
}

/// 2×2 实对称矩阵特征分解，特征值从大到小（截面点云 PCA 用）。
List<(double, List<double>)> eigenDecomposition2d(List<List<double>> matrix) {
  final a = matrix[0][0];
  final b = matrix[0][1];
  final c = matrix[1][1];
  final trace = a + c;
  final disc = math.sqrt(math.max(0, (a - c) * (a - c) / 4 + b * b));
  final l1 = trace / 2 + disc;
  final l2 = trace / 2 - disc;
  List<double> vector(double l) {
    // (A − λI)v = 0
    final x = b;
    final y = l - a;
    if (x.abs() < 1e-12 && y.abs() < 1e-12) return [1.0, 0.0];
    if (x.abs() < 1e-12) return [1.0, 0.0];
    final length = math.sqrt(x * x + y * y);
    return [x / length, y / length];
  }

  final v1 = vector(l1);
  final v2 = [-v1[1], v1[0]];
  return [(l1, v1), (l2, v2)];
}

/// 3×3 实对称矩阵的循环 Jacobi 特征分解，按特征值从大到小返回。
List<(double, List<double>)> eigenDecomposition3d(List<List<double>> matrix) {
  final m = [
    for (final row in matrix) [...row],
  ];
  final v = List.generate(3, (i) => List<double>.filled(3, 0.0)..[i] = 1.0);
  for (var sweep = 0; sweep < 32; sweep++) {
    var off = 0.0;
    for (var p = 0; p < 3; p++) {
      for (var q = p + 1; q < 3; q++) {
        off += m[p][q] * m[p][q];
      }
    }
    if (off < 1e-22) break;
    for (var p = 0; p < 3; p++) {
      for (var q = p + 1; q < 3; q++) {
        if (m[p][q].abs() < 1e-14) continue;
        final theta = (m[q][q] - m[p][p]) / (2 * m[p][q]);
        final sign = theta >= 0 ? 1.0 : -1.0;
        final t = sign / (theta.abs() + math.sqrt(theta * theta + 1));
        final c = 1 / math.sqrt(t * t + 1);
        final s = t * c;
        for (var k = 0; k < 3; k++) {
          final mkp = m[k][p], mkq = m[k][q];
          m[k][p] = c * mkp - s * mkq;
          m[k][q] = s * mkp + c * mkq;
        }
        for (var k = 0; k < 3; k++) {
          final mpk = m[p][k], mqk = m[q][k];
          m[p][k] = c * mpk - s * mqk;
          m[q][k] = s * mpk + c * mqk;
        }
        for (var k = 0; k < 3; k++) {
          final vkp = v[k][p], vkq = v[k][q];
          v[k][p] = c * vkp - s * vkq;
          v[k][q] = s * vkp + c * vkq;
        }
      }
    }
  }
  final pairs = <(double, List<double>)>[
    for (var i = 0; i < 3; i++) (m[i][i], [v[0][i], v[1][i], v[2][i]]),
  ];
  pairs.sort((a, b) => b.$1.compareTo(a.$1));
  return pairs;
}
