// Mobile app → hospital platform (Ahmed Essam's backend).
//
//   POST <HOSPITAL_API_URL>/cases               header X-Ingest-Key
//   GET  <HOSPITAL_API_URL>/cases/{id}/status   header X-Ingest-Key
//   GET  <HOSPITAL_API_URL>/health              (wake-up ping)
//
// Enabled with --dart-define=HOSPITAL_API_URL=... and HOSPITAL_INGEST_KEY=...
// Body follows contracts/README.md (`crash_detected` = POST /cases body).

import 'dart:async';
import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:http/http.dart' as http;

import '../../domain/domain.dart';

enum HospitalReportState { notConfigured, sending, sent, failed }

class HospitalCaseResult extends Equatable {
  const HospitalCaseResult(this.state, {this.alertId, this.error});
  const HospitalCaseResult.notConfigured() : this(HospitalReportState.notConfigured);
  const HospitalCaseResult.sending() : this(HospitalReportState.sending);

  final HospitalReportState state;
  final String? alertId;
  final String? error;

  @override
  List<Object?> get props => [state, alertId, error];
}

class HospitalCaseStatus extends Equatable {
  const HospitalCaseStatus({
    required this.status,
    required this.accepted,
    this.hospitalName,
    this.etaSceneSeconds,
    this.offeredTo = const [],
  });

  factory HospitalCaseStatus.fromJson(Map<String, dynamic> j) => HospitalCaseStatus(
        status: j['status'] as String? ?? 'detected',
        accepted: j['accepted'] as bool? ?? false,
        hospitalName: (j['hospital'] as Map<String, dynamic>?)?['name'] as String?,
        etaSceneSeconds: (j['eta_scene_seconds'] as num?)?.toInt(),
        offeredTo: [
          for (final h in (j['offered_to'] as List<dynamic>? ?? const [])) '$h',
        ],
      );

  final String status;
  final bool accepted;
  final String? hospitalName;
  final int? etaSceneSeconds;

  /// Hospitals the case is waiting on right now (pending offers).
  final List<String> offeredTo;

  bool get isFinished => status == 'closed' || status == 'cancelled';

  /// One line for the driver.
  String get label => switch (status) {
        'detected' || 'contacts_notified' => offeredTo.isEmpty
            ? 'Received — looking for an available hospital'
            : 'Received — waiting for the hospital to accept',
        'ambulance_assigned' => 'Ambulance assigned',
        'en_route_to_scene' => 'Ambulance on the way',
        'on_scene' => 'Ambulance has arrived',
        'en_route_to_hospital' => 'On the way to hospital',
        'at_hospital' => 'At hospital',
        'closed' => 'Case closed',
        'cancelled' => 'No hospital accepted — call emergency services',
        _ => status,
      };

  @override
  List<Object?> get props => [status, accepted, hospitalName, etaSceneSeconds, offeredTo];
}

