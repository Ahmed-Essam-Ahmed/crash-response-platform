// Ahmed — automatic session start/stop (locked decision 1), driven by a
// fake GPS stream: no device, no plugins.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:safedrive/domain/domain.dart';
import 'package:safedrive/services/driving/auto_driving_detector.dart';

void main() {
  late StreamController<SpeedFix> gps;
  late AutoDrivingDetector detector;
  final t0 = DateTime(2026, 11, 19, 12);

  Future<void> fix(double kmh, int sec) async {
    gps.add((speedKmh: kmh, at: t0.add(Duration(seconds: sec))));
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() {
    gps = StreamController<SpeedFix>();
    detector =
        AutoDrivingDetector(fixSource: () => gps.stream, probeGyroscope: false);
  });

  tearDown(() async {
    detector.dispose();
    await gps.close();
  });

  test('sustained speed above 20 km/h for 30 s auto-starts a session',
      () async {
    for (var s = 0; s <= 25; s += 5) {
      await fix(40, s);
    }
    expect(detector.current.status, DrivingStatus.idle);
    await fix(40, 31);
    expect(detector.current.status, DrivingStatus.driving);
    expect(detector.current.autoDetected, isTrue);
    expect(detector.current.sensors.gps, isTrue);
  });

  test('a short burst of speed does not start a session', () async {
    await fix(40, 0);
    await fix(40, 20);
    await fix(5, 25); // dwell broken
    await fix(40, 40);
    expect(detector.current.status, DrivingStatus.idle);
  });

  test('5 minutes stationary ends an auto session', () async {
    await fix(50, 0);
    await fix(50, 31);
    expect(detector.current.status, DrivingStatus.driving);
    await fix(0, 40);
    await fix(0, 200);
    expect(detector.current.status, DrivingStatus.driving);
    await fix(0, 341);
    expect(detector.current.status, DrivingStatus.idle);
  });

  test('manual sessions are never auto-stopped', () async {
    await detector.startManual();
    await fix(0, 0);
    await fix(0, 600);
    expect(detector.current.status, DrivingStatus.driving);
    expect(detector.current.autoDetected, isFalse);
    await detector.stopManual();
    expect(detector.current.status, DrivingStatus.idle);
  });

  test('a GPS stream that never emits is restarted (Android plugin race)',
      () async {
    var subscriptions = 0;
    final live = StreamController<SpeedFix>();
    final silent = StreamController<SpeedFix>(); // never emits, never closes
    final d = AutoDrivingDetector(
      fixSource: () {
        subscriptions++;
        // 1st: silent forever, like geolocator before its service is bound.
        return subscriptions == 1 ? silent.stream : live.stream;
      },
      noFixTimeout: const Duration(milliseconds: 50),
      probeGyroscope: false,
    );
    expect(d.current.sensors.gps, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(subscriptions, 2);
    live.add((speedKmh: 30, at: t0));
    await Future<void>.delayed(Duration.zero);
    expect(d.current.sensors.gps, isTrue);
    expect(d.current.speedKmh, 30);
    d.dispose();
    await live.close();
    await silent.close();
  });
}
