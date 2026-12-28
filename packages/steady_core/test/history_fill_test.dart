import 'dart:async';

import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:test/test.dart';

const _day = Duration(days: 1);
final _now = DateTime.utc(2026, 12, 24, 16, 38);

/// One reading an hour, from [from] days ago until [until] days ago.
List<GlucoseReading> _days(int from, int until) => [
  for (var h = from * 24; h > until * 24; h--)
    GlucoseReading(
      time: _now.subtract(Duration(hours: h)),
      mgdl: 100 + (h % 40).toDouble(),
      source: SourceId.health,
    ),
];

void main() {
  late FakeClock clock;
  late InMemoryGlucoseRepository repo;
  late InMemorySyncStateStore state;

  setUp(() {
    clock = FakeClock(_now);
    repo = InMemoryGlucoseRepository();
    state = InMemorySyncStateStore();
  });

  HistoryFill fill(FakeHistorySource s) => HistoryFill(
    source: s,
    repository: repo,
    state: state,
    clock: clock.call,
    pause: Duration.zero,
  );

  Future<int> stored() async =>
      (await repo.raw(DateTime.utc(2000), DateTime.utc(2100))).length;

  test('the first sync alone stops at two weeks; the fill brings the rest, '
      'across months without readings', () async {
    final source = FakeHistorySource([..._days(500, 300), ..._days(120, 0)]);
    await GlucoseSync(
      source: source,
      repository: repo,
      state: state,
      clock: clock.call,
    ).syncNow();
    expect(await repo.earliestTime(), _now.subtract(_day * 14));

    final r = (await fill(source).run())!;
    expect(r.ok, isTrue);
    expect(r.finished, isTrue);
    expect(await repo.earliestTime(), _now.subtract(_day * 500));
    expect(await stored(), source.all.length);
  });

  test('reads newest first', () async {
    final source = FakeHistorySource(_days(60, 0));
    await fill(source).run();
    final starts = [for (final c in source.inner.fetchCalls) c.$1];
    expect(starts, [for (var i = 1; i <= 5; i++) _now.subtract(_day * 14 * i)]);
  });

  test('does not touch the cursor of the regular sync', () async {
    final source = FakeHistorySource(_days(60, 0));
    final cursor = SyncState(source: SourceId.health, cursor: _now);
    await state.write(cursor);
    await fill(source).run();
    expect(await state.read(SourceId.health), cursor);
  });

  test('goes on where it stopped after a failure', () async {
    final source = FakeHistorySource(_days(100, 0));
    source.onFetch = (n) {
      if (n == 3) {
        source.inner.fetchError = const SourceException(
          SourceErrorKind.unavailable,
          'locked',
        );
      }
    };
    final failed = (await fill(source).run())!;
    expect(failed.ok, isFalse);
    expect(failed.reachedBack, _now.subtract(_day * 42));
    final s = (await state.read(HistoryFill.stateId(SourceId.health)))!;
    expect(s.lastError, contains('locked'));
    expect(s.lastSuccess, isNull);

    // A new start of the app, minutes later.
    source
      ..onFetch = null
      ..inner.fetchError = null
      ..inner.fetchCalls.clear();
    clock.advance(const Duration(minutes: 3));
    final r = (await fill(source).run())!;
    expect(r.finished, isTrue);
    expect(source.inner.fetchCalls.first.$2, _now.subtract(_day * 42));
    expect(await stored(), source.all.length);
  });

  test('once finished, asks once a day and reads only what is older', () async {
    final source = FakeHistorySource(_days(30, 0));
    final f = fill(source);
    await f.run();
    final calls = source.inner.fetchCalls.length;

    clock.advance(const Duration(hours: 5));
    expect(await f.run(), isNull);
    expect(source.oldestAsked, 1);

    clock.advance(const Duration(hours: 20));
    await f.run();
    expect(source.oldestAsked, 2);
    expect(source.inner.fetchCalls, hasLength(calls), reason: 'nothing older');

    // Access to older data was given meanwhile.
    source.add(_days(90, 30));
    clock.advance(_day);
    final r = (await f.run())!;
    expect(r.finished, isTrue);
    expect(source.inner.fetchCalls[calls].$2, _now.subtract(_day * 42));
    expect(await repo.earliestTime(), _now.subtract(_day * 90));
  });

  test('an empty or unreadable store is asked again next time', () async {
    final source = FakeHistorySource(const []);
    final f = fill(source);
    expect(await f.run(), isNull);
    expect(source.inner.fetchCalls, isEmpty);
    source.add(_days(20, 0));
    expect((await f.run())!.finished, isTrue);
  });

  test('stop ends it after the current piece and keeps the place', () async {
    final source = FakeHistorySource(_days(100, 0));
    final f = fill(source);
    source.onFetch = (n) {
      if (n == 1) unawaited(f.stop());
    };
    final r = (await f.run())!;
    expect(r.finished, isFalse);
    expect(source.inner.fetchCalls, hasLength(2));
    expect(r.reachedBack, _now.subtract(_day * 28));
    expect(await f.run(), isNull, reason: 'stopped');
  });

  test('calls while one runs share it', () async {
    final source = FakeHistorySource(_days(30, 0));
    final f = fill(source);
    final a = f.run(), b = f.run();
    expect(identical(await a, await b), isTrue);
    expect(source.oldestAsked, 1);
  });
}
