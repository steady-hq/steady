import 'dart:math' as math;

import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

const _src = SourceId('fake');
final _now = DateTime(2026, 12, 2, 9, 41);

GlucoseReading _r(DateTime t, double mgdl, {Trend? trend}) =>
    GlucoseReading(time: t, mgdl: mgdl, source: _src, trend: trend);

/// One reading every 5 minutes for [span] up to [end], from [f] of the
/// minutes before [end].
List<GlucoseReading> _line(
  DateTime end,
  Duration span,
  double Function(int minutesBefore) f,
) => [
  for (var m = span.inMinutes; m >= 0; m -= 5)
    _r(end.subtract(Duration(minutes: m)), f(m)),
];

void main() {
  const composer = GlanceComposer();
  const settings = AppSettings();

  group('compose', () {
    test('without readings shows a placeholder and no curve', () {
      final s = composer.compose(GlucoseSeries.empty, settings, _now);
      expect(s.valueText, '--');
      expect(s.mgdl, isNull);
      expect(s.readingTime, isNull);
      expect(s.band, isNull);
      expect(s.trend, isNull);
      expect(s.isStale, isTrue);
      expect(s.last3Hours, isEmpty);
      expect(s.moments, [GlanceMoment(_now, 'No readings yet', isStale: true)]);
      expect(s.chartLow, lessThan(s.targetLow));
      expect(s.chartHigh, greaterThan(s.targetHigh));
    });

    test('a fresh reading in range has its value, trend and band', () {
      final series = GlucoseSeries([
        ..._line(
          _now.subtract(const Duration(minutes: 5)),
          const Duration(hours: 12),
          (m) => 110,
        ),
        _r(_now.subtract(const Duration(minutes: 2)), 118, trend: Trend.rising),
      ]);
      final s = composer.compose(series, settings, _now);
      expect(s.valueText, '118');
      expect(s.unitLabel, 'mg/dL');
      expect(s.trend, Trend.rising);
      expect(s.trendLabel, 'Rising');
      expect(s.band, GlucoseBand.inRange);
      expect(s.bandLabel, 'In range');
      expect(s.isStale, isFalse);
      expect(s.moments.first, GlanceMoment(_now, '2 min ago', isStale: false));
      expect(s.generatedAt, _now.toUtc());
    });

    test('follows the unit and the target range', () {
      final series = GlucoseSeries([_r(_now, 200)]);
      final s = composer.compose(
        series,
        const AppSettings(unit: GlucoseUnit.mmol),
        _now,
      );
      expect(s.valueText, '11.1');
      expect(s.unitLabel, 'mmol/L');
      expect((s.targetLowText, s.targetHighText), ('3.9', '10.0'));
      expect(s.band, GlucoseBand.high);
      expect(s.bandLabel, 'Above range');
    });

    test('a stale reading has no trend and no band words', () {
      final series = GlucoseSeries([
        _r(
          _now.subtract(const Duration(minutes: 40)),
          64,
          trend: Trend.falling,
        ),
      ]);
      final s = composer.compose(series, settings, _now);
      expect(s.isStale, isTrue);
      expect(s.trend, isNull);
      expect(s.bandLabel, isEmpty);
      expect(s.band, GlucoseBand.low);
      expect(s.moments.first.ageText, 'Last updated 40 min ago');
    });

    test('curves cover 3 and 12 hours, oldest first, within the scale', () {
      final series = GlucoseSeries(
        _line(_now, const Duration(hours: 14), (m) => 100 + (m % 60) * 2.0),
      );
      final s = composer.compose(series, settings, _now);
      final from3 = _now.subtract(const Duration(hours: 3)).toUtc();
      final from12 = _now.subtract(const Duration(hours: 12)).toUtc();
      expect(s.last3Hours.first.time.isBefore(from3), isFalse);
      expect(s.last12Hours.first.time.isBefore(from12), isFalse);
      expect(s.last3Hours.last.time, _now.toUtc());
      for (final c in [s.last3Hours, s.last12Hours]) {
        for (var i = 1; i < c.length; i++) {
          expect(c[i].time.isAfter(c[i - 1].time), isTrue);
        }
      }
      // Downsampled, but short of a widget's width.
      expect(s.last12Hours.length, lessThan(110));
      for (final p in [...s.last3Hours, ...s.last12Hours]) {
        expect(p.mgdl, inInclusiveRange(s.chartLow, s.chartHigh));
      }
      expect(s.chartLow, lessThan(s.targetLow));
      expect(s.chartHigh, greaterThan(218));
    });

    test('keeps a short peak when downsampling', () {
      final series = GlucoseSeries([
        for (var m = 0; m < 600; m++)
          _r(_now.subtract(Duration(minutes: m)), m == 300 ? 260 : 120),
      ]);
      final s = composer.compose(series, settings, _now);
      expect(s.last12Hours.map((p) => p.mgdl), contains(260));
    });

    test('load reads the last 12 hours from the repository', () async {
      final repo = InMemoryGlucoseRepository(
        readings: _line(_now, const Duration(hours: 20), (m) => 120),
      );
      final s = await composer.load(repo, settings, _now);
      expect(s.valueText, '120');
      expect(
        s.last12Hours.first.time.isBefore(
          _now.subtract(const Duration(hours: 12)).toUtc(),
        ),
        isFalse,
      );
    });
  });

  group('watch words', () {
    test('the range line follows the band and the unit', () {
      const range = TargetRange.standard;
      expect(
        GlanceCopy.rangeLine(GlucoseBand.inRange, range, GlucoseUnit.mgdl),
        'In your range of 70–180',
      );
      expect(
        GlanceCopy.rangeLine(GlucoseBand.veryHigh, range, GlucoseUnit.mmol),
        'Above your range of 3.9–10.0',
      );
      expect(
        GlanceCopy.rangeLine(GlucoseBand.low, range, GlucoseUnit.mgdl),
        'Below your range of 70–180',
      );
    });

    test('a fresh reading has its range line, a stale one keeps it', () {
      final fresh = composer.compose(
        GlucoseSeries([_r(_now, 142)]),
        settings,
        _now,
      );
      expect(fresh.rangeText, 'In your range of 70–180');
      final empty = composer.compose(GlucoseSeries.empty, settings, _now);
      expect(empty.rangeText, isEmpty);
      expect(empty.recentText, isEmpty);
      expect(empty.today, isNull);
    });

    test('a rise in the last 3 hours is told from where it started', () {
      // Flat at 104 until 08:26, then up to 142 by 09:30, then flat.
      final start = DateTime(2026, 12, 2, 8, 26);
      final series = GlucoseSeries([
        for (
          var t = _now.subtract(const Duration(hours: 3));
          !t.isAfter(_now);
          t = t.add(const Duration(minutes: 5))
        )
          _r(
            t,
            t.isAfter(start)
                ? math.min(142, 104 + t.difference(start).inMinutes * 0.7)
                : 104,
            trend: Trend.flat,
          ),
      ]);
      final s = composer.compose(series, settings, _now);
      expect(s.recentText, 'Rose 38 after 08:26');
      expect(s.recentTrendText, 'now levelling out');
    });

    test('a fall, still going, says so', () {
      final series = GlucoseSeries(
        _line(_now, const Duration(hours: 2), (m) => 120 + m * 0.5),
      );
      final last = series.latest!;
      final s = composer.compose(
        GlucoseSeries([
          ...series.readings.take(series.length - 1),
          GlucoseReading(
            time: last.time,
            mgdl: last.mgdl,
            source: _src,
            trend: Trend.falling,
          ),
        ]),
        settings,
        _now,
      );
      expect(s.recentText, 'Fell 60 after 07:41');
      expect(s.recentTrendText, 'still falling');
    });

    test('small changes say how narrow the readings stayed', () {
      final s = composer.compose(
        GlucoseSeries(
          _line(_now, const Duration(hours: 4), (m) => 100 + (m % 30) / 2),
        ),
        settings,
        _now,
      );
      expect(s.recentText, 'Stayed between 100 and 113');
      expect(s.recentTrendText, isEmpty);
      expect(GlanceCopy.stayed(112, 112.2, GlucoseUnit.mgdl), 'Stayed at 112');
    });

    test('a stale reading keeps the sentence but not the words for now', () {
      final series = GlucoseSeries(
        _line(
          _now.subtract(const Duration(minutes: 40)),
          const Duration(hours: 2),
          (m) => 160 - m * 0.5,
        ),
      );
      final s = composer.compose(series, settings, _now);
      expect(s.isStale, isTrue);
      expect(s.recentText, startsWith('Rose'));
      expect(s.recentTrendText, isEmpty);
    });

    test('the words for now follow the change and the trend', () {
      expect(
        GlanceCopy.recentTrend(RecentChange.rose, Trend.risingFast),
        'still rising',
      );
      expect(
        GlanceCopy.recentTrend(RecentChange.rose, Trend.falling),
        'now falling',
      );
      expect(
        GlanceCopy.recentTrend(RecentChange.fell, Trend.rising),
        'now rising',
      );
      expect(GlanceCopy.recentTrend(RecentChange.fell, null), isEmpty);
      expect(GlanceCopy.recentTrend(RecentChange.none, Trend.rising), isEmpty);
    });

    test('none of the watch words give advice or name a condition', () {
      final words = [
        GlanceCopy.rangeLine(
          GlucoseBand.high,
          TargetRange.standard,
          GlucoseUnit.mgdl,
        ),
        GlanceCopy.rose(38, _now, GlucoseUnit.mgdl),
        GlanceCopy.fell(38, _now, GlucoseUnit.mmol),
        GlanceCopy.stayed(98, 130, GlucoseUnit.mgdl),
        for (final c in RecentChange.values)
          for (final t in [...Trend.values, null]) GlanceCopy.recentTrend(c, t),
        GlanceCopy.covered(const Duration(hours: 10)),
      ];
      for (final w in words) {
        expect(findForbiddenWording(w), isEmpty, reason: w);
      }
    });
  });

  group('today', () {
    test('shares, average and time above for today so far', () {
      // From midnight to 09:40: 120 except 140 minutes at 200.
      final midnight = DateTime(2026, 12, 2);
      final series = GlucoseSeries([
        for (var m = 0; m <= 580; m += 5)
          _r(
            midnight.add(Duration(minutes: m)),
            m >= 300 && m < 440 ? 200 : 120,
          ),
      ]);
      final t = composer.compose(series, settings, _now).today!;
      expect(t.inRange + t.above + t.below, closeTo(1, 1e-9));
      expect(t.above, closeTo(140 / 580, 1e-9));
      expect(t.below, 0);
      expect(t.inRangeText, '76%');
      expect(t.aboveText, '2h 20m');
      expect(t.belowText, '0m');
      expect(t.averageText, '139');
      expect(t.coveredText, '10 h');
    });

    test('counts only today, and nothing before its first reading', () {
      final series = GlucoseSeries(
        _line(
          DateTime(2026, 12, 1, 23, 55),
          const Duration(hours: 3),
          (m) => 250,
        ),
      );
      expect(composer.compose(series, settings, _now).today, isNull);
      final withToday = GlucoseSeries([
        ...series.readings,
        _r(DateTime(2026, 12, 2, 0, 20), 100),
        _r(DateTime(2026, 12, 2, 0, 40), 110),
      ]);
      final t = composer.compose(withToday, settings, _now).today!;
      // The reading at 23:55 covers 00:00 to 00:10 at 250 (a reading
      // stands for 15 minutes at most), the one at 00:20 another 15 at
      // 100; today ends at the latest reading.
      expect(t.coveredText, '25 min');
      expect(t.aboveText, '10m');
    });

    test(
      'load reads from midnight when today is longer than 12 hours',
      () async {
        final late = DateTime(2026, 12, 2, 21, 0);
        final repo = InMemoryGlucoseRepository(
          readings: _line(
            late,
            const Duration(hours: 22),
            (m) => m > 800 ? 220 : 120,
          ),
        );
        final t = (await composer.load(repo, settings, late)).today!;
        expect(t.coveredText, '21 h');
        expect(t.above, greaterThan(0));
      },
    );
  });

  group('moments', () {
    final reading = DateTime(2026, 12, 2, 14, 5);

    test('step every minute, turn stale after 15 minutes, then settle', () {
      final m = composer.moments(reading, reading);
      expect(m.first, GlanceMoment(reading, 'just now', isStale: false));
      expect(
        m[1],
        GlanceMoment(
          reading.add(const Duration(minutes: 1)),
          '1 min ago',
          isStale: false,
        ),
      );
      final firstStale = m.firstWhere((x) => x.isStale);
      expect(
        firstStale.at,
        reading.add(const Duration(minutes: 15, seconds: 1)).toUtc(),
      );
      expect(firstStale.ageText, 'Last updated 15 min ago');
      expect(
        m.last,
        GlanceMoment(
          reading.add(const Duration(minutes: 60)),
          'Last updated at 14:05',
          isStale: true,
        ),
      );
      for (var i = 1; i < m.length; i++) {
        expect(m[i].at.isAfter(m[i - 1].at), isTrue);
        expect(
          (m[i].ageText, m[i].isStale) != (m[i - 1].ageText, m[i - 1].isStale),
          isTrue,
        );
      }
      expect(m.length, lessThan(70));
    });

    test('start at now, with the words for now', () {
      final now = reading.add(const Duration(minutes: 7, seconds: 30));
      final m = composer.moments(reading, now);
      expect(m.first, GlanceMoment(now, '7 min ago', isStale: false));
      expect(m[1].at, reading.add(const Duration(minutes: 8)).toUtc());
    });

    test('an old reading has one moment', () {
      final now = reading.add(const Duration(hours: 3));
      expect(composer.moments(reading, now), [
        GlanceMoment(now, 'Last updated at 14:05', isStale: true),
      ]);
    });
  });
}
