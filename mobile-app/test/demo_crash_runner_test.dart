import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:safedrive/application/demo/demo_crash_generator.dart';
import 'package:safedrive/application/demo/demo_crash_runner.dart';
import 'package:safedrive/application/demo/demo_override.dart';
import 'package:safedrive/application/emergency/emergency_cubit.dart';
import 'package:safedrive/domain/domain.dart';
import 'package:safedrive/services/demo/demo_scenario_client.dart';
import 'package:safedrive/services/storage/contacts_repository.dart';
import 'package:safedrive/services/storage/medical_profile_repository.dart';

import 'fakes.dart';

const _gps = GeoLocation(latitude: 30.10, longitude: 31.30);
const _road = GeoLocation(latitude: 26.5591, longitude: 31.6957);
const _scenario = DemoScenario(
  driverCode: 'drv-003',
  driverName: 'Omar Gamal',
  profile: MedicalProfile(fullName: 'Omar Gamal', age: 41, sex: 'male', bloodType: 'O-'),
  contacts: [EmergencyContact(id: 'demo-1', name: 'Hoda Gamal (Wife)', phone: '01000000000', priority: 1)],
  location: _road,
  locationLabel: 'Cairo–Aswan Agricultural Rd, Sohag',
);

void main() {
  late DemoOverride override;
  late DemoAwareLocationProvider location;
  late DemoAwareMedicalProfileRepository medical;
  late DemoAwareContactsRepository contacts;

  setUp(() {
    override = DemoOverride();
    location = DemoAwareLocationProvider(FakeLocationProvider(_gps), override);
    medical = DemoAwareMedicalProfileRepository(
        InMemoryMedicalProfileRepository(const MedicalProfile(fullName: 'Phone Owner')), override);
    contacts = DemoAwareContactsRepository(
        InMemoryContactsRepository(const [EmergencyContact(id: 'own', name: 'Me', phone: '010', priority: 1)]),
        override);
  });

  test('while a demo crash is active, location, profile and contacts are the driver\'s', () async {
    override.set(_scenario);
    expect(await location.current(), _road);
    expect(medical.current.fullName, 'Omar Gamal');
    expect(medical.current.bloodType, 'O-');
    expect(contacts.current.single.phone, '01000000000');
  });

  test('without a demo crash, the phone\'s own data is used', () async {
    expect(await location.current(), _gps);
    expect(medical.current.fullName, 'Phone Owner');
    expect(contacts.current.single.name, 'Me');
  });

  test('the override clears when the emergency ends', () async {
    final states = StreamController<EmergencyState>();
    override.bindTo(states.stream);
    override.set(_scenario);
    states.add(const EmergencyIdle());
    await Future<void>.delayed(Duration.zero);
    expect(override.active, isNull);
    expect(await location.current(), _gps);
    await states.close();
  });

  test('runner: fetch → override → generate (AI-checked) → replay, in that order', () async {
    final log = <String>[];
    List<SensorSample>? replayed;
    final runner = DemoCrashRunner(
      fetch: () async {
        log.add('fetch');
        return _scenario;
      },
      generator: DemoCrashGenerator(random: math.Random(1), aiCheck: (_) async {
        log.add('ai:${override.active?.driverCode}');
        return true;
      }),
      replay: (samples) async {
        log.add('replay');
        replayed = samples;
      },
      override: override,
    );
    final s = await runner.run();
    expect(s.driverCode, 'drv-003');
    expect(log, ['fetch', 'ai:drv-003', 'replay']);
    expect(replayed, isNotEmpty);
    expect(override.active, _scenario); // stays until the emergency ends
  });

  test('runner: a failed fetch replays nothing and sets no override', () async {
    var replays = 0;
    final runner = DemoCrashRunner(
      fetch: () async => throw const DemoScenarioException('demo mode is off on the website'),
      generator: DemoCrashGenerator(random: math.Random(1)),
      replay: (_) async => replays++,
      override: override,
    );
    await expectLater(runner.run(), throwsA(isA<DemoScenarioException>()));
    expect(replays, 0);
    expect(override.active, isNull);
  });
}
