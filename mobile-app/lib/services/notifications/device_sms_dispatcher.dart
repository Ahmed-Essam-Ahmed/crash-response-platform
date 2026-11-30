// On-device SMS + phone call channel — free, no server, no keys.
//
// After the countdown, the phone itself (its own SIM) sends the alert SMS to
// every emergency contact in priority order and then calls contact #1 —
// nobody has to tap anything. Android only (iOS never allows silent SMS or
// calls), needs SEND_SMS + CALL_PHONE, and a SIM with signal: on the emulator
// every send reports "this device cannot send SMS".
//
// Native side: MainActivity.kt, channel "safedrive/telephony".

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/domain.dart';
import 'alert_dispatcher.dart';

/// What the dispatcher needs from the phone. Every call returns null on
/// success, or a short human-readable error.
abstract interface class DeviceTelephony {
  Future<bool> hasTelephony();
  Future<String?> sendSms(String phone, String message);
  Future<String?> call(String phone);
}

class MethodChannelTelephony implements DeviceTelephony {
  const MethodChannelTelephony();

  static const _channel = MethodChannel('safedrive/telephony');

  /// Only Android phones can do this.
  static bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<bool> hasTelephony() async {
    try {
      return await _channel.invokeMethod<bool>('hasTelephony') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> sendSms(String phone, String message) =>
      _invoke('sendSms', {'phone': phone, 'message': message});

  @override
  Future<String?> call(String phone) => _invoke('call', {'phone': phone});

  Future<String?> _invoke(String method, Map<String, String> args) async {
    try {
      return await _channel.invokeMethod<String?>(method, args);
    } on PlatformException catch (e) {
      return e.message ?? e.code;
    } on MissingPluginException {
      return 'not supported on this device';
    }
  }
}

class DeviceSmsDispatcher implements AlertDispatcher {
  DeviceSmsDispatcher({
    DeviceTelephony telephony = const MethodChannelTelephony(),
    this.callFirstContact = true,
  }) : _phone = telephony;

  final DeviceTelephony _phone;
  final bool callFirstContact;

  @override
  bool get isAutomatic => true;

  /// Removes spaces / dashes / brackets — the SIM dials local numbers
  /// (01xxxxxxxxx) and international ones (+20…) as they are.
  static String clean(String phone) => phone.replaceAll(RegExp(r'[\s\-().]'), '');

  @override
  Future<DispatchReport> notifyContacts(List<EmergencyContact> contacts, String message) async {
    if (contacts.isEmpty) {
      return const DispatchReport(
        push: ChannelStatus.notConfigured,
        smsGateway: ChannelStatus.failed,
        composer: ChannelStatus.failed,
        details: ['No emergency contacts configured'],
      );
    }
    if (!await _phone.hasTelephony()) {
      return const DispatchReport(
        push: ChannelStatus.notConfigured,
        smsGateway: ChannelStatus.failed,
        composer: ChannelStatus.needsUserTap,
        details: ['This device has no SIM / phone — automatic SMS and call unavailable'],
      );
    }

    final sorted = [...contacts]..sort((a, b) => a.priority.compareTo(b.priority));
    final details = <String>[];
    var smsOk = 0;

    // SMS to everyone first, so the location is out before the call starts.
    for (final c in sorted) {
      final err = await _phone.sendSms(clean(c.phone), message);
      if (err == null) {
        smsOk++;
        details.add('SMS sent to ${c.name}');
      } else {
        details.add('SMS to ${c.name} failed: $err');
      }
    }

    var callOk = false;
    if (callFirstContact) {
      final first = sorted.first;
      final err = await _phone.call(clean(first.phone));
      callOk = err == null;
      details.add(callOk ? 'Calling ${first.name}…' : 'Call to ${first.name} failed: $err');
    }

    return DispatchReport(
      push: ChannelStatus.notConfigured,
      smsGateway: smsOk > 0 || callOk ? ChannelStatus.sent : ChannelStatus.failed,
      composer: ChannelStatus.needsUserTap,
      details: details,
    );
  }
}
