// Combining alert channels.
//
//   CompositeAlertDispatcher  — runs EVERY channel (Telegram AND SIM SMS) so
//                               contacts are reached by all available routes.
//   FallbackAlertDispatcher   — tries channels in order and stops at the first
//                               that delivers (SIM SMS → Twilio), so contacts
//                               do not get the same SMS / call twice.

import '../../domain/domain.dart';
import 'alert_dispatcher.dart';

/// Ranks statuses so merged reports keep the most useful one.
int _rank(ChannelStatus s) => switch (s) {
      ChannelStatus.sent => 3,
      ChannelStatus.failed => 2,
      ChannelStatus.needsUserTap => 1,
      ChannelStatus.notConfigured => 0,
    };

ChannelStatus _best(Iterable<ChannelStatus> all) =>
    all.reduce((a, b) => _rank(a) >= _rank(b) ? a : b);

DispatchReport mergeReports(List<DispatchReport> reports) => DispatchReport(
      push: _best(reports.map((r) => r.push)),
      smsGateway: _best(reports.map((r) => r.smsGateway)),
      composer: _best(reports.map((r) => r.composer)),
      details: [for (final r in reports) ...r.details],
    );

class CompositeAlertDispatcher implements AlertDispatcher {
  CompositeAlertDispatcher(this.channels) : assert(channels.isNotEmpty);

  final List<AlertDispatcher> channels;

  @override
  bool get isAutomatic => channels.any((c) => c.isAutomatic);

  @override
  Future<DispatchReport> notifyContacts(List<EmergencyContact> contacts, String message) async {
    // Parallel: a slow Telegram request must not delay the SMS.
    final reports = await Future.wait([
      for (final c in channels) _safe(c, contacts, message),
    ]);
    return mergeReports(reports);
  }
}

class FallbackAlertDispatcher implements AlertDispatcher {
  FallbackAlertDispatcher(this.channels) : assert(channels.isNotEmpty);

  final List<AlertDispatcher> channels;

  @override
  bool get isAutomatic => channels.any((c) => c.isAutomatic);

  @override
  Future<DispatchReport> notifyContacts(List<EmergencyContact> contacts, String message) async {
    final reports = <DispatchReport>[];
    for (final c in channels) {
      final r = await _safe(c, contacts, message);
      reports.add(r);
      if (r.anyAutomaticSent) break;
    }
    return mergeReports(reports);
  }
}

Future<DispatchReport> _safe(
  AlertDispatcher channel,
  List<EmergencyContact> contacts,
  String message,
) async {
  try {
    return await channel.notifyContacts(contacts, message);
  } catch (e) {
    return DispatchReport(
      push: ChannelStatus.notConfigured,
      smsGateway: ChannelStatus.failed,
      composer: ChannelStatus.needsUserTap,
      details: ['Alert channel error: $e'],
    );
  }
}
