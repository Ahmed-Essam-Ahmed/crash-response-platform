// The AI model gives the crash verdict: it can veto a rule-based accident,
// and the rule-based Crash Confidence takes over only when it is offline.

import 'package:flutter_test/flutter_test.dart';
import 'package:safedrive/application/emergency/emergency_cubit.dart';
import 'package:safedrive/domain/domain.dart';
import 'package:safedrive/services/mocks/mock_detection_engine.dart';
import 'package:safedrive/services/mocks/mock_driving_detector.dart';
import 'package:safedrive/services/storage/contacts_repository.dart';
import 'package:safedrive/services/storage/event_repository_memory.dart';
import 'package:safedrive/services/storage/settings_repository.dart';

import 'fakes.dart';

class _NotACrashModel implements SeverityModelClient {
  @override
  Future<Severity> getSeverity(FeatureVector f, {SensorWindow? window}) async => const Severity(
        level: SeverityLevel.high,
        score: 0.9,
        isCrash: false,
        crashProbability: 0.1,
      );
}

void main() {
  test('model says "not a crash" → no countdown even for a severe-looking event',
      () async {
    final engine = MockDetectionEngine();
    final events = InMemoryEventRepository();
    final cubit = EmergencyCubit(
      engine: engine,
      severityModel: _NotACrashModel(),
      events: events,
      contacts: InMemoryContactsRepository(const [
        EmergencyContact(id: '1', name: 'Mom', phone: '01012345678', priority: 1),
      ]),
      settings: InMemorySettingsRepository(),
      location: FakeLocationProvider(),
      dispatcher: RecordingDispatcher(),
      driving: MockDrivingDetector(),
      severityTimeout: const Duration(seconds: 1),
    );

    engine.emit(EventClass.severeAccident);
    await Future<void>.delayed(const Duration(milliseconds: 300));

    expect(cubit.state, isA<EmergencyIdle>());
    final h = await events.history();
    expect(h.single.status, AccidentStatus.cancelled);

    await cubit.close();
    engine.dispose();
  });

  test('Severity.escalates needs both the crash verdict and high severity', () {
    expect(const Severity(level: SeverityLevel.high, score: 0.9).escalates, isTrue);
    expect(
        const Severity(level: SeverityLevel.high, score: 0.9, isCrash: false).escalates,
        isFalse);
    expect(const Severity(level: SeverityLevel.medium, score: 0.5).escalates, isFalse);
  });
}
