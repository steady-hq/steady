import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_health/source_health.dart';
import 'package:source_health/testing.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

/// Saving glucose to Apple Health, shared by headless and device e2e. The
/// glucose comes from a stand-in for the direct sensor connection (a fake
/// source with its id), and the health store is a fake gateway behind the
/// real `HealthGlucoseExportTarget`, so it runs the same on a device
/// without Health permissions or a sensor.

/// Readings every five minutes for the hour before [e2eNow], plus a minute
/// value, as the sensor connection delivers them.
List<GlucoseReading> _sensorHour() => [
  for (var m = 60; m >= 5; m -= 5)
    GlucoseReading(
      time: e2eNow.subtract(Duration(minutes: m)),
      mgdl: 100 + m.toDouble(),
      source: SourceId.libre3Ble,
    ),
  GlucoseReading(
    time: e2eNow.subtract(const Duration(minutes: 1)),
    mgdl: 104,
    kind: ReadingKind.live,
    source: SourceId.libre3Ble,
  ),
];

/// Turn on "Save to Apple Health" in Settings: the last readings are
/// saved once (minute values and readings the sensor app already saved
/// are left out), each new reading follows, and turning it off stops it.
Future<void> saveGlucoseToHealth(WidgetTester tester) async {
  final clock = FakeClock(e2eNow);
  final sensor = FakeGlucoseSource(
    id: SourceId.libre3Ble,
    readings: _sensorHour(),
  );
  // The sensor maker's app already saved the reading 30 minutes ago, a
  // few seconds off Steady's time for it.
  final gateway = FakeHealthGateway()
    ..addSeries(
      start: e2eNow.subtract(const Duration(minutes: 30, seconds: -6)),
      count: 1,
    );
  final deps = e2eDependencies(
    clock: clock,
    settings: const AppSettings(
      activeSource: SourceId.libre3Ble,
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
    extraSources: [
      SourceOption(
        source: sensor,
        name: 'Sensor',
        description: 'Direct connection, as a test stand-in.',
      ),
    ],
    exportTarget: HealthGlucoseExportTarget(gateway: gateway),
  );
  await startApp(tester, deps);
  List<HealthGlucoseSample> saved() => [
    for (final s in gateway.glucose)
      if (s.sourceId == steadyAppId) s,
  ];

  // Nothing is saved until the person turns it on.
  await tapKey(tester, 'tab.settings');
  final toggle = find.byKey(const Key('settings.export'));
  await reveal(tester, toggle);
  expect(find.text('Save to Apple Health'), findsOneWidget);
  expect(saved(), isEmpty);
  expect(find.text(DataSourcesCopy.keepsAYear('Apple Health')), findsOneWidget);

  await tapKey(tester, 'settings.export');
  expect(gateway.writeAccessRequests, 1);
  expect(gateway.accessRequests, 0, reason: 'asks to save glucose only');
  expect(tester.widget<CupertinoSwitch>(toggle).value, isTrue);
  // 12 five-minute readings, less the one already in Apple Health.
  expect(saved(), hasLength(11));

  // A new reading arrives and follows on its own.
  clock.advance(const Duration(minutes: 5));
  sensor.emitLive([
    GlucoseReading(time: e2eNow, mgdl: 99, source: SourceId.libre3Ble),
  ]);
  await tester.pumpAndSettle();
  await deps.refresh();
  expect(saved(), hasLength(12));
  expect(saved().last.time, e2eNow.toUtc());

  // A refresh saves nothing twice.
  await deps.refresh();
  expect(saved(), hasLength(12));

  // Off again: what was saved stays, nothing new follows.
  await tapKey(tester, 'settings.export');
  clock.advance(const Duration(minutes: 5));
  sensor.emitLive([
    GlucoseReading(
      time: e2eNow.add(const Duration(minutes: 5)),
      mgdl: 98,
      source: SourceId.libre3Ble,
    ),
  ]);
  await tester.pumpAndSettle();
  await deps.refresh();
  expect(saved(), hasLength(12));
  await endApp(tester);
}
