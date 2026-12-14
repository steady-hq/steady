import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

const _fake = SourceId('fake');
final _now = DateTime(2026, 11, 30, 9, 41);

const _onboarded = AppSettings(
  activeSource: _fake,
  disclaimerAccepted: true,
  onboardingComplete: true,
);

GlucoseReading _r(
  DateTime t,
  double mgdl, {
  ReadingKind kind = ReadingKind.history,
}) => GlucoseReading(time: t, mgdl: mgdl, kind: kind, source: _fake);

/// One reading every 5 minutes from [from] to [to] (inclusive), with
/// values from [f] of the minutes since [from].
List<GlucoseReading> _line(
  DateTime from,
  DateTime to,
  double Function(int minute) f,
) => [
  for (var t = from; !t.isAfter(to); t = t.add(const Duration(minutes: 5)))
    _r(t, f(t.difference(from).inMinutes)),
  if (to.difference(from).inMinutes % 5 != 0)
    _r(to, f(to.difference(from).inMinutes)),
];

Future<void> _flush() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _World {
  _World({AppSettings settings = _onboarded, DateTime? now})
    : clock = FakeClock(now ?? _now),
      settings = InMemorySettingsStore(settings);

  final FakeClock clock;
  final InMemorySettingsStore settings;
  final readings = InMemoryGlucoseRepository();
  final logs = InMemoryLogRepository();
  final source = FakeGlucoseSource();

  late final cubit = TodayCubit(
    readings: readings,
    logs: logs,
    settings: settings,
    catalog: SourceCatalog([
      SourceOption(source: source, name: 'Fake', description: 'Test'),
    ]),
    clock: clock.call,
    tick: null,
  );

  Future<TodayState> settle() async {
    cubit; // create
    await _flush();
    await cubit.refresh();
    await _flush();
    return cubit.state;
  }
}

