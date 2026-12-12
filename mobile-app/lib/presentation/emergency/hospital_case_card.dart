import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/hospital/hospital_api_client.dart';
import '../theme.dart';

/// Shows the hospital side of the emergency: case sent → hospital accepted →
/// ambulance on the way. Polls GET /cases/{id}/status every 8 s.
class HospitalCaseCard extends StatefulWidget {
  const HospitalCaseCard({super.key, required this.result, this.client});

  final HospitalCaseResult result;
  final HospitalApiClient? client;

  @override
  State<HospitalCaseCard> createState() => _HospitalCaseCardState();
}

class _HospitalCaseCardState extends State<HospitalCaseCard> {
  Timer? _timer;
  HospitalCaseStatus? _status;

  @override
  void initState() {
    super.initState();
    _maybePoll();
  }

  @override
  void didUpdateWidget(HospitalCaseCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.result != widget.result) _maybePoll();
  }

  void _maybePoll() {
    _timer?.cancel();
    final id = widget.result.alertId;
    final client = widget.client;
    if (widget.result.state != HospitalReportState.sent || id == null || client == null) {
      return;
    }
    Future<void> tick() async {
      try {
        final s = await client.status(id);
        if (!mounted) return;
        setState(() => _status = s);
        if (s.isFinished) _timer?.cancel();
      } catch (_) {
        // Keep the last known status; try again on the next tick.
      }
    }

    tick();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = widget.result;
    if (r.state == HospitalReportState.notConfigured) return const SizedBox.shrink();

    final (IconData icon, Color color, String title, String? sub) = switch (r.state) {
      HospitalReportState.sending => (
          Icons.local_hospital_outlined,
          AppColors.warn,
          'Sending your case to nearby hospitals…',
          null,
        ),
      HospitalReportState.failed => (
          Icons.error_outline,
          AppColors.danger,
          'Could not reach the hospital platform',
          'Call emergency services below. (${r.error ?? 'error'})',
        ),
      _ => _sentLine(),
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(kRadius),
      ),
      child: Row(
        children: [
          r.state == HospitalReportState.sending
              ? const SizedBox(
                  width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
              : Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                if (sub != null) Text(sub, style: text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }

  (IconData, Color, String, String?) _sentLine() {
    final s = _status;
    final ref = widget.result.alertId == null ? '' : 'Case ${widget.result.alertId}';
    if (s == null) {
      return (Icons.local_hospital, AppColors.ok, 'Case sent to hospitals', ref.isEmpty ? null : ref);
    }
    final eta = s.etaSceneSeconds;
    final sub = [
      if (s.hospitalName != null) s.hospitalName!,
      if (s.hospitalName == null && s.offeredTo.isNotEmpty) 'Offered to ${s.offeredTo.join(', ')}',
      if (eta != null && !s.isFinished) 'ETA ~${(eta / 60).ceil()} min',
      if (ref.isNotEmpty) ref,
    ].join(' · ');
    final color = s.status == 'cancelled' ? AppColors.danger : AppColors.ok;
    return (Icons.local_hospital, color, s.label, sub.isEmpty ? null : sub);
  }
}
