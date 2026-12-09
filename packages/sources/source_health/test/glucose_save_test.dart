import 'package:flutter_test/flutter_test.dart';
import 'package:source_health/source_health.dart';
import 'package:steady_core/steady_core.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 9, 8);
  GlucoseReading reading(int minute, [double mgdl = 100]) => GlucoseReading(
    time: t0.add(Duration(minutes: minute)),
    mgdl: mgdl,
    source: SourceId.libreLinkUp,
  );

  test('sync ids follow the reading time, not the value', () {
    expect(glucoseSyncId(reading(0)), glucoseSyncId(reading(0, 140)));
    expect(glucoseSyncId(reading(0)), isNot(glucoseSyncId(reading(5))));
    expect(glucoseSyncId(reading(0)), startsWith(steadyGlucoseSyncPrefix));
    expect(
      glucoseSyncId(reading(0)),
      'steady-glucose-${t0.millisecondsSinceEpoch}',
    );
  });

  test('a later save has a higher version, so it replaces', () {
    final first = glucoseSaves([reading(0)], t0.add(const Duration(hours: 1)));
    final again = glucoseSaves([reading(0)], t0.add(const Duration(hours: 2)));
    expect(first.single.syncId, again.single.syncId);
    expect(again.single.syncVersion, greaterThan(first.single.syncVersion));
  });

  test('carries time and value, and goes over the channel as a map', () {
    final saved = t0.add(const Duration(minutes: 30));
    final save = glucoseSaves([reading(5, 123.5)], saved).single;
    expect(save.toMap(), {
      'time': t0.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
      'mgdl': 123.5,
      'syncId': glucoseSyncId(reading(5)),
      'syncVersion': saved.millisecondsSinceEpoch,
    });
  });

  group('PluginHealthGateway on iOS', () {
    test('saves tagged samples through the app channel', () async {
      final sent = <List<GlucoseSave>>[];
      final saved = t0.add(const Duration(hours: 1));
      final gateway = PluginHealthGateway(
        ios: true,
        clock: () => saved,
        appleSaver: (saves) async => sent.add(saves),
      );
      await gateway.writeGlucose([reading(0), reading(5, 150)]);
      expect(sent.single, glucoseSaves([reading(0), reading(5, 150)], saved));
    });

    test('sends nothing for no readings', () async {
      var calls = 0;
      final gateway = PluginHealthGateway(
        ios: true,
        appleSaver: (_) async => calls++,
      );
      await gateway.writeGlucose(const []);
      expect(calls, 0);
    });

    test('channel failures reach the caller', () async {
      final gateway = PluginHealthGateway(
        ios: true,
        appleSaver: (_) async => throw const SourceException(
          SourceErrorKind.permissionDenied,
          'Not allowed',
        ),
      );
      await expectLater(
        gateway.writeGlucose([reading(0)]),
        throwsA(isA<SourceException>()),
      );
    });
  });
}
