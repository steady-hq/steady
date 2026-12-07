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
