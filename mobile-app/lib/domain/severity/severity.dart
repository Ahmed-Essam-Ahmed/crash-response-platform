// CONTRACT FILE — verdict from the external AI model (file 02 §6.4).
//
// Team decision (Nov 2026): the ML teammate's model gives the Stage-2
// VERDICT — "was this a real crash?" — plus how severe it is. The app's
// rule-based Crash Confidence stays as (a) the offline fallback and (b) the
// baseline the model is compared against in the report.

import 'package:equatable/equatable.dart';

import '../detection/feature_vector.dart';
import '../entities/entities.dart';

enum SeverityLevel { low, medium, high }

class Severity extends Equatable {
  const Severity({
    required this.level,
    required this.score,
    this.isCrash = true,
    double? crashProbability,
  }) : crashProbability = crashProbability ?? score;

  final SeverityLevel level;

  /// Model severity score, 0–1.
  final double score;

  /// The model's verdict: is this a real crash? Rule-based fallback
  /// severities leave it true (the rules already classed it an accident).
  final bool isCrash;

  /// Model's probability that this was a crash, 0–1.
  final double crashProbability;

  bool get isHigh => level == SeverityLevel.high;

  /// What escalates to the emergency countdown: a confirmed, high-severity crash.
  bool get escalates => isCrash && isHigh;

  @override
  List<Object?> get props => [level, score, isCrash, crashProbability];
}

/// Black box around the teammate's model. On-device (TFLite) or HTTPS API —
/// hidden behind this interface. Throws if the model is unreachable; the caller
/// then falls back to the rule-based Crash Confidence.
///
/// [window] is the raw sensor window around the trigger. The AI model V1
/// (`POST /predict`) works on raw readings, so it needs this; clients that
/// work on the app's features can ignore it.
abstract interface class SeverityModelClient {
  Future<Severity> getSeverity(FeatureVector f, {SensorWindow? window});
}
