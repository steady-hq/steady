import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  // [now] is Monday 30 Nov 2026, 09:41.
  TimeRange span(InsightsPeriod p, [int back = 0]) =>
      InsightsPage(p, back).fullSpanAt(now);

  test('weeks start on Monday', () {
    expect(span(InsightsPeriod.week).start.toLocal(), DateTime(2026, 11, 30));
    expect(span(InsightsPeriod.week).end.toLocal(), DateTime(2026, 12, 7));
    expect(
      span(InsightsPeriod.week, 1).start.toLocal(),
      DateTime(2026, 11, 23),
    );
    // Mid-week, the week still starts on Monday.
    final thursday = DateTime(2026, 12, 3, 22);
    expect(
      const InsightsPage(InsightsPeriod.week)
          .fullSpanAt(thursday)
          .start
          .toLocal(),
      DateTime(2026, 11, 30),
    );
    // Sunday belongs to the week before.
    final sunday = DateTime(2026, 11, 29, 23);
    expect(
      const InsightsPage(InsightsPeriod.week)
          .fullSpanAt(sunday)
          .start
          .toLocal(),
      DateTime(2026, 11, 23),
    );
  });

  test('months are calendar months, across a year', () {
    expect(
      span(InsightsPeriod.month),
      TimeRange(DateTime(2026, 11), DateTime(2026, 12)),
    );
    expect(span(InsightsPeriod.month, 1).start.toLocal(), DateTime(2026, 10));
    expect(span(InsightsPeriod.month, 11).start.toLocal(), DateTime(2025, 12));
    expect(span(InsightsPeriod.month, 11).end.toLocal(), DateTime(2026));
  });

  test('90 days are thirteen weeks that end with this week', () {
    final q = span(InsightsPeriod.quarter);
    expect(q.start.toLocal(), DateTime(2026, 9, 7));
    expect(q.end.toLocal(), DateTime(2026, 12, 7));
    expect(span(InsightsPeriod.quarter, 1).end.toLocal(), DateTime(2026, 9, 7));
    expect(
      span(InsightsPeriod.quarter, 1).start.toLocal(),
      DateTime(2026, 6, 8),
    );
  });

  test('the current page is cut at now; earlier ones are whole', () {
    expect(
      const InsightsPage(InsightsPeriod.week).spanAt(now).end.toLocal(),
      now,
    );
    expect(
      const InsightsPage(InsightsPeriod.week, 1).spanAt(now),
      span(InsightsPeriod.week, 1),
    );
  });

  test('the period before is the whole one just before', () {
    expect(
      const InsightsPage(InsightsPeriod.week).previousAt(now),
      span(InsightsPeriod.week, 1),
    );
    expect(
      const InsightsPage(
        InsightsPeriod.month,
        2,
      ).previousAt(now).start.toLocal(),
      DateTime(2026, 8),
    );
  });

  test('arrows step one page; nothing is later than the current page', () {
    const page = InsightsPage(InsightsPeriod.month);
    expect(page.isCurrent, isTrue);
    expect(page.later, isNull);
    expect(page.earlier, const InsightsPage(InsightsPeriod.month, 1));
    expect(page.earlier.later, page);
  });
}
