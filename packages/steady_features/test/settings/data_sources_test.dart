import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

// Local times: "today" is the phone's day in any time zone.
final _now = DateTime(2026, 12, 9, 14, 30);

SourceRowState _row(
  SourceId id,
  String name, {
  SourceStatus status = const SourceStatus.connected(),
  bool active = false,
}) => SourceRowState(
  id: id,
  name: name,
  description: '',
  tag: null,
  state: status.state,
  statusText: ShellCopy.sourceState(status),
  active: active,
  status: status,
);

SourcesState _sources({
  SourceStatus? llu,
  SourceStatus health = const SourceStatus.needsSetup(),
  SourceId? active,
  bool on = true,
}) => SourcesState(
  rows: [
    _row(SourceId.health, 'Apple Health', status: health),
    _row(
      SourceId.libreLinkUp,
      'LibreLinkUp',
      status: llu ?? const SourceStatus.needsSetup(),
    ),
  ],
  active: active ?? (llu == null ? null : SourceId.libreLinkUp),
  primaryOn: on,
  secondary: SourceId.health,
);

ActivitySample _sleepBlock(DateTime start, Duration length) => ActivitySample(
  start: start,
  end: start.add(length),
  kind: ActivitySampleKind.sleep,
  value: length.inMinutes.toDouble(),
);

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  const loaded = HealthArrivals(loaded: true);

  group('glucoseLine', () {
    GlucoseLine line(
      SourcesState s, {
      HealthArrivals a = loaded,
      DateTime? newest,
    }) => glucoseLine(
      sources: s,
      arrivals: a,
      now: _now,
      newestPrimary: newest,
      store: 'Apple Health',
    );

    test('nothing connected', () {
      expect(
        line(_sources()),
        const GlucoseLine('Not connected', SourceState.needsSetup),
      );
    });

    test('LibreLinkUp, fresh, with how long ago', () {
      expect(
        line(
          _sources(llu: const SourceStatus.connected()),
          newest: _now.subtract(const Duration(minutes: 2)),
        ),
        const GlucoseLine('LibreLinkUp · 2 min ago', SourceState.connected),
      );
    });

    test('older from Apple Health once it supplied history', () {
      expect(
        line(
          _sources(llu: const SourceStatus.connected()),
          a: const HealthArrivals(loaded: true, olderFromHealth: true),
          newest: _now.subtract(const Duration(minutes: 2)),
        ).subtitle,
        'LibreLinkUp · 2 min ago · older from Apple Health',
      );
    });

    test('stale keeps its time and the stale dot', () {
      expect(
        line(
          _sources(llu: const SourceStatus.stale()),
          newest: _now.subtract(const Duration(minutes: 40)),
        ),
        const GlucoseLine('LibreLinkUp · 40 min ago', SourceState.stale),
      );
    });

    test('off, still signed in', () {
      expect(
        line(_sources(llu: const SourceStatus.connected(), on: false)),
        const GlucoseLine('LibreLinkUp · Off', SourceState.needsSetup),
      );
    });

    test('signed out asks to sign in again', () {
      for (final s in [
        const SourceStatus.needsSetup(),
        const SourceStatus.error(SourceErrorKind.authFailed),
      ]) {
        final l = line(_sources(llu: s, active: SourceId.libreLinkUp));
        expect(l.subtitle, 'LibreLinkUp · Signed out · Sign in again');
        expect(l.state, SourceState.error);
      }
    });

    test('network error, rate limited and connecting say so', () {
      expect(
        line(_sources(llu: const SourceStatus.error(SourceErrorKind.network)))
            .subtitle,
        'LibreLinkUp · No connection',
      );
      expect(
        line(
          _sources(llu: const SourceStatus.error(SourceErrorKind.rateLimited)),
        ).subtitle,
        'LibreLinkUp · Paused by the service, retrying later',
      );
      expect(
        line(_sources(llu: const SourceStatus.connecting())),
        const GlucoseLine('LibreLinkUp · Connecting', SourceState.connecting),
      );
    });

    test('Apple Health only, with and without glucose', () {
      expect(
        line(
          _sources(health: const SourceStatus.connected()),
          a: HealthArrivals(
            loaded: true,
            newestGlucose: _now.subtract(const Duration(minutes: 14)),
          ),
        ),
        const GlucoseLine('Apple Health · 14 min ago', SourceState.connected),
      );
      expect(
        line(_sources(health: const SourceStatus.connected())).subtitle,
        'Apple Health · None yet',
      );
    });

    test('Apple Health chosen as the source before it became secondary', () {
      expect(
        line(
          _sources(
            health: const SourceStatus.connected(),
            active: SourceId.health,
          ),
        ).subtitle,
        'Apple Health · None yet',
      );
    });
  });

  group('healthRows', () {
    Map<String, String> values(HealthArrivals a, {bool use24h = true}) => {
      for (final r in healthRows(
        a,
        now: _now,
        formats: Formats(use24h: use24h),
      ))
        r.title: r.value,
    };

    test('empty until the stores answered', () {
      expect(values(const HealthArrivals()).values.toSet(), {''});
    });

    test('None yet for each kind that never arrived', () {
      expect(values(loaded), {
        'Glucose': 'None yet',
        'Sleep': 'None yet',
        'Workouts': 'None yet',
        'Steps': 'None yet',
      });
    });

    test('what arrived, in local days', () {
      final night = summarizeHealthArrivals(
        now: _now,
        newestGlucose: DateTime(2025, 12, 4, 8),
        sleep: [
          _sleepBlock(
            DateTime(2026, 12, 8, 23, 20),
            const Duration(minutes: 430),
          ),
        ],
        log: [
          ActivityEntry(
            id: 'run',
            time: DateTime(2026, 12, 8, 18),
            utcOffset: _now.timeZoneOffset,
            kind: ActivityKind.run,
            duration: const Duration(minutes: 30),
            origin: EntryOrigin.health,
          ),
        ],
        steps: [
          ActivitySample(
            start: DateTime(2026, 12, 9, 9),
            end: DateTime(2026, 12, 9, 10),
            kind: ActivitySampleKind.steps,
            value: 4210,
          ),
        ],
      );
      expect(values(night), {
        'Glucose': 'Up to 4 Dec 2025',
        'Sleep': 'Last night, 7\u00a0h 10\u00a0m',
        'Workouts': 'Yesterday',
        'Steps': 'Today, 4,210',
      });
    });

    test('recent glucose shows the time in the person\'s clock style', () {
      final a = HealthArrivals(
        loaded: true,
        newestGlucose: DateTime(2026, 12, 9, 14, 16),
      );
      expect(values(a)['Glucose'], 'Today, 14:16');
      expect(values(a, use24h: false)['Glucose'], 'Today, 2:16 PM');
      final y = HealthArrivals(
        loaded: true,
        newestGlucose: DateTime(2026, 12, 8, 22, 5),
      );
      expect(values(y)['Glucose'], 'Yesterday, 22:05');
    });

    test('an older night and workout show their day', () {
      final a = summarizeHealthArrivals(
        now: _now,
        sleep: [
          _sleepBlock(DateTime(2026, 12, 5, 23), const Duration(hours: 8)),
        ],
        log: [
          ActivityEntry(
            id: 'walk',
            time: DateTime(2026, 12, 3, 18),
            utcOffset: _now.timeZoneOffset,
            kind: ActivityKind.walk,
            duration: const Duration(minutes: 30),
            origin: EntryOrigin.health,
          ),
        ],
      );
      expect(values(a)['Sleep'], '6 Dec, 8\u00a0h');
      expect(values(a)['Workouts'], '3 Dec');
    });

    test('hoursMinutes', () {
      expect(hoursMinutes(const Duration(minutes: 45)), '45\u00a0m');
      expect(hoursMinutes(const Duration(hours: 8)), '8\u00a0h');
      expect(hoursMinutes(const Duration(minutes: 430)), '7\u00a0h 10\u00a0m');
    });
  });

  group('footers', () {
    test('the glucose group says where readings are kept', () {
      expect(
        glucoseFooter(store: 'Apple Health', showsSave: true),
        'Steady keeps a year of readings on this phone. Older readings, and '
        'any gaps, come from Apple Health.',
      );
      expect(
        glucoseFooter(store: null, showsSave: false),
        'Steady keeps a year of readings on this phone.',
      );
    });

    test('a refused save replaces it with where to allow saving', () {
      const refused = WorkoutImportView(
        available: true,
        enabled: true,
        refused: true,
        footer: 'Allow it',
      );
      expect(
        glucoseFooter(store: 'Apple Health', showsSave: true, save: refused),
        'Allow it',
      );
      expect(
        glucoseFooter(store: 'Apple Health', showsSave: false, save: refused),
        startsWith('Steady keeps a year'),
      );
    });

    test('From Apple Health adds a hint when something is missing', () {
      expect(
        DataSourcesCopy.healthFooter('Apple Health', anyMissing: false),
        'Shown next to your glucose on Home and in Insights. Apple Health '
        'decides what Steady may read; you choose there.',
      );
      expect(
        DataSourcesCopy.healthFooter('Health Connect', anyMissing: true),
        endsWith(
          'If you expected data here, check that it’s allowed in Health '
          'Connect.',
        ),
      );
    });
  });

  group('insightsSources', () {
    test('primary with older history and the kinds that arrived', () {
      final a = HealthArrivals(
        loaded: true,
        olderFromHealth: true,
        lastSleep: SleepSession([
          _sleepBlock(DateTime(2026, 12, 8, 23), const Duration(hours: 7)),
        ]),
        stepsToday: 100,
      );
      final s = insightsSources(
        sources: _sources(llu: const SourceStatus.connected()),
        arrivals: a,
        store: 'Apple Health',
      );
      expect(s.glucose, 'LibreLinkUp');
      expect(s.olderFrom, 'Older from Apple Health');
      expect(s.activity, (kinds: 'Sleep, steps', store: 'Apple Health'));
    });

    test('Apple Health only, nothing else arrived', () {
      final s = insightsSources(
        sources: _sources(health: const SourceStatus.connected()),
        arrivals: loaded,
        store: 'Apple Health',
      );
      expect(s, const InsightsSources(glucose: 'Apple Health'));
    });
  });

  group('NewestReadingCubit', () {
    test('the primary\'s newest reading, not the health store\'s', () async {
      final readings = InMemoryGlucoseRepository();
      final settings = InMemorySettingsStore(
        const AppSettings(activeSource: SourceId.libreLinkUp),
      );
      await readings.upsert([
        GlucoseReading(
          time: _now.subtract(const Duration(minutes: 3)),
          mgdl: 100,
          source: SourceId.libreLinkUp,
        ),
        GlucoseReading(
          time: _now.subtract(const Duration(minutes: 1)),
          mgdl: 100,
          source: SourceId.health,
        ),
      ]);
      final cubit = NewestReadingCubit(
        readings: readings,
        settings: settings,
        clock: () => _now,
      );
      await _flush();
      await _flush();
      expect(
        cubit.state.primary,
        _now.subtract(const Duration(minutes: 3)).toUtc(),
      );
      await settings.write(const AppSettings(activeSource: SourceId.health));
      await cubit.refresh();
      expect(cubit.state.primary, isNull);
      await cubit.close();
    });
  });

  group('HealthChoiceCubit', () {
    late FakeGlucoseSource health, llu;
    late InMemorySettingsStore settings;
    late SourcesCubit sources;

    setUp(() {
      health = FakeGlucoseSource(
        id: SourceId.health,
        status: const SourceStatus.needsSetup(),
      );
      llu = FakeGlucoseSource(id: SourceId.libreLinkUp);
      settings = InMemorySettingsStore(
        const AppSettings(
          activeSource: SourceId.libreLinkUp,
          onboardingComplete: true,
        ),
      );
      sources = SourcesCubit(
        catalog: SourceCatalog([
          SourceOption(source: health, name: 'Apple Health', description: ''),
          SourceOption(source: llu, name: 'LibreLinkUp', description: ''),
        ]),
        settings: settings,
      );
    });

    tearDown(() => sources.close());

    test('first time: one sheet, glucose next to the primary, every kind '
        'on; after that it opens the settings', () async {
      var sheets = 0, opened = 0;
      final stores = [
        InMemoryWorkoutImportStore(),
        InMemoryWorkoutImportStore(),
      ];
      final cubit = HealthChoiceCubit(
        sources: sources,
        available: true,
        reads: [
          for (final s in stores)
            (
              store: s,
              enable: () async {
                await s.write(WorkoutImportState(enabled: true));
                return const WorkoutImportResult(added: 0);
              },
            ),
        ],
        askAll: () async {
          sheets++;
          return true;
        },
        openSettings: () async => opened++,
      );
      await _flush();
      expect(cubit.state.asked, isFalse);

      await cubit.choose();
      expect(sheets, 1);
      expect(opened, 0);
      expect(cubit.state.asked, isTrue);
      expect(cubit.state.busy, isFalse);
      for (final s in stores) {
        expect((await s.read()).enabled, isTrue);
      }
      expect(sources.state.secondaryRow!.state, SourceState.connected);
      // The primary stays the source.
      expect((await settings.read()).activeSource, SourceId.libreLinkUp);

      await cubit.choose();
      expect(sheets, 1);
      expect(opened, 1);
      await cubit.close();
    });

    test(
      'with no primary, Apple Health becomes what glucose comes from',
      () async {
        await settings.write(const AppSettings(onboardingComplete: true));
        final cubit = HealthChoiceCubit(sources: sources, available: true);
        await cubit.choose();
        expect((await settings.read()).activeSource, SourceId.health);
        expect(sources.state.primary, isNull);
        await cubit.close();
      },
    );

    test('nothing to choose without a health store', () async {
      final cubit = HealthChoiceCubit(sources: sources, available: false);
      await cubit.choose();
      expect(health.fetchCalls, isEmpty);
      expect(sources.state.secondaryRow!.state, SourceState.needsSetup);
      await cubit.close();
    });
  });

  test('the sheet before choosing another person says what goes', () {
    expect(
      DataSourcesCopy.choosePersonMessage(
        source: 'LibreLinkUp',
        from: 'Sam',
        to: 'Kim',
      ),
      'Steady removes Sam’s LibreLinkUp readings from this phone and '
      'brings in Kim’s last 12 hours.',
    );
    final saving = DataSourcesCopy.choosePersonMessage(
      source: 'LibreLinkUp',
      from: 'Sam',
      to: 'Kim',
      savingTo: 'Apple Health',
    );
    expect(saving, contains('Saving to Apple Health turns off'));
    expect(saving, contains('Kim’s readings aren’t saved next to Sam’s'));
    final unnamed = DataSourcesCopy.choosePersonMessage(
      source: 'LibreLinkUp',
      from: '',
      to: '',
      savingTo: 'Apple Health',
    );
    expect(unnamed, isNot(contains(' ’s')));
    expect(DataSourcesCopy.choosePersonAction(''), 'Show This Person');
    expect(DataSourcesCopy.person(''), 'No name given');
  });
}
