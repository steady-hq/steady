import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

import '../insights/fixtures.dart';

final class RecordingSharer implements ReportSharer {
  final shared = <(List<int>, String, String)>[];
  Object? failWith;

  @override
  Future<bool> share(
    List<int> bytes, {
    required String fileName,
    required String subject,
  }) async {
    if (failWith != null) throw failWith!;
    shared.add((bytes, fileName, subject));
    return true;
  }
}

/// 100 mg/dL, with 30 minutes at 60 every night from 03:00 on 25 Nov and
/// an hour at 300 from 20:00 on 28 Nov.
double sample(DateTime t) {
  final l = t.toLocal();
  final day = DateTime(l.year, l.month, l.day);
  if (day == DateTime(2026, 11, 25) && l.hour == 3 && l.minute < 30) {
    return 60;
  }
  if (day == DateTime(2026, 11, 28) && l.hour == 20) return 300;
  return 100;
}

InsightsInputs inputsWith({
  AppSettings settings = const AppSettings(),
  DateTime? from,
  List<LogEntry> logs = const [],
}) => InsightsInputs(
  readings: InMemoryGlucoseRepository(
    readings: readings(from ?? DateTime(2026, 11, 17), now, value: sample),
  ),
  logs: InMemoryLogRepository(entries: logs),
  activity: InMemoryActivityRepository(),
  settings: InMemorySettingsStore(settings),
  clock: () => now,
);

final breakfast = MealEntry(
  id: 'm1',
  time: DateTime(2026, 11, 29, 8, 30),
  utcOffset: Duration.zero,
  title: 'Oats',
);

final walk = ActivityEntry(
  id: 'a1',
  time: DateTime(2026, 11, 29, 17),
  utcOffset: Duration.zero,
  kind: ActivityKind.walk,
  duration: const Duration(minutes: 40),
);

/// The [n] days with today, ending now.
TimeRange last(int n) {
  final today = DateTime(now.year, now.month, now.day);
  return TimeRange(DateTime(today.year, today.month, today.day - (n - 1)), now);
}

Future<ClinicReport> compute(
  TimeRange period, {
  AppSettings settings = const AppSettings(),
  DateTime? from,
}) async {
  final inputs = inputsWith(
    settings: settings,
    from: from,
    logs: [breakfast, walk],
  );
  final data = await inputs.load(
    TimeRange(now.subtract(const Duration(days: 200)), now),
  );
  return ClinicReport.compute(
    data: data,
    period: period,
    now: now,
    sourceName: 'Sample data',
  );
}

