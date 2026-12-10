import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

const _src = SourceId('fake');
final _now = DateTime(2026, 12, 2, 9, 41);

GlucoseReading _r(DateTime t, double mgdl) =>
    GlucoseReading(time: t, mgdl: mgdl, source: _src);

class _Log implements DiagnosticsSink {
  final lines = <String>[];
  @override
  void add(String tag, String message) => lines.add('$tag: $message');
}

void main() {
  late FakeClock clock;
  late FakeGlucoseSource source;
  late InMemorySettingsStore settings;
  late InMemoryGlucoseRepository readings;
  late InMemorySyncStateStore syncState;
  late RecordingGlancePublisher publisher;
  late GlanceFeed feed;
  late _Log log;

  WidgetRefresh refresh({Duration wait = const Duration(seconds: 3)}) =>
      WidgetRefresh(
        catalog: SourceCatalog([
          SourceOption(source: source, name: 'Fake', description: 'Fake'),
        ]),
        settings: settings,
        readings: readings,
        syncState: syncState,
        clock: clock.call,
        feed: feed,
        log: log,
        statusWait: wait,
      );

  setUp(() {
    clock = FakeClock(_now);
    source = FakeGlucoseSource(
      capabilities: const SourceCapabilities(live: false),
    );
    settings = InMemorySettingsStore(
      const AppSettings(activeSource: _src, onboardingComplete: true),
    );
    // What the app stored the last time it was open, an hour ago.
    readings = InMemoryGlucoseRepository(
      readings: [_r(_now.subtract(const Duration(hours: 1)), 110)],
    );
    syncState = InMemorySyncStateStore();
    publisher = RecordingGlancePublisher();
    feed = GlanceFeed(
      readings: readings,
      settings: settings,
      publisher: publisher,
      clock: clock.call,
    );
    log = _Log();
  });

  test(
    'syncs the active source and gives the widgets the new reading',
    () async {
      source.add([_r(_now.subtract(const Duration(minutes: 2)), 142)]);

      await refresh().run();

      expect(source.fetchCalls, isNotEmpty);
      final snapshot = publisher.published.single;
      expect(snapshot.valueText, '142');
      expect(
        snapshot.readingTime,
        _now.subtract(const Duration(minutes: 2)).toUtc(),
      );
      expect(snapshot.isStale, isFalse);
      expect(log.lines.single, 'widgets: background: fake fetched 1 readings');
    },
  );

  test(
    'with nothing new, still refreshes the widgets from what is stored',
    () async {
      await refresh().run();

      final snapshot = publisher.published.single;
      expect(snapshot.valueText, '110');
      expect(snapshot.isStale, isTrue);
    },
  );

  test('a source that is not set up is not fetched', () async {
    source.setStatus(const SourceStatus.needsSetup());

    await refresh(wait: const Duration(milliseconds: 10)).run();

    expect(source.fetchCalls, isEmpty);
    expect(publisher.published.single.valueText, '110');
    expect(log.lines.single, 'widgets: background: fake is not set up');
  });

  test('a failing fetch is logged and the widgets still update', () async {
    source.fetchError = const SourceException(
      SourceErrorKind.network,
      'offline',
    );

    await refresh().run();

    expect(publisher.published.single.valueText, '110');
    expect(log.lines.single, contains('background: fake fetched 0'));
  });

  test('with no active source, only refreshes the widgets', () async {
    await settings.write(const AppSettings(onboardingComplete: true));

    await refresh().run();

    expect(source.fetchCalls, isEmpty);
    expect(publisher.published, hasLength(1));
  });

  group('with the health store as secondary', () {
    late FakeGlucoseSource health;

    WidgetRefresh withHealth() => WidgetRefresh(
      catalog: SourceCatalog([
        SourceOption(source: source, name: 'Fake', description: 'Fake'),
        SourceOption(source: health, name: 'Health', description: 'Health'),
      ]),
      settings: settings,
      readings: readings,
      syncState: syncState,
      clock: clock.call,
      feed: feed,
      secondary: health,
      log: log,
    );

    setUp(() {
      health = FakeGlucoseSource(
        id: SourceId.health,
        capabilities: const SourceCapabilities(live: false),
      );
    });

    test('syncs it next to the primary', () async {
      await withHealth().run();
      expect(source.fetchCalls, isNotEmpty);
      expect(health.fetchCalls, isNotEmpty);
      expect(log.lines, hasLength(2));
    });

    test('syncs only it while the primary is off', () async {
      await settings.write(
        const AppSettings(
          activeSource: _src,
          activeSourceOn: false,
          onboardingComplete: true,
        ),
      );
      health.add([
        GlucoseReading(
          time: _now.subtract(const Duration(minutes: 4)),
          mgdl: 131,
          source: SourceId.health,
        ),
      ]);
      await withHealth().run();
      expect(source.fetchCalls, isEmpty);
      expect(health.fetchCalls, isNotEmpty);
      expect(publisher.published.single.valueText, '131');
    });

    test('syncs it once when it is also the active source', () async {
      await settings.write(
        const AppSettings(
          activeSource: SourceId.health,
          onboardingComplete: true,
        ),
      );
      await withHealth().run();
      expect(log.lines, ['widgets: background: health fetched 0 readings']);
    });
  });

  group('while the app is open', () {
    test('does not sync a live source again, only publishes', () async {
      source = FakeGlucoseSource(
        capabilities: const SourceCapabilities(live: true),
      );
      source.add([_r(_now.subtract(const Duration(minutes: 2)), 142)]);

      await refresh().run(inFront: true);

      expect(source.fetchCalls, isEmpty);
      expect(publisher.published.single.valueText, '110');
      expect(
        log.lines.single,
        'widgets: wake while open: fake already followed',
      );
    });

    test('still syncs a source without live readings', () async {
      source.add([_r(_now.subtract(const Duration(minutes: 2)), 142)]);

      await refresh().run(inFront: true);

      expect(source.fetchCalls, isNotEmpty);
      expect(publisher.published.single.valueText, '142');
    });

    test(
      'a live source still syncs when the app is in the background',
      () async {
        source = FakeGlucoseSource(
          capabilities: const SourceCapabilities(live: true),
        );
        source.add([_r(_now.subtract(const Duration(minutes: 2)), 142)]);

        await refresh().run();

        expect(source.fetchCalls, isNotEmpty);
        expect(publisher.published.single.valueText, '142');
      },
    );
  });
}