/// Builds the POST /cases body. Pure — unit-tested.
Map<String, Object?> buildCasePayload({
  required AccidentEventResult result,
  required Severity? verdict,
  required bool fromModel,
  required double severity,
  required GeoLocation location,
  required MedicalProfile profile,
  required List<EmergencyContact> contacts,
  required String tripId,
}) {
  final f = result.features;
  final double? mlProb = verdict?.crashProbability;
  final aiConfirmed = fromModel && (verdict?.isCrash ?? false);
  final ruleConfidence = (result.confidence / 100).clamp(0.0, 1.0);
  final rollover =
      result.eventClass == EventClass.possibleRollover || f.orientationDelta >= 90;
  final speedText = '${f.speedBefore.round()} → ${f.speedAfter.round()} km/h';
  final peak = f.peakAccel.toStringAsFixed(1);
  final sorted = [...contacts]..sort((a, b) => a.priority.compareTo(b.priority));

  String? nonEmpty(String s) => s.trim().isEmpty ? null : s.trim();

  return {
    'schema_version': '1.0',
    'type': 'crash_detected',
    'trip_id': tripId,
    'severity': severity,
    // contracts: 'preliminary' when the AI could not be reached (conf ≤ 0.3).
    'severity_source': aiConfirmed ? 'ai' : 'preliminary',
    'severity_confidence': aiConfirmed
        ? double.parse((mlProb ?? 0).toStringAsFixed(3))
        : double.parse((ruleConfidence * 0.3).toStringAsFixed(3)),
    'severity_summary': aiConfirmed
        ? '${result.eventClass.label} confirmed by AI model; $speedText, peak $peak g.'
        : '${result.eventClass.label} (on-phone rules, AI unreachable); $speedText, peak $peak g.',
    'mechanism': rollover
        ? 'Possible rollover detected by the phone: $speedText, peak $peak g.'
        : 'Impact detected by the phone: $speedText, peak $peak g.',
    'occurred_at': result.timestamp.toUtc().toIso8601String(),
    'location': {'lat': location.latitude, 'lon': location.longitude},
    'detection': {
      'rule': result.eventClass.name,
      'rule_confidence': double.parse(ruleConfidence.toStringAsFixed(3)),
      'ai_reachable': fromModel,
      if (mlProb != null) 'ml_confidence': mlProb,
    },
    'impact_factors': {
      'impact_type': rollover ? 'rollover' : 'impact',
      'peak_g': double.parse(peak),
      'delta_v_mps': double.parse((f.deltaV / 3.6).toStringAsFixed(2)),
      'speed_before_kmh': f.speedBefore,
      'speed_after_kmh': f.speedAfter,
      'free_fall': f.freeFallFlag,
    },
    if (!profile.isEmpty)
      'patient': {
        if (nonEmpty(profile.fullName) != null) 'name': profile.fullName.trim(),
        if (profile.age != null) 'age': profile.age,
        if (profile.sex != null) 'sex': profile.sex,
        if (profile.sex != null) 'gender': profile.sex, // older backends
        if (profile.bloodType != null) 'blood_type': profile.bloodType,
        if (profile.conditions.isNotEmpty) 'conditions': profile.conditions,
        if (profile.medications.isNotEmpty) 'medications': profile.medications,
        if (profile.allergies.isNotEmpty) 'allergies': profile.allergies,
        if (nonEmpty(profile.notes) != null) 'notes': profile.notes.trim(),
      },
    'emergency_contacts': [
      for (final c in sorted)
        {'name': c.name, 'phone': c.phone, 'primary': identical(c, sorted.first)},
    ],
  };
}

class HospitalApiClient {
  HospitalApiClient(
    String baseUrl,
    this._ingestKey, {
    http.Client? client,
    this.retryDelays = const [Duration(seconds: 3), Duration(seconds: 10)],
  })  : _base = baseUrl.replaceAll(RegExp(r'/+$'), ''),
        _client = client ?? http.Client();

  static const configuredUrl = String.fromEnvironment('HOSPITAL_API_URL');
  static const configuredKey = String.fromEnvironment('HOSPITAL_INGEST_KEY');
  static bool get isConfigured => configuredUrl.isNotEmpty && configuredKey.isNotEmpty;

  final String _base;
  final String _ingestKey;
  final http.Client _client;
  final List<Duration> retryDelays;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'X-Ingest-Key': _ingestKey,
      };

  /// Sends the case; retries on network/server errors. Never throws.
  Future<HospitalCaseResult> report(Map<String, Object?> payload) async {
    final body = jsonEncode(payload);
    String error = 'unknown error';
    for (var attempt = 0; attempt <= retryDelays.length; attempt++) {
      if (attempt > 0) await Future<void>.delayed(retryDelays[attempt - 1]);
      try {
        final res = await _client
            .post(Uri.parse('$_base/cases'), headers: _headers, body: body)
            .timeout(const Duration(seconds: 15));
        if (res.statusCode == 201 || res.statusCode == 200) {
          final j = jsonDecode(res.body) as Map<String, dynamic>;
          return HospitalCaseResult(HospitalReportState.sent, alertId: j['alert_id'] as String?);
        }
        error = 'HTTP ${res.statusCode}';
        // 4xx = our payload or key is wrong; retrying will not help.
        if (res.statusCode >= 400 && res.statusCode < 500) break;
      } catch (err) {
        error = err.toString();
      }
    }
    return HospitalCaseResult(HospitalReportState.failed, error: error);
  }

  Future<HospitalCaseStatus> status(String alertId) async {
    final res = await _client
        .get(Uri.parse('$_base/cases/${Uri.encodeComponent(alertId)}/status'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) throw StateError('status HTTP ${res.statusCode}');
    return HospitalCaseStatus.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Wakes a sleeping free-tier server before it is needed.
  Future<void> ping() => wakeUp(_client, _base);
}

/// `GET {base}/health` and ignore the answer — the request itself wakes it.
Future<void> wakeUp(http.Client client, String base) async {
  try {
    await client.get(Uri.parse('$base/health')).timeout(const Duration(seconds: 60));
  } catch (_) {}
}
