// The app ↔ AI model V1 link: raw window in the model's units → /predict.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:safedrive/domain/domain.dart';
import 'package:safedrive/services/severity/crash_prediction_api_client.dart';

final _t0 = DateTime(2026, 11, 19, 12);

/// 30 s window at 50 Hz, event at +20 s, speed 60 km/h dropping to 0 after.
SensorWindow _window() {
  final samples = <SensorSample>[];
  for (var i = 0; i < 1500; i++) {
    final t = _t0.add(Duration(milliseconds: i * 20));
    final afterCrash = i >= 1000;
    samples.add(SensorSample(
      timestamp: t,
      ax: 0,
      ay: 0,
      az: 9.80665,
      gx: 0,
      gy: 0,
      gz: 3.14159265358979 / 180 * 90, // 90 deg/s
      speedKmh: afterCrash ? 0 : 60,
    ));
  }
  return SensorWindow(id: 'w1', eventTime: _t0.add(const Duration(seconds: 20)), samples: samples);
}

const _f = FeatureVector(
  peakAccel: 5,
  meanAccel: 1.2,
  stdAccelPerAxis: Axis3(0.3, 0.3, 0.3),
  jerkMax: 40,
  gyroEnergy: 2,
  orientationDelta: 10,
  speedBefore: 60,
  speedAfter: 0,
  deltaV: 60,
  stopTime: 1,
  postEventMovement: 0,
  eventDuration: 0.05,
  freeFallFlag: false,
  saturationDuration: 0,
);

void main() {
  test('request: 16 s window, accel in g, gyro in deg/s, 1 Hz speed in km/h', () {
    final body = buildPredictRequest(_window());
    final g = body['gsensor']! as List;
    final gyro = body['gyro']! as List;
    final speed = body['gps_speed']! as List;

    expect(g.length, inInclusiveRange(799, 801)); // 16 s at 50 Hz
    expect(gyro.length, g.length);
    expect((g.first as List)[2], closeTo(1.0, 1e-3));
    expect((gyro.first as List)[2], closeTo(90, 1e-2));
    expect(speed.length, inInclusiveRange(15, 17));
    expect(speed.first, 60);
    expect(speed.last, 0);
  });

  test('crash response → escalating verdict', () async {
    late Map<String, dynamic> sent;
    final client = CrashPredictionApiClient('http://ai.test:8000/', client: MockClient((req) async {
      expect(req.url.toString(), 'http://ai.test:8000/predict');
      sent = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
          '{"prediction":"crash","is_crash":true,"crash_score":0.82,"model_version":"random_forest_v1"}',
          200);
    }));
    final s = await client.getSeverity(_f, window: _window());
    expect(sent.keys, containsAll(['gsensor', 'gyro', 'gps_speed']));
    expect(s.isCrash, isTrue);
    expect(s.escalates, isTrue);
    expect(s.crashProbability, 0.82);
  });

  test('no_crash response → no alert', () async {
    final client = CrashPredictionApiClient('http://ai.test', client: MockClient((_) async =>
        http.Response('{"prediction":"no_crash","is_crash":false,"crash_score":0.06}', 200)));
    final s = await client.getSeverity(_f, window: _window());
    expect(s.isCrash, isFalse);
    expect(s.escalates, isFalse);
  });

  test('server error → throws (app falls back to rule-based confidence)', () async {
    final client = CrashPredictionApiClient('http://ai.test',
        client: MockClient((_) async => http.Response('boom', 500)));
    expect(() => client.getSeverity(_f, window: _window()), throwsStateError);
    expect(() => client.getSeverity(_f), throwsStateError);
  });

  test('demo pre-check: isCrash() tags the request X-Source: demo for the AI log', () async {
    late http.Request seen;
    final client = CrashPredictionApiClient('http://ai.test', source: 'demo',
        client: MockClient((req) async {
      seen = req;
      return http.Response('{"prediction":"crash","is_crash":true,"crash_score":0.7}', 200);
    }));
    expect(await client.isCrash(_window()), isTrue);
    expect(seen.headers['X-Source'], 'demo');
  });

  test('the app\'s own requests carry no X-Source (logged as "app")', () async {
    late http.Request seen;
    final client = CrashPredictionApiClient('http://ai.test', client: MockClient((req) async {
      seen = req;
      return http.Response('{"prediction":"no_crash","is_crash":false,"crash_score":0.1}', 200);
    }));
    await client.getSeverity(_f, window: _window());
    expect(seen.headers.containsKey('X-Source'), isFalse);
  });
}
