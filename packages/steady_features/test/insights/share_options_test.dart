import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  InsightsView view(InsightsPage page) =>
      InsightsView.compute(series: days(14), page: page, now: now);

  test('last 14 days comes first, then the page on screen', () {
    final options = shareOptions(
      view(const InsightsPage(InsightsPeriod.week, 1)),
      now,
    );
    expect(options.map((o) => o.id), ['fortnight', 'onScreen']);
    final fortnight = options.first;
    expect(fortnight.title, 'Last 14 days');
    expect(fortnight.note, 'The period most glucose reports use');
    expect(fortnight.dates, '17 Nov to today');
    expect(fortnight.period, lastFourteenDays(now));
    final page = options.last;
    expect(page.title, 'Last week');
    expect(page.note, 'What Insights shows now, 23 Nov to 29 Nov');
    expect(page.period.start, DateTime(2026, 11, 23).toUtc());
    expect(page.period.end, DateTime(2026, 11, 30).toUtc());
  });

  test('the current page is shared up to now', () {
    final page = shareOptions(
      view(const InsightsPage(InsightsPeriod.month)),
      now,
    ).last;
    expect(page.title, 'November');
    expect(page.period.end, now.toUtc());
  });

  test('no forbidden wording', () {
    for (final o in shareOptions(
      view(const InsightsPage(InsightsPeriod.quarter)),
      now,
    )) {
      for (final s in [o.title, o.note, o.dates]) {
        expect(findForbiddenWording(s), isEmpty, reason: s);
      }
    }
  });
}
