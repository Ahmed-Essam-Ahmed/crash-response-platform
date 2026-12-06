import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safedrive/domain/domain.dart';
import 'package:safedrive/services/notifications/alert_dispatcher.dart';
import 'package:safedrive/services/notifications/composite_dispatcher.dart';
import 'package:safedrive/services/notifications/device_sms_dispatcher.dart';

/// Records what the dispatcher asked the phone to do.
class FakeTelephony implements DeviceTelephony {
  FakeTelephony({this.telephony = true, this.smsErrors = const {}, this.callError});

  final bool telephony;
  final Map<String, String> smsErrors; // phone → error
  final String? callError;
  final sms = <(String, String)>[];
  final calls = <String>[];

  @override
  Future<bool> hasTelephony() async => telephony;

  @override
  Future<String?> sendSms(String phone, String message) async {
    sms.add((phone, message));
    return smsErrors[phone];
  }

  @override
  Future<String?> call(String phone) async {
    calls.add(phone);
    return callError;
  }
}

/// A channel with a fixed outcome, to test the combiners.
class FixedDispatcher implements AlertDispatcher {
  FixedDispatcher(this.report, {this.throws = false});
  final DispatchReport report;
  final bool throws;
  int runs = 0;

  @override
  bool get isAutomatic => true;

  @override
  Future<DispatchReport> notifyContacts(List<EmergencyContact> contacts, String message) async {
    runs++;
    if (throws) throw StateError('boom');
    return report;
  }
}

const _contacts = [
  EmergencyContact(id: '2', name: 'Dad', phone: '011 2222-3333', priority: 2),
  EmergencyContact(id: '1', name: 'Mom', phone: '01012345678', priority: 1),
];

const _ok = DispatchReport(
  push: ChannelStatus.notConfigured,
  smsGateway: ChannelStatus.sent,
  composer: ChannelStatus.needsUserTap,
  details: ['ok'],
);
const _fail = DispatchReport(
  push: ChannelStatus.notConfigured,
  smsGateway: ChannelStatus.failed,
  composer: ChannelStatus.needsUserTap,
  details: ['fail'],
);

