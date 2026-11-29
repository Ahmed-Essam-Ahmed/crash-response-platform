// Lock-screen crash alert follows the countdown, and I'M OK on the
// notification cancels it.

import 'package:flutter_test/flutter_test.dart';
import 'package:safedrive/application/emergency/crash_alert_sync.dart';
import 'package:safedrive/application/emergency/emergency_cubit.dart';
import 'package:safedrive/domain/domain.dart';
import 'package:safedrive/services/mocks/mock_detection_engine.dart';
import 'package:safedrive/services/mocks/mock_driving_detector.dart';
import 'package:safedrive/services/mocks/mock_severity_client.dart';
import 'package:safedrive/services/notifications/crash_alert_notifier.dart';
import 'package:safedrive/services/storage/contacts_repository.dart';
import 'package:safedrive/services/storage/event_repository_memory.dart';
import 'package:safedrive/services/storage/settings_repository.dart';

import 'fakes.dart';

class _RecordingAlert implements CrashAlertNotifier {
  void Function()? tapImOk;
  final calls = <String>[];

  @override
  Future<void> init({required void Function() onImOk}) async => tapImOk = onImOk;
  @override
  Future<void> showCountdown({required int seconds}) async => calls.add('show $seconds');
  @override
  Future<void> cancel() async => calls.add('cancel');
}

void main() {
  late MockDetectionEngine engine;
  late EmergencyCubit cubit;
  late _RecordingAlert alert;
  late InMemoryEventRepository events;

  setUp(() async {
    engine = MockDetectionEngine();
    events = InMemoryEventRepository();
    cubit = EmergencyCubit(
      engine: engine,
      severityModel: MockSeverityModelClient(),
      events: events,
      contacts: InMemoryContactsRepository(const []),
      settings: InMemorySettingsRepository(),
      location: FakeLocationProvider(),
      dispatcher: RecordingDispatcher(),
      driving: MockDrivingDetector(),
      severityTimeout: const Duration(seconds: 1),
    );
    alert = _RecordingAlert();
    final sync = CrashAlertSync(alert, cubit);
    await sync.start();
    // Same filter as the app's BlocListener: only when the state type changes.
    EmergencyState last = cubit.state;
    cubit.stream.listen((s) {
      if (s.runtimeType != last.runtimeType) sync.onState(s);
      last = s;
    });
  });

  tearDown(() async {
    await cubit.close();
    engine.dispose();
  });

  test('countdown shows the lock-screen alert once', () async {
    engine.emit(EventClass.severeAccident);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(cubit.state, isA<EmergencyCountdown>());
    expect(alert.calls.where((c) => c.startsWith('show')).length, 1);
  });

  test("I'M OK on the notification cancels the countdown and clears it", () async {
    engine.emit(EventClass.severeAccident);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(cubit.state, isA<EmergencyCountdown>());

    alert.tapImOk!();
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(cubit.state, isA<EmergencyCancelled>());
    expect(alert.calls.last, 'cancel');
    expect((await events.history()).single.status, AccidentStatus.cancelled);
  });

  test("I'M OK does nothing when no countdown is running", () async {
    alert.tapImOk!();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(cubit.state, isA<EmergencyIdle>());
  });
}
