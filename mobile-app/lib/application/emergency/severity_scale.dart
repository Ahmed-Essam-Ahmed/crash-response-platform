// Clinical severity 1–10 for the hospital platform (it picks the hospital
// type from it: ≥ 8 trauma centre, ≥ 5.5 major, else minor).
//
// AI model V1 only answers crash / no crash, so the NUMBER comes from impact
// physics measured on the phone; the AI decides WHETHER it is a crash.
// Weights are experimental starting values, to be tuned with test data.

import '../../domain/domain.dart';

class SeverityScale {
  const SeverityScale._();

  /// Speed change (km/h) that counts as the maximum.
  static const fullDeltaV = 80.0;

  /// Peak g at or below this adds nothing; [fullPeakG] counts as maximum.
  static const basePeakG = 2.0;
  static const fullPeakG = 8.0;

  static double of(AccidentEventResult r) {
    final f = r.features;
    final dv = (f.deltaV.abs() / fullDeltaV).clamp(0.0, 1.0);
    final g = ((f.peakAccel - basePeakG) / (fullPeakG - basePeakG)).clamp(0.0, 1.0);
    final rollover = r.eventClass == EventClass.possibleRollover || f.orientationDelta >= 90;
    final mix = (0.5 * dv + 0.3 * g + (rollover ? 0.2 : 0.0)).clamp(0.0, 1.0);
    var s = 1 + 9 * mix;
    // Floors: a rule-confirmed severe crash / rollover is never "minor".
    if (r.eventClass == EventClass.severeAccident && s < 6) s = 6;
    if (rollover && s < 7) s = 7;
    return double.parse(s.toStringAsFixed(1));
  }
}
