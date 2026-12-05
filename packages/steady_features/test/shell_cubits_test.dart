import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

final _t0 = DateTime.utc(2026, 11, 30, 12);

SourceCatalog _catalog(FakeGlucoseSource a, [FakeGlucoseSource? b]) =>
    SourceCatalog([
      SourceOption(source: a, name: 'Fake A', description: 'First'),
      if (b != null) SourceOption(source: b, name: 'Fake B', description: 'B'),
    ]);

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  group('ShellCopy', () {
    test('formats range in both units', () {
      expect(
        ShellCopy.range(TargetRange.standard, GlucoseUnit.mgdl),
        '70–180 mg/dL',
      );
      expect(
        ShellCopy.range(TargetRange.standard, GlucoseUnit.mmol),
        '3.9–10.0 mmol/L',
      );
    });

    test('describes every status', () {
      expect(
        ShellCopy.sourceState(const SourceStatus.connected()),
        'Connected',
      );
      expect(
        ShellCopy.sourceState(
          const SourceStatus.error(SourceErrorKind.permissionDenied),
        ),
        'Permission not granted',
      );
      for (final k in SourceErrorKind.values) {
        expect(ShellCopy.sourceError(k), isNotEmpty);
      }
    });

    test('formatAgo', () {
      expect(formatAgo(_t0, _t0), 'just now');
      expect(formatAgo(_t0, _t0.add(const Duration(minutes: 4))), '4 min ago');
      expect(formatAgo(_t0, _t0.add(const Duration(hours: 3))), '3 h ago');
      expect(formatAgo(_t0, _t0.add(const Duration(days: 2))), '2 d ago');
    });
  });

  group('SourceCatalog', () {
    test('rejects duplicate ids', () {
      final a = FakeGlucoseSource();
      expect(
        () => SourceCatalog([
          SourceOption(source: a, name: 'a', description: ''),
          SourceOption(source: a, name: 'b', description: ''),
        ]),
        throwsArgumentError,
      );
    });

    test('byId', () {
      final a = FakeGlucoseSource();
      final c = _catalog(a);
      expect(c.byId(a.id)?.name, 'Fake A');
      expect(c.byId(null), isNull);
      expect(c.byId(const SourceId('nope')), isNull);
    });
  });

  group('OnboardingCubit', () {
    test(
      'walks welcome, tour, disclaimer, units, source and saves choices',
      () async {
        final store = InMemorySettingsStore();
        final c = OnboardingCubit(store: store);
        expect(c.state.step, OnboardingStep.welcome);
        c.start();
        expect(c.state.step, OnboardingStep.tour);
        c.finishTour();
        expect(c.state.step, OnboardingStep.disclaimer);
        c.finishTour();
        expect(c.state.step, OnboardingStep.disclaimer);
        await c.acceptDisclaimer();
        expect(c.state.step, OnboardingStep.units);
        expect((await store.read()).disclaimerAccepted, isTrue);
        c.selectUnit(GlucoseUnit.mmol);
        expect((await store.read()).unit, GlucoseUnit.mgdl);
        await c.confirmUnit();
        expect(c.state.step, OnboardingStep.source);
        expect((await store.read()).unit, GlucoseUnit.mmol);
        expect((await store.read()).onboardingComplete, isFalse);
        await c.close();
      },
    );

    test('back moves one step and stops at the first', () {
      final c = OnboardingCubit(store: InMemorySettingsStore());
      expect(c.back(), isFalse);
      c
        ..start()
        ..finishTour();
      expect(c.back(), isTrue);
      expect(c.state.step, OnboardingStep.tour);
      expect(c.back(), isTrue);
      expect(c.state.step, OnboardingStep.welcome);
      expect(c.back(), isFalse);
    });

    test('skips the disclaimer when already accepted', () {
      final c = OnboardingCubit(
        store: InMemorySettingsStore(),
        initial: const AppSettings(disclaimerAccepted: true),
      );
      expect(c.state.step, OnboardingStep.units);
    });
  });

  group('SettingsCubit', () {
    test('follows the store and formats', () async {
      final a = FakeGlucoseSource();
      final store = InMemorySettingsStore(
        AppSettings(activeSource: a.id, unit: GlucoseUnit.mmol),
      );
      final c = SettingsCubit(store: store, catalog: _catalog(a));
      expect(c.state.loaded, isFalse);
      await _flush();
      expect(c.state.loaded, isTrue);
      expect(c.state.rangeText, '3.9–10.0 mmol/L');
      expect(c.state.sourceName, 'Fake A');
      await c.setUnit(GlucoseUnit.mgdl);
      await _flush();
      expect(c.state.rangeText, '70–180 mg/dL');
      await c.close();
    });

    test('presets bring their limits; edits make the range custom', () async {
      final store = InMemorySettingsStore();
      final c = SettingsCubit(store: store, catalog: SourceCatalog([]));
      Future<AppSettings> read() => store.read();

      await c.choosePreset(RangePreset.tight);
      expect((await read()).rangePreset, RangePreset.tight);
      expect((await read()).targetRange.high, 140);

      await c.choosePreset(RangePreset.olderOrHighRisk);
      expect((await read()).targetRange, TargetRange.standard);
      expect((await read()).rangeGoals!.inRangeOver, 0.50);

      await c.stepEdge(RangeEdge.veryHigh, up: true);
      expect((await read()).rangePreset, RangePreset.custom);
      expect((await read()).targetRange.veryHigh, 260);
      expect((await read()).rangeGoals, isNull);

      // Custom keeps the edited limits.
      await c.choosePreset(RangePreset.custom);
      expect((await read()).targetRange.veryHigh, 260);

      await c.resetTargetRange();
      expect((await read()).targetRange, TargetRange.standard);
      expect((await read()).rangePreset, RangePreset.standard);
      await c.close();
    });

    test('a step that would break the order does nothing', () async {
      final store = InMemorySettingsStore(
        const AppSettings(
          targetRange: TargetRange(low: 100, high: 120),
          rangePreset: RangePreset.custom,
        ),
      );
      final c = SettingsCubit(store: store, catalog: SourceCatalog([]));
      await c.stepEdge(RangeEdge.low, up: true);
      await c.stepEdge(RangeEdge.high, up: false);
      expect(
        (await store.read()).targetRange,
        const TargetRange(low: 100, high: 120),
      );
      await c.close();
    });

    test('saves the report name trimmed', () async {
      final store = InMemorySettingsStore(const AppSettings());
      final c = SettingsCubit(store: store, catalog: SourceCatalog([]));
      await c.setReportName('  Jordan Lee ');
      expect((await store.read()).reportName, 'Jordan Lee');
      await c.setReportName('');
      expect((await store.read()).reportName, '');
      await c.close();
    });
  });

  group('SourcesCubit and SetupCubit', () {
    test('rows reflect status and the active source', () async {
      final a = FakeGlucoseSource(status: const SourceStatus.needsSetup());
      final b = FakeGlucoseSource(id: const SourceId('b'));
      final store = InMemorySettingsStore(AppSettings(activeSource: b.id));
      final c = SourcesCubit(catalog: _catalog(a, b), settings: store);
      await _flush();
      expect(c.state.rows.map((r) => r.statusText), [
        'Not connected',
        'Connected',
      ]);
      expect(c.state.activeRow?.name, 'Fake B');
      a.setStatus(const SourceStatus.error(SourceErrorKind.network));
      await _flush();
      expect(c.state.rows.first.statusText, 'No connection');
      await c.close();
    });

    test('a finished setup activates the source and ends onboarding', () async {
      final a = FakeGlucoseSource(status: const SourceStatus.needsSetup());
      final store = InMemorySettingsStore();
      final log = DiagnosticsLog(clock: () => _t0);
      final c = SourcesCubit(catalog: _catalog(a), settings: store, log: log);
      final setup = c.startSetup(a.id);
      expect(setup.state.step, isA<SetupInfo>());
      expect(setup.state.sourceName, 'Fake A');
      await setup.submit();
      expect(setup.state.done, isTrue);
      final s = await store.read();
      expect(s.activeSource, a.id);
      expect(s.onboardingComplete, isTrue);
      await _flush();
      expect(c.state.activeRow?.statusText, 'Connected');
      expect(log.asText(), contains('active'));
      await setup.close();
      await c.close();
    });

    test('failed steps retry and credentials pass their fields', () async {
      final seen = <SetupInput>[];
      var attempt = 0;
      final flow = HandlerSetupFlow(
        initial: const SetupCredentials(
          title: 'Sign in',
          fields: [SetupField(key: 'email', label: 'Email')],
        ),
        onInput: (current, input, emit) {
          seen.add(input);
          if (attempt++ == 0) {
            throw const SourceException(SourceErrorKind.authFailed, 'no');
          }
          if (current is SetupFailed) {
            return const SetupCredentials(
              title: 'Sign in',
              fields: [SetupField(key: 'email', label: 'Email')],
            );
          }
          return const SetupDone(title: 'Done');
        },
      );
      var done = 0;
      final c = SetupCubit(flow: flow, sourceName: 'X', onDone: () => done++);
      await c.submit({'email': 'a@b.c'});
      expect(c.state.step, isA<SetupFailed>());
      expect((c.state.step as SetupFailed).kind, SourceErrorKind.authFailed);
      await c.submit();
      expect(seen[1], isA<SetupRetry>());
      expect(c.state.step, isA<SetupCredentials>());
      await c.submit({'email': 'a@b.c'});
      expect((seen.first as SetupFieldsInput).values['email'], 'a@b.c');
      expect(c.state.done, isTrue);
      expect(done, 1);
      await c.submit();
      expect(done, 1);
      await c.close();
    });

    test('closing an unfinished setup cancels the flow', () async {
      var cancelled = false;
      final flow = HandlerSetupFlow(
        initial: const SetupInfo(title: 'Hi'),
        onInput: (c, i, e) => const SetupDone(title: 'ok'),
        onCancel: () => cancelled = true,
      );
      final c = SetupCubit(flow: flow, sourceName: 'X');
      await c.close();
      expect(cancelled, isTrue);
    });

    test('disconnect clears the active source', () async {
      final a = FakeGlucoseSource();
      final store = InMemorySettingsStore(AppSettings(activeSource: a.id));
      final c = SourcesCubit(catalog: _catalog(a), settings: store);
      await c.disconnect(a.id);
      expect((await store.read()).activeSource, isNull);
      await _flush();
      expect(c.state.rows.single.state, SourceState.needsSetup);
      await c.close();
    });
  });

  group('ActiveSourceSync', () {
    test(
      'syncs the active source once connected and follows switches',
      () async {
        final clock = FakeClock(_t0);
        final a = FakeGlucoseSource(
          status: const SourceStatus.needsSetup(),
          readings: [
            GlucoseReading(
              time: _t0.subtract(const Duration(hours: 1)),
              mgdl: 100,
              source: const SourceId('fake'),
            ),
          ],
        );
        final b = FakeGlucoseSource(id: const SourceId('b'));
        final repo = InMemoryGlucoseRepository();
        final store = InMemorySettingsStore();
        final syncState = InMemorySyncStateStore();
        final log = DiagnosticsLog(clock: clock.call);
        final sync = ActiveSourceSync(
          catalog: _catalog(a, b),
          settings: store,
          readings: repo,
          syncState: syncState,
          clock: clock.call,
          log: log,
          every: null,
        )..start();
        await store.write(AppSettings(activeSource: a.id));
        await _flush();
        await sync.idle;
        expect(a.fetchCalls, isEmpty, reason: 'not connected yet');
        a.setStatus(const SourceStatus.connected());
        await _flush();
        await sync.idle;
        expect(a.fetchCalls, isNotEmpty);
        expect((await repo.latest())?.mgdl, 100);
        expect((await syncState.read(a.id))?.lastSuccess, isNotNull);

        a.emitLive([
          GlucoseReading(
            time: _t0,
            mgdl: 120,
            source: a.id,
            kind: ReadingKind.live,
          ),
        ]);
        await _flush();
        await sync.idle;
        expect((await repo.latest())?.mgdl, 120);

        final calls = a.fetchCalls.length;
        await sync.refresh();
        expect(a.fetchCalls.length, greaterThan(calls));
        expect(log.asText(), contains('fetched 1 readings'));

        await store.write(AppSettings(activeSource: b.id));
        await _flush();
        await sync.idle;
        expect(b.fetchCalls, isNotEmpty);
        final aCalls = a.fetchCalls.length;
        await sync.refresh();
        expect(a.fetchCalls.length, aCalls);
        await sync.stop();
      },
    );

    test('logs a failed fetch instead of throwing', () async {
      final a = FakeGlucoseSource()
        ..fetchError = const SourceException(SourceErrorKind.network, 'off');
      final log = DiagnosticsLog(clock: () => _t0);
      final sync = ActiveSourceSync(
        catalog: _catalog(a),
        settings: InMemorySettingsStore(AppSettings(activeSource: a.id)),
        readings: InMemoryGlucoseRepository(),
        syncState: InMemorySyncStateStore(),
        clock: () => _t0,
        log: log,
        every: null,
      )..start();
      await _flush();
      await sync.idle;
      expect(log.asText(), contains('network'));
      await sync.stop();
    });
  });

  group('DiagnosticsLog and DiagnosticsCubit', () {
    test('log keeps the newest lines up to capacity', () {
      final log = DiagnosticsLog(clock: () => _t0, capacity: 2);
      log
        ..add('a', '1')
        ..add('a', '2')
        ..add('a', '3');
      expect(log.lines.map((l) => l.message), ['2', '3']);
    });

    test('takes values and secrets out of every line', () {
      final log = DiagnosticsLog(clock: () => _t0)
        ..add('export', 'save failed: 142 mg/dL for sam@example.com');
      expect(
        log.lines.single.message,
        'save failed: [value] mg/dL for [email]',
      );
    });

    test('reports source facts and the log, never a reading', () async {
      final a = FakeGlucoseSource();
      final repo = InMemoryGlucoseRepository(
        readings: [
          for (var i = 0; i < 5; i++)
            GlucoseReading(
              time: _t0.subtract(Duration(minutes: 5 * i)),
              mgdl: 100.0 + i,
              source: a.id,
            ),
        ],
      );
      final log = DiagnosticsLog(clock: () => _t0)..add('sync', 'hello');
      final sync = InMemorySyncStateStore();
      await sync.write(SyncState(source: a.id, cursor: _t0, lastSuccess: _t0));
      final c = DiagnosticsCubit(
        catalog: _catalog(a),
        settings: InMemorySettingsStore(AppSettings(activeSource: a.id)),
        readings: repo,
        log: log,
        clock: () => _t0,
        syncState: sync,
      );
      await c.refresh();
      final facts = {for (final f in c.state.source) f.label: f.value};
      expect(c.state.loading, isFalse);
      expect(facts['Active source'], 'Fake A');
      expect(facts['Status'], 'Connected');
      expect(facts['Readings, last 24 h'], '5');
      expect(facts['Last sync'], 'just now');
      expect(c.state.report, contains('[sync] hello'));
      for (var i = 0; i < 5; i++) {
        expect(c.state.report, isNot(contains('${100 + i}')));
      }
      // When readings arrived is said as an age, never as a time.
      expect(facts['Sync cursor'], 'just now');
      await c.close();
    });

    test('with no source, says so', () async {
      final c = DiagnosticsCubit(
        catalog: SourceCatalog([]),
        settings: InMemorySettingsStore(),
        readings: InMemoryGlucoseRepository(),
        log: DiagnosticsLog(clock: () => _t0),
        clock: () => _t0,
      );
      await c.refresh();
      expect(c.state.source.first.value, 'None');
    });
  });
}
