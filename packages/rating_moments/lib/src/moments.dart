import 'dart:async';

import 'policy.dart';
import 'record.dart';
import 'rules.dart';

/// Where the [RatingRecord] is kept, as one JSON string.
abstract interface class RatingStore {
  Future<String?> read();
  Future<void> write(String json);
}

/// Keeps the record in memory. For tests and previews.
final class InMemoryRatingStore implements RatingStore {
  InMemoryRatingStore([this.json]);

  String? json;

  @override
  Future<String?> read() async => json;

  @override
  Future<void> write(String json) async => this.json = json;
}

/// The rules plus their record: what the app talks to.
///
/// Calls run one after another, so a note and a check never race.
final class RatingMoments {
  RatingMoments({
    required this.store,
    required this.now,
    required this.version,
    RatingPolicy policy = const RatingPolicy(),
  }) : rules = RatingRules(policy);

  final RatingStore store;

  /// The current time. Injected so the rules can be tested.
  final DateTime Function() now;

  /// The running app's version, e.g. `26.12.2`.
  final String version;
  final RatingRules rules;

  RatingRecord? _record;
  DateTime? _firstSeenIfNew;
  Future<void> _queue = Future.value();

  Future<T> _serial<T>(Future<T> Function() work) {
    final done = _queue.then((_) => work());
    _queue = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }

  Future<RatingRecord> _load() async {
    final cached = _record;
    if (cached != null) return cached;
    var record = RatingRecord.decode(await store.read());
    if (record.firstSeen == null) {
      final now = this.now();
      final given = _firstSeenIfNew;
      record = record.copyWith(
        firstSeen: given != null && given.isBefore(now) ? given : now,
      );
      await store.write(record.encode());
    }
    return _record = record;
  }

  Future<void> _save(RatingRecord record) async {
    _record = record;
    await store.write(record.encode());
  }

  /// The record as it stands; starts it when missing. A new record's
  /// first-run date is [firstSeenIfNew] when given and earlier than now:
  /// an app that adds these rules in an update can pass when it was
  /// really first used, so the update does not restart the count.
  Future<RatingRecord> record({DateTime? firstSeenIfNew}) {
    _firstSeenIfNew ??= firstSeenIfNew;
    return _serial(_load);
  }

  /// Marks today as an active day.
  Future<void> noteActiveDay() => noteActiveDays([now()]);

  /// Marks the local days of [times] as active (see
  /// [RatingRules.withActiveDays]).
  Future<void> noteActiveDays(Iterable<DateTime> times) => _serial(() async {
    final record = await _load();
    final next = rules.withActiveDays(record, times, now());
    if (next.activeDays.length != record.activeDays.length ||
        !next.activeDays.every(record.activeDays.contains)) {
      await _save(next);
    }
  });

  /// Something went wrong or looked bad: no ask for a while.
  Future<void> noteTrouble() => _serial(() async {
    await _save((await _load()).copyWith(lastTrouble: now()));
  });

  /// Whether to ask now. See [RatingRules.check].
  Future<RatingVerdict> check({required bool calm, DateTime? openedAt}) =>
      _serial(
        () async => rules.check(
          await _load(),
          now(),
          version: version,
          calm: calm,
          openedAt: openedAt,
        ),
      );

  /// Records that the system prompt was requested now.
  Future<void> noteAsked() => _serial(() async {
    await _save(rules.withAsk(await _load(), now(), version));
  });

  /// How close the person is to counting as a regular.
  Future<RatingStanding> standing() =>
      _serial(() async => rules.standing(await _load(), now()));

  /// Test builds: treat the person as a regular, or stop doing so.
  Future<void> setForceQualified(bool on) => _serial(() async {
    await _save((await _load()).copyWith(forceQualified: on));
  });
}
