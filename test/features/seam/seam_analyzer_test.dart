import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/features/seam/seam_analyzer.dart';

SeamHeightSample sample(int seconds, double height) => SeamHeightSample(
  DateTime.utc(2026).add(Duration(seconds: seconds)),
  0,
  height,
  0,
);

void main() {
  test('只按朝目标方向的净进度估算，到达时允许跨过目标', () {
    final ascent = SeamMotionAnalyzer.analyze(
      [sample(0, 100), sample(5, 101)],
      102,
      1,
    );
    final retreat = SeamMotionAnalyzer.analyze(
      [sample(0, 101), sample(5, 100)],
      102,
      1,
    );
    expect(ascent.remainingTime, const Duration(seconds: 5));
    expect(retreat.remainingTime, isNull);
    expect(SeamMotionAnalyzer.reached(102.1, 102, 1), isTrue);
    expect(SeamMotionAnalyzer.reached(99.9, 100, -1), isTrue);
  });

  test('断流后的新坐标不把离线这段位移算进实时估算', () {
    final estimate = SeamMotionAnalyzer.analyze(
      [sample(0, 100), sample(20, 110)],
      115,
      1,
    );
    expect(estimate.remainingTime, isNull);
    expect(estimate.remainingHeight, 5);
  });
}
