// Medical profile store. Encrypted on the device (same secure storage as the
// emergency contacts); it leaves the phone only inside a confirmed crash case.

import 'dart:async';
import 'dart:convert';

import '../../domain/domain.dart';
import 'persistent_repositories.dart';

abstract interface class MedicalProfileRepository {
  MedicalProfile get current;
  Stream<MedicalProfile> watch();
  Future<void> save(MedicalProfile profile);
}

class InMemoryMedicalProfileRepository implements MedicalProfileRepository {
  InMemoryMedicalProfileRepository([this._value = const MedicalProfile()]);

  final _controller = StreamController<MedicalProfile>.broadcast();
  MedicalProfile _value;

  @override
  MedicalProfile get current => _value;

  @override
  Stream<MedicalProfile> watch() async* {
    yield _value;
    yield* _controller.stream;
  }

  @override
  Future<void> save(MedicalProfile profile) async {
    _value = profile;
    _controller.add(profile);
  }

  void dispose() => _controller.close();
}

class SecureMedicalProfileRepository implements MedicalProfileRepository, Loadable {
  SecureMedicalProfileRepository(this._store);

  static const _key = 'medical_profile';
  final SecretStore _store;
  final _controller = StreamController<MedicalProfile>.broadcast();
  MedicalProfile _value = const MedicalProfile();

  @override
  MedicalProfile get current => _value;

  @override
  Future<void> load() async {
    try {
      final raw = await _store.read(_key);
      _value = raw == null
          ? const MedicalProfile()
          : MedicalProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      _value = const MedicalProfile();
    }
    _controller.add(_value);
  }

  @override
  Stream<MedicalProfile> watch() async* {
    yield _value;
    yield* _controller.stream;
  }

  @override
  Future<void> save(MedicalProfile profile) async {
    _value = profile;
    _controller.add(profile);
    await _store.write(_key, jsonEncode(profile.toJson()));
  }

  void dispose() => _controller.close();
}