void main() {
  group('buildTodayState', () {
    TodayState build({
      AppSettings settings = _onboarded,
      List<GlucoseReading> readings = const [],
      List<LogEntry> entries = const [],
      DateTime? now,
      TodayWindow window = TodayWindow.h12,
      SourceStatus status = const SourceStatus.connected(),
    }) => buildTodayState(
      TodayInputs(
        now: now ?? _now,
        window: window,
        settings: settings,
        series: GlucoseSeries.resolve(readings),
        entries: entries,
        sourceName: 'Fake',
        sourceStatus: status,
      ),
    );

    test('no source', () {
      final s = build(settings: const AppSettings());
      expect(s.status, TodayStatus.noSource);
      expect(s.readout, isNull);
    });

    test('source but no readings', () {
      final s = build();
      expect(s.status, TodayStatus.noData);
      expect(s.source!.name, 'Fake');
      expect(s.source!.detail, 'Connected');
    });

    test('a fresh reading: value, trend, band and age', () {
      final s = build(
        readings: _line(
          _now.subtract(const Duration(hours: 2)),
          _now.subtract(const Duration(minutes: 2)),
          (_) => 115,
        ),
      );
      expect(s.status, TodayStatus.ready);
      expect(s.readout!.value, '115');
      expect(s.readout!.unitLabel, 'mg/dL');
      expect(s.readout!.trend, Trend.flat);
      expect(s.readout!.trendLabel, 'Steady');
      expect(s.readout!.band, GlucoseBand.inRange);
      expect(s.source!.state, SourceState.connected);
      expect(s.source!.prefix, 'In range');
      expect(s.source!.detail, '2 min ago');
      expect(s.isStale, isFalse);
    });

    test('a reading older than 15 min is stale', () {
      final s = build(
        readings: _line(
          _now.subtract(const Duration(hours: 2)),
          _now.subtract(const Duration(minutes: 16)),
          (_) => 115,
        ),
      );
      expect(s.isStale, isTrue);
      expect(s.source!.state, SourceState.stale);
      expect(s.source!.detail, 'Last updated 16 min ago');
      expect(s.source!.prefix, isNull);
      expect(s.readout!.trend, isNull);
      expect(s.readout!.trendLabel, 'No trend');
      // The day's high and low stay, so nothing under them moves.
      expect(s.sentence, startsWith('High 115 at '));
    });

    test('a reading hours old says since when', () {
      final s = build(
        readings: [_r(_now.subtract(const Duration(hours: 3)), 120)],
      );
      expect(s.source!.detail, 'Last updated at 06:41');
    });

    test('a source error is shown instead of the age', () {
      final s = build(
        readings: [_r(_now.subtract(const Duration(minutes: 1)), 120)],
        status: const SourceStatus.error(SourceErrorKind.network),
      );
      expect(s.source!.state, SourceState.error);
      expect(s.source!.detail, 'No connection');
    });

    test('formats in mmol/L', () {
      final s = build(
        settings: _onboarded.copyWith(unit: GlucoseUnit.mmol),
        readings: [_r(_now.subtract(const Duration(minutes: 1)), 115)],
      );
      expect(s.readout!.value, '6.4');
      expect(s.readout!.unitLabel, 'mmol/L');
      expect(s.formatValue(180), '10.0');
    });

    test('a high reading is above range', () {
      final s = build(
        readings: [_r(_now.subtract(const Duration(minutes: 1)), 200)],
      );
      expect(s.readout!.band, GlucoseBand.high);
      expect(s.source!.prefix, 'Above range');
    });

    test('metrics cover today so far', () {
      final midnight = DateTime(2026, 11, 30);
      // 00:00 to 06:00 at 100, 06:00 to 09:40 at 200.
      final s = build(
        readings: [
          // Yesterday, very high: must not count.
          ..._line(
            midnight.subtract(const Duration(hours: 3)),
            midnight.subtract(const Duration(minutes: 5)),
            (_) => 300,
          ),
          ..._line(
            midnight,
            midnight.add(const Duration(hours: 6, minutes: -5)),
            (_) => 100,
          ),
          ..._line(
            midnight.add(const Duration(hours: 6)),
            _now.subtract(const Duration(minutes: 1)),
            (_) => 200,
          ),
        ],
      );
      final m = {for (final t in s.metrics) t.label: t};
      expect(m['In range']!.value, '62');
      expect(m['In range']!.suffix, '%');
      expect(m['Above range']!.value, '3h 41m');
      expect(m['Rise']!.value, '1');
      expect(int.parse(m['Average']!.value), inInclusiveRange(130, 145));
    });

    test('the chart covers the picked window', () {
      final readings = _line(
        _now.subtract(const Duration(hours: 26)),
        _now.subtract(const Duration(minutes: 1)),
        (_) => 110,
      );
      for (final w in TodayWindow.values) {
        final s = build(readings: readings, window: w);
        final chart = s.chart!;
        expect(chart.window.end, _now.toUtc());
        expect(chart.window.duration, w.duration);
        expect(chart.series.isEmpty, isFalse);
        expect(
          chart.summary,
          startsWith(
            w == TodayWindow.d7
                ? 'Glucose, last 7 days.'
                : 'Glucose, last ${w.hours} hours.',
          ),
        );
        expect(chart.summary, contains('Now 110, steady.'));
      }
    });

    test('a meal is matched with its rise', () {
      final start = _now.subtract(const Duration(hours: 3));
      final meal = MealEntry(
        id: 'm1',
        time: start.add(const Duration(minutes: 30)),
        utcOffset: Duration.zero,
        title: 'Oatmeal',
      );
      // Flat 100, rise from +30 to a 190 peak at +90, back to 100 by +150.
      double f(int m) {
        if (m <= 30) return 100;
        if (m <= 90) return 100 + (m - 30) * 1.5;
        if (m <= 150) return 190 - (m - 90) * 1.5;
        return 100;
      }

      final s = build(
        readings: _line(start, _now.subtract(const Duration(minutes: 1)), f),
        entries: [meal],
      );
      expect(s.moments, hasLength(1));
      final row = s.moments.single;
      expect(row.entryId, 'm1');
      expect(row.title, 'Oatmeal');
      expect(row.time, '07:11');
      expect(row.delta, '+90');
      expect(row.band, GlucoseBand.high);
      expect(row.subtitle, startsWith('Rose +90 to 190 · above range for'));
      expect(s.chart!.events.single.label, 'Oatmeal');
      expect(s.chart!.spikes, hasLength(1));
      expect(s.metrics.firstWhere((m) => m.label == 'Rise').value, '1');
    });

    test('a rise without a meal asks to be logged', () {
      final start = _now.subtract(const Duration(hours: 3));
      double f(int m) {
        if (m <= 30) return 100;
        if (m <= 90) return 100 + (m - 30) * 1.0;
        if (m <= 150) return 160 - (m - 90) * 1.0;
        return 100;
      }

      final s = build(
        readings: _line(start, _now.subtract(const Duration(minutes: 1)), f),
      );
      final row = s.moments.single;
      expect(row.isUnloggedRise, isTrue);
      expect(row.title, 'Rise, nothing logged');
      expect(row.subtitle, 'Rose +60 to 160 · Tap to log what happened');
    });

    test('a meal with no rise says so', () {
      final meal = MealEntry(
        id: 'm1',
        time: _now.subtract(const Duration(hours: 3)),
        utcOffset: Duration.zero,
        title: 'Salad',
      );
      final s = build(
        readings: _line(
          _now.subtract(const Duration(hours: 4)),
          _now.subtract(const Duration(minutes: 1)),
          (_) => 105,
        ),
        entries: [
          meal,
          ActivityEntry(
            id: 'a1',
            time: _now.subtract(const Duration(hours: 1)),
            utcOffset: Duration.zero,
            kind: ActivityKind.walk,
            duration: const Duration(minutes: 30),
          ),
        ],
      );
      expect(s.moments.map((m) => m.title), ['Walk', 'Salad']);
      expect(s.moments.last.subtitle, 'No notable rise');
      expect(s.moments.first.subtitle, '30 min');
      final walk = s.chart!.events.firstWhere((e) => e.id == 'a1');
      expect(walk.kind, TodayEventKind.activity);
      expect(walk.end, isNotNull);
    });

    test('an imported workout shows like a logged activity, marked', () {
      final s = build(
        readings: _line(
          _now.subtract(const Duration(hours: 4)),
          _now.subtract(const Duration(minutes: 1)),
          (_) => 105,
        ),
        entries: [
          ActivityEntry(
            id: 'workout-w1',
            time: _now.subtract(const Duration(hours: 2)),
            utcOffset: Duration.zero,
            kind: ActivityKind.run,
            duration: const Duration(minutes: 35),
            origin: EntryOrigin.health,
          ),
        ],
      );
      expect(s.moments.single.title, 'Run');
      expect(s.moments.single.subtitle, '35 min · Imported');
      final run = s.chart!.events.single;
      expect(run.kind, TodayEventKind.activity);
      expect(run.end, _now.subtract(const Duration(minutes: 85)).toUtc());
    });

    test('the line keeps the high and low during a rise', () {
      final start = _now.subtract(const Duration(hours: 2));
      final s = build(
        readings: _line(
          start,
          _now.subtract(const Duration(minutes: 1)),
          (m) => m < 60 ? 100 : 100 + (m - 60) * 1.0,
        ),
      );
      expect(s.sentence, startsWith('High 159 at '));
    });

    test("otherwise it names today's highest and lowest", () {
      final midnight = DateTime(2026, 11, 30);
      final s = build(
        readings: [
          _r(midnight.add(const Duration(hours: 3)), 90),
          _r(midnight.add(const Duration(hours: 3, minutes: 5)), 92),
          _r(_now.subtract(const Duration(minutes: 3)), 130),
        ],
      );
      expect(s.sentence, 'High 130 at 09:38 · Low 90 at 03:00');
    });
  });

  group('day score', () {
    TodayState build(
      List<GlucoseReading> readings, [
      List<LogEntry> e = const [],
    ]) => buildTodayState(
      TodayInputs(
        now: _now,
        window: TodayWindow.h12,
        settings: _onboarded,
        series: GlucoseSeries.resolve(readings),
        entries: e,
        sourceName: 'Fake',
        sourceStatus: const SourceStatus.connected(),
      ),
    );

    test('a flat in-range day scores 100 with its parts', () {
      final s = build(
        _line(
          DateTime(2026, 11, 30),
          _now.subtract(const Duration(minutes: 1)),
          (_) => 110,
        ),
      );
      final score = s.score!;
      expect(score.title, 'Day score');
      expect(score.value, '100');
      expect(score.unavailable, isNull);
      expect(score.parts.map((p) => p.label), ['Time in range', 'Steadiness']);
      expect(score.detail, contains('Time in range 100%'));
      expect(score.detail, isNot(contains(' of ')));
      expect(score.spokenDetail, contains('Time in range 100%, 71 of 71'));
      expect(score.info.title, 'Day score');
      expect(score.info.body, contains('0 to 100'));
      expect(score.info.body, contains('only the hours that have'));
      // Midnight to 09:40 has readings throughout.
      expect(score.basis, 'from 10 h of readings');
      expect(
        score.spokenLabel,
        startsWith('Day score 100, from 10 h of readings. Time in range'),
      );
    });

    test('the score says how many hours of readings it covers', () {
      // Readings 00:00-02:00 and 05:00-09:40: the three-hour gap is left
      // out, so the score rests on about 6 h 40 min.
      final s = build([
        ..._line(DateTime(2026, 11, 30), DateTime(2026, 11, 30, 2), (_) => 110),
        ..._line(
          DateTime(2026, 11, 30, 5),
          _now.subtract(const Duration(minutes: 1)),
          (_) => 110,
        ),
      ]);
      expect(s.score!.value, '100');
      expect(s.score!.basis, 'from 7 h of readings');
    });

    test('too little data shows why there is no score', () {
      final s = build(
        _line(
          _now.subtract(const Duration(hours: 1)),
          _now.subtract(const Duration(minutes: 1)),
          (_) => 110,
        ),
      );
      expect(s.score!.value, '–');
      expect(s.score!.parts, isEmpty);
      expect(s.score!.detail, s.score!.unavailable);
      expect(s.score!.unavailable, contains('2 h'));
      expect(s.score!.basis, isNull);
      expect(s.score!.spokenLabel, startsWith('Day score –. A day score'));
    });

    test("today's complete meals count as a part", () {
      final s = build(
        _line(
          DateTime(2026, 11, 30),
          _now.subtract(const Duration(minutes: 1)),
          (_) => 110,
        ),
        [
          MealEntry(
            id: 'm1',
            time: DateTime(2026, 11, 30, 6),
            utcOffset: Duration.zero,
            title: 'Toast',
          ),
          // Yesterday's meal does not count.
          MealEntry(
            id: 'm0',
            time: DateTime(2026, 11, 29, 20),
            utcOffset: Duration.zero,
            title: 'Soup',
          ),
        ],
      );
      final parts = s.score!.parts;
      expect(parts, hasLength(3));
      expect(parts.last.label, 'Meals');
      expect(parts.last.value, '1 of 1 at or under 180');
      expect(s.score!.detail, endsWith('· Meals 1 of 1 at or under 180'));
      // On screen each part has a line of its own and never breaks.
      final lines = s.score!.detailForDisplay.split('\n');
      expect(lines, hasLength(3));
      expect(lines, everyElement(isNot(contains(' '))));
      expect(
        lines.map((l) => l.replaceAll('\u00A0', ' ')).join(' · '),
        s.score!.detail,
      );
      expect(s.score!.value, '100');
    });
  });

  group('TodayCubit', () {
    test('loads from the stores and follows new readings', () async {
      final w = _World();
      await w.readings.upsert(
        _line(
          _now.subtract(const Duration(hours: 3)),
          _now.subtract(const Duration(minutes: 4)),
          (_) => 110,
        ),
      );
      var s = await w.settle();
      expect(s.status, TodayStatus.ready);
      expect(s.readout!.value, '110');
      expect(s.source!.name, 'Fake');

      await w.readings.upsert([_r(_now, 126, kind: ReadingKind.live)]);
      await _flush();
      await w.cubit.refresh();
      s = w.cubit.state;
      expect(s.readout!.value, '126');
      expect(s.source!.detail, 'just now');
      await w.cubit.close();
    });

    test('goes stale after 15 minutes without a reading', () async {
      final w = _World();
      await w.readings.upsert([
        _r(_now.subtract(const Duration(minutes: 1)), 110),
      ]);
      var s = await w.settle();
      expect(s.isStale, isFalse);

      w.clock.advance(const Duration(minutes: 14));
      await w.cubit.refresh();
      expect(w.cubit.state.isStale, isFalse);

      w.clock.advance(const Duration(minutes: 2));
      await w.cubit.refresh();
      s = w.cubit.state;
      expect(s.isStale, isTrue);
      expect(s.source!.detail, 'Last updated 17 min ago');
      await w.cubit.close();
    });

    test('rolls over to a new day at midnight', () async {
      final late = DateTime(2026, 11, 30, 23, 50);
      final w = _World(now: late);
      await w.readings.upsert(
        _line(late.subtract(const Duration(hours: 4)), late, (_) => 250),
      );
      var s = await w.settle();
      expect(s.metrics.firstWhere((m) => m.label == 'In range').value, '0');

      w.clock.set(DateTime(2026, 12, 1, 0, 20));
      await w.readings.upsert(
        _line(DateTime(2026, 12, 1), w.clock.now, (_) => 100),
      );
      await w.cubit.refresh();
      s = w.cubit.state;
      expect(s.metrics.firstWhere((m) => m.label == 'In range').value, '100');
      expect(s.metrics.firstWhere((m) => m.label == 'Above range').value, '0m');
      // The chart still reaches back into yesterday.
      expect(s.chart!.series.points.any((p) => p.mgdl == 250), isTrue);
      await w.cubit.close();
    });

    test('follows settings: unit and source', () async {
      final w = _World();
      await w.readings.upsert([
        _r(_now.subtract(const Duration(minutes: 1)), 180),
      ]);
      await w.settle();
      await w.settings.write(_onboarded.copyWith(unit: GlucoseUnit.mmol));
      await _flush();
      await w.cubit.refresh();
      expect(w.cubit.state.readout!.value, '10.0');

      await w.settings.write(_onboarded.copyWith(activeSource: () => null));
      await _flush();
      await w.cubit.refresh();
      expect(w.cubit.state.status, TodayStatus.noSource);
      await w.cubit.close();
    });

    test('shows the source status as it changes', () async {
      final w = _World();
      await w.settle();
      expect(w.cubit.state.status, TodayStatus.noData);
      expect(w.cubit.state.source!.detail, 'Connected');
      w.source.setStatus(const SourceStatus.error(SourceErrorKind.network));
      await _flush();
      expect(w.cubit.state.source!.detail, 'No connection');
      await w.cubit.close();
    });

    test('follows the log', () async {
      final w = _World();
      await w.readings.upsert(
        _line(
          _now.subtract(const Duration(hours: 3)),
          _now.subtract(const Duration(minutes: 1)),
          (_) => 110,
        ),
      );
      await w.settle();
      expect(w.cubit.state.moments, isEmpty);
      await w.logs.save(
        MealEntry(
          id: 'm1',
          time: _now.subtract(const Duration(minutes: 20)),
          utcOffset: Duration.zero,
          title: 'Toast',
        ),
      );
      await _flush();
      expect(w.cubit.state.moments.single.title, 'Toast');
      expect(w.cubit.state.moments.single.subtitle, 'No notable rise so far');

      // Something logged right now shows at once.
      await w.logs.save(
        NoteEntry(id: 'n1', time: _now, utcOffset: Duration.zero, note: 'Now'),
      );
      await _flush();
      expect(w.cubit.state.moments.map((m) => m.title), ['Now', 'Toast']);
      await w.cubit.close();
    });

    test('window, chart width and scrub', () async {
      final w = _World();
      await w.readings.upsert(
        _line(
          _now.subtract(const Duration(hours: 25)),
          _now.subtract(const Duration(minutes: 1)),
          (m) => 100 + (m % 60) / 2,
        ),
      );
      await w.settle();
      expect(w.cubit.state.window, TodayWindow.h12);

      w.cubit.selectWindow(TodayWindow.h3);
      expect(w.cubit.state.chart!.window.duration, const Duration(hours: 3));

      w.cubit.selectWindow(TodayWindow.h24);
      final wide = w.cubit.state.chart!.series.pointCount;
      w.cubit.setChartWidth(60);
      expect(w.cubit.state.chart!.series.pointCount, lessThan(wide));

      final at = _now.subtract(const Duration(minutes: 61));
      // The scrubbed reading takes the place of the current one: same
      // shape, with the time where the trend is.
      final live = w.cubit.state.readout!;
      w.cubit.scrub(at);
      final scrub = w.cubit.state.scrub!;
      expect(scrub.readout.unitLabel, live.unitLabel);
      expect(scrub.readout.trend, isNull);
      expect(scrub.readout.trendLabel, startsWith('08:4'));
      expect(scrub.day, 'Today');
      expect(scrub.line, 'In range · Today');
      expect(w.cubit.state.readout, same(live));
      w.cubit.scrub(null);
      expect(w.cubit.state.scrub, isNull);
      await w.cubit.close();
    });

    test('scrubbing far from any reading shows nothing', () async {
      final w = _World();
      await w.readings.upsert([
        _r(_now.subtract(const Duration(minutes: 1)), 110),
      ]);
      await w.settle();
      w.cubit.scrub(_now.subtract(const Duration(hours: 5)));
      expect(w.cubit.state.scrub, isNull);
      await w.cubit.close();
    });

    group('history', () {
      // Ten days of readings: 110 on even days of the month, 200 on odd.
      Future<_World> world() async {
        final w = _World();
        await w.readings.upsert(
          _line(
            DateTime(2026, 11, 20),
            _now.subtract(const Duration(minutes: 1)),
            (_) => 110,
          ),
        );
        await w.readings.upsert(
          _line(
            DateTime(2026, 11, 27),
            DateTime(2026, 11, 27, 23, 55),
            (_) => 200,
          ),
        );
        await w.settle();
        return w;
      }

      String tir(TodayState s) =>
          s.metrics.firstWhere((m) => m.label == 'In range').value;

      test('starts live on today and can go back', () async {
        final w = await world();
        final s = w.cubit.state;
        expect(s.isLive, isTrue);
        expect(s.canGoBack, isTrue);
        expect(s.dayIsToday, isTrue);
        expect(s.dayLabel, 'Today · Mon 30 Nov');
        expect(s.emptyDay, 'Nothing logged yet today.');
        expect(s.chart!.window.end, _now.toUtc());
        await w.cubit.close();
      });

      test('stepping back shows that day: chart, numbers and log', () async {
        final w = await world();
        await w.logs.save(
          MealEntry(
            id: 'old',
            time: DateTime(2026, 11, 27, 12),
            utcOffset: Duration.zero,
            title: 'Soup',
          ),
        );
        w.cubit.stepDays(-3);
        await _flush();
        await w.cubit.refresh();
        await _flush();
        final s = w.cubit.state;
        expect(s.isLive, isFalse);
        expect(s.dayIsToday, isFalse);
        expect(s.dayLabel, 'Fri 27 Nov');
        expect(tir(s), '0');
        expect(s.moments.single.title, 'Soup');
        expect(s.emptyDay, isNull);
        // The whole day, midnight to midnight, so the meal is on the chart.
        expect(s.window, TodayWindow.h24);
        expect(s.chart!.window.start, DateTime(2026, 11, 27).toUtc());
        expect(s.chart!.window.end, DateTime(2026, 11, 28).toUtc());
        expect(s.chart!.events.single.label, 'Soup');
        expect(s.chart!.series.points.any((p) => p.mgdl == 200), isTrue);
        expect(s.chart!.summary, startsWith('Glucose, Fri 27 Nov. Peak 200'));
        // The sentence is about that day, and a new entry starts on it.
        expect(s.sentence, startsWith('High 200 at '));
        expect(s.dayLabel, 'Fri 27 Nov');
        expect(s.logTime, DateTime(2026, 11, 27, 12).toUtc());
        // The reading at the top stays the current one.
        expect(s.readout!.value, '110');

        w.cubit.stepDays(-1);
        await _flush();
        await w.cubit.refresh();
        expect(w.cubit.state.dayLabel, 'Thu 26 Nov');
        expect(tir(w.cubit.state), '100');
        expect(w.cubit.state.emptyDay, 'Nothing logged on this day.');

        // Forward again, day by day, until today is live.
        for (var i = 0; i < 4; i++) {
          w.cubit.stepDays(1);
          await _flush();
          await w.cubit.refresh();
        }
        expect(w.cubit.state.isLive, isTrue);
        expect(w.cubit.state.dayLabel, 'Today · Mon 30 Nov');
        expect(w.cubit.state.logTime, isNull);
        await w.cubit.close();
      });

      test('at 7D the numbers are about the whole week', () async {
        final w = await world();
        w.cubit.selectWindow(TodayWindow.d7);
        await _flush();
        await w.cubit.refresh();
        var s = w.cubit.state;
        expect(s.isWeek, isTrue);
        expect(s.dayLabel, 'Last 7 days');
        expect(s.earlierLabel, 'Earlier week');
        expect(s.score, isNull);
        expect(s.moments, isEmpty);
        expect(s.emptyDay, 'Zoom in to a day to see what was logged.');
        expect(s.logTime, isNull);
        // Neither all of today's 100% nor all of the 27th's 0%.
        expect(int.parse(tir(s)), inExclusiveRange(0, 100));
        expect(s.sentence, startsWith('High 200 on Fri · Low '));

        // The step is a week.
        w.cubit.stepDays(-1);
        await _flush();
        await w.cubit.refresh();
        s = w.cubit.state;
        expect(s.isLive, isFalse);
        // As far as the oldest reading allows, named by its dates.
        expect(s.chart!.window.end.isBefore(_now), isTrue);
        expect(s.dayLabel, matches(RegExp(r'^\d+ – \d+ Nov$')));
        await w.cubit.close();
      });

      test('the hint on how to move the chart goes once it is used', () async {
        final w = await world();
        expect(w.cubit.state.showChartHint, isTrue);
        w.cubit.stepDays(-1);
        await _flush();
        // Not while a past day is in view, and stepping is not using it.
        expect(w.cubit.state.showChartHint, isFalse);
        w.cubit.goLive();
        expect(w.cubit.state.showChartHint, isTrue);
        w.cubit.panBy(const Duration(hours: 1));
        w.cubit.goLive();
        await _flush();
        expect(w.cubit.state.showChartHint, isFalse);
        expect((await w.settings.read()).chartHintSeen, isTrue);
        await w.cubit.close();
      });

      test('a past day is the same at every zoom', () async {
        final w = await world();
        w.cubit.stepDays(-3);
        await _flush();
        await w.cubit.refresh();
        for (final zoom in [TodayWindow.h3, TodayWindow.h24]) {
          w.cubit.selectWindow(zoom);
          await _flush();
          await w.cubit.refresh();
          expect(w.cubit.state.dayLabel, 'Fri 27 Nov', reason: zoom.label);
          expect(tir(w.cubit.state), '0', reason: zoom.label);
        }
        await w.cubit.close();
      });

      test('panning moves the window and comes back to live', () async {
        final w = await world();
        w.cubit.panBy(const Duration(hours: 2));
        expect(w.cubit.state.isLive, isFalse);
        expect(
          w.cubit.state.chart!.window.end,
          _now.subtract(const Duration(hours: 2)).toUtc(),
        );
        // Dragging forward past now stops at now and goes live.
        w.cubit.panBy(const Duration(hours: -5));
        expect(w.cubit.state.isLive, isTrue);
        expect(w.cubit.state.chart!.window.end, _now.toUtc());
        await w.cubit.close();
      });

      test('stops at the oldest reading', () async {
        final w = await world();
        w.cubit.panBy(const Duration(days: 400));
        await _flush();
        await w.cubit.refresh();
        final s = w.cubit.state;
        expect(s.canGoBack, isFalse);
        // The first reading sits a quarter of the way into the window.
        expect(
          s.chart!.window.start,
          DateTime(2026, 11, 20).subtract(const Duration(hours: 3)).toUtc(),
        );
        expect(s.dayLabel, 'Fri 20 Nov');
        await w.cubit.close();
      });

      test('Now returns from anywhere', () async {
        final w = await world();
        w.cubit.stepDays(-6);
        await _flush();
        await w.cubit.refresh();
        w.cubit.goLive();
        await _flush();
        await w.cubit.refresh();
        final s = w.cubit.state;
        expect(s.isLive, isTrue);
        expect(s.dayIsToday, isTrue);
        expect(s.chart!.window.end, _now.toUtc());
        await w.cubit.close();
      });

      test('a scrubbed reading on another day names the day', () async {
        final w = await world();
        w.cubit.stepDays(-3);
        await _flush();
        await w.cubit.refresh();
        w.cubit.scrub(DateTime(2026, 11, 27, 6));
        final scrub = w.cubit.state.scrub!;
        expect(scrub.readout.value, '200');
        expect(scrub.readout.trendLabel, '06:00');
        expect(scrub.line, 'Above range · Fri 27 Nov');
        await w.cubit.close();
      });

      test('with nothing stored there is nowhere to go', () async {
        final w = _World();
        await w.settle();
        w.cubit.panBy(const Duration(hours: 3));
        expect(w.cubit.state.isLive, isTrue);
        expect(w.cubit.state.canGoBack, isFalse);
        await w.cubit.close();
      });
    });

    test('a periodic tick moves now forward', () async {
      final clock = FakeClock(_now);
      final readings = InMemoryGlucoseRepository();
      await readings.upsert([
        _r(_now.subtract(const Duration(minutes: 1)), 110),
      ]);
      final cubit = TodayCubit(
        readings: readings,
        logs: InMemoryLogRepository(),
        settings: InMemorySettingsStore(_onboarded),
        catalog: SourceCatalog([
          SourceOption(
            source: FakeGlucoseSource(),
            name: 'Fake',
            description: 'Test',
          ),
        ]),
        clock: clock.call,
        tick: const Duration(milliseconds: 10),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(cubit.state.isStale, isFalse);
      clock.advance(const Duration(minutes: 30));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(cubit.state.isStale, isTrue);
      await cubit.close();
    });
  });

  group('second feedback round', () {
    test('chartScaleTop steps', () {
      expect(chartScaleTop(150), 220);
      expect(chartScaleTop(240), 260);
      expect(chartScaleTop(290), 300);
      expect(chartScaleTop(390), 400);
      expect(chartScaleTop(450), 500);
    });

    test('the scale holds still from one day to the next', () async {
      final w = _World();
      // Today and the 27th stay low; the 25th went to 280.
      await w.readings.upsert(
        _line(
          DateTime(2026, 11, 20),
          _now.subtract(const Duration(minutes: 1)),
          (_) => 110,
        ),
      );
      await w.readings.upsert(
        _line(
          DateTime(2026, 11, 25, 12),
          DateTime(2026, 11, 25, 13),
          (_) => 280,
        ),
      );
      await w.settle();
      final scales = <double>[w.cubit.state.chart!.scaleTop];
      for (var i = 0; i < 3; i++) {
        w.cubit.stepDays(-1);
        await w.settle();
        scales.add(w.cubit.state.chart!.scaleTop);
      }
      expect(scales, everyElement(300));
      await w.cubit.close();
    });

    test('yesterday is named with its date', () {
      expect(
        TodayCopy.dayRowLabel(DateTime(2026, 11, 29), DateTime(2026, 11, 30)),
        'Yesterday · Sun 29 Nov',
      );
      expect(
        TodayCopy.dayRowLabel(DateTime(2026, 11, 30), DateTime(2026, 11, 30)),
        'Today · Mon 30 Nov',
      );
      expect(
        TodayCopy.dayRowLabel(DateTime(2026, 11, 28), DateTime(2026, 11, 30)),
        'Sat 28 Nov',
      );
    });

    test('a night of sleep shades the chart and lists the night', () {
      final midnight = DateTime(2026, 11, 30);
      final bed = midnight.subtract(const Duration(minutes: 20));
      final up = midnight.add(const Duration(hours: 6, minutes: 55));
      final s = buildTodayState(
        TodayInputs(
          now: _now,
          window: TodayWindow.h12,
          settings: _onboarded,
          series: GlucoseSeries.resolve(
            _line(
              midnight.subtract(const Duration(hours: 2)),
              _now.subtract(const Duration(minutes: 1)),
              (m) => m < 300 ? 98 : 130,
            ),
          ),
          entries: const [],
          sourceName: 'Fake',
          sourceStatus: const SourceStatus.connected(),
          sleep: [
            ActivitySample(
              start: bed,
              end: up,
              kind: ActivitySampleKind.sleep,
              value: 430,
            ),
          ],
        ),
      );
      final event = s.chart!.events.single;
      expect(event.kind, TodayEventKind.sleep);
      expect(event.end, up.toUtc());
      final night = s.moments.singleWhere((m) => m.isSleep);
      expect(night.title, 'Sleep');
      expect(night.time, '06:55');
      expect(night.subtitle, '23:40 – 06:55 · 7h 10m asleep · 98 to 130 mg/dL');
      expect(night.isUnloggedRise, isFalse);
    });

    test('a night written as many short stages is one sleep, with the '
        'times it was interrupted', () {
      final midnight = DateTime(2026, 11, 30);
      ActivitySample stage(int fromMin, int toMin) => ActivitySample(
        start: midnight.add(Duration(minutes: fromMin)),
        end: midnight.add(Duration(minutes: toMin)),
        kind: ActivitySampleKind.sleep,
        value: (toMin - fromMin).toDouble(),
      );
      final s = buildTodayState(
        TodayInputs(
          now: _now,
          window: TodayWindow.h12,
          settings: _onboarded,
          series: GlucoseSeries.resolve(
            _line(
              midnight.subtract(const Duration(hours: 2)),
              _now.subtract(const Duration(minutes: 1)),
              (_) => 110,
            ),
          ),
          entries: const [],
          sourceName: 'Fake',
          sourceStatus: const SourceStatus.connected(),
          sleep: [
            stage(89, 94),
            stage(96, 180),
            stage(181, 400),
            stage(420, 442),
            // Back to sleep more than 90 min later: a sleep of its own.
            stage(540, 560),
          ],
        ),
      );
      expect(
        s.chart!.events.where((e) => e.kind == TodayEventKind.sleep),
        hasLength(2),
      );
      final sleeps = s.moments.where((m) => m.isSleep).toList();
      expect(sleeps, hasLength(2));
      final night = sleeps.last;
      expect(night.id, 'sleep-${stage(89, 94).start.millisecondsSinceEpoch}');
      expect(night.time, '07:22');
      expect(
        night.subtitle,
        '01:29 – 07:22 · 5h 30m asleep · Woke 3 times · 110 to 110 mg/dL',
      );
      expect(
        sleeps.first.subtitle,
        '09:00 – 09:20 · 20m asleep · 110 to 110 mg/dL',
      );
    });

    test('wake-ups in words', () {
      expect(TodayCopy.wokeTimes(1), 'Woke once');
      expect(TodayCopy.wokeTimes(4), 'Woke 4 times');
    });

    test('the cubit reads sleep from the activity store', () async {
      final clock = FakeClock(_now);
      final readings = InMemoryGlucoseRepository();
      final activity = InMemoryActivityRepository();
      await readings.upsert(
        _line(
          DateTime(2026, 11, 29, 20),
          _now.subtract(const Duration(minutes: 1)),
          (_) => 110,
        ),
      );
      await activity.upsert([
        ActivitySample(
          start: DateTime(2026, 11, 29, 23),
          end: DateTime(2026, 11, 30, 6),
          kind: ActivitySampleKind.sleep,
          value: 400,
        ),
      ]);
      final cubit = TodayCubit(
        readings: readings,
        logs: InMemoryLogRepository(),
        settings: InMemorySettingsStore(_onboarded),
        catalog: SourceCatalog([
          SourceOption(
            source: FakeGlucoseSource(),
            name: 'Fake',
            description: 'Test',
          ),
        ]),
        clock: clock.call,
        activity: activity,
        tick: null,
      );
      await _flush();
      await cubit.refresh();
      await _flush();
      expect(cubit.state.moments.where((m) => m.isSleep), hasLength(1));
      await cubit.close();
    });
  });

  group('steps', () {
    // Local hours, so the day is the same in any time zone.
    ActivitySample hour(int h, double steps, {int minutes = 60}) =>
        ActivitySample(
          start: DateTime(2026, 11, 30, h),
          end: DateTime(2026, 11, 30, h).add(Duration(minutes: minutes)),
          kind: ActivitySampleKind.steps,
          value: steps,
        );

    TodayState build({
      List<ActivitySample> steps = const [],
      List<LogEntry> entries = const [],
      DateTime? now,
    }) {
      final at = now ?? _now;
      return buildTodayState(
        TodayInputs(
          now: at,
          window: TodayWindow.h12,
          settings: _onboarded,
          series: GlucoseSeries.resolve(
            _line(
              DateTime(2026, 11, 30),
              at.subtract(const Duration(minutes: 1)),
              (_) => 110,
            ),
          ),
          entries: entries,
          sourceName: 'Fake',
          sourceStatus: const SourceStatus.connected(),
          steps: steps,
        ),
      );
    }

    test('without steps there is no steps row', () {
      final s = build();
      expect(s.moments.where((m) => m.kind == TodayEventKind.steps), isEmpty);
    });

    test("the day's steps are one row, on top, with the busiest hour", () {
      // 09:00 is still running at 09:41.
      final s = build(
        steps: [hour(7, 400), hour(8, 3200), hour(9, 150, minutes: 41)],
        entries: [
          NoteEntry(
            id: 'n1',
            time: DateTime(2026, 11, 30, 6),
            utcOffset: Duration.zero,
            note: 'Woke up',
          ),
        ],
      );
      final row = s.moments.first;
      expect(row.kind, TodayEventKind.steps);
      expect(row.title, 'Steps');
      expect(row.time, '09:41');
      expect(row.subtitle, '3,750 so far · Most from 08:00 to 09:00');
      expect(row.readOnly, isTrue);
      expect(row.isUnloggedRise, isFalse);
      expect(row.entryId, isNull);
      // Steps never draw on the chart.
      expect(
        s.chart!.events.where((e) => e.kind == TodayEventKind.steps),
        isEmpty,
      );
    });

    test("a past day's total says \"in the day\"", () {
      final s = build(
        steps: [hour(7, 400), hour(18, 5200)],
        now: DateTime(2026, 12, 1, 9),
      );
      // Live, the day in view is the 1st: no steps then.
      expect(s.moments.where((m) => m.kind == TodayEventKind.steps), isEmpty);
      expect(TodayCopy.stepsLine(5600, soFar: false), '5,600 in the day');
    });

    test('a meal says how many steps followed it', () {
      final meal = MealEntry(
        id: 'm1',
        time: DateTime(2026, 11, 30, 7, 30),
        utcOffset: Duration.zero,
        title: 'Oatmeal',
      );
      final s = build(
        // Half of 07:00 and all of 08:00 (to 09:00 is the full 90 min).
        steps: [hour(7, 400), hour(8, 1200), hour(9, 150, minutes: 41)],
        entries: [meal],
      );
      final row = s.moments.singleWhere((m) => m.entryId == 'm1');
      expect(row.subtitle, 'No notable rise · 1,400 steps after');
    });

    test('a meal with no steps after it says nothing about steps', () {
      final meal = MealEntry(
        id: 'm1',
        time: DateTime(2026, 11, 30, 5),
        utcOffset: Duration.zero,
        title: 'Toast',
      );
      final s = build(steps: [hour(8, 1200)], entries: [meal]);
      final row = s.moments.singleWhere((m) => m.entryId == 'm1');
      expect(row.subtitle, 'No notable rise');
    });

    test('numbers in words', () {
      expect(TodayCopy.count(0), '0');
      expect(TodayCopy.count(999), '999');
      expect(TodayCopy.count(1000), '1,000');
      expect(TodayCopy.count(1234567), '1,234,567');
      expect(TodayCopy.withStepsAfter('x', 1), 'x · 1 step after');
      expect(TodayCopy.withStepsAfter('x', null), 'x');
    });

    test('the cubit reads steps from the activity store', () async {
      final readings = InMemoryGlucoseRepository();
      final activity = InMemoryActivityRepository();
      await readings.upsert(
        _line(
          DateTime(2026, 11, 30),
          _now.subtract(const Duration(minutes: 1)),
          (_) => 110,
        ),
      );
      final cubit = TodayCubit(
        readings: readings,
        logs: InMemoryLogRepository(),
        settings: InMemorySettingsStore(_onboarded),
        catalog: SourceCatalog([
          SourceOption(
            source: FakeGlucoseSource(),
            name: 'Fake',
            description: 'Test',
          ),
        ]),
        clock: FakeClock(_now).call,
        activity: activity,
        tick: null,
      );
      await _flush();
      await cubit.refresh();
      await _flush();
      expect(
        cubit.state.moments.where((m) => m.kind == TodayEventKind.steps),
        isEmpty,
      );
      // An import landing while Home is open shows at once.
      await activity.upsert([hour(8, 2000)]);
      await _flush();
      await _flush();
      final row = cubit.state.moments.firstWhere(
        (m) => m.kind == TodayEventKind.steps,
      );
      expect(row.subtitle, '2,000 so far · Most from 08:00 to 09:00');
      await cubit.close();
    });
  });
}
