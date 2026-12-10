import 'policy.dart';
import 'record.dart';

/// Why a rating ask is not made now. Listed in the order they are checked.
enum RatingBlock {
  /// The app is showing something that makes this a bad moment.
  notCalm,

  /// The app came to the front only a moment ago.
  justOpened,

  /// Something went wrong or looked bad a short while ago.
  recentTrouble,

  /// The app first ran less than [RatingPolicy.minAge] ago.
  tooNew,

  /// Not enough active days lately.
  tooFewDays,

  /// Already asked in this app version.
  askedThisVersion,

  /// Asked too recently.
  cooldown,

  /// Asked [RatingPolicy.maxPerYear] times in the last 365 days.
  yearlyCap,
}

/// Whether the person counts as a regular, and how close they are.
final class RatingStanding {
  const RatingStanding({
    required this.activeDays,
    required this.neededDays,
    required this.windowDays,
    required this.oldEnough,
    required this.forced,
  });

  /// Active days within the last [windowDays].
  final int activeDays;
  final int neededDays;
  final int windowDays;

  /// Whether the app first ran long enough ago.
  final bool oldEnough;

  /// Treated as a regular by the test-build switch, which also asks at
  /// every moment (see [RatingRules.check]).
  final bool forced;

  bool get qualified => forced || (oldEnough && activeDays >= neededDays);
}

/// The answer to "may the app ask for a rating now?".
final class RatingVerdict {
  const RatingVerdict.ask() : block = null;
  const RatingVerdict.wait(RatingBlock this.block);

  /// Why not, or null when the ask may be made.
  final RatingBlock? block;

  bool get ask => block == null;

  @override
  String toString() => ask ? 'ask' : 'wait (${block!.name})';
}

/// The rules themselves: pure functions of the record and the time.
final class RatingRules {
  const RatingRules([this.policy = const RatingPolicy()]);

  final RatingPolicy policy;

  RatingStanding standing(RatingRecord record, DateTime now) {
    final recent = recentDays(now, policy.windowDays).toSet();
    final first = record.firstSeen;
    return RatingStanding(
      activeDays: record.activeDays.where(recent.contains).length,
      neededDays: policy.minActiveDays,
      windowDays: policy.windowDays,
      oldEnough:
          first != null &&
          !now.difference(first).isNegative &&
          now.difference(first) >= policy.minAge,
      forced: record.forceQualified,
    );
  }

  /// Whether to ask now. [calm] is the app's own judgement of the moment;
  /// [openedAt] is when the app last came to the front.
  RatingVerdict check(
    RatingRecord record,
    DateTime now, {
    required String version,
    required bool calm,
    DateTime? openedAt,
  }) {
    if (openedAt == null || now.difference(openedAt) < policy.settleAfterOpen) {
      return const RatingVerdict.wait(RatingBlock.justOpened);
    }
    final standing = this.standing(record, now);
    // The test-build switch asks at every moment, so the moments themselves
    // can be tried: only the settle time after opening still applies.
    if (standing.forced) return const RatingVerdict.ask();
    if (!calm) return const RatingVerdict.wait(RatingBlock.notCalm);
    final trouble = record.lastTrouble;
    if (trouble != null && now.difference(trouble) < policy.quietAfterTrouble) {
      return const RatingVerdict.wait(RatingBlock.recentTrouble);
    }
    if (!standing.oldEnough) {
      return const RatingVerdict.wait(RatingBlock.tooNew);
    }
    if (standing.activeDays < standing.neededDays) {
      return const RatingVerdict.wait(RatingBlock.tooFewDays);
    }
    if (record.asks.any((a) => a.version == version)) {
      return const RatingVerdict.wait(RatingBlock.askedThisVersion);
    }
    final last = record.lastAsk;
    if (last != null && now.difference(last.at) < policy.cooldown) {
      return const RatingVerdict.wait(RatingBlock.cooldown);
    }
    final yearAgo = now.subtract(const Duration(days: 365));
    if (record.asks.where((a) => a.at.isAfter(yearAgo)).length >=
        policy.maxPerYear) {
      return const RatingVerdict.wait(RatingBlock.yearlyCap);
    }
    return const RatingVerdict.ask();
  }

  /// [record] with [now]'s local day marked active, and days older than
  /// [RatingPolicy.keepDays] dropped.
  RatingRecord withActiveDay(RatingRecord record, DateTime now) =>
      withActiveDays(record, [now], now);

  /// [record] with the local days of [times] marked active. Days before
  /// the first run, after [now] or older than [RatingPolicy.keepDays] are
  /// left out (and dropped).
  RatingRecord withActiveDays(
    RatingRecord record,
    Iterable<DateTime> times,
    DateTime now,
  ) {
    final keep = recentDays(now, policy.keepDays).toSet();
    final first = record.firstSeen;
    final since = first == null ? null : dayKey(first);
    bool counts(String day) =>
        keep.contains(day) && (since == null || day.compareTo(since) >= 0);
    return record.copyWith(
      activeDays: {
        ...record.activeDays.where(keep.contains),
        ...times.map(dayKey).where(counts),
      },
    );
  }

  /// [record] with an ask at [now] in [version]; asks older than a year
  /// are dropped.
  RatingRecord withAsk(RatingRecord record, DateTime now, String version) {
    final yearAgo = now.subtract(const Duration(days: 365));
    return record.copyWith(
      asks: [
        ...record.asks.where((a) => a.at.isAfter(yearAgo)),
        RatingAsk(now, version),
      ],
    );
  }
}
