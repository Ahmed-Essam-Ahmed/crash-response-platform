// Ahmed — every detection threshold in ONE externalized table (file 02 §4,
// NFR-11). Every value is an EXPERIMENTAL parameter, tuned from our own
// recorded dataset — not a universally correct number. The report keeps a
// table of initial vs final values.

class DetectionConfig {
  const DetectionConfig({
    // Stage 1 — trigger (deliberately sensitive)
    this.extremeImpactG = 4.5,
    this.impactTriggerG = 2.5,
    this.impactHoldSec = 0.02,
    this.gyroImpactRad = 6.0,
    this.gyroImpactMinG = 1.5,
    this.sustainedAccelG = 0.5,
    this.sustainedAccelSec = 0.5,
    this.sustainedYawRad = 0.6,
    this.sustainedYawSec = 1.0,
    this.gravityTauSec = 5.0,
    // Stage 2 — verification window
    this.preWindowSec = 10,
    this.postWindowSec = 10,
    this.bufferSec = 30,
    this.cooldownSec = 12,
    // Features
    this.saturationG = 7.8,
    this.freeFallG = 0.35,
    this.freeFallSec = 0.2,
    this.stillnessScaleMps2 = 3.0,
    // Classification
    this.severePeakG = 4.0,
    this.severeDeltaV = 40,
    this.severeSpeedAfter = 10,
    this.possibleDeltaV = 10,
    this.potholeMaxDuration = 0.1,
    this.rolloverRotationDeg = 90,
    this.rolloverOrientationDeg = 60,
    this.orientationFullScaleDeg = 100,
    // Crash Confidence weights (evidence) and penalties
    this.wImpact = 0.25,
    this.wDeltaV = 0.30,
    this.wStopTime = 0.10,
    this.wOrientation = 0.15,
    this.wStillness = 0.10,
    this.wRollover = 0.10,
    this.pFreeFall = 0.40,
    this.pGpsUnchanged = 0.30,
    this.pShortSpike = 0.20,
  });

  // ---- Stage 1: trigger ----
  /// A single sample this extreme triggers instantly (severe impacts can be
  /// shorter than one hold window).
  final double extremeImpactG;

  /// Acceleration magnitude that counts as an impact when held [impactHoldSec].
  final double impactTriggerG;
  final double impactHoldSec;

  /// Strong rotation together with an elevated impact.
  final double gyroImpactRad;
  final double gyroImpactMinG;

  /// Gravity-removed acceleration held this long → braking/acceleration event.
  final double sustainedAccelG;
  final double sustainedAccelSec;

  /// Angular velocity held this long → turning event.
  final double sustainedYawRad;
  final double sustainedYawSec;

  /// Low-pass time constant used to estimate the gravity vector.
  final double gravityTauSec;

  // ---- Stage 2: verification window (±10 s around the trigger) ----
  final double preWindowSec;
  final double postWindowSec;
  final double bufferSec;
  final double cooldownSec;

  // ---- Feature thresholds ----
  /// Phone accelerometers clip at ±8 g; values here count as "saturated".
  final double saturationG;
  final double freeFallG;
  final double freeFallSec;

  /// Accel-magnitude std (m/s²) in the last 2 s that counts as full movement.
  final double stillnessScaleMps2;

  // ---- Classification ----
  final double severePeakG;
  final double severeDeltaV;
  final double severeSpeedAfter;
  final double possibleDeltaV;
  final double potholeMaxDuration;
  final double rolloverRotationDeg;
  final double rolloverOrientationDeg;
  final double orientationFullScaleDeg;

  // ---- Crash Confidence = Σ wᵢ·fᵢ − penalties ----
  final double wImpact;
  final double wDeltaV;
  final double wStopTime;
  final double wOrientation;
  final double wStillness;
  final double wRollover;
  final double pFreeFall;
  final double pGpsUnchanged;
  final double pShortSpike;
}
