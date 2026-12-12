import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:safedrive/application/demo/demo_crash_generator.dart';
import 'package:safedrive/domain/domain.dart';

double _peakG(List<SensorSample> s) =>
    s.map((x) => math.sqrt(x.ax * x.ax + x.ay * x.ay + x.az * x.az) / 9.81).reduce(math.max);

void main() {
  final start = DateTime(2026, 12, 12, 10);

  test('every generated crash stays within physical limits', () async {
    final gen = DemoCrashGenerator(random: math.Random(7));
    for (var i = 0; i < 100; i++) {
      final c = await gen.generate(start: start);
      expect(c.peakG, inInclusiveRange(4.5, 8.0));
      expect(c.speedBeforeKmh, inInclusiveRange(40, 120));
      expect(DemoCrashGenerator.patterns, contains(c.pattern));
      expect(_peakG(c.samples), greaterThanOrEqualTo(4.5)); // the 4.5 g instant trigger always fires
      expect(c.samples.first.speedKmh, closeTo(c.speedBeforeKmh, 0.01));
      expect(c.samples.last.speedKmh, lessThanOrEqualTo(c.speedBeforeKmh - 25)); // Δv ≥ 25 km/h
      expect(c.samples.length, greaterThan(16 * 50)); // ≥ 16 s at 50 Hz around the event
    }
  });

  test('regenerates until the AI says crash', () async {
    final answers = [false, false, true];
    var calls = 0;
    final gen = DemoCrashGenerator(random: math.Random(1), aiCheck: (_) async => answers[calls++]);
    final c = await gen.generate(start: start);
    expect(calls, 3);
    expect(c.aiConfirmed, isTrue);
    expect(c.attempts, 3);
  });

  test('after 5 refusals it uses the strongest pattern', () async {
    var calls = 0;
    final gen = DemoCrashGenerator(random: math.Random(2), aiCheck: (_) async {
      calls++;
      return false;
    });
    final c = await gen.generate(start: start);
    expect(calls, 5);
    expect(c.aiConfirmed, isFalse);
    expect(c.peakG, 8.0);
    expect(c.speedBeforeKmh, 120);
  });

  test('an unreachable AI never hangs the demo', () async {
    final gen = DemoCrashGenerator(
      random: math.Random(3),
      aiCheck: (_) => Completer<bool?>().future, // never answers
      aiTimeout: const Duration(milliseconds: 50),
    );
    final c = await gen.generate(start: start).timeout(const Duration(seconds: 2));
    expect(c.aiConfirmed, isFalse);
    expect(c.attempts, 1);
  });

  test('AI error (null) keeps the generated crash', () async {
    final gen = DemoCrashGenerator(random: math.Random(4), aiCheck: (_) async => null);
    final c = await gen.generate(start: start);
    expect(c.aiConfirmed, isFalse);
    expect(c.attempts, 1);
  });
}
