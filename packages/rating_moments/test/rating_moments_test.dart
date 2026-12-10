import 'package:rating_moments/rating_moments.dart';
import 'package:test/test.dart';

void main() {
  // Local times: the rules count local calendar days.
  final start = DateTime(2026, 12, 1, 9);
  const rules = RatingRules();

  /// A record first seen at [start] with an active day on each of the
  /// [days] after it (0 = the first day).
  RatingRecord activeOn(Iterable<int> days, {DateTime? firstSeen}) =>
      RatingRecord(
        firstSeen: firstSeen ?? start,
        activeDays: [
          for (final d in days) dayKey(start.add(Duration(days: d))),
        ],
      );

  RatingVerdict check(
    RatingRecord record,
    DateTime now, {
    bool calm = true,
    String version = '26.12.2',
    DateTime? openedAt,
  }) => rules.check(
    record,
    now,
    version: version,
    calm: calm,
    openedAt: openedAt ?? now.subtract(const Duration(minutes: 1)),
  );

  /// [record] with readings on each of the 14 days up to [now]: a regular.
  RatingRecord asRegular(RatingRecord record, DateTime now) =>
      rules.withActiveDays(record, [
        for (var d = 0; d < 14; d++) now.subtract(Duration(days: d)),
      ], now);

  RatingVerdict checkRegular(
    RatingRecord record,
    DateTime now, {
    bool calm = true,
    String version = '26.12.2',
    DateTime? openedAt,
  }) => check(
    asRegular(record, now),
    now,
    calm: calm,
    version: version,
    openedAt: openedAt,
  );

  group('dayKey and recentDays', () {
    test('use the local calendar date', () {
      expect(dayKey(DateTime(2026, 3, 9, 23, 59)), '2026-03-09');
      expect(recentDays(DateTime(2026, 3, 2, 8), 3), [
        '2026-03-02',
        '2026-03-01',
        '2026-02-28',
      ]);
    });

    test('never skip or repeat a day across a clock change', () {
      final days = recentDays(DateTime(2026, 11, 3, 0, 30), 10);
      expect(days.toSet(), hasLength(10));
      expect(days.last, '2026-10-25');
    });
  });

  group('who qualifies', () {
    final day15 = start.add(const Duration(days: 14, hours: 2));

    test('8 active days of the last 14, two weeks after the first run', () {
      final record = activeOn([7, 8, 9, 10, 11, 12, 13, 14]);
      final s = rules.standing(record, day15);
      expect(s.activeDays, 8);
      expect(s.qualified, isTrue);
      expect(check(record, day15).ask, isTrue);
    });

    test('7 active days are not enough', () {
      final record = activeOn([8, 9, 10, 11, 12, 13, 14]);
      expect(check(record, day15).block, RatingBlock.tooFewDays);
    });

    test('days before the window do not count', () {
      // Active on days 0 to 9, then away: by day 24 none are in the window.
      final record = activeOn(List.generate(10, (i) => i));
      final later = start.add(const Duration(days: 24));
      expect(rules.standing(record, later).activeDays, 0);
      expect(check(record, later).block, RatingBlock.tooFewDays);
    });

    test('a first run under 14 days ago is too new, however active', () {
      final record = activeOn(
        List.generate(14, (i) => i),
        firstSeen: start.add(const Duration(days: 1)),
      );
      expect(check(record, day15).block, RatingBlock.tooNew);
    });

    test('the test-build switch asks at every moment', () {
      final now = start.add(const Duration(minutes: 5));
      var record = RatingRecord(
        firstSeen: start,
        forceQualified: true,
        lastTrouble: now.subtract(const Duration(minutes: 1)),
      );
      record = rules.withAsk(record, now, '26.12.2');
      expect(check(record, now, calm: false).ask, isTrue);
      // Only the settle time after opening still applies.
      expect(
        check(
          record,
          now,
          openedAt: now.subtract(const Duration(seconds: 3)),
        ).block,
        RatingBlock.justOpened,
      );
    });
  });

  group('the moment', () {
    final record = RatingRecord(firstSeen: start);
    final now = start.add(const Duration(days: 20));

    test('waits when the app says the moment is not calm', () {
      expect(checkRegular(record, now, calm: false).block, RatingBlock.notCalm);
    });

    test('waits for 10 seconds after the app opens', () {
      final opened = now.subtract(const Duration(seconds: 9));
      expect(
        checkRegular(record, now, openedAt: opened).block,
        RatingBlock.justOpened,
      );
      expect(
        rules
            .check(record, now, version: 'v', calm: true, openedAt: null)
            .block,
        RatingBlock.justOpened,
      );
    });

    test('waits 3 hours after trouble', () {
      final troubled = record.copyWith(
        lastTrouble: now.subtract(const Duration(hours: 2)),
      );
      expect(checkRegular(troubled, now).block, RatingBlock.recentTrouble);
      final later = now.add(const Duration(hours: 2));
      expect(checkRegular(troubled, later).ask, isTrue);
    });
  });

  group('how often', () {
    final base = RatingRecord(firstSeen: start);
    final first = start.add(const Duration(days: 20));

    test('once per version', () {
      final asked = rules.withAsk(base, first, '26.12.2');
      final much = first.add(const Duration(days: 200));
      expect(checkRegular(asked, much).block, RatingBlock.askedThisVersion);
      expect(checkRegular(asked, much, version: '27.6.1').ask, isTrue);
    });

    test('120 days apart, even in a new version', () {
      final asked = rules.withAsk(base, first, '26.12.2');
      expect(
        checkRegular(
          asked,
          first.add(const Duration(days: 119)),
          version: '27.1.1',
        ).block,
        RatingBlock.cooldown,
      );
      expect(
        checkRegular(
          asked,
          first.add(const Duration(days: 121)),
          version: '27.1.1',
        ).ask,
        isTrue,
      );
    });

    test('at most twice in any 365 days', () {
      var r = rules.withAsk(base, first, 'a');
      final second = first.add(const Duration(days: 130));
      r = rules.withAsk(r, second, 'b');
      final third = second.add(const Duration(days: 130));
      expect(checkRegular(r, third, version: 'c').block, RatingBlock.yearlyCap);
      final fourth = first.add(const Duration(days: 366));
      expect(checkRegular(r, fourth, version: 'c').ask, isTrue);
    });

    test('asks older than a year are forgotten', () {
      var r = rules.withAsk(base, first, 'a');
      r = rules.withAsk(r, first.add(const Duration(days: 400)), 'b');
      expect(r.asks.map((a) => a.version), ['b']);
    });
  });

  group('record', () {
    test('round-trips through JSON', () {
      final r = RatingRecord(
        firstSeen: start,
        activeDays: ['2026-12-02', '2026-12-01'],
        asks: [RatingAsk(start, '26.12.2')],
        lastTrouble: start,
        forceQualified: true,
      );
      final back = RatingRecord.decode(r.encode());
      expect(back.firstSeen, start.toUtc());
      expect(back.activeDays, ['2026-12-01', '2026-12-02']);
      expect(back.asks, r.asks);
      expect(back.lastTrouble, start.toUtc());
      expect(back.forceQualified, isTrue);
    });

    test('unreadable text gives an empty record', () {
      for (final bad in [null, '', '{', '[]', '{"asks": 3}']) {
        final r = RatingRecord.decode(bad);
        expect(r.firstSeen, isNull);
        expect(r.asks, isEmpty);
      }
    });

    test('days before the first run do not count', () {
      final r = rules.withActiveDays(RatingRecord(firstSeen: start), [
        start.subtract(const Duration(days: 2)),
        start.add(const Duration(hours: 3)),
        start.add(const Duration(days: 1)),
        start.add(const Duration(days: 40)),
      ], start.add(const Duration(days: 1, hours: 1)));
      expect(r.activeDays, [
        dayKey(start),
        dayKey(start.add(const Duration(days: 1))),
      ]);
    });

    test('keeps only the last 30 days', () {
      var r = RatingRecord(firstSeen: start);
      for (var d = 0; d < 40; d++) {
        r = rules.withActiveDay(r, start.add(Duration(days: d)));
      }
      expect(r.activeDays, hasLength(30));
      expect(r.activeDays.first, dayKey(start.add(const Duration(days: 10))));
    });
  });

  group('RatingMoments', () {
    late DateTime now;
    late InMemoryRatingStore store;
    late RatingMoments moments;

    setUp(() {
      now = start;
      store = InMemoryRatingStore();
      moments = RatingMoments(store: store, now: () => now, version: '26.12.2');
    });

    test('an update can start the count from the first real use', () async {
      final earlier = start.subtract(const Duration(days: 30));
      final r = await moments.record(firstSeenIfNew: earlier);
      expect(r.firstSeen, earlier.toUtc());
      // Only for a new record: later calls keep the stored date.
      final again = RatingMoments(store: store, now: () => now, version: 'v');
      expect(
        (await again.record(firstSeenIfNew: start)).firstSeen,
        earlier.toUtc(),
      );
      // A date in the future is ignored.
      final fresh = RatingMoments(
        store: InMemoryRatingStore(),
        now: () => now,
        version: 'v',
      );
      final later = start.add(const Duration(days: 1));
      expect(
        (await fresh.record(firstSeenIfNew: later)).firstSeen,
        start.toUtc(),
      );
    });

    test('starts the record on first use and keeps it', () async {
      final r = await moments.record();
      expect(r.firstSeen, start.toUtc());
      expect(RatingRecord.decode(store.json).firstSeen, start.toUtc());
    });

    test('asks once a regular reaches a calm moment, then not again', () async {
      for (var d = 0; d <= 14; d++) {
        now = start.add(Duration(days: d));
        await moments.noteActiveDay();
      }
      final opened = now.subtract(const Duration(minutes: 1));
      expect((await moments.check(calm: true, openedAt: opened)).ask, isTrue);
      await moments.noteAsked();
      expect(
        (await moments.check(calm: true, openedAt: opened)).block,
        RatingBlock.askedThisVersion,
      );

      // A fresh service over the same store remembers it.
      final again = RatingMoments(
        store: store,
        now: () => now,
        version: '26.12.2',
      );
      expect(
        (await again.check(calm: true, openedAt: opened)).block,
        RatingBlock.askedThisVersion,
      );
    });

    test('trouble holds an ask back', () async {
      for (var d = 0; d <= 14; d++) {
        now = start.add(Duration(days: d));
        await moments.noteActiveDay();
      }
      await moments.noteTrouble();
      now = now.add(const Duration(minutes: 5));
      final opened = now.subtract(const Duration(minutes: 1));
      expect(
        (await moments.check(calm: true, openedAt: opened)).block,
        RatingBlock.recentTrouble,
      );
      // The test-build switch asks anyway.
      await moments.setForceQualified(true);
      expect((await moments.check(calm: true, openedAt: opened)).ask, isTrue);
    });

    test('an active day is written once per day', () async {
      var writes = 0;
      final counting = _CountingStore(() => writes++);
      final m = RatingMoments(store: counting, now: () => now, version: 'v');
      await m.noteActiveDay();
      await m.noteActiveDay();
      await m.noteActiveDay();
      // One for the first-run date, one for the day.
      expect(writes, 2);
      expect((await m.standing()).activeDays, 1);
    });
  });
}

final class _CountingStore implements RatingStore {
  _CountingStore(this.onWrite);
  final void Function() onWrite;
  String? json;

  @override
  Future<String?> read() async => json;

  @override
  Future<void> write(String json) async {
    onWrite();
    this.json = json;
  }
}
