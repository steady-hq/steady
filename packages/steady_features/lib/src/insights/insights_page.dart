import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

/// How long one Insights page is. Weeks start on Monday; months are
/// calendar months; the long view is the thirteen weeks (91 days) that end
/// with the current week, so it lines up with the week-by-week bars.
enum InsightsPeriod {
  week('Week'),
  month('Month'),
  quarter('90 days');

  const InsightsPeriod(this.label);

  /// Segment label, e.g. "Week".
  final String label;

  /// Weeks in the long view.
  static const quarterWeeks = 13;
}

/// One page of Insights: a [period] and how many of them back from the
/// one that holds today (0 is the current one, still running).
@immutable
final class InsightsPage {
  const InsightsPage(this.period, [this.back = 0]) : assert(back >= 0);

  final InsightsPeriod period;
  final int back;

  /// True for the page that holds today.
  bool get isCurrent => back == 0;

  InsightsPage get earlier => InsightsPage(period, back + 1);

  /// Null on the current page: there is nothing later yet.
  InsightsPage? get later => back == 0 ? null : InsightsPage(period, back - 1);

  /// The page's whole span in local time, from its first midnight to the
  /// midnight after its last day. On the current page it ends after today.
  TimeRange fullSpanAt(DateTime now) {
    final today = startOfDay(now.toLocal());
    switch (period) {
      case InsightsPeriod.week:
        final monday = _addDays(today, -(today.weekday - 1) - 7 * back);
        return TimeRange(monday, _addDays(monday, 7));
      case InsightsPeriod.month:
        final first = DateTime(today.year, today.month - back);
        return TimeRange(first, DateTime(first.year, first.month + 1));
      case InsightsPeriod.quarter:
        const weeks = InsightsPeriod.quarterWeeks;
        final monday = _addDays(today, -(today.weekday - 1));
        final end = _addDays(monday, 7 - 7 * weeks * back);
        return TimeRange(_addDays(end, -7 * weeks), end);
    }
  }

  /// What the page shows: [fullSpanAt], cut at [now] on the current page.
  TimeRange spanAt(DateTime now) {
    final full = fullSpanAt(now);
    return full.end.isAfter(now) ? TimeRange(full.start, now) : full;
  }

  /// The whole period just before this page, for comparison: last week,
  /// last month or the 91 days before.
  TimeRange previousAt(DateTime now) => earlier.fullSpanAt(now);

  @override
  bool operator ==(Object other) =>
      other is InsightsPage && other.period == period && other.back == back;

  @override
  int get hashCode => Object.hash(period, back);

  @override
  String toString() => 'InsightsPage(${period.name}, $back)';
}

/// Local midnight [days] after [day], correct across daylight saving.
DateTime _addDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);
