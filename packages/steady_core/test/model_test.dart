import 'dart:convert';

import 'package:steady_core/steady_core.dart';
import 'package:test/test.dart';

void main() {
  final t = DateTime.utc(2026, 3, 1, 8);

  test('GlucoseReading stores UTC and compares by value', () {
    final local = DateTime(2026, 3, 1, 8);
    final a = GlucoseReading(time: local, mgdl: 110, source: SourceId.health);
    final b = GlucoseReading(
      time: local.toUtc(),
      mgdl: 110,
      source: SourceId.health,
    );
    expect(a.time.isUtc, isTrue);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a.kind, ReadingKind.history);
    expect(a.copyWith(trend: () => Trend.rising).trend, Trend.rising);
    expect(a.copyWith(mgdl: 111), isNot(a));
  });

  test('Trend.fromRate uses 1 and 2 mg/dL per minute', () {
    expect(Trend.fromRate(-2), Trend.fallingFast);
    expect(Trend.fromRate(-1.5), Trend.falling);
    expect(Trend.fromRate(-0.99), Trend.flat);
    expect(Trend.fromRate(0.99), Trend.flat);
    expect(Trend.fromRate(1), Trend.rising);
    expect(Trend.fromRate(2), Trend.risingFast);
    expect(Trend.fromRate(double.nan), isNull);
  });

  group('TargetRange limits', () {
    const r = TargetRange.standard;

    test('step moves to the next allowed choice', () {
      expect(r.step(RangeEdge.high, up: false)!.high, 170);
      expect(r.step(RangeEdge.low, up: true)!.low, 75);
      expect(r.step(RangeEdge.veryLow, up: true)!.veryLow, 55);
      expect(r.step(RangeEdge.veryHigh, up: false)!.veryHigh, 240);
    });

    test('step stops at the ends of the choices', () {
      final top = TargetRange.tryCreate(
        veryLow: 40,
        low: 60,
        high: 220,
        veryHigh: 300,
      )!;
      expect(top.step(RangeEdge.veryHigh, up: true), isNull);
      expect(top.step(RangeEdge.veryLow, up: false), isNull);
      expect(top.step(RangeEdge.low, up: false), isNull);
    });

    test('step skips choices that would break the order', () {
      const close = TargetRange(veryLow: 54, low: 60, high: 190, veryHigh: 200);
      // Very low 60 would not stay under low 60.
      final up = close.step(RangeEdge.veryLow, up: true)!;
      expect(up.veryLow, 55);
      expect(up.step(RangeEdge.veryLow, up: true), isNull);
      // High 200 or more would not stay under very high 200.
      expect(close.step(RangeEdge.high, up: true), isNull);
      expect(close.step(RangeEdge.veryHigh, up: false), isNull);
      expect(close.step(RangeEdge.veryHigh, up: true)!.veryHigh, 220);
    });

    test('tryCreate rejects bad limits', () {
      expect(
        TargetRange.tryCreate(veryLow: 54, low: 70, high: 180, veryHigh: 250),
        r,
      );
      expect(
        TargetRange.tryCreate(veryLow: 54, low: 70, high: 70, veryHigh: 250),
        isNull,
      );
      expect(
        TargetRange.tryCreate(veryLow: 54, low: 72, high: 180, veryHigh: 250),
        isNull,
      );
      expect(
        TargetRange.tryCreate(veryLow: 54, low: 70, high: 180, veryHigh: 400),
        isNull,
      );
    });

    test('every preset uses allowed limits', () {
      for (final p in RangePreset.values) {
        final range = p.range;
        if (range == null) continue;
        expect(
          TargetRange.tryCreate(
            veryLow: range.veryLow,
            low: range.low,
            high: range.high,
            veryHigh: range.veryHigh,
          ),
          range,
          reason: p.name,
        );
      }
    });

    test('presets carry the published goals', () {
      final std = RangePreset.standard.goals!;
      expect(std.inRangeOver, 0.70);
      expect(std.belowUnder, 0.04);
      expect(std.veryLowUnder, 0.01);
      expect(std.aboveUnder, 0.25);
      expect(std.veryHighUnder, 0.05);
      final older = RangePreset.olderOrHighRisk.goals!;
      expect(older.inRangeOver, 0.50);
      expect(older.belowUnder, 0.01);
      expect(older.veryHighUnder, 0.10);
      expect(older.aboveUnder, isNull);
      expect(RangePreset.olderOrHighRisk.range, TargetRange.standard);
      expect(RangePreset.tight.range, const TargetRange(low: 70, high: 140));
      expect(RangePreset.tight.goals, isNull);
      expect(RangePreset.custom.range, isNull);
    });
  });

  test('TargetRange classifies the five consensus bands', () {
    const r = TargetRange.standard;
    expect(r.classify(53.9), GlucoseBand.veryLow);
    expect(r.classify(54), GlucoseBand.low);
    expect(r.classify(69.9), GlucoseBand.low);
    expect(r.classify(70), GlucoseBand.inRange);
    expect(r.classify(180), GlucoseBand.inRange);
    expect(r.classify(180.1), GlucoseBand.high);
    expect(r.classify(250), GlucoseBand.high);
    expect(r.classify(250.1), GlucoseBand.veryHigh);
    expect(r.copyWith(high: 160), const TargetRange(high: 160));
  });

  test('TimeRange is half-open', () {
    final r = TimeRange(t, t.add(const Duration(hours: 1)));
    expect(r.contains(t), isTrue);
    expect(r.contains(r.end), isFalse);
    expect(r.duration, const Duration(hours: 1));
    final next = TimeRange(r.end, r.end.add(const Duration(hours: 1)));
    expect(r.overlaps(next), isFalse);
    expect(
      r.overlaps(TimeRange(t.add(const Duration(minutes: 59)), next.end)),
      isTrue,
    );
    expect(r.union(next), TimeRange(t, next.end));
    expect(() => TimeRange(r.end, t), throwsArgumentError);
    final covering = TimeRange.covering([r.end, t]);
    expect(covering.contains(t) && covering.contains(r.end), isTrue);
    expect(() => TimeRange.covering(const []), throwsArgumentError);
  });

  test('log entries keep UTC time plus the offset they were logged at', () {
    final meal = MealEntry(
      id: 'm1',
      time: t,
      utcOffset: const Duration(hours: -8),
      title: 'Oatmeal',
      tags: ['breakfast'],
    );
    expect(meal.wallTime.hour, 0);
    expect(meal.copyWith(title: 'Eggs').title, 'Eggs');
    expect(meal.copyWith(), meal);
    expect(meal.copyWith(note: () => 'x'), isNot(meal));
    expect(() => meal.tags.add('x'), throwsUnsupportedError);

    final activity = ActivityEntry(
      id: 'a1',
      time: t,
      utcOffset: Duration.zero,
      kind: ActivityKind.walk,
      duration: const Duration(minutes: 20),
    );
    expect(activity.end, t.add(const Duration(minutes: 20)));
    expect(activity.origin, EntryOrigin.manual);

    final note = NoteEntry(
      id: 'n1',
      time: t,
      utcOffset: Duration.zero,
      note: 'Felt tired',
    );
    expect(note.text, 'Felt tired');

    final LogEntry entry = meal;
    final label = switch (entry) {
      MealEntry() => 'meal',
      ActivityEntry() => 'activity',
      NoteEntry() => 'note',
    };
    expect(label, 'meal');
  });

  test('AppSettings defaults and copyWith', () {
    const s = AppSettings();
    expect(s.unit, GlucoseUnit.mgdl);
    expect(s.targetRange, TargetRange.standard);
    expect(s.activeSource, isNull);
    final next = s.copyWith(activeSource: () => SourceId.health);
    expect(next.activeSource, SourceId.health);
    expect(next.copyWith(unit: GlucoseUnit.mmol).activeSource, SourceId.health);
    expect(next.copyWith(activeSource: () => null), s);
  });

  test('AppSettings: the health store is never the primary source', () {
    const s = AppSettings();
    expect(s.primarySource, isNull);
    expect(s.activeSourceOn, isTrue);
    expect(
      s.copyWith(activeSource: () => SourceId.health).primarySource,
      isNull,
    );
    final llu = s.copyWith(activeSource: () => SourceId.libreLinkUp);
    expect(llu.primarySource, SourceId.libreLinkUp);
    final off = llu.copyWith(activeSourceOn: false);
    expect(off.primarySource, SourceId.libreLinkUp, reason: 'still chosen');
    expect(off, isNot(llu));
  });

  test('SourceStatus transitions', () {
    const connected = SourceStatus.connected();
    const stale = SourceStatus.stale();
    const setup = SourceStatus.needsSetup();
    const net = SourceStatus.error(SourceErrorKind.network);
    expect(connected.canBeFollowedBy(stale), isTrue);
    expect(setup.canBeFollowedBy(stale), isFalse);
    expect(net.canBeFollowedBy(stale), isFalse);
    expect(connected.canBeFollowedBy(connected), isFalse);
    expect(stale.canBeFollowedBy(connected), isTrue);
    expect(
      net.canBeFollowedBy(const SourceStatus.error(SourceErrorKind.authFailed)),
      isTrue,
    );
    expect(net.error, SourceErrorKind.network);
  });

  test('GlanceSnapshot survives a JSON round trip', () {
    final snapshot = GlanceSnapshot(
      generatedAt: t,
      readingTime: t.subtract(const Duration(minutes: 1)),
      mgdl: 112,
      valueText: '6.2',
      unitLabel: 'mmol/L',
      trend: Trend.rising,
      trendLabel: 'Rising',
      band: GlucoseBand.inRange,
      bandLabel: 'In range',
      isStale: false,
      targetLow: 70,
      targetHigh: 180,
      last3Hours: [GlancePoint(t.subtract(const Duration(hours: 1)), 104)],
      last12Hours: [
        GlancePoint(t.subtract(const Duration(hours: 9)), 98.5),
        GlancePoint(t, 112),
      ],
      chartLow: 60,
      chartHigh: 190,
      moments: [
        GlanceMoment(t, '1 min ago', isStale: false),
        GlanceMoment(
          t.add(const Duration(minutes: 15)),
          'Last updated 16 min ago',
          isStale: true,
        ),
      ],
      score: 82,
      rangeText: 'In your range of 3.9–10.0',
      targetLowText: '3.9',
      targetHighText: '10.0',
      recentText: 'Rose 2.1 after 08:30',
      recentTrendText: 'now levelling out',
      today: const GlanceToday(
        below: 0.01,
        inRange: 0.91,
        above: 0.08,
        inRangeText: '91%',
        averageText: '6.7',
        aboveText: '55m',
        belowText: '5m',
        coveredText: '10 h',
      ),
    );
    final decoded = GlanceSnapshot.fromJson(
      jsonDecode(jsonEncode(snapshot.toJson())) as Map<String, Object?>,
    );
    expect(decoded, snapshot);
    expect(snapshot.toJson()['v'], GlanceSnapshot.schemaVersion);
    expect(decoded.hashCode, snapshot.hashCode);

    final empty = GlanceSnapshot(
      generatedAt: t,
      valueText: '--',
      unitLabel: 'mg/dL',
      isStale: true,
      targetLow: 70,
      targetHigh: 180,
    );
    expect(
      GlanceSnapshot.fromJson(
        jsonDecode(jsonEncode(empty.toJson())) as Map<String, Object?>,
      ),
      empty,
    );
    // A snapshot from before the watch fields still reads.
    final old = empty.toJson()
      ..remove('rangeText')
      ..remove('targetLowText')
      ..remove('targetHighText')
      ..remove('recentText')
      ..remove('recentTrendText')
      ..remove('today');
    expect(GlanceSnapshot.fromJson(old), empty);
  });

  test('GlanceSnapshot.sameContentAs ignores only when it was made', () {
    GlanceSnapshot make(DateTime at, {String value = '112'}) => GlanceSnapshot(
      generatedAt: at,
      readingTime: t,
      mgdl: 112,
      valueText: value,
      unitLabel: 'mg/dL',
      isStale: false,
      targetLow: 70,
      targetHigh: 180,
      moments: [GlanceMoment(at, 'just now', isStale: false)],
    );
    final later = t.add(const Duration(minutes: 4));
    expect(make(t).sameContentAs(make(later)), isTrue);
    expect(make(t).sameContentAs(make(t, value: '113')), isFalse);
    // Without its own scale the curve uses the target range.
    expect(make(t).chartLow, 70);
    expect(make(t).chartHigh, 180);
  });

  test('randomId gives distinct 32-character hex ids', () {
    final ids = {for (var i = 0; i < 100; i++) randomId()};
    expect(ids, hasLength(100));
    expect(ids.every(RegExp(r'^[0-9a-f]{32}$').hasMatch), isTrue);
  });
}
