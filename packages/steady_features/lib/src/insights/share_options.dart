import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import '../copy/formats.dart';
import '../copy/templates.dart';
import '../report/report_cubit.dart';
import 'insights_view.dart';

/// One period the report can be shared for, worded for the share sheet.
@immutable
final class ShareOption {
  const ShareOption({
    required this.id,
    required this.title,
    required this.note,
    required this.dates,
    required this.period,
  });

  /// Stable name for keys: `fortnight` or `onScreen`.
  final String id;

  /// "Last 14 days" or the page's title, e.g. "Last week".
  final String title;

  /// One line on why to pick it.
  final String note;

  /// e.g. "17 Nov to today".
  final String dates;
  final TimeRange period;

  @override
  bool operator ==(Object other) =>
      other is ShareOption &&
      other.id == id &&
      other.title == title &&
      other.note == note &&
      other.dates == dates &&
      other.period == period;

  @override
  int get hashCode => Object.hash(id, title, note, dates, period);
}

/// What the share sheet offers for [view] at [now]: the last 14 days first
/// (the default, the window most glucose reports use), then the page on
/// screen. When the page is those same 14 days, only one is offered.
List<ShareOption> shareOptions(InsightsView view, DateTime now) {
  final f = Formats(unit: view.unit);
  final fortnight = lastFourteenDays(now);
  return [
    ShareOption(
      id: 'fortnight',
      title: Templates.shareFortnight,
      note: Templates.shareFortnightNote,
      dates: fill(Templates.insightsDatesSoFar, {
        'start': f.dayMonth(fortnight.start),
      }),
      period: fortnight,
    ),
    if (view.span != fortnight)
      ShareOption(
        id: 'onScreen',
        title: view.title,
        note: fill(Templates.shareOnScreenNote, {'dates': view.dates}),
        dates: view.dates,
        period: view.span,
      ),
  ];
}
