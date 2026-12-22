import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

const _src = SourceId('fake');
final _now = DateTime(2026, 12, 16, 9, 0);

GlucoseReading _r(DateTime t, double mgdl) =>
    GlucoseReading(time: t, mgdl: mgdl, source: _src);

GlanceSnapshot _snap(DateTime at, String value) => GlanceSnapshot(
  generatedAt: at,
  readingTime: at,
  mgdl: double.parse(value),
  valueText: value,
  unitLabel: 'mg/dL',
  isStale: false,
  targetLow: 70,
  targetHigh: 180,
  moments: [GlanceMoment(at, 'now', isStale: false)],
);

class _Log implements DiagnosticsSink {
  final lines = <String>[];
  @override
  void add(String tag, String message) => lines.add('$tag: $message');
}

void main() {
  late FakeClock clock;
  late InMemorySecretStore store;

  WidgetRedrawGate gate() => WidgetRedrawGate(store: store, clock: clock.call);

  setUp(() {
    clock = FakeClock(_now);
    store = InMemorySecretStore();
  });

  group('WidgetRedrawGate', () {
    test('in front, every new snapshot redraws', () async {
      final g = gate();
      expect(await g.allow(_snap(_now, '110'), inFront: true), isTrue);
      clock.advance(const Duration(minutes: 1));
      expect(await g.allow(_snap(clock(), '112'), inFront: true), isTrue);
    });

    test('a snapshot the widgets already show never redraws', () async {
      final g = gate();
      expect(await g.allow(_snap(_now, '110'), inFront: true), isTrue);
      clock.advance(const Duration(hours: 2));
      // Same reading, later generatedAt and age words: nothing to draw.
      final later = GlanceSnapshot(
        generatedAt: clock(),
        readingTime: _now,
        mgdl: 110,
        valueText: '110',
        unitLabel: 'mg/dL',
        isStale: false,
        targetLow: 70,
        targetHigh: 180,
        moments: [GlanceMoment(clock(), '2 h ago', isStale: true)],
      );
      expect(await g.allow(later, inFront: true), isFalse);
      expect(await g.allow(later, inFront: false), isFalse);
    });

    test('in the background, at most one redraw per gap', () async {
      final g = gate();
      expect(await g.allow(_snap(_now, '110'), inFront: false), isTrue);
      clock.advance(const Duration(minutes: 29));
      expect(await g.allow(_snap(clock(), '120'), inFront: false), isFalse);
      clock.advance(const Duration(minutes: 1));
      // The held reading is superseded by whatever is newest now.
      expect(await g.allow(_snap(clock(), '125'), inFront: false), isTrue);
    });

    test('front redraws do not use up the background allowance', () async {
      final g = gate();
      expect(await g.allow(_snap(_now, '110'), inFront: true), isTrue);
      clock.advance(const Duration(minutes: 1));
      expect(await g.allow(_snap(clock(), '111'), inFront: false), isTrue);
    });

    test('remembers across short-lived copies of the app', () async {
      expect(await gate().allow(_snap(_now, '110'), inFront: false), isTrue);
      clock.advance(const Duration(minutes: 5));
      expect(
        await gate().allow(_snap(clock(), '115'), inFront: false),
        isFalse,
      );
    });

    test('a clock set back does not block redraws', () async {
      expect(await gate().allow(_snap(_now, '110'), inFront: false), isTrue);
      clock.set(_now.subtract(const Duration(hours: 1)));
      expect(await gate().allow(_snap(clock(), '115'), inFront: false), isTrue);
    });

    test('a failing store still lets redraws through', () async {
      final g = WidgetRedrawGate(store: _BrokenStore(), clock: clock.call);
      expect(await g.allow(_snap(_now, '110'), inFront: false), isTrue);
    });
  });

  group('GatedGlancePublisher', () {
    late RecordingGlancePublisher inner;
    late bool front;
    late _Log log;

    GatedGlancePublisher publisher() => GatedGlancePublisher(
      inner: inner,
      gate: gate(),
      inFront: () async => front,
      log: log,
    );

    setUp(() {
      inner = RecordingGlancePublisher();
      front = false;
      log = _Log();
    });

    test('hands over every snapshot, redrawing only when allowed', () async {
      final p = publisher();
      await p.publish(_snap(_now, '110'));
      clock.advance(const Duration(minutes: 5));
      await p.publish(_snap(clock(), '118'));

      expect(inner.published.map((s) => s.valueText), ['110', '118']);
      expect(inner.redraws, [true, false]);
      expect(log.lines, [
        'widgets: background: widgets redrawn',
        'widgets: background: no redraw (unchanged or too soon)',
      ]);
    });

    test('a publish without redraw never redraws', () async {
      front = true;
      await publisher().publish(_snap(_now, '110'), redraw: false);
      expect(inner.redraws, [false]);
    });

    // Guard for the widgets going stale while the app is closed: wake-ups
    // every 5 minutes for a day (the health store's own-save wake-ups can
    // come that often) must stay well inside the iOS refresh budget
    // (typically 40-70 a day), while the widgets still get a new reading
    // at least every half hour.
    test('background wake-ups all day stay inside the budget', () async {
      final source = FakeGlucoseSource(
        capabilities: const SourceCapabilities(live: true),
      );
      final settings = InMemorySettingsStore(
        const AppSettings(activeSource: _src, onboardingComplete: true),
      );
      final readings = InMemoryGlucoseRepository();
      final syncState = InMemorySyncStateStore();

      var redraws = 0;
      DateTime? lastRedraw;
      var longestGap = Duration.zero;
      for (var i = 0; i < 24 * 12; i++) {
        source.add([
          _r(clock().subtract(const Duration(minutes: 1)), 100 + i % 40),
        ]);
        // Each wake-up may be a new short-lived copy of the app.
        inner = RecordingGlancePublisher();
        final feed = GlanceFeed(
          readings: readings,
          settings: settings,
          publisher: publisher(),
          clock: clock.call,
        );
        await WidgetRefresh(
          catalog: SourceCatalog([
            SourceOption(source: source, name: 'Fake', description: 'Fake'),
          ]),
          settings: settings,
          readings: readings,
          syncState: syncState,
          clock: clock.call,
          feed: feed,
        ).run();
        expect(inner.published, hasLength(1));
        if (inner.redraws.single) {
          redraws++;
          if (lastRedraw != null) {
            final gap = clock().difference(lastRedraw);
            if (gap > longestGap) longestGap = gap;
          }
          lastRedraw = clock();
        }
        clock.advance(const Duration(minutes: 5));
      }

      expect(redraws, inInclusiveRange(40, 48));
      expect(longestGap, lessThanOrEqualTo(const Duration(minutes: 30)));
    });
  });
}

class _BrokenStore implements SecretStore {
  @override
  Future<String?> read(String key) async => throw StateError('locked');
  @override
  Future<void> write(String key, String value) async =>
      throw StateError('locked');
  @override
  Future<void> delete(String key) async {}
}
