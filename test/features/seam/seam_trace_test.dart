import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/features/seam/seam_trace.dart';

void main() {
  final origin = DateTime.utc(2026);
  DateTime at(int seconds) => origin.add(Duration(seconds: seconds));

  test('four seconds of unchanged height stay in the active clock', () {
    final trace = SeamTrace(at(0), 10)..record(at(1), 11);
    trace.record(at(4), 11);
    trace.record(at(5), 12);

    expect(trace.elapsed(at(5)), const Duration(seconds: 5));
    expect(trace.average(at(5)), closeTo(0.4, 1e-8));
  });

  test('the next change after rest adds one second and updates the trace', () {
    final trace = SeamTrace(at(0), 10)..record(at(1), 11);
    expect(trace.elapsed(at(5)), const Duration(seconds: 5));
    expect(trace.resting(at(6)), isTrue);
    expect(trace.elapsed(at(6)), const Duration(seconds: 1));

    trace.record(at(10), 12);
    expect(trace.points.last.elapsed, const Duration(seconds: 2));
    expect(trace.points.last.height, 12);
    trace.record(at(12), 14);
    expect(trace.finish(at(17)).last.elapsed, const Duration(seconds: 4));
    expect(trace.average(at(17)), 1);
  });

  test('a change exactly five seconds later counts as one resumed sample', () {
    final trace = SeamTrace(at(0), 10)..record(at(5), 11);
    expect(trace.elapsed(at(5)), const Duration(seconds: 1));
  });

  test('the recent average uses the last minute of effective time', () {
    final trace = SeamTrace(at(0), 0);
    for (var second = 1; second <= 30; second++) {
      trace.record(at(second), second.toDouble());
    }
    trace.record(at(40), 30);
    for (var second = 41; second <= 110; second++) {
      trace.record(at(second), 30.0 + (second - 40) * 2);
    }

    expect(trace.elapsed(at(110)), const Duration(seconds: 100));
    expect(trace.average(at(110)), closeTo(170 / 100, 1e-8));
    expect(trace.average(at(110), window: const Duration(minutes: 1)), 2);
    final first = trace.points.firstWhere(
      (point) => point.elapsed == const Duration(seconds: 30),
    );
    final afterRest = trace.points.firstWhere(
      (point) => point.elapsed == const Duration(seconds: 31),
    );
    final rolling = trace.points.firstWhere(
      (point) => point.elapsed == const Duration(seconds: 61),
    );
    expect(first.recentSpeed, 1);
    expect(afterRest.recentSpeed, closeTo(32 / 31, 1e-8));
    expect(rolling.recentSpeed, closeTo(91 / 60, 1e-8));
    expect(trace.points.last.recentSpeed, trace.recentSpeed(at(110)));
    expect(trace.finish(at(112)).last.recentSpeed, trace.recentSpeed(at(112)));
  });

  test(
    'a loss of coordinates does not restore rest or count a height jump',
    () {
      final trace = SeamTrace(at(0), 10)..record(at(1), 11);
      trace.suspend(at(7), at(4));
      expect(trace.elapsed(at(7)), const Duration(seconds: 1));
      trace
        ..record(at(15), 90)
        ..record(at(17), 92);

      expect(trace.finish(at(17)).any((point) => point.gap), isTrue);
      expect(trace.average(at(17)), 1);
      expect(trace.points.last.recentSpeed, 1);
    },
  );
}
