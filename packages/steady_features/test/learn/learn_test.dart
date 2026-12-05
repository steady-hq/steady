import 'dart:convert';
import 'dart:io';

import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

const _fake = SourceId('fake');
final _now = DateTime(2026, 11, 30, 18);

Snack _snack(
  String id, {
  List<String> topics = const ['food'],
  List<String> triggers = const [],
}) => Snack(
  id: id,
  title: 'Read $id',
  body: 'Body',
  topics: topics,
  triggers: triggers,
);

final _snacks = [
  _snack('a', triggers: [ReadTrigger.afterMealSpike]),
  _snack('b', triggers: [ReadTrigger.afterMealSpike, ReadTrigger.postWalk]),
  _snack('c', topics: ['sleep'], triggers: [ReadTrigger.overnightHigh]),
  _snack('d', topics: ['lows'], triggers: [ReadTrigger.lowReading]),
  _snack('e', topics: ['basics']),
  _snack('f', topics: ['unknown']),
];

/// One reading every 5 minutes from [from] to [to], valued by [f] of the
/// local hour.
GlucoseSeries _series(
  DateTime from,
  DateTime to,
  double Function(DateTime t) f,
) => GlucoseSeries.resolve([
  for (var t = from; !t.isAfter(to); t = t.add(const Duration(minutes: 5)))
    GlucoseReading(
      time: t,
      mgdl: f(t),
      kind: ReadingKind.history,
      source: _fake,
    ),
]);

DaySummary _day(double Function(DateTime t) f, {DateTime? from}) =>
    DaySummary.of(
      _series(from ?? DateTime(2026, 11, 29, 20), _now, f),
      _now,
      clock: () => _now,
    );

