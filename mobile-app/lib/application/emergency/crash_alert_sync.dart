// Keeps the lock-screen crash alert in step with the emergency flow:
// countdown starts → alarm notification; countdown ends → removed;
// I'M OK on the notification → countdown cancelled.

import '../../services/notifications/crash_alert_notifier.dart';
import 'emergency_cubit.dart';

class CrashAlertSync {
  CrashAlertSync(this.alert, this.cubit);

  final CrashAlertNotifier alert;
  final EmergencyCubit cubit;

  Future<void> start() => alert.init(onImOk: () {
        if (cubit.state is EmergencyCountdown) cubit.cancel();
      });

  /// Call on every emergency state change (new state type).
  void onState(EmergencyState s) {
    if (s is EmergencyCountdown) {
      alert.showCountdown(seconds: s.total);
    } else {
      alert.cancel();
    }
  }
}