void main() {
  group('DeviceSmsDispatcher', () {
    test('texts every contact in priority order, then calls contact #1', () async {
      final phone = FakeTelephony();
      final report = await DeviceSmsDispatcher(telephony: phone)
          .notifyContacts(_contacts, 'SafeDrive Emergency Alert https://maps.google.com/?q=1,2');

      expect(phone.sms.map((s) => s.$1), ['01012345678', '01122223333']);
      expect(phone.sms.first.$2, contains('maps.google.com'));
      expect(phone.calls, ['01012345678']);
      expect(report.smsGateway, ChannelStatus.sent);
      expect(report.anyAutomaticSent, isTrue);
      expect(report.details, ['SMS sent to Mom', 'SMS sent to Dad', 'Calling Mom…']);
    });

    test('one line per contact when some sends fail', () async {
      final phone = FakeTelephony(
        smsErrors: {'01122223333': 'no mobile network'},
        callError: 'call permission not granted',
      );
      final report = await DeviceSmsDispatcher(telephony: phone).notifyContacts(_contacts, 'x');

      expect(report.smsGateway, ChannelStatus.sent); // Mom still got it
      expect(report.details, [
        'SMS sent to Mom',
        'SMS to Dad failed: no mobile network',
        'Call to Mom failed: call permission not granted',
      ]);
    });

    test('everything failing is reported as failed (so the alert is queued)', () async {
      final phone = FakeTelephony(
        smsErrors: {'01012345678': 'radio off', '01122223333': 'radio off'},
        callError: 'radio off',
      );
      final report = await DeviceSmsDispatcher(telephony: phone).notifyContacts(_contacts, 'x');
      expect(report.smsGateway, ChannelStatus.failed);
      expect(report.anyAutomaticSent, isFalse);
    });

    test('no SIM / emulator → nothing sent, buttons offered', () async {
      final phone = FakeTelephony(telephony: false);
      final report = await DeviceSmsDispatcher(telephony: phone).notifyContacts(_contacts, 'x');
      expect(phone.sms, isEmpty);
      expect(phone.calls, isEmpty);
      expect(report.smsGateway, ChannelStatus.failed);
      expect(report.composer, ChannelStatus.needsUserTap);
    });

    test('no contacts', () async {
      final report = await DeviceSmsDispatcher(telephony: FakeTelephony()).notifyContacts([], 'x');
      expect(report.smsGateway, ChannelStatus.failed);
      expect(report.details.single, contains('No emergency contacts'));
    });

    test('call can be switched off', () async {
      final phone = FakeTelephony();
      await DeviceSmsDispatcher(telephony: phone, callFirstContact: false)
          .notifyContacts(_contacts, 'x');
      expect(phone.calls, isEmpty);
      expect(phone.sms, hasLength(2));
    });
  });

  group('MethodChannelTelephony', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('safedrive/telephony');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('passes phone + message to the native side and returns its error', () async {
      final seen = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (c) async {
        seen.add(c);
        return switch (c.method) {
          'hasTelephony' => true,
          'sendSms' => null,
          'call' => 'call permission not granted',
          _ => null,
        };
      });
      const t = MethodChannelTelephony();
      expect(await t.hasTelephony(), isTrue);
      expect(await t.sendSms('0100', 'hi'), isNull);
      expect(await t.call('0100'), 'call permission not granted');
      expect(seen[1].arguments, {'phone': '0100', 'message': 'hi'});
    });

    test('missing native side → error string, not a crash', () async {
      const t = MethodChannelTelephony();
      expect(await t.hasTelephony(), isFalse);
      expect(await t.sendSms('0100', 'hi'), isNotNull);
    });
  });

  group('EmergencyMessage', () {
    test('reports the speed BEFORE the crash, not the ~0 after it', () {
      final m = EmergencyMessage.build(
        severity: null,
        speedBeforeKmh: 72.4,
        location: null,
      );
      expect(m, contains('Speed before the crash: 72 km/h'));
      expect(m, contains('Location: Unavailable'));
    });

    test('no GPS speed → Unknown, not 0', () {
      final m = EmergencyMessage.build(severity: null, speedBeforeKmh: 0, location: null);
      expect(m, contains('Speed before the crash: Unknown'));
    });
  });

  group('combining channels', () {
    test('Composite runs every channel and merges the reports', () async {
      final telegram = FixedDispatcher(const DispatchReport(
        push: ChannelStatus.sent,
        smsGateway: ChannelStatus.notConfigured,
        composer: ChannelStatus.needsUserTap,
        details: ['Telegram alert sent'],
      ));
      final sms = FixedDispatcher(_ok);
      final report = await CompositeAlertDispatcher([telegram, sms]).notifyContacts(_contacts, 'x');
      expect(telegram.runs, 1);
      expect(sms.runs, 1);
      expect(report.push, ChannelStatus.sent);
      expect(report.smsGateway, ChannelStatus.sent);
      expect(report.details, ['Telegram alert sent', 'ok']);
    });

    test('Composite survives a channel that throws', () async {
      final report = await CompositeAlertDispatcher([
        FixedDispatcher(_ok, throws: true),
        FixedDispatcher(_ok),
      ]).notifyContacts(_contacts, 'x');
      expect(report.anyAutomaticSent, isTrue);
      expect(report.details.first, contains('boom'));
    });

    test('Fallback stops at the first channel that delivers', () async {
      final sim = FixedDispatcher(_ok);
      final twilio = FixedDispatcher(_ok);
      await FallbackAlertDispatcher([sim, twilio]).notifyContacts(_contacts, 'x');
      expect(sim.runs, 1);
      expect(twilio.runs, 0); // contacts do not get the SMS twice
    });

    test('Fallback moves on when the SIM fails', () async {
      final sim = FixedDispatcher(_fail);
      final twilio = FixedDispatcher(_ok);
      final report = await FallbackAlertDispatcher([sim, twilio]).notifyContacts(_contacts, 'x');
      expect(twilio.runs, 1);
      expect(report.smsGateway, ChannelStatus.sent);
      expect(report.details, ['fail', 'ok']);
    });
  });
}
