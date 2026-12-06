// Ahmed — real DrivingDetector (locked decision 1: automatic sessions).
// Replaces MockDrivingDetector in production. Watches the GPS speed stream:
//   • speed ≥ autoStartKmh held for autoStartDwell  → session auto-starts
//   • speed ≤ stopKmh held for autoStopDwell        → auto session ends
// Manual start/stop override stays available (a manual session is only
// stopped manually). GPS permission can arrive after construction: on error
// the stream is retried every [retryEvery]. If the stream stays silent for
// [noFixTimeout] it is restarted too: geolocator's Android plugin, when
// asked before its location service is bound (right at app start), logs
// "Location background service has not started correctly" and then never
// emits or errors, which left GPS "Unavailable" for good.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../domain/domain.dart';

/// One GPS fix as the detector needs it (injectable for tests).
typedef SpeedFix = ({double speedKmh, DateTime at});

class AutoDrivingDetector implements DrivingDetector {
  AutoDrivingDetector({
    Stream<SpeedFix> Function()? fixSource,
    this.autoStartKmh = 20,
    this.autoStartDwell = const Duration(seconds: 30),
    this.stopKmh = 3,
    this.autoStopDwell = const Duration(minutes: 5),
    this.retryEvery = const Duration(seconds: 15),
    this.noFixTimeout = const Duration(seconds: 20),
    bool probeGyroscope = true,
  }) : _fixSource = fixSource ?? _geolocatorFixes {
    _current = DrivingSnapshot(status: DrivingStatus.idle, sensors: _sensors);
    _listen();
    if (probeGyroscope) _probeGyro();
  }

  final double autoStartKmh;
  final Duration autoStartDwell;
  final double stopKmh;
  final Duration autoStopDwell;
  final Duration retryEvery;
  final Duration noFixTimeout;
  final Stream<SpeedFix> Function() _fixSource;

  final _controller = StreamController<DrivingSnapshot>.broadcast();
  late DrivingSnapshot _current;
  SensorAvailability _sensors = const SensorAvailability(
      accelerometer: true, gyroscope: true, gps: false);

  StreamSubscription<SpeedFix>? _sub;
  Timer? _retry;
  Timer? _watchdog;
  bool _gotFix = false;
  bool _disposed = false;

  double _speedKmh = 0;
  double? _override; // Test Mode replay speed
  DateTime? _aboveSince;
  DateTime? _stillSince;
  int _sessionCounter = 0;

  @override
  DrivingSnapshot get current => _current;

  @override
  Stream<DrivingSnapshot> get snapshots async* {
    yield _current;
    yield* _controller.stream;
  }

  // ------------------------------------------------------------ GPS input

