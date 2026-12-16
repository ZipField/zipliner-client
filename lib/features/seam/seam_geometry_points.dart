import 'package:zipliner_client/features/seam/seam_analyzer.dart';

/// 有效采样 [start, end) 相对段首的坐标点集（跳过离群下标）。
List<List<double>> relativePoints(
  List<SeamPositionSample> samples,
  List<int> effective,
  int start,
  int end, [
  Set<int> excluded = const {},
]) {
  final origin = samples[effective[start]];
  return [
    for (var k = start; k < end; k++)
      if (!excluded.contains(k))
        [
          samples[effective[k]].x - origin.x,
          samples[effective[k]].height - origin.height,
          samples[effective[k]].z - origin.z,
        ],
  ];
}

/// 多段范围的坐标点集（相对 origin 有效下标处的采样）。
List<List<double>> pointsInRanges(
  List<SeamPositionSample> samples,
  List<int> effective,
  List<(int, int)> ranges,
  Set<int> excluded,
  int originIndex,
) {
  final origin = samples[effective[originIndex]];
  return [
    for (final (start, end) in ranges)
      for (var k = start; k < end; k++)
        if (!excluded.contains(k))
          [
            samples[effective[k]].x - origin.x,
            samples[effective[k]].height - origin.height,
            samples[effective[k]].z - origin.z,
          ],
  ];
}

/// 多段时间戳（秒），与 [pointsInRanges] 的点集一一对应。
List<double> elapsedInSeconds(
  List<SeamPositionSample> samples,
  List<int> effective,
  List<(int, int)> ranges,
  Set<int> excluded,
) => [
  for (final (start, end) in ranges)
    for (var k = start; k < end; k++)
      if (!excluded.contains(k))
        samples[effective[k]].activeElapsed.inMicroseconds / 1e6,
];
