import 'dart:math' as math;

/// The simulated glucose curve: a pure function of the seed and the time,
/// so any window can be produced again, identically, at any moment.
///
/// A day has a gentle daily rhythm, a small early-morning rise and three
/// meals plus an occasional snack. Meal times and sizes vary from day to
/// day with the seed.
final class DemoModel {
  const DemoModel({this.seed = 1, this.utcOffset = Duration.zero});

  final int seed;

  /// Offset of the simulated person's wall clock from UTC, so meals land
  /// at local meal times.
  final Duration utcOffset;

  static const _minuteMs = 60000;
  static const _dayMinutes = 1440;

  /// mg/dL at [time], rounded to a whole number like a sensor reports.
  double valueAt(DateTime time) {
    final localMinute =
        (time.millisecondsSinceEpoch + utcOffset.inMilliseconds) ~/ _minuteMs;
    final day = (localMinute / _dayMinutes).floor();
    final minuteOfDay = localMinute - day * _dayMinutes;

    var value = 104.0 + 6 * (_unit(day, 0) - 0.5);
    // Daily rhythm, lowest in the small hours.
    value += 5 * math.sin((minuteOfDay - 9 * 60) * 2 * math.pi / _dayMinutes);
    // Early-morning rise between about 4 and 8.
    value += 10 * _bump((minuteOfDay - 6 * 60) / 120);
    // Meals of today and yesterday (a late dinner carries past midnight).
    for (final d in [day - 1, day]) {
      final sinceDayStart = (localMinute - d * _dayMinutes).toDouble();
      for (var meal = 0; meal < 4; meal++) {
        final at = _mealMinute(d, meal);
        if (at == null) continue;
        value +=
            _mealSize(d, meal) * _response(sinceDayStart - at, _peak(d, meal));
      }
    }
    // Slow wander plus a little sensor noise.
    value += 4 * math.sin(localMinute / 37.0 + seed);
    value += 3 * (_unit(localMinute, 99) - 0.5);
    return value.clamp(55, 320).roundToDouble();
  }

  /// Meal starts of local day [day] (whole days since the epoch on the
  /// simulated wall clock), as minutes after local midnight by meal index:
  /// 0 breakfast, 1 lunch, 2 dinner, 3 the snack on days that have one.
  Map<int, double> mealsOn(int day) => {
    for (var meal = 0; meal < 4; meal++) meal: ?_mealMinute(day, meal),
  };

  /// Minute of the local day of meal [index], or null when the snack is
  /// skipped that day.
  /// The night that ends on the morning of local day [day], as the
  /// stretches asleep in minutes after that day's local midnight (bedtime
  /// is negative, the evening before), oldest first. The short awake
  /// spells in between are left out, the way Apple Health and Health
  /// Connect write a night.
  ///
  /// Bedtime falls between about 22:45 and 23:45, waking between 6:00
  /// and 7:00 (before breakfast), with up to two brief awakenings.
  List<(double, double)> sleepBefore(int day) {
    final bed = -75 + 60 * _unit(day, 30);
    final wake = 6 * 60 + 60 * _unit(day, 31);
    final wakings = (_unit(day, 32) * 3).floor();
    final out = <(double, double)>[];
    var start = bed;
    for (var i = 1; i <= wakings; i++) {
      // Spread the awakenings through the night, each 5 to 20 minutes.
      final at =
          bed +
          (wake - bed) *
              (i / (wakings + 1) + 0.08 * (_unit(day, 33 + i) - 0.5));
      final awake = 5 + 15 * _unit(day, 36 + i);
      out.add((start, at));
      start = at + awake;
    }
    out.add((start, wake));
    return out;
  }

  double? _mealMinute(int day, int index) => switch (index) {
    0 => 7 * 60 + 15 + 60 * _unit(day, 1),
    1 => 12 * 60 + 60 * _unit(day, 2),
    2 => 18 * 60 + 30 + 75 * _unit(day, 3),
    _ => _unit(day, 4) < 0.5 ? 15 * 60 + 90 * _unit(day, 5) : null,
  };

  double _mealSize(int day, int index) => switch (index) {
    0 => 30 + 45 * _unit(day, 11),
    1 => 35 + 55 * _unit(day, 12),
    2 => 40 + 70 * _unit(day, 13),
    _ => 15 + 25 * _unit(day, 14),
  };

  double _peak(int day, int index) => 40 + 35 * _unit(day, 20 + index);

  /// Shape of a meal response [t] minutes after eating: 0 before, 1 at
  /// [peak] minutes, fading to nothing over the following hours.
  static double _response(double t, double peak) {
    if (t <= 0) return 0;
    final x = t / peak;
    return x * math.exp(1 - x);
  }

  static double _bump(double x) => math.exp(-x * x);

  /// A repeatable number in [0, 1) for this seed, [n] and [salt].
  double _unit(int n, int salt) {
    var h = (seed * 0x9E3779B1) ^ (n * 0x85EBCA6B) ^ (salt * 0xC2B2AE35);
    h &= 0xFFFFFFFF;
    h ^= h >> 16;
    h = (h * 0x7FEB352D) & 0xFFFFFFFF;
    h ^= h >> 15;
    h = (h * 0x846CA68B) & 0xFFFFFFFF;
    h ^= h >> 16;
    return h / 0x100000000;
  }
}
