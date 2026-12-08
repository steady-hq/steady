/// The thresholds that decide who is asked for a rating, and how often.
final class RatingPolicy {
  const RatingPolicy({
    this.minAge = const Duration(days: 14),
    this.windowDays = 14,
    this.minActiveDays = 8,
    this.cooldown = const Duration(days: 120),
    this.maxPerYear = 2,
    this.quietAfterTrouble = const Duration(hours: 24),
    this.settleAfterOpen = const Duration(seconds: 10),
    this.keepDays = 30,
  }) : assert(windowDays > 0),
       assert(minActiveDays <= windowDays),
       assert(keepDays >= windowDays);

  /// How long ago the app must have first run on this device.
  final Duration minAge;

  /// The recent local days that count, today included.
  final int windowDays;

  /// Active days needed within the last [windowDays].
  final int minActiveDays;

  /// The least time between two asks.
  final Duration cooldown;

  /// The most asks in any 365 days. Apple shows its prompt at most three
  /// times a year, so two keeps one spare.
  final int maxPerYear;

  /// No ask for this long after something went wrong or looked bad.
  final Duration quietAfterTrouble;

  /// No ask this soon after the app came to the front.
  final Duration settleAfterOpen;

  /// Active days older than this are forgotten.
  final int keepDays;
}
