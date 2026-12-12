// DEMO MODE ONLY. While a demo crash is running, the emergency dispatch must
// carry the demo driver's profile, contacts and road location instead of the
// phone's own. These decorators swap them in for exactly that window: the
// override is set by DemoCrashRunner and cleared when the emergency ends.

import 'dart:async';

import '../../domain/domain.dart';
import '../../services/demo/demo_scenario_client.dart';
import '../../services/location/location_provider.dart';
import '../../services/storage/contacts_repository.dart';
import '../../services/storage/medical_profile_repository.dart';
import '../emergency/emergency_cubit.dart';

/// Built with --dart-define=DEMO_MODE=true (presentation demo builds only).
const bool demoModeEnabled = bool.fromEnvironment('DEMO_MODE');

class DemoOverride {
  DemoScenario? _active;
  StreamSubscription<EmergencyState>? _sub;

  DemoScenario? get active => _active;

  void set(DemoScenario scenario) => _active = scenario;
  void clear() => _active = null;

  /// Clears the override once the emergency is over (cancelled or back to idle).
  void bindTo(Stream<EmergencyState> states) {
    _sub?.cancel();
    _sub = states.listen((s) {
      if (s is EmergencyIdle || s is EmergencyCancelled) clear();
    });
  }

  void dispose() => _sub?.cancel();
}

class DemoAwareLocationProvider implements LocationProvider {
  DemoAwareLocationProvider(this._inner, this._override);
  final LocationProvider _inner;
  final DemoOverride _override;

  @override
  Future<GeoLocation?> current() async => _override.active?.location ?? await _inner.current();

  @override
  Future<bool> ensurePermission() => _inner.ensurePermission();
}

class DemoAwareMedicalProfileRepository implements MedicalProfileRepository {
  DemoAwareMedicalProfileRepository(this._inner, this._override);
  final MedicalProfileRepository _inner;
  final DemoOverride _override;

  /// The UI (profile screen) keeps showing and editing the phone's own profile.
  MedicalProfileRepository get inner => _inner;

  @override
  MedicalProfile get current => _override.active?.profile ?? _inner.current;

  @override
  Stream<MedicalProfile> watch() => _inner.watch();

  @override
  Future<void> save(MedicalProfile profile) => _inner.save(profile);
}

class DemoAwareContactsRepository implements ContactsRepository {
  DemoAwareContactsRepository(this._inner, this._override);
  final ContactsRepository _inner;
  final DemoOverride _override;

  ContactsRepository get inner => _inner;

  @override
  List<EmergencyContact> get current => _override.active?.contacts ?? _inner.current;

  @override
  Stream<List<EmergencyContact>> watch() => _inner.watch();

  @override
  Future<void> saveAll(List<EmergencyContact> contacts) => _inner.saveAll(contacts);
}
