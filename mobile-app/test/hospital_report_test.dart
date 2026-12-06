// Confirmed crash → POST /cases on the hospital platform, with severity 1–10,
// the AI verdict, the medical profile and the contacts.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:safedrive/application/emergency/emergency_cubit.dart';
import 'package:safedrive/application/emergency/severity_scale.dart';
import 'package:safedrive/domain/domain.dart';
import 'package:safedrive/services/hospital/hospital_api_client.dart';
import 'package:safedrive/services/mocks/mock_detection_engine.dart';
import 'package:safedrive/services/mocks/mock_driving_detector.dart';
import 'package:safedrive/services/mocks/mock_severity_client.dart';
import 'package:safedrive/services/storage/contacts_repository.dart';
import 'package:safedrive/services/storage/event_repository_memory.dart';
import 'package:safedrive/services/storage/medical_profile_repository.dart';
import 'package:safedrive/services/storage/settings_repository.dart';

import 'fakes.dart';

const _site = GeoLocation(latitude: 30.05, longitude: 31.24, speedKmh: 0);
const _profile = MedicalProfile(
  fullName: 'Ahmed Test',
  age: 24,
  sex: 'male',
  bloodType: 'O+',
  allergies: ['Penicillin'],
);
const _contacts = [
  EmergencyContact(id: '2', name: 'Dad', phone: '01000000002', priority: 2),
  EmergencyContact(id: '1', name: 'Mom', phone: '01000000001', priority: 1),
];

void main() {
  test('payload follows the contract (crash_detected = POST /cases body)', () {
    final r = MockDetectionEngine.buildResult(EventClass.severeAccident);
    final p = buildCasePayload(
      result: r,
      verdict: const Severity(
          level: SeverityLevel.high, score: 0.82, isCrash: true, crashProbability: 0.82),
      fromModel: true,
      severity: SeverityScale.of(r),
      location: _site,
      profile: _profile,
      contacts: _contacts,
      tripId: 'trip-1',
    );
    expect(p['location'], {'lat': 30.05, 'lon': 31.24});
    expect(p['severity_source'], 'ai');
    expect(p['severity_confidence'], 0.82);
    expect(p['severity'] as double, inInclusiveRange(6, 10));
    expect((p['impact_factors']! as Map)['impact_type'], isNotNull);
    final patient = p['patient']! as Map;
    expect(patient['blood_type'], 'O+');
    expect(patient['sex'], 'male');
    final contacts = p['emergency_contacts']! as List;
    expect((contacts.first as Map)['name'], 'Mom'); // priority 1 first
    expect((contacts.first as Map)['primary'], isTrue);
    expect((contacts.last as Map)['primary'], isFalse);
    expect(DateTime.tryParse(p['occurred_at']! as String), isNotNull);
    jsonEncode(p); // must be serialisable
  });

  test('AI unreachable → preliminary with confidence ≤ 0.3', () {
    final r = MockDetectionEngine.buildResult(EventClass.severeAccident);
    final p = buildCasePayload(
      result: r,
      verdict: null,
      fromModel: false,
      severity: SeverityScale.of(r),
      location: _site,
      profile: const MedicalProfile(),
      contacts: const [],
      tripId: 't',
    );
    expect(p['severity_source'], 'preliminary');
    expect(p['severity_confidence'] as double, lessThanOrEqualTo(0.3));
    expect(p.containsKey('patient'), isFalse); // empty profile is not sent
  });

  test('severity scale: rollover and severe crashes are never minor', () {
    for (final c in [EventClass.severeAccident, EventClass.possibleRollover]) {
      final s = SeverityScale.of(MockDetectionEngine.buildResult(c));
      expect(s, inInclusiveRange(6, 10), reason: c.name);
    }
    final pothole = SeverityScale.of(MockDetectionEngine.buildResult(EventClass.pothole));
    expect(pothole, inInclusiveRange(1, 10));
  });

  test('report retries a server error, then returns the alert id', () async {
    var calls = 0;
    final client = HospitalApiClient('http://h.test/', 'k',
        retryDelays: const [Duration.zero, Duration.zero],
        client: MockClient((req) async {
          calls++;
          expect(req.url.toString(), 'http://h.test/cases');
          expect(req.headers['X-Ingest-Key'] ?? req.headers['x-ingest-key'], 'k');
          return calls == 1
              ? http.Response('down', 503)
              : http.Response('{"alert_id":"A-1"}', 201);
        }));
    final r = await client.report({'location': {'lat': 1, 'lon': 2}});
    expect(r.state, HospitalReportState.sent);
    expect(r.alertId, 'A-1');
    expect(calls, 2);
  });

  test('wrong key (401) is not retried and reports failure', () async {
    var calls = 0;
    final client = HospitalApiClient('http://h.test', 'bad',
        retryDelays: const [Duration.zero, Duration.zero],
        client: MockClient((_) async {
          calls++;
          return http.Response('{"detail":"invalid ingest key"}', 401);
        }));
    final r = await client.report(const {});
    expect(r.state, HospitalReportState.failed);
    expect(calls, 1);
  });

  test('status is parsed for the driver', () async {
    final client = HospitalApiClient('http://h.test', 'k',
        client: MockClient((req) async {
          expect(req.url.path, '/cases/A-1/status');
          return http.Response(
              '{"status":"en_route_to_scene","accepted":true,'
              '"hospital":{"name":"Near General"},"eta_scene_seconds":420}',
              200);
        }));
    final s = await client.status('A-1');
    expect(s.accepted, isTrue);
    expect(s.hospitalName, 'Near General');
    expect(s.label, 'Ambulance on the way');
    expect(s.isFinished, isFalse);
  });

  test('status before acceptance names the hospital it was offered to', () {
    final s = HospitalCaseStatus.fromJson({
      'status': 'contacts_notified',
      'accepted': false,
      'offered_to': ['Riverside Trauma Centre'],
    });
    expect(s.offeredTo, ['Riverside Trauma Centre']);
    expect(s.label, 'Received — waiting for the hospital to accept');
    expect(HospitalCaseStatus.fromJson({'status': 'detected'}).label,
        'Received — looking for an available hospital');
  });

  test('cubit: dispatch reports the case and shows it on the active state', () async {
    Map<String, dynamic>? sent;
    final hospital = HospitalApiClient('http://h.test', 'k',
        retryDelays: const [],
        client: MockClient((req) async {
          sent = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response('{"alert_id":"A-9"}', 201);
        }));
    final engine = MockDetectionEngine();
    final cubit = EmergencyCubit(
      engine: engine,
      severityModel: MockSeverityModelClient(),
      events: InMemoryEventRepository(),
      contacts: InMemoryContactsRepository(_contacts),
      settings: InMemorySettingsRepository(),
      location: FakeLocationProvider(_site),
      dispatcher: RecordingDispatcher(),
      driving: MockDrivingDetector(),
      hospital: hospital,
      medical: InMemoryMedicalProfileRepository(_profile),
      severityTimeout: const Duration(seconds: 1),
    );
    engine.emit(EventClass.severeAccident);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(cubit.state, isA<EmergencyCountdown>());
    await cubit.dispatch();
    final s = cubit.state as EmergencyActive;
    expect(s.hospital.state, HospitalReportState.sent);
    expect(s.hospital.alertId, 'A-9');
    expect(sent!['location'], {'lat': 30.05, 'lon': 31.24});
    expect((sent!['patient'] as Map)['name'], 'Ahmed Test');
    await cubit.close();
    engine.dispose();
  });
}
