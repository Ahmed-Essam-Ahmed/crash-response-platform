import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safedrive/domain/domain.dart';
import 'package:safedrive/presentation/home/demo_crash_button.dart';
import 'package:safedrive/services/demo/demo_scenario_client.dart';

const _scenario = DemoScenario(
  driverCode: 'drv-001',
  driverName: 'Mariam Adel',
  profile: MedicalProfile(fullName: 'Mariam Adel'),
  contacts: [],
  location: GeoLocation(latitude: 30.0, longitude: 31.0),
  locationLabel: 'Ring Road, Cairo',
);

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  test('the button is hidden unless the app is built with DEMO_MODE=true', () {
    expect(DemoCrashButton.enabled, isFalse);
  });

  testWidgets('tapping runs one demo crash and shows who and where', (tester) async {
    var runs = 0;
    final done = Completer<DemoScenario>();
    await tester.pumpWidget(_host(DemoCrashButton(onRun: () {
      runs++;
      return done.future;
    })));
    await tester.tap(find.text('Simulate crash'));
    await tester.pump();
    await tester.tap(find.byType(DemoCrashButton)); // a second tap while running does nothing
    await tester.pump();
    expect(runs, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    done.complete(_scenario);
    await tester.pumpAndSettle();
    expect(find.textContaining('Mariam Adel'), findsOneWidget);
    expect(find.textContaining('Ring Road, Cairo'), findsOneWidget);
  });

  testWidgets('a failure is shown, and the button works again', (tester) async {
    await tester.pumpWidget(_host(DemoCrashButton(
        onRun: () async => throw const DemoScenarioException('demo mode is off on the website'))));
    await tester.tap(find.text('Simulate crash'));
    await tester.pumpAndSettle();
    expect(find.textContaining('demo mode is off on the website'), findsOneWidget);
    expect(find.text('Simulate crash'), findsOneWidget);
  });
}
