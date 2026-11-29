// Driver's medical profile. Sent to the hospital platform ONLY when a crash
// is confirmed and the countdown runs out — never during normal driving.

import 'package:equatable/equatable.dart';

class MedicalProfile extends Equatable {
  const MedicalProfile({
    this.fullName = '',
    this.age,
    this.sex,
    this.bloodType,
    this.conditions = const [],
    this.medications = const [],
    this.allergies = const [],
    this.notes = '',
  });

  static const sexes = ['male', 'female'];
  static const bloodTypes = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

  final String fullName;
  final int? age;

  /// 'male' | 'female' | null (not given).
  final String? sex;

  /// One of [bloodTypes] or null (unknown).
  final String? bloodType;
  final List<String> conditions;
  final List<String> medications;
  final List<String> allergies;
  final String notes;

  bool get isEmpty =>
      fullName.trim().isEmpty &&
      age == null &&
      sex == null &&
      bloodType == null &&
      conditions.isEmpty &&
      medications.isEmpty &&
      allergies.isEmpty &&
      notes.trim().isEmpty;

  Map<String, Object?> toJson() => {
        'full_name': fullName,
        'age': age,
        'sex': sex,
        'blood_type': bloodType,
        'conditions': conditions,
        'medications': medications,
        'allergies': allergies,
        'notes': notes,
      };

  factory MedicalProfile.fromJson(Map<String, dynamic> j) {
    List<String> list(Object? v) =>
        v is List ? [for (final e in v) e.toString()] : const <String>[];
    return MedicalProfile(
      fullName: j['full_name'] as String? ?? '',
      age: (j['age'] as num?)?.toInt(),
      sex: j['sex'] as String?,
      bloodType: j['blood_type'] as String?,
      conditions: list(j['conditions']),
      medications: list(j['medications']),
      allergies: list(j['allergies']),
      notes: j['notes'] as String? ?? '',
    );
  }

  @override
  List<Object?> get props =>
      [fullName, age, sex, bloodType, conditions, medications, allergies, notes];
}
