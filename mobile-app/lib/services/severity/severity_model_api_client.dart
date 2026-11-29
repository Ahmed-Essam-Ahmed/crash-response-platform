// Real SeverityModelClient for the ML teammate's model hosted as an HTTP API.
// Enabled from AppServices when the app is built with
//   --dart-define=SEVERITY_API_URL=https://<his-server>
// Otherwise the MockSeverityModelClient stays in place.
//
// API contract (send this to the ML teammate):
//   POST <baseUrl>/assess      Content-Type: application/json
//   body  = FeatureVector.toJson()   (units in feature_vector.dart)
//   200 → {"is_crash": true|false,
//          "crash_probability": 0.0-1.0,
//          "severity": "low"|"medium"|"high",
//          "score": 0.0-1.0}
// Any error / non-200 / timeout → throws → rule-based fallback.

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/domain.dart';

class SeverityModelApiClient implements SeverityModelClient {
  SeverityModelApiClient(String baseUrl, {http.Client? client})
      : _endpoint = Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/assess'),
        _client = client ?? http.Client();

  static const configuredUrl = String.fromEnvironment('SEVERITY_API_URL');
  static bool get isConfigured => configuredUrl.isNotEmpty;

  final Uri _endpoint;
  final http.Client _client;

  @override
  Future<Severity> getSeverity(FeatureVector f, {SensorWindow? window}) async {
    final res = await _client.post(
      _endpoint,
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode(f.toJson()),
    );
    if (res.statusCode != 200) {
      throw StateError('Severity model HTTP ${res.statusCode}');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final level = switch (body['severity']) {
      'high' => SeverityLevel.high,
      'medium' => SeverityLevel.medium,
      _ => SeverityLevel.low,
    };
    final p = (body['crash_probability'] as num?)?.toDouble();
    final score = (body['score'] as num?)?.toDouble() ?? p ?? 0;
    return Severity(
      level: level,
      score: score,
      isCrash: body['is_crash'] as bool? ?? (p != null ? p >= 0.5 : true),
      crashProbability: p ?? score,
    );
  }
}
