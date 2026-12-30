import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

const _src = SourceId('fake');
final _now = DateTime(2026, 12, 16, 9, 0);

GlucoseReading _r(DateTime t, double mgdl) =>
    GlucoseReading(time: t, mgdl: mgdl, source: _src);

GlucoseBand _band(double v) => v < 70
    ? GlucoseBand.low
    : v > 180
    ? GlucoseBand.high
    : GlucoseBand.inRange;

GlanceSnapshot _snap(DateTime at, String value) => GlanceSnapshot(
  generatedAt: at,
  readingTime: at,
  mgdl: double.parse(value),
  band: _band(double.parse(value)),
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
        band: GlucoseBand.inRange,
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

    test(
      'in the background, small changes wait and big moves redraw',
      () async {
        final g = gate();
        expect(await g.allow(_snap(_now, '110'), inFront: false), isTrue);
        clock.advance(const Duration(minutes: 15));
        expect(
          await g.decide(_snap(clock(), '125'), inFront: false),
          RedrawReason.smallChange,
        );
        clock.advance(const Duration(minutes: 15));
        // Compared with what the widgets show (110), not the held 125.
        expect(
          await g.decide(_snap(clock(), '130'), inFront: false),
          RedrawReason.bigMove,
        );
        clock.advance(const Duration(minutes: 5));
        expect(
          await g.decide(_snap(clock(), '112'), inFront: false),
          isNot(RedrawReason.bigMove),
        );
      },
    );

    test('a range band change redraws even when small', () async {
      final g = gate();
      expect(await g.allow(_snap(_now, '178'), inFront: false), isTrue);
      clock.advance(const Duration(minutes: 5));
      expect(
        await g.decide(_snap(clock(), '182'), inFront: false),
        RedrawReason.colourChange,
      );
    });

    test('an old reading on screen redraws on any change', () async {
      final g = gate();
      expect(await g.allow(_snap(_now, '110'), inFront: false), isTrue);
      clock.advance(const Duration(hours: 2, minutes: 1));
      expect(
        await g.decide(_snap(clock(), '111'), inFront: false),
        RedrawReason.gettingOld,
      );
    });

    test('the step grows with the redraws of the last day', () async {
      expect(WidgetRedrawGate.stepFor(0), WidgetRedrawGate.smallStep);
      expect(WidgetRedrawGate.stepFor(5), WidgetRedrawGate.smallStep);
      expect(WidgetRedrawGate.stepFor(6), WidgetRedrawGate.largeStep);
      expect(WidgetRedrawGate.stepFor(9), WidgetRedrawGate.largeStep);
      expect(WidgetRedrawGate.stepFor(10), isNull);

      final g = gate();
      // Six background redraws: the first one and five moves of 25.
      for (final v in ['100', '125', '100', '125', '100', '125']) {
        expect(await g.allow(_snap(clock(), v), inFront: false), isTrue);
        clock.advance(const Duration(minutes: 1));
      }
      expect(
        await g.decide(_snap(clock(), '145'), inFront: false),
        RedrawReason.smallChange,
      );
      expect(
        await g.decide(_snap(clock(), '160'), inFront: false),
        RedrawReason.bigMove,
      );
      // A day later those redraws no longer count.
      clock.advance(const Duration(days: 1));
      expect(
        await g.decide(_snap(clock(), '140'), inFront: false),
        RedrawReason.bigMove,
      );
    });

    test('front redraws do not use up the background allowance', () async {
      final g = gate();
      expect(await g.allow(_snap(_now, '110'), inFront: true), isTrue);
      clock.advance(const Duration(minutes: 1));
      expect(await g.allow(_snap(clock(), '111'), inFront: true), isTrue);
      expect(
        await g.decide(_snap(clock(), '131'), inFront: false),
        RedrawReason.bigMove,
      );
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
      expect(await gate().allow(_snap(clock(), '135'), inFront: false), isTrue);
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
      clock.advance(const Duration(minutes: 5));
      await p.publish(_snap(clock(), '190'));

      expect(inner.published.map((s) => s.valueText), ['110', '118', '190']);
      expect(inner.redraws, [true, false, true]);
      expect(log.lines, [
        'widgets: background: widgets redrawn (first or no reading)',
        'widgets: background: no redraw (small change)',
        'widgets: background: widgets redrawn (colour change)',
      ]);
    });

    test('a publish without redraw never redraws', () async {
      front = true;
      await publisher().publish(_snap(_now, '110'), redraw: false);
      expect(inner.redraws, [false]);
    });

    // Guard for the widgets going stale while the app is closed: a day
    // of background wake-ups every 15 minutes (as seen on a device) with
    // readings that swing through the day must spend about the 8 or so
    // background redraws iOS allows, and the widgets must never show
    // another range band than the newest reading after a wake-up.
    test('a day of background wake-ups spends few redraws well', () async {
      final source = FakeGlucoseSource(
        capabilities: const SourceCapabilities(live: true),
      );
      final settings = InMemorySettingsStore(
        const AppSettings(activeSource: _src, onboardingComplete: true),
      );
      final readings = InMemoryGlucoseRepository();
      final syncState = InMemorySyncStateStore();

      var redraws = 0;
      GlanceSnapshot? shown;
      for (var i = 0; i < 24 * 4; i++) {
        // Calm nights, three swings by day (meals), back to calm.
        final hour = (i ~/ 4) % 24;
        final swing = (hour == 8 || hour == 13 || hour == 19)
            ? 60.0
            : (hour == 9 || hour == 14 || hour == 20)
            ? 30.0
            : 0.0;
        final mgdl = 105 + swing + (i % 3) * 3;
        source.add([_r(clock().subtract(const Duration(minutes: 1)), mgdl)]);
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
        final newest = inner.published.single;
        if (inner.redraws.single) {
          redraws++;
          shown = newest;
        }
        expect(shown?.band, newest.band, reason: 'wake-up $i');
        clock.advance(const Duration(minutes: 15));
      }

      expect(redraws, inInclusiveRange(6, 16));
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
