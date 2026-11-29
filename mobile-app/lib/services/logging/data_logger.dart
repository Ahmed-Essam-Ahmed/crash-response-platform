// Ahmed — DataLogger (FR-18): records labeled sensor CSVs for the dataset
// (and for the ML teammate's model + tools/train_rf.py). Format from the brief:
//   timestamp,ax,ay,az,gx,gy,gz,speed,latitude,longitude,label
// timestamp = ms since epoch, accel m/s², gyro rad/s, speed km/h.
// One file per recording: <label>_<yyyyMMddTHHmmss>.csv in the app's
// documents folder (safedrive_logs/).

import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../domain/domain.dart';

/// 100 Hz — the rate the AI model was trained on (VZCrash: 1600 samples / 16 s).
const _sampling = Duration(milliseconds: 10);

class DataLogger {
  DataLogger(this._driving);

  final DrivingDetector _driving;

  static const labels = [
    'normal_driving',
    'braking',
    'hard_braking',
    'speed_bump',
    'pothole',
    'sharp_turn',
    'sudden_stop',
    'phone_drop',
    'sim_impact',
  ];

  IOSink? _sink;
  String? _label;
  int _rows = 0;
  StreamSubscription<AccelerometerEvent>? _accSub;
  StreamSubscription<GyroscopeEvent>? _gyrSub;
  double _gx = 0, _gy = 0, _gz = 0;

  bool get isRecording => _sink != null;
  String? get label => _label;
  int get rows => _rows;

  static Future<Directory> _dir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}${Platform.pathSeparator}safedrive_logs');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<void> start(String label) async {
    await stop();
    _label = label;
    _rows = 0;
    final ts = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('-', '')
        .split('.')
        .first;
    final file = File('${(await _dir()).path}${Platform.pathSeparator}${label}_$ts.csv');
    final sink = file.openWrite()
      ..writeln('timestamp,ax,ay,az,gx,gy,gz,speed,latitude,longitude,label');
    _sink = sink;

    _gyrSub = gyroscopeEventStream(samplingPeriod: _sampling).listen(
      (e) {
        _gx = e.x;
        _gy = e.y;
        _gz = e.z;
      },
      onError: (_) {},
      cancelOnError: true,
    );
    _accSub = accelerometerEventStream(samplingPeriod: _sampling).listen(
      (e) {
        final snap = _driving.current;
        final speed = snap.sensors.gps ? snap.speedKmh.toStringAsFixed(2) : '';
        _sink?.writeln('${DateTime.now().millisecondsSinceEpoch},'
            '${e.x},${e.y},${e.z},$_gx,$_gy,$_gz,$speed,,,$label');
        _rows++;
      },
      onError: (_) {},
      cancelOnError: true,
    );
  }

  Future<void> stop() async {
    await _accSub?.cancel();
    await _gyrSub?.cancel();
    _accSub = null;
    _gyrSub = null;
    final sink = _sink;
    _sink = null;
    _label = null;
    if (sink != null) {
      await sink.flush();
      await sink.close();
    }
  }

  /// Recorded files, newest first.
  Future<List<File>> recordings() async {
    final d = await _dir();
    final files = await d
        .list()
        .where((e) => e is File && e.path.endsWith('.csv'))
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  Future<void> delete(File f) async {
    if (await f.exists()) await f.delete();
  }

  Future<void> dispose() => stop();
}
