// Lock-screen crash alert.
//
// When a crash countdown starts while the phone is locked / the app is in the
// background, a full-screen "alarm" notification wakes the screen and opens
// the countdown over the lock screen, with an I'M OK button on the
// notification itself. Cancelled as soon as the countdown ends either way.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

abstract interface class CrashAlertNotifier {
  /// [onImOk] runs when the driver taps I'M OK on the notification.
  Future<void> init({required void Function() onImOk});
  Future<void> showCountdown({required int seconds});
  Future<void> cancel();
}

/// Tests, web and desktop: does nothing.
class NoopCrashAlertNotifier implements CrashAlertNotifier {
  const NoopCrashAlertNotifier();
  @override
  Future<void> init({required void Function() onImOk}) async {}
  @override
  Future<void> showCountdown({required int seconds}) async {}
  @override
  Future<void> cancel() async {}
}

class LocalCrashAlertNotifier implements CrashAlertNotifier {
  LocalCrashAlertNotifier({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const _id = 911;
  static const _channelId = 'safedrive_crash_alert';
  static const _imOkAction = 'im_ok';
  static const _lockScreen = MethodChannel('safedrive/lockscreen');

  final FlutterLocalNotificationsPlugin _plugin;
  void Function()? _onImOk;
  bool _ready = false;

  @override
  Future<void> init({required void Function() onImOk}) async {
    _onImOk = onImOk;
    if (_ready) return;
    try {
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
        onDidReceiveNotificationResponse: (r) {
          if (r.actionId == _imOkAction) _onImOk?.call();
        },
      );
      // Notification permission is asked on the Permissions screen. On
      // Android 14+ the "full-screen" part may need the user to allow it in
      // the app's settings; without it the alert still shows as a loud
      // heads-up notification with the I'M OK button.
      _ready = true;
    } catch (e) {
      debugPrint('SafeDrive: crash alert notifications unavailable: $e');
    }
  }

  @override
  Future<void> showCountdown({required int seconds}) async {
    if (!_ready) return;
    await _setShowOverLockScreen(true);
    try {
      await _plugin.show(
        _id,
        'Crash detected',
        'Sending your location to your contacts in $seconds s. Tap I\'M OK if you are fine.',
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            'Crash alerts',
            channelDescription: 'Wakes the phone when a crash is detected',
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.alarm,
            fullScreenIntent: true,
            ongoing: true,
            autoCancel: false,
            visibility: NotificationVisibility.public,
            timeoutAfter: (seconds + 5) * 1000,
            actions: const [
              AndroidNotificationAction(
                _imOkAction,
                'I\'M OK',
                showsUserInterface: true,
                cancelNotification: true,
              ),
            ],
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
            interruptionLevel: InterruptionLevel.timeSensitive,
          ),
        ),
      );
    } catch (e) {
      debugPrint('SafeDrive: could not show crash alert: $e');
    }
  }

  @override
  Future<void> cancel() async {
    if (!_ready) return;
    try {
      await _plugin.cancel(_id);
    } catch (_) {}
    await _setShowOverLockScreen(false);
  }

  /// Lets the countdown screen appear over the lock screen only while an
  /// emergency is running (MainActivity.kt).
  static Future<void> _setShowOverLockScreen(bool on) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _lockScreen.invokeMethod<void>('showOverLockScreen', on);
    } catch (_) {}
  }
}
