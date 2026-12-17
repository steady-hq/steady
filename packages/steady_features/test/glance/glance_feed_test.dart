import 'dart:async';

import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

const _src = SourceId('fake');
final _now = DateTime(2026, 12, 2, 9, 41);

GlucoseReading _r(DateTime t, double mgdl) =>
    GlucoseReading(time: t, mgdl: mgdl, source: _src);

class _FailingPublisher implements GlancePublisher {
  @override
  Future<void> publish(GlanceSnapshot snapshot, {bool redraw = true}) async =>
      throw StateError('no widget extension');
}

class _Log implements DiagnosticsSink {
  final lines = <String>[];
  @override
  void add(String tag, String message) => lines.add('$tag: $message');
}

void main() {
  late FakeClock clock;
  late InMemorySettingsStore settings;
  late InMemoryGlucoseRepository readings;
  late RecordingGlancePublisher publisher;
  late GlanceFeed feed;

  setUp(() {
    clock = FakeClock(_now);
    settings = InMemorySettingsStore();
    readings = InMemoryGlucoseRepository(readings: [_r(_now, 110)]);
    publisher = RecordingGlancePublisher();
    feed = GlanceFeed(
      readings: readings,
      settings: settings,
      publisher: publisher,
      clock: clock.call,
    );
  });

  tearDown(() => feed.stop());

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
      await feed.idle;
    }
  }

  test('publishes once on start', () async {
    feed.start();
    await settle();
    expect(publisher.published, hasLength(1));
    expect(publisher.published.single.valueText, '110');
    expect(feed.last, publisher.published.single);
  });

  test('publishes again when a new reading is stored', () async {
    feed.start();
    await settle();
    clock.advance(const Duration(minutes: 5));
    await readings.upsert([_r(clock(), 131)]);
    await settle();
    expect(publisher.published.map((s) => s.valueText), ['110', '131']);
  });

  test('publishes again when the unit changes', () async {
    feed.start();
    await settle();
    await settings.write(const AppSettings(unit: GlucoseUnit.mmol));
    await settle();
    expect(publisher.published.last.valueText, '6.1');
    expect(publisher.published.last.unitLabel, 'mmol/L');
  });

  test('does not send the same picture twice', () async {
    feed.start();
    await settle();
    clock.advance(const Duration(minutes: 3));
    await feed.update();
    // Same reading, only later: the widget's moments already cover it.
    expect(publisher.published, hasLength(1));
  });

  test('merges a burst of changes', () async {
    feed.start();
    await settle();
    clock.advance(const Duration(minutes: 5));
    final updates = [
      for (var i = 1; i <= 5; i++)
        readings.upsert([_r(_now.add(Duration(minutes: i)), 110.0 + i)]),
    ];
    await Future.wait(updates);
    await settle();
    expect(publisher.published.length, lessThanOrEqualTo(3));
    expect(publisher.published.last.valueText, '115');
  });

  test('a failing publisher is logged, not thrown', () async {
    final log = _Log();
    final failing = GlanceFeed(
      readings: readings,
      settings: settings,
      publisher: _FailingPublisher(),
      clock: clock.call,
      log: log,
    );
    await failing.update();
    expect(log.lines.single, startsWith('widgets: could not update'));
    expect(failing.last, isNull);
    await failing.stop();
  });

  test('stops following changes after stop', () async {
    feed.start();
    await settle();
    await feed.stop();
    await readings.upsert([_r(_now.add(const Duration(minutes: 5)), 150)]);
    await settle();
    expect(publisher.published, hasLength(1));
    unawaited(feed.stop());
  });
}