Future<void> _flush() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('ReadTrigger.forDay', () {
    final old = DateTime(2026, 10, 1);

    List<String> of(
      DaySummary day, {
      List<LogEntry> entries = const [],
      DateTime? earliest,
      GlucoseBand? current,
    }) => ReadTrigger.forDay(
      day: day,
      entries: entries,
      now: _now,
      earliest: earliest ?? old,
      current: current,
    );

    test('a flat day in range is mostly in range, nothing else', () {
      expect(of(_day((_) => 110)), [ReadTrigger.highTimeInRange]);
    });

    test('too little data says nothing about the day', () {
      expect(of(_day((_) => 110, from: DateTime(2026, 11, 30, 16))), isEmpty);
    });

    test('the first week of readings, and no readings at all', () {
      final day = _day((_) => 110, from: DateTime(2026, 11, 30, 16));
      expect(of(day, earliest: DateTime(2026, 11, 26)), [
        ReadTrigger.firstWeek,
      ]);
      expect(of(day, earliest: DateTime(2026, 11, 23, 17)), isEmpty);
      expect(
        ReadTrigger.forDay(
          day: day,
          entries: const [],
          now: _now,
          earliest: null,
        ),
        [ReadTrigger.firstWeek],
      );
    });

    test('in the first week the basics come before what the day shows', () {
      final t = of(
        _day((_) => 110),
        earliest: DateTime(2026, 11, 26),
        current: GlucoseBand.low,
      );
      expect(t, [
        ReadTrigger.lowReading,
        ReadTrigger.firstWeek,
        ReadTrigger.highTimeInRange,
      ]);
    });

    test('a rise after a meal', () {
      final day = _day((t) => t.day == 30 && t.hour == 12 ? 210 : 105);
      expect(day.rises, isNotEmpty);
      expect(of(day), contains(ReadTrigger.afterMealSpike));
    });

    test('a low now, or earlier today, comes first', () {
      expect(
        of(_day((_) => 110), current: GlucoseBand.low).first,
        ReadTrigger.lowReading,
      );
      expect(
        of(_day((_) => 110), current: GlucoseBand.veryLow).first,
        ReadTrigger.lowReading,
      );
      final day = _day((t) => t.day == 30 && t.hour == 15 ? 60 : 110);
      expect(day.lows, isNotEmpty);
      expect(of(day).first, ReadTrigger.lowReading);
      expect(of(day), isNot(contains(ReadTrigger.overnightLow)));
    });

    test('a low in the night', () {
      final day = _day((t) => t.day == 30 && t.hour == 3 ? 60 : 110);
      expect(of(day).take(2), [
        ReadTrigger.lowReading,
        ReadTrigger.overnightLow,
      ]);
    });

    test('a night above range for an hour or more', () {
      final high = _day(
        (t) => t.day == 30 && t.hour >= 2 && t.hour < 4 ? 220 : 110,
      );
      expect(of(high), contains(ReadTrigger.overnightHigh));
      final brief = _day(
        (t) => t.day == 30 && t.hour == 2 && t.minute < 20 ? 220 : 110,
      );
      expect(of(brief), isNot(contains(ReadTrigger.overnightHigh)));
    });

    test('a day of ups and downs', () {
      final day = _day((t) => t.hour.isEven ? 70 : 230);
      expect(of(day), contains(ReadTrigger.highVariability));
      expect(of(day), isNot(contains(ReadTrigger.highTimeInRange)));
    });

    test('activity logged today, not yesterday', () {
      ActivityEntry walk(DateTime t) => ActivityEntry(
        id: 'w${t.day}',
        time: t,
        utcOffset: t.timeZoneOffset,
        kind: ActivityKind.walk,
        duration: const Duration(minutes: 30),
      );
      final day = _day((_) => 110);
      expect(
        of(day, entries: [walk(DateTime(2026, 11, 30, 8))]),
        contains(ReadTrigger.postWalk),
      );
      expect(
        of(day, entries: [walk(DateTime(2026, 11, 29, 8))]),
        isNot(contains(ReadTrigger.postWalk)),
      );
    });
  });

  group('ReadTrigger.forPeriod', () {
    GlucoseStats stats(double Function(DateTime t) f) {
      final from = DateTime(2026, 11, 23);
      return GlucoseStats.of(_series(from, _now, f), TimeRange(from, _now));
    }

    test('no data', () {
      expect(
        ReadTrigger.forPeriod(
          GlucoseStats.of(GlucoseSeries.empty, TimeRange(_now, _now)),
        ),
        [ReadTrigger.noData],
      );
    });

    test('in range, variable, with lows', () {
      expect(ReadTrigger.forPeriod(stats((_) => 110)), [
        ReadTrigger.highTimeInRange,
        ReadTrigger.weeklySummary,
      ]);
      expect(ReadTrigger.forPeriod(stats((t) => t.hour.isEven ? 60 : 240)), [
        ReadTrigger.lowReading,
        ReadTrigger.highVariability,
        ReadTrigger.weeklySummary,
      ]);
      expect(ReadTrigger.forPeriod(stats((_) => 250)), [
        ReadTrigger.weeklySummary,
      ]);
    });
  });

  group('ReadTrigger wording and content', () {
    test('only the moment gets a reason of its own, never the numbers', () {
      expect(ReadTrigger.reason(ReadTrigger.firstWeek), 'For your first days');
      expect(
        ReadTrigger.reason(ReadTrigger.noData),
        'While you wait for readings',
      );
      expect(
        ReadTrigger.reason(ReadTrigger.weeklySummary),
        'About your summary',
      );
      // One read can suit several of these, so the read's topic is shown.
      for (final t in [
        ReadTrigger.highTimeInRange,
        ReadTrigger.afterMealSpike,
        ReadTrigger.lowReading,
        null,
        'something_new',
      ]) {
        expect(ReadTrigger.reason(t), isNull, reason: '$t');
      }
    });

    test('the content only uses triggers the app can fire', () {
      final file = File('../../content/snacks.json');
      final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      final snacks = json['snacks']! as List<Object?>;
      expect(snacks, isNotEmpty);
      final used = <String>{
        for (final s in snacks)
          ...((s! as Map<String, Object?>)['triggers'] as List<Object?>? ??
                  const [])
              .cast<String>(),
      };
      expect(used.difference(ReadTrigger.all.toSet()), isEmpty);
      // And every rule has something to offer.
      expect(ReadTrigger.all.toSet().difference(used), isEmpty);
    });
  });

  group('SnackPicker.forMoment', () {
    test('nothing without reads', () {
      expect(
        SnackPicker.forMoment(const [], const [ReadTrigger.noData], _now),
        isNull,
      );
    });

    test('the first trigger that has a read wins, and is named', () {
      final pick = SnackPicker.forMoment(_snacks, [
        ReadTrigger.overnightLow,
        ReadTrigger.overnightHigh,
        ReadTrigger.afterMealSpike,
      ], _now)!;
      expect(pick.snack.id, 'c');
      expect(pick.trigger, ReadTrigger.overnightHigh);
    });

    test('is the same all day, and rotates between days', () {
      const t = [ReadTrigger.afterMealSpike];
      final morning = SnackPicker.forMoment(
        _snacks,
        t,
        DateTime(2026, 11, 30, 0, 1),
      )!;
      final night = SnackPicker.forMoment(
        _snacks,
        t,
        DateTime(2026, 11, 30, 23, 59),
      )!;
      expect(morning.snack, night.snack);
      final next = SnackPicker.forMoment(
        _snacks,
        t,
        DateTime(2026, 12, 1, 12),
      )!;
      expect({morning.snack.id, next.snack.id}, {'a', 'b'});
    });

    test('a read opened on an earlier day is not offered again', () {
      const t = [ReadTrigger.overnightHigh, ReadTrigger.lowReading];
      final pick = SnackPicker.forMoment(
        _snacks,
        t,
        _now,
        readAt: {'c': DateTime(2026, 11, 29, 23)},
      )!;
      expect(pick.snack.id, 'd');
      expect(pick.trigger, ReadTrigger.lowReading);
    });

    test('a read opened today stays where it was offered', () {
      final pick = SnackPicker.forMoment(
        _snacks,
        const [ReadTrigger.overnightHigh],
        _now,
        readAt: {'c': DateTime(2026, 11, 30, 9)},
      )!;
      expect(pick.snack.id, 'c');
    });

    test('with no matching read the next unread one is offered', () {
      final readAt = {
        for (final id in ['a', 'b', 'c', 'd']) id: DateTime(2026, 11, 1),
      };
      final pick = SnackPicker.forMoment(
        _snacks,
        const [ReadTrigger.afterMealSpike],
        _now,
        readAt: readAt,
      )!;
      expect(pick.trigger, isNull);
      expect(['e', 'f'], contains(pick.snack.id));
      expect(
        SnackPicker.forMoment(
          _snacks,
          const [ReadTrigger.afterMealSpike],
          _now,
          readAt: readAt,
          fallback: false,
        ),
        isNull,
      );
    });

    test('nothing once everything was read', () {
      final readAt = {for (final s in _snacks) s.id: DateTime(2026, 11, 1)};
      expect(
        SnackPicker.forMoment(_snacks, const [], _now, readAt: readAt),
        isNull,
      );
    });
  });

  group('ReadSuggestionCubit', () {
    late InMemoryReadProgressStore reads;
    final clock = FakeClock(_now);

    ReadSuggestionCubit build({
      List<String> triggers = const [],
      bool fallback = true,
      ContentRepository? content,
    }) => ReadSuggestionCubit(
      content: content ?? InMemoryContentRepository(_snacks),
      reads: reads,
      clock: clock.call,
      triggers: triggers,
      fallback: fallback,
    );

    setUp(() {
      reads = InMemoryReadProgressStore();
      clock.set(_now);
    });

    test('offers the read for what the data shows, with why', () async {
      final c = build(triggers: const [ReadTrigger.overnightHigh]);
      expect(c.state, isNull);
      await _flush();
      expect(c.state!.snack.id, 'c');
      expect(c.state!.reason, snackTopicName(c.state!.snack.topics.first));
      expect(c.state!.read, isFalse);
      await c.close();
    });

    test('follows the triggers as the data changes', () async {
      final c = build(fallback: false);
      await _flush();
      expect(c.state, isNull);
      c.setTriggers(const [ReadTrigger.lowReading]);
      expect(c.state!.snack.id, 'd');
      expect(c.state!.reason, snackTopicName(c.state!.snack.topics.first));
      c.setTriggers(const []);
      expect(c.state, isNull);
      await c.close();
    });

    test('shows it as read once opened, and moves on the next day', () async {
      final c = build(triggers: const [ReadTrigger.overnightHigh]);
      await _flush();
      await reads.markRead('c', _now);
      await _flush();
      expect(c.state!.snack.id, 'c');
      expect(c.state!.read, isTrue);

      clock.set(DateTime(2026, 12, 1, 8));
      c.setTriggers(const [ReadTrigger.overnightHigh, ReadTrigger.lowReading]);
      expect(c.state!.snack.id, 'd');
      expect(c.state!.read, isFalse);
      await c.close();
    });

    test('without a matching read it offers the next unread one', () async {
      final c = build();
      await _flush();
      expect(c.state, isNotNull);
      expect(c.state!.reason, snackTopicName(c.state!.snack.topics.first));
      await c.close();
    });

    test('content that cannot be read offers nothing', () async {
      final c = build(content: _Failing());
      await _flush();
      expect(c.state, isNull);
      await c.close();
    });
  });

  group('SteadyGuide', () {
    // The rules of content/tool/validate_snacks.py, so Steady's own pages
    // read like the rest of the Library.
    final forbidden = RegExp(
      r'\b(cure[sd]?|treat(s|ed|ing|ment|ments)?|diagnos\w*|prescri\w*|'
      r'dos(e|es|ed|ing|age|ages)|miracle|detox\w*|guarantee\w*|bad|'
      r'cheat\w*|junk|clean eating|must|should|never|always)\b',
      caseSensitive: false,
    );
    final conditions = RegExp(
      r'\b(diabet\w*|prediabet\w*|type [12]|a1c|hba1c|insulin\w*|'
      r'hypoglyc\w*|hyperglyc\w*|disease\w*|patients?)\b',
      caseSensitive: false,
    );
    // A sentence may not open with a command, even after a leading
    // condition ("If you feel unwell, contact ...").
    final command = RegExp(
      r'^(?:(?:if|when|before|after|while|once|until|unless)\b[^.]*?,\s*)?'
      r'(add|agree|aim|ask|avoid|be|begin|bring|call|check|choose|compare|'
      r"consider|contact|cut|discuss|do|don't|drink|eat|fill|find|focus|"
      r'follow|get|give|go|keep|know|learn|let|limit|log|look|make|mention|'
      r'move|note|notice|pair|pick|plan|prepare|put|reach|read|record|'
      r'remember|schedule|see|seek|share|skip|speak|start|stop|swap|take|'
      r'talk|tell|think|track|try|use|wait|walk|watch|write)\b',
      caseSensitive: false,
    );
    Iterable<String> sentences(String s) => s
        .trim()
        .split(RegExp(r'(?<=[.!?:])\s+|\n\n'))
        .where((x) => x.isNotEmpty);
    int words(String s) => RegExp(r"[A-Za-z0-9'’./%-]+").allMatches(s).length;

    for (final g in SteadyGuide.values) {
      test('${g.name} follows the Learn writing rules', () {
        expect(g.title.length, lessThanOrEqualTo(50));
        expect(words(g.body), inInclusiveRange(35, 90));
        expect(words(g.takeaway), lessThanOrEqualTo(20));
        expect(g.sources, isNotEmpty);
        for (final s in g.sources) {
          expect(s.url, startsWith('https://'));
          expect(conditions.hasMatch(s.label), isFalse, reason: s.label);
        }
        for (final text in [g.title, g.body, g.takeaway]) {
          expect(forbidden.firstMatch(text)?.group(0), isNull, reason: text);
          expect(conditions.firstMatch(text)?.group(0), isNull, reason: text);
          for (final sentence in sentences(text)) {
            expect(command.hasMatch(sentence), isFalse, reason: sentence);
          }
        }
      });
    }
  });

  group('LibraryCubit', () {
    test('groups reads by first topic, known topics first', () async {
      final c = LibraryCubit(
        content: InMemoryContentRepository(_snacks),
        reads: InMemoryReadProgressStore(),
      );
      expect(c.state.loaded, isFalse);
      await c.load();
      await _flush();
      final s = c.state;
      expect(s.loaded, isTrue);
      expect(s.failed, isFalse);
      expect(s.sections.map((x) => x.name), [
        'Basics',
        'Food',
        'Sleep',
        'Lows',
        'unknown',
      ]);
      expect(s.sections[1].snacks.map((x) => x.id), ['a', 'b']);
      // Steady's own pages come first and count as reads.
      expect(s.guides, [SteadyGuide.about, SteadyGuide.methodology]);
      expect(s.total, 8);
      expect(s.readCount, 0);
      expect(s.progress, 0);
      expect(s.countText, '0 of 8');
      expect(s.progressText, '0 of 8 read');
      await c.close();
    });

    test('follows what has been read', () async {
      final reads = InMemoryReadProgressStore({'a': DateTime(2026, 11, 1)});
      final c = LibraryCubit(
        content: InMemoryContentRepository(_snacks),
        reads: reads,
      );
      await c.load();
      await _flush();
      expect(c.state.readCount, 1);
      expect(c.state.isRead(_snacks.first), isTrue);
      expect(c.state.isRead(_snacks[1]), isFalse);

      await reads.markRead('b', _now);
      await reads.markRead('gone', _now); // a read no longer in the content
      await _flush();
      expect(c.state.countText, '2 of 8');
      expect(c.state.progress, closeTo(1 / 4, 1e-9));

      await reads.markRead(SteadyGuide.about.readId, _now);
      await _flush();
      expect(c.state.isGuideRead(SteadyGuide.about), isTrue);
      expect(c.state.isGuideRead(SteadyGuide.methodology), isFalse);
      expect(c.state.countText, '3 of 8');

      for (final s in _snacks) {
        await reads.markRead(s.id, _now);
      }
      await reads.markRead(SteadyGuide.methodology.readId, _now);
      await _flush();
      expect(c.state.progress, 1);
      expect(c.state.progressText, 'All 8 read');
      await c.close();
    });

    test('empty and failing content', () async {
      final empty = LibraryCubit(
        content: InMemoryContentRepository(),
        reads: InMemoryReadProgressStore(),
      );
      await empty.load();
      await _flush();
      expect(empty.state.loaded, isTrue);
      expect(empty.state.total, 0);
      expect(empty.state.progress, 0);
      expect(empty.state.progressText, '0 of 0 read');
      await empty.close();

      final failing = LibraryCubit(
        content: _Failing(),
        reads: InMemoryReadProgressStore(),
      );
      await failing.load();
      expect(failing.state.failed, isTrue);
      await failing.close();
    });
  });

  group('InMemoryReadProgressStore', () {
    test('keeps the first time a read was opened', () async {
      final store = InMemoryReadProgressStore();
      final seen = <int>[];
      final sub = store.watch().listen((m) => seen.add(m.length));
      await store.markRead('a', DateTime(2026, 11, 29, 8));
      await store.markRead('a', DateTime(2026, 11, 30, 8));
      await _flush();
      expect(await store.read(), {'a': DateTime(2026, 11, 29, 8).toUtc()});
      expect(seen, [0, 1]);
      await sub.cancel();
    });
  });
}

final class _Failing implements ContentRepository {
  @override
  Future<List<Snack>> all() async => throw StateError('boom');
  @override
  Future<Snack?> byId(String id) async => null;
  @override
  Future<List<Snack>> byTopic(String topic) async => const [];
  @override
  Future<List<Snack>> byTrigger(String trigger) async => const [];
}
