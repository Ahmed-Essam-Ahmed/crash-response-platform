// DEMO MODE ONLY. Makes one believable crash recording (25 s of 50 Hz phone
// data, impact at 12 s) with randomized but physical values:
//   • peak 4.5–8 g (the phone sensor clips at ±8 g; ≥ 4.5 g always fires the
//     detector's instant trigger), impact pulse 80–180 ms;
//   • speed before 40–120 km/h, then down to 0–8 km/h within 1.5–3 s;
//   • one of four impact patterns (frontal, rear-end, side, rollover).
// Before replaying, the recording is shown to the AI model once ([aiCheck]).
// If the model says "no crash" a new one is drawn (max 5 tries), then the
// strongest pattern is used. Prototyped against random_forest_v1: 200/200
// random draws scored ≥ 0.53 (threshold 0.19).

import 'dart:async';
import 'dart:math' as math;

import '../../domain/domain.dart';

class DemoCrash {
  const DemoCrash({
    required this.samples,
    required this.pattern,
    required this.peakG,
    required this.speedBeforeKmh,
    required this.aiConfirmed,
    required this.attempts,
  });

  final List<SensorSample> samples;
  final String pattern;
  final double peakG;
  final double speedBeforeKmh;

  /// True when the AI model said "crash" for exactly this recording.
  final bool aiConfirmed;
  final int attempts;

  DemoCrash _withAi(bool confirmed, int attempts) => DemoCrash(
        samples: samples,
        pattern: pattern,
        peakG: peakG,
        speedBeforeKmh: speedBeforeKmh,
        aiConfirmed: confirmed,
        attempts: attempts,
      );
}

class DemoCrashGenerator {
  DemoCrashGenerator({
    math.Random? random,
    this.aiCheck,
    this.aiTimeout = const Duration(seconds: 6),
  }) : _rnd = random ?? math.Random();

  static const patterns = ['frontal', 'rearEnd', 'side', 'rollover'];
  static const patternLabels = {
    'frontal': 'Frontal collision',
    'rearEnd': 'Rear-end collision',
    'side': 'Side impact',
    'rollover': 'Rollover',
  };
  static const maxAttempts = 5;
  static const hz = 50;
  static const durationSec = 25.0;
  static const eventAtSec = 12.0;
  static const _g = 9.81;
  static const _clipG = 8.0;

  /// true = crash, false = no crash, null = AI unavailable.
  final Future<bool?> Function(List<SensorSample> samples)? aiCheck;
  final Duration aiTimeout;
  final math.Random _rnd;

  Future<DemoCrash> generate({required DateTime start}) async {
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      final crash = _make(start: start);
      final check = aiCheck;
      if (check == null) return crash._withAi(false, attempt);
      bool? verdict;
      try {
        verdict = await check(crash.samples).timeout(aiTimeout);
      } catch (_) {
        verdict = null;
      }
      if (verdict == null) return crash._withAi(false, attempt); // AI down: keep it
      if (verdict) return crash._withAi(true, attempt);
    }
    return _make(start: start, pattern: 'frontal', peakG: 8.0, speedBefore: 120)
        ._withAi(false, maxAttempts);
  }

  DemoCrash _make({
    required DateTime start,
    String? pattern,
    double? peakG,
    double? speedBefore,
  }) {
    final rnd = _rnd;
    double gauss(double sd) {
      final u1 = math.max(rnd.nextDouble(), 1e-12), u2 = rnd.nextDouble();
      return sd * math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
    }

    final pat = pattern ?? patterns[rnd.nextInt(patterns.length)];
    final peak = peakG ?? 4.5 + rnd.nextDouble() * 3.5;
    final before = speedBefore ?? 40 + rnd.nextDouble() * 80;
    final after = rnd.nextDouble() * 8;
    final stopSec = 1.5 + rnd.nextDouble() * 1.5;
    final pulseSec = 0.08 + rnd.nextDouble() * 0.1;
    final sign = rnd.nextBool() ? 1.0 : -1.0;
    final spin = 1.5 + rnd.nextDouble() * 2.5; // rad/s
    final tilt = rnd.nextDouble() * 0.3;
    // Dynamic part so that |gravity + impact| lands a little above the target
    // (sensor noise must never pull the measured peak under it).
    final dynPeak = math.sqrt(math.pow(peak + 0.15, 2) - 1);

    final n = (durationSec * hz).round();
    final out = <SensorSample>[];
    double? heldSpeed;
    var heldSecond = -1;

    for (var i = 0; i < n; i++) {
      final t = i / hz;
      final rel = t - eventAtSec;
      var grav = [0.0, 0.0, 1.0];
      final dyn = [0.0, 0.0, 0.0];
      final gyr = [0.0, 0.0, 0.0];
      final speed = rel < 0
          ? before
          : rel < stopSec
              ? before - (before - after) * (rel / stopSec)
              : after;
      final inPulse = rel >= 0 && rel < pulseSec;
      final tilted = [sign * tilt, 0.0, math.sqrt(1 - tilt * tilt)];

      switch (pat) {
        case 'frontal':
          if (inPulse) dyn[1] = -dynPeak;
          if (rel >= 0 && rel < 0.4) gyr[2] = sign * spin * 0.4;
          if (rel >= pulseSec) grav = tilted;
        case 'rearEnd':
          if (inPulse) dyn[1] = dynPeak;
          if (rel >= pulseSec && rel < pulseSec + 1.2) dyn[1] = -0.6; // braking after the hit
          if (rel >= 0 && rel < 0.3) gyr[0] = spin * 0.3;
        case 'side':
          if (inPulse) dyn[0] = sign * dynPeak;
          if (rel >= 0 && rel < 0.6) gyr[2] = sign * spin;
          if (rel >= pulseSec) grav = tilted;
        default: // rollover
          final rate = spin + 1.5;
          if (inPulse) dyn[0] = sign * dynPeak;
          if (rel >= 0 && rel < 1.0) {
            gyr[0] = rate;
            grav = [0.0, math.sin(rate * rel), math.cos(rate * rel)];
          }
          if (rel >= 1.0) grav = [0.0, math.sin(rate), math.cos(rate)];
      }

      double axis(int k) =>
          ((grav[k] + dyn[k]) * _g + gauss(0.4)).clamp(-_clipG * _g, _clipG * _g).toDouble();

      if (t.floor() != heldSecond) {
        heldSecond = t.floor();
        heldSpeed = speed; // GPS reports about once per second
      }

      out.add(SensorSample(
        timestamp: start.add(Duration(microseconds: (t * 1e6).round())),
        ax: axis(0),
        ay: axis(1),
        az: axis(2),
        gx: gyr[0] + gauss(0.03),
        gy: gyr[1] + gauss(0.03),
        gz: gyr[2] + gauss(0.03),
        speedKmh: heldSpeed,
      ));
    }
    return DemoCrash(
      samples: out,
      pattern: pat,
      peakG: peak,
      speedBeforeKmh: before,
      aiConfirmed: false,
      attempts: 1,
    );
  }
}