void main() {
  test('the default period is the last 14 days with today', () {
    final p = lastFourteenDays(now);
    expect(p.start, DateTime(2026, 11, 17).toUtc());
    expect(p.end, now.toUtc());
  });

  group('ClinicReport', () {
    test('header, bands and statistics for 7 days', () async {
      final r = await compute(last(7));
      expect(r.hasData, isTrue);
      expect(r.dayCount, 7);
      expect(r.title, 'Glucose report');
      expect(r.created, 'Created 30 Nov 2026');
      expect(r.hasBefore, isTrue);
      expect(r.periodLine, '7 days: 24 to 30 Nov 2026');
      expect(r.detailLine, 'Sample data  ·  mg/dL  ·  range 70 to 180 mg/dL');
      expect(r.bands.map((b) => b.band), GlucoseBand.values.reversed);
      expect(r.bands.map((b) => b.limits), [
        'Above 250',
        '181 to 250',
        '70 to 180',
        '54 to 69',
        'Below 54',
      ]);
      final sum = r.bands.fold(0.0, (s, b) => s + b.fraction);
      expect(sum, closeTo(1, 1e-9));
      final veryHigh = r.bands.first;
      expect(veryHigh.fraction, greaterThan(0));
      expect(veryHigh.perDay, endsWith(' a day'));
      expect(r.bands[2].percent, '99%');
      expect(r.stats.map((s) => s.label), [
        'Average glucose',
        'GMI',
        'Variability (CV)',
        'Standard deviation',
        'Sensor active',
        'Time in range',
      ]);
      expect(r.stats.first.note, 'mg/dL');
      expect(r.stats.last.note, '70 to 180 mg/dL');
      // The 7 days before (17 to 23 Nov) are all at 100.
      expect(r.statsSub, 'Next to the 7 days before, 17 to 23 Nov 2026.');
      expect(r.stats.first.before, '100');
      expect(r.stats[1].before, '5.7%');
      expect(r.stats.last.before, '100%');
      // Today is only partly over, so not all of the period has data.
      expect(r.early, isNotNull);
    });

    test('time of day, days and the small charts', () async {
      final r = await compute(last(7));
      expect(r.dayParts.map((p) => p.name), [
        'Night',
        'Morning',
        'Afternoon',
        'Evening',
      ]);
      expect(r.dayParts.first.hours, '00:00 to 06:00');
      expect(r.dayParts.last.hours, '18:00 to 00:00');
      expect(r.dayParts.first.median, '100');
      expect(r.dayParts[1].below, '0%');
      expect(r.dayParts[1].above, '0%');
      expect(r.days, hasLength(7));
      expect(r.views, hasLength(7));
      expect(r.daysTitle, 'Every day');
      final sun = r.days[5];
      expect(sun.label, 'Sun 29');
      expect(sun.tableDate, 'Sun 29 Nov');
      expect(sun.meals, 1);
      expect(sun.mealMinutes, [510]);
      expect(sun.activity.single, (from: 1020.0, to: 1060.0));
      expect(sun.trace, hasLength(1));
      expect(sun.trace!.single.first.minute, 0);
      expect(sun.sensor, '100%');
      expect(sun.bands, ['–', '–', '100%', '–', '–']);
      final wed = r.days[1];
      expect(wed.lowest, '60');
      expect(wed.bands[1], '2%');
      final sat = r.days[4];
      expect(sat.highest, '300');
      expect(sat.average, '108');
      expect(r.total.tableDate, '7 days');
      expect(r.total.meals, 1);
    });

    test('highs and lows, oldest first', () async {
      final r = await compute(last(7));
      expect(r.stretches, hasLength(2));
      final high = r.stretches.last;
      expect(high.kind, StretchKind.veryHigh);
      expect(high.date, 'Sat 28 Nov');
      expect(high.band, 'Above 250');
      expect(high.start, '20:00');
      expect(high.length, '1 h');
      expect(high.extreme, '300');
      final low = r.stretches.first;
      expect(low.band, 'Below 70');
      expect(low.start, '03:00');
      expect(low.length, '30 min');
      expect(low.extreme, '60');
      expect(r.stretchMore, isNull);
      expect(
        r.stretchSub,
        'Every stretch below 70 mg/dL or above 250 mg/dL lasting 15 min '
        'or more.',
      );
    });

    test('30 days keeps the small charts to the last 14', () async {
      final r = await compute(last(30), from: DateTime(2026, 9, 1));
      expect(r.days, hasLength(30));
      expect(r.views, hasLength(14));
      expect(r.views.first.date, DateTime(2026, 11, 17));
      expect(r.daysTitle, 'The last 14 days');
      expect(r.days.first.trace, isNull);
      expect(r.periodLine, '30 days: 1 to 30 Nov 2026');
      expect(r.fileName, 'steady-report-2026-11-01-30d.pdf');
      expect(r.subject, 'Steady glucose report, 1 to 30 Nov 2026');
    });

    test('a period across months and with no data before it', () async {
      final r = await compute(last(14));
      expect(r.periodLine, '14 days: 17 to 30 Nov 2026');
      expect(r.statsSub, 'No readings from the 14 days before.');
      expect(r.hasBefore, isFalse);
      expect(r.stats.first.before, '–');
      final q = await compute(last(90));
      expect(q.periodLine, '90 days: 2 Sep to 30 Nov 2026');
      // Days without readings show dashes.
      expect(q.days.first.hasData, isFalse);
      expect(q.days.first.average, '–');
      expect(q.days.first.inRange, '–');
    });

    test('mmol/L limits do not overlap', () async {
      final r = await compute(
        last(7),
        settings: const AppSettings(unit: GlucoseUnit.mmol),
      );
      expect(r.bands.map((b) => b.limits), [
        'Above 13.9',
        '10.1 to 13.9',
        '3.9 to 10.0',
        '3.0 to 3.8',
        'Below 3.0',
      ]);
      expect(r.stats.first.value, '5.6');
      expect(r.tableSub, contains('mmol/L'));
    });

    test('no readings', () async {
      final r = ClinicReport.compute(
        data: InsightsData(
          series: GlucoseSeries.empty,
          settings: const AppSettings(),
        ),
        period: last(7),
        now: now,
      );
      expect(r.hasData, isFalse);
      expect(r.early, isNull);
      expect(r.stats.first.value, '–');
      expect(r.stretches, isEmpty);
      expect(r.detailLine, 'mg/dL  ·  range 70 to 180 mg/dL');
    });

    test('no forbidden wording anywhere in the report', () async {
      final r = await compute(last(90));
      final texts = [
        r.title,
        r.periodLine,
        r.detailLine,
        r.statsSub,
        ?r.early,
        r.patternSub,
        r.daysTitle,
        r.stretchSub,
        r.tableSub,
        for (final b in r.bands) ...[b.label, b.limits, b.perDay],
        for (final s in r.stats) ...[s.label, s.note],
        for (final p in r.dayParts) ...[p.name, p.hours],
        for (final m in r.methodology) ...[m.title, m.body],
        Templates.reportFooter,
        ClinicReport.page(1, 3),
      ];
      for (final s in texts) {
        expect(findForbiddenWording(s), isEmpty, reason: s);
      }
      expect(ClinicReport.page(2, 3), 'Page 2 of 3');
    });
  });

  group('ReportCubit', () {
    late RecordingSharer sharer;
    late List<(ClinicReport, String?)> rendered;
    late InMemorySettingsStore settings;
    late ReportCubit cubit;

    ReportCubit cubitWith(InsightsInputs inputs) => ReportCubit(
      inputs: inputs,
      render: (r, {name}) async {
        rendered.add((r, name));
        return [1, 2, 3];
      },
      sharer: sharer,
      sourceName: (id) => id == null ? null : 'Sample data',
    );

    setUp(() {
      sharer = RecordingSharer();
      rendered = [];
      final inputs = inputsWith();
      settings = inputs.settings as InMemorySettingsStore;
      cubit = cubitWith(inputs);
    });

    tearDown(() => cubit.close());

    test('shares the asked period in one go', () async {
      expect(cubit.state, const ReportState());
      final sharing = cubit.share(last(14));
      expect(cubit.state.sharing, isTrue);
      await sharing;
      expect(cubit.state, const ReportState());
      expect(rendered.single.$1.dayCount, 14);
      final (bytes, file, subject) = sharer.shared.single;
      expect(bytes, [1, 2, 3]);
      expect(file, 'steady-report-2026-11-17-14d.pdf');
      expect(subject, 'Steady glucose report, 17 to 30 Nov 2026');
      await cubit.share(last(7));
      expect(rendered.last.$1.dayCount, 7);
    });

    test('prints the name from Settings, trimmed, or none', () async {
      await cubit.share(last(7));
      expect(rendered.last.$2, isNull);
      await settings.write(const AppSettings(reportName: '  Jordan Lee '));
      await cubit.share(last(7));
      expect(rendered.last.$2, 'Jordan Lee');
      await settings.write(const AppSettings(reportName: '   '));
      await cubit.share(last(7));
      expect(rendered.last.$2, isNull);
    });

    test('a second tap while sharing does nothing', () async {
      final first = cubit.share(last(7));
      await cubit.share(last(7));
      await first;
      expect(sharer.shared, hasLength(1));
    });

    test('a failed share says so and can be retried', () async {
      sharer.failWith = StateError('no sheet');
      await cubit.share(last(14));
      expect(cubit.state.shareError, Templates.reportShareFailed);
      expect(cubit.state.sharing, isFalse);
      cubit.clearError();
      expect(cubit.state.shareError, isNull);
      sharer.failWith = null;
      await cubit.share(last(14));
      expect(cubit.state.shareError, isNull);
      expect(sharer.shared, hasLength(1));
    });

    test('a past week page is shared as that whole week', () async {
      final week = const InsightsPage(InsightsPeriod.week, 1).spanAt(now);
      await cubit.share(week);
      expect(rendered.last.$1.dayCount, 7);
      expect(rendered.last.$1.periodLine, '7 days: 23 to 29 Nov 2026');
    });

    test('a period running past now is cut at now', () async {
      final week = const InsightsPage(InsightsPeriod.week).fullSpanAt(now);
      final r = await cubit.build(week);
      expect(r.period.end, now.toUtc());
      expect(r.dayCount, 1);
    });

    test('nothing is shared without readings', () async {
      final empty = cubitWith(
        InsightsInputs(
          readings: InMemoryGlucoseRepository(),
          logs: InMemoryLogRepository(),
          activity: InMemoryActivityRepository(),
          settings: InMemorySettingsStore(const AppSettings()),
          clock: () => now,
        ),
      );
      await empty.share(last(14));
      expect(sharer.shared, isEmpty);
      expect(empty.state.shareError, Templates.reportNoData);
      await empty.close();
    });
  });
}
