// DEMO MODE ONLY. One tap of "Simulate crash":
//   1. ask the website for a random seeded driver + Egyptian road point;
//   2. make the dispatch use them (DemoOverride);
//   3. draw a crash recording the AI model agrees is a crash;
//   4. replay it through the REAL detector — the normal emergency flow
//      (countdown, alerts, hospital case) takes it from there.

import '../../domain/domain.dart';
import '../../services/demo/demo_scenario_client.dart';
import 'demo_crash_generator.dart';
import 'demo_override.dart';

class DemoCrashRunner {
  DemoCrashRunner({
    required this.fetch,
    required this.generator,
    required this.replay,
    required this.override,
  });

  final Future<DemoScenario> Function() fetch;
  final DemoCrashGenerator generator;
  final Future<void> Function(List<SensorSample> samples) replay;
  final DemoOverride override;

  /// The last crash drawn (for the UI: pattern, peak, AI verdict).
  DemoCrash? lastCrash;

  Future<DemoScenario> run() async {
    final scenario = await fetch();
    override.set(scenario);
    try {
      final crash = await generator.generate(start: DateTime.now());
      lastCrash = crash;
      await replay(crash.samples);
    } catch (_) {
      override.clear();
      rethrow;
    }
    return scenario;
  }
}