  /// Background detection: on Android this GPS stream runs inside a
  /// foreground service (ongoing notification + wake lock), which keeps the
  /// whole app — sensors and detection engine included — alive with the
  /// screen off. On iOS, background location updates do the same.
  static LocationSettings backgroundSettings() {
    if (kIsWeb) {
      return const LocationSettings(
          accuracy: LocationAccuracy.high, distanceFilter: 0);
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 0,
          intervalDuration: const Duration(seconds: 1),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'SafeDrive is protecting you',
            notificationText: 'Crash detection keeps running while you drive.',
            notificationChannelName: 'SafeDrive crash detection',
            enableWakeLock: true,
            setOngoing: true,
          ),
        );
      case TargetPlatform.iOS:
        return AppleSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 0,
          activityType: ActivityType.automotiveNavigation,
          pauseLocationUpdatesAutomatically: false,
          allowBackgroundLocationUpdates: true,
          showBackgroundLocationIndicator: true,
        );
      default:
        return const LocationSettings(
            accuracy: LocationAccuracy.high, distanceFilter: 0);
    }
  }

  static Stream<SpeedFix> _geolocatorFixes() => Geolocator.getPositionStream(
        locationSettings: backgroundSettings(),
      ).map((p) => (
            speedKmh: p.speed >= 0 ? p.speed * 3.6 : 0.0,
            at: p.timestamp,
          ));

  void _listen() {
    if (_disposed) return;
    _gotFix = false;
    try {
      _sub = _fixSource().listen(
        _onFix,
        onError: (Object _) => _scheduleRetry(),
        onDone: _scheduleRetry,
        cancelOnError: true,
      );
      _watchdog?.cancel();
      _watchdog = Timer(noFixTimeout, () {
        if (_gotFix || _disposed) return;
        _sub?.cancel(); // silent stream → start a fresh one
        _sub = null;
        _listen();
      });
    } catch (_) {
      _scheduleRetry(); // no permission yet / no GPS on this platform
    }
  }

  void _scheduleRetry() {
    _sub = null;
    if (_disposed) return;
    if (_sensors.gps) {
      _sensors = SensorAvailability(
          accelerometer: true, gyroscope: _sensors.gyroscope, gps: false);
      _emit(_with());
    }
    _retry?.cancel();
    _retry = Timer(retryEvery, _listen);
  }

  Future<void> _probeGyro() async {
    try {
      await gyroscopeEventStream().first.timeout(const Duration(seconds: 3));
    } catch (_) {
      // No gyroscope → degrade (file 02 §3: no rollover class).
      _sensors = SensorAvailability(
          accelerometer: true, gyroscope: false, gps: _sensors.gps);
      if (!_disposed) _emit(_with());
    }
  }

  void _onFix(SpeedFix fix) {
    _gotFix = true;
    _watchdog?.cancel();
    if (!_sensors.gps) {
      _sensors = SensorAvailability(
          accelerometer: true, gyroscope: _sensors.gyroscope, gps: true);
    }
    _speedKmh = fix.speedKmh;
    final now = fix.at;
    final driving = _current.status == DrivingStatus.driving;

    if (!driving) {
      if (fix.speedKmh >= autoStartKmh) {
        _aboveSince ??= now;
        if (now.difference(_aboveSince!) >= autoStartDwell) {
          _start(auto: true);
          return;
        }
      } else {
        _aboveSince = null; // dwell broken, start over
      }
    } else if (_current.autoDetected) {
      if (fix.speedKmh <= stopKmh) {
        _stillSince ??= now;
        if (now.difference(_stillSince!) >= autoStopDwell) {
          _stop();
          return;
        }
      } else {
        _stillSince = null;
      }
    }
    _emit(_with());
  }

  // ------------------------------------------------------------ sessions

  @override
  Future<void> startManual() async => _start(auto: false);

  @override
  Future<void> stopManual() async => _stop();

  void _start({required bool auto}) {
    if (_current.status == DrivingStatus.driving) return;
    _sessionCounter++;
    _aboveSince = null;
    _stillSince = null;
    _emit(DrivingSnapshot(
      status: DrivingStatus.driving,
      sensors: _sensors,
      speedKmh: _override ?? _speedKmh,
      autoDetected: auto,
      sessionId:
          'session-${DateTime.now().millisecondsSinceEpoch}-$_sessionCounter',
    ));
  }

  void _stop() {
    _aboveSince = null;
    _stillSince = null;
    _emit(DrivingSnapshot(
        status: DrivingStatus.idle, sensors: _sensors, speedKmh: _speedKmh));
  }

  /// Test Mode / demo: show the replayed GPS speed instead of the live one.
  void overrideSpeed(double? kmh) {
    _override = kmh;
    _emit(_with());
  }

  DrivingSnapshot _with() => DrivingSnapshot(
        status: _current.status,
        sensors: _sensors,
        speedKmh: _override ?? _speedKmh,
        autoDetected: _current.autoDetected,
        sessionId: _current.sessionId,
      );

  void _emit(DrivingSnapshot s) {
    if (_disposed) return;
    _current = s;
    _controller.add(s);
  }

  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _watchdog?.cancel();
    _sub?.cancel();
    _controller.close();
  }
}
