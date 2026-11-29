// AI model V1 (Random Forest, ML teammate) — the crash verdict.
//
//   Mobile app → POST <AI_API_URL>/predict → crash / no_crash → mobile app
//
// Enabled when the app is built with
//   --dart-define=AI_API_URL=http://<server>:7001
// The app sends RAW readings only; the AI service computes its own 11
// features (accel/gyro magnitude max/mean/std, speed start/end/max/min/drop).
//
// Request  (units are what the model was trained on):
//   {"gsensor":   [[x,y,z], ...]   accelerometer, g (incl. gravity)
//    "gyro":      [[x,y,z], ...]   gyroscope, degrees/second
//    "gps_speed": [v, ...]}        GPS speed, km/h, one value per second
// Response:
//   {"prediction": "crash"|"no_crash", "is_crash": bool,
//    "crash_score": 0-1, "model_version": "random_forest_v1"}
//
// Any error / non-200 / timeout → throws → rule-based Crash Confidence.

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/domain.dart';

const double _g = 9.80665;
const double _radToDeg = 57.29577951308232;

/// Builds the /predict body from the app's sensor window: [preSec] before
/// the trigger and [postSec] after it (≈16 s total, as the model expects).
Map<String, Object> buildPredictRequest(
  SensorWindow window, {
  double preSec = 6,
  double postSec = 10,
}) {
  final from = window.eventTime.subtract(Duration(milliseconds: (preSec * 1000).round()));
  final to = window.eventTime.add(Duration(milliseconds: (postSec * 1000).round()));
  final samples = window.samples
      .where((s) => !s.timestamp.isBefore(from) && !s.timestamp.isAfter(to))
      .toList()
    ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  if (samples.isEmpty) {
    throw StateError('Sensor window has no samples around the event');
  }

  double r4(double v) => (v * 10000).roundToDouble() / 10000;

  final gsensor = [
    for (final s in samples) [r4(s.ax / _g), r4(s.ay / _g), r4(s.az / _g)],
  ];
  final gyro = [
    for (final s in samples)
      [r4(s.gx * _radToDeg), r4(s.gy * _radToDeg), r4(s.gz * _radToDeg)],
  ];

  // GPS speed: one reading per second (last known speed in each second).
  final speeds = <double>[];
  double? last;
  final start = samples.first.timestamp;
  var second = 0;
  for (final s in samples) {
    final sec = s.timestamp.difference(start).inMilliseconds ~/ 1000;
    while (second < sec) {
      if (last != null) speeds.add(last);
      second++;
    }
    if (s.speedKmh != null) last = s.speedKmh;
  }
  if (last != null) speeds.add(last);
  if (speeds.isEmpty) speeds.add(0); // no GPS fix at all

  return {
    'gsensor': gsensor,
    'gyro': gyro,
    'gps_speed': [for (final v in speeds) r4(v)],
  };
}

class CrashPredictionApiClient implements SeverityModelClient {
  CrashPredictionApiClient(String baseUrl, {http.Client? client})
      : _endpoint = Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/predict'),
        _client = client ?? http.Client();

  static const configuredUrl = String.fromEnvironment('AI_API_URL');
  static bool get isConfigured => configuredUrl.isNotEmpty;

  final Uri _endpoint;
  final http.Client _client;

  @override
  Future<Severity> getSeverity(FeatureVector f, {SensorWindow? window}) async {
    if (window == null) throw StateError('AI model needs the raw sensor window');
    final res = await _client.post(
      _endpoint,
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode(buildPredictRequest(window)),
    );
    if (res.statusCode != 200) {
      throw StateError('AI model HTTP ${res.statusCode}: ${res.body}');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final score = (body['crash_score'] as num).toDouble();
    final isCrash = body['is_crash'] as bool? ?? body['prediction'] == 'crash';
    // V1 is binary (crash / no crash) — a confirmed crash escalates.
    return Severity(
      level: isCrash ? SeverityLevel.high : SeverityLevel.low,
      score: score,
      isCrash: isCrash,
      crashProbability: score,
    );
  }
}
