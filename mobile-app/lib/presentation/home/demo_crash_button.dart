// DEMO MODE ONLY (built with --dart-define=DEMO_MODE=true): one tap simulates
// a crash for a random seeded driver at a random point on an Egyptian road.

import 'package:flutter/material.dart';

import '../../application/demo/demo_override.dart';
import '../../services/demo/demo_scenario_client.dart';

class DemoCrashButton extends StatefulWidget {
  const DemoCrashButton({super.key, required this.onRun});

  static bool get enabled => demoModeEnabled;

  final Future<DemoScenario> Function() onRun;

  @override
  State<DemoCrashButton> createState() => _DemoCrashButtonState();
}

class _DemoCrashButtonState extends State<DemoCrashButton> {
  bool _busy = false;
  DemoScenario? _last;
  String? _error;

  Future<void> _run() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await widget.onRun();
      if (mounted) setState(() => _last = s);
    } catch (e) {
      if (mounted) setState(() => _error = e is DemoScenarioException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const red = Color(0xFFE5322D);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: red,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, letterSpacing: 0.3),
            ),
            onPressed: _busy ? null : _run,
            icon: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                  )
                : const Icon(Icons.car_crash_rounded),
            label: Text(_busy ? 'Simulating…' : 'Simulate crash'),
          ),
        ),
        if (_last != null && _error == null) ...[
          const SizedBox(height: 8),
          Text('Driver: ${_last!.driverName}', style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
          Text('Location: ${_last!.locationLabel}', style: text.bodySmall),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: text.bodySmall?.copyWith(color: red)),
        ],
      ],
    );
  }
}
