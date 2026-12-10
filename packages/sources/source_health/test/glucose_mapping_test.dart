import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:source_health/source_health.dart';
import 'package:steady_core/steady_core.dart';

import 'fixtures.dart';

void main() {
  final day = DateTime.utc(2026, 11, 30);
  final from = day;
  final to = day.add(const Duration(days: 1));

  HealthGlucoseSample sample(
    DateTime time,
    double value, {
    String id = 'a',
    String sourceId = 'com.example.cgm',
    String sourceName = 'CGM',
    HealthGlucoseUnit unit = HealthGlucoseUnit.mgdl,
    bool userEntered = false,
  }) => HealthGlucoseSample(
    id: id,
    time: time,
    value: value,
    unit: unit,
    sourceId: sourceId,
    sourceName: sourceName,
    userEntered: userEntered,
  );

  group('recorded HealthKit payload', () {
    final points = loadPoints(
      'healthkit_glucose.json',
      'points',
      HealthDataType.BLOOD_GLUCOSE,
      unit: 'MILLIGRAM_PER_DECILITER',
    );
    final samples = [for (final p in points) glucoseSampleFromPoint(p)!];

    test('copies plugin points into samples', () {
      expect(samples, hasLength(6));
      final first = samples.first;
      expect(first.id, '8B1E-0001');
      expect(first.time, DateTime.utc(2026, 11, 30, 8));
      expect(first.time.isUtc, isTrue);
      expect(first.value, 104);
      expect(first.unit, HealthGlucoseUnit.mgdl);
      expect(first.sourceId, 'com.abbott.librelink.us3');
      expect(first.sourceName, 'Libre 3');
      expect(first.userEntered, isFalse);
      expect(samples[4].userEntered, isTrue, reason: 'recording_method 3');
    });

    test('maps to one history reading per time, fingerstick left out', () {
      final m = mapGlucoseSamples(samples, from: from, to: to);
      expect(m.readings.map((r) => r.mgdl), [104, 109, 121, 133]);
      expect(m.readings.map((r) => r.time), [
        DateTime.utc(2026, 11, 30, 8),
        DateTime.utc(2026, 11, 30, 8, 5),
        DateTime.utc(2026, 11, 30, 8, 10),
        DateTime.utc(2026, 11, 30, 8, 15),
      ]);
      expect(m.readings.every((r) => r.kind == ReadingKind.history), isTrue);
      expect(m.readings.every((r) => r.source == SourceId.health), isTrue);
      expect(
        m.report,
        const GlucoseMappingReport(
          received: 6,
          kept: 4,
          userEntered: 1,
          duplicates: 1,
          writers: {'Libre 3': 4},
        ),
      );
    });

    test('fingersticks can be included', () {
      final m = mapGlucoseSamples(
        samples,
        from: from,
        to: to,
        includeUserEntered: true,
      );
      expect(m.readings, hasLength(5));
      expect(m.report.writers, {'Libre 3': 4, 'Health': 1});
    });
  });

  group('recorded Health Connect payload', () {
    final points = loadPoints(
      'health_connect_glucose.json',
      'points',
      HealthDataType.BLOOD_GLUCOSE,
      unit: 'MILLIGRAM_PER_DECILITER',
    );
    final samples = [for (final p in points) glucoseSampleFromPoint(p)!];

    test('rounds conversion noise and drops an mmol/L value stored as '
        'mg/dL', () {
      final m = mapGlucoseSamples(samples, from: from, to: to);
      expect(m.readings.map((r) => r.mgdl), [99.0, 113.5]);
      expect(m.report.implausible, 1);
      expect(m.report.writers, {'com.freestylelibre3.app.de': 2});
    });
  });

  group('mapGlucoseSamples', () {
    test('reads back what Steady saved itself, as health', () {
      final t = day.add(const Duration(hours: 8));
      final m = mapGlucoseSamples(
        [
          sample(t, 110, id: 'own', sourceId: steadyAppId),
          sample(t.add(const Duration(minutes: 5)), 120),
        ],
        from: from,
        to: to,
      );
      expect(m.readings.map((r) => r.mgdl), [110, 120]);
      expect(m.readings.map((r) => r.source).toSet(), {SourceId.health});
      expect(m.report.own, 1);
      expect(m.report.toJson()['own'], 1);
    });

    test('another app wins over Steady at the same time', () {
      final t = day.add(const Duration(hours: 8));
      for (final order in [true, false]) {
        final own = sample(t, 110, id: 'a', sourceId: steadyAppId);
        final other = sample(t, 112, id: 'z', sourceId: 'zz.sensor');
        final m = mapGlucoseSamples(
          order ? [own, other] : [other, own],
          from: from,
          to: to,
        );
        expect(m.readings.single.mgdl, 112);
        expect(m.report.duplicates, 1);
        expect(m.report.own, 0);
      }
    });

    test('converts mmol/L to mg/dL', () {
      final m = mapGlucoseSamples(
        [sample(day, 5.5, unit: HealthGlucoseUnit.mmol)],
        from: from,
        to: to,
      );
      expect(m.readings.single.mgdl, 99.1);
    });

    test('drops unknown units', () {
      final m = mapGlucoseSamples(
        [sample(day, 100, unit: HealthGlucoseUnit.other)],
        from: from,
        to: to,
      );
      expect(m.readings, isEmpty);
      expect(m.report.unknownUnit, 1);
    });

    test('keeps from <= time < to', () {
      final m = mapGlucoseSamples(
        [
          sample(from, 100, id: '1'),
          sample(to, 101, id: '2'),
          sample(from.subtract(const Duration(seconds: 1)), 102, id: '3'),
        ],
        from: from,
        to: to,
      );
      expect(m.readings.single.time, from);
      expect(m.report.outsideWindow, 2);
    });

    test('drops non-finite and implausible values', () {
      final m = mapGlucoseSamples(
        [
          sample(day, double.nan),
          sample(day.add(const Duration(minutes: 5)), 0),
          sample(day.add(const Duration(minutes: 10)), 1200),
          sample(day.add(const Duration(minutes: 15)), 40),
        ],
        from: from,
        to: to,
      );
      expect(m.readings.single.mgdl, 40);
      expect(m.report.implausible, 3);
    });

    test('sorts oldest first whatever order the store used', () {
      final m = mapGlucoseSamples(
        [
          for (var i = 9; i >= 0; i--)
            sample(day.add(Duration(minutes: 5 * i)), 100.0 + i, id: '$i'),
        ],
        from: from,
        to: to,
      );
      expect(m.readings.map((r) => r.mgdl), [
        for (var i = 0; i < 10; i++) 100.0 + i,
      ]);
    });

    test('duplicate choice does not depend on input order', () {
      final a = sample(day, 100, id: 'x', sourceId: 'b.app');
      final b = sample(day, 140, id: 'y', sourceId: 'a.app');
      final c = sample(day, 120, id: 'w', sourceId: 'a.app');
      for (final order in [
        [a, b, c],
        [c, b, a],
        [b, a, c],
      ]) {
        final m = mapGlucoseSamples(order, from: from, to: to);
        expect(m.readings.single.mgdl, 120, reason: 'a.app first, then id w');
      }
    });

    test('converts a local time to UTC', () {
      final local = DateTime(2026, 11, 30, 12);
      final s = sample(local, 100);
      expect(s.time.isUtc, isTrue);
      expect(s.time, local.toUtc());
    });
  });
}
