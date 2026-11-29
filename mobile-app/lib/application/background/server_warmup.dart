// Free-tier servers sleep when idle and need ~1 min to wake. When a trip
// starts, ping the AI and hospital servers so they are awake before a crash.

import 'dart:async';

import 'package:http/http.dart' as http;

import '../../domain/domain.dart';
import '../../services/hospital/hospital_api_client.dart' show wakeUp;

class ServerWarmup {
  ServerWarmup(this._driving, List<String> baseUrls, {http.Client? client})
      : _urls = [
          for (final u in baseUrls)
            if (u.trim().isNotEmpty) u.trim().replaceAll(RegExp(r'/+$'), ''),
        ],
        _client = client ?? http.Client() {
    if (_urls.isEmpty) return;
    _sub = _driving.snapshots.listen(_on);
  }

  final DrivingDetector _driving;
  final List<String> _urls;
  final http.Client _client;
  StreamSubscription<DrivingSnapshot>? _sub;
  DrivingStatus _last = DrivingStatus.idle;

  void _on(DrivingSnapshot s) {
    if (s.status == DrivingStatus.driving && _last != DrivingStatus.driving) {
      for (final u in _urls) {
        unawaited(wakeUp(_client, u));
      }
    }
    _last = s.status;
  }

  void dispose() => _sub?.cancel();
}
