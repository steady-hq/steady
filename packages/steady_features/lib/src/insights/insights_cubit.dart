import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import 'insights_inputs.dart';
import 'insights_page.dart';
import 'insights_view.dart';

@immutable
final class InsightsState {
  const InsightsState({required this.page, this.view});

  final InsightsPage page;

  /// Null until the first computation for [page] is done.
  final InsightsView? view;

  InsightsPeriod get period => page.period;

  bool get loading => view == null || view!.page != page;

  @override
  bool operator ==(Object other) =>
      other is InsightsState && other.page == page && other.view == view;

  @override
  int get hashCode => Object.hash(page, view);
}

/// The Insights tab: picks a page (a week, month or 90 days, stepped back
/// with arrows), reads its data and turns it into an [InsightsView].
/// Recomputes when readings, logs or settings change.
final class InsightsCubit extends Cubit<InsightsState> {
  InsightsCubit({
    required this.inputs,
    InsightsPeriod initial = InsightsPeriod.week,
    this.use24h = true,
  }) : super(InsightsState(page: InsightsPage(initial)));

  final InsightsInputs inputs;
  final bool use24h;
  StreamSubscription<void>? _sub;
  int _generation = 0;

  /// Some patterns compare the last 14 days, so at least this much before
  /// the page's end is read whatever the period.
  static const minimumSpan = Duration(days: 15);

  /// Starts watching for changes and computes the first view.
  Future<void> start() {
    _sub ??= inputs.changes().listen((_) => refresh());
    return refresh();
  }

  /// Switches to the current page of [period].
  Future<void> select(InsightsPeriod period) => open(InsightsPage(period));

  /// One page back.
  Future<void> earlier() => open(state.page.earlier);

  /// One page forward; nothing on the current page.
  Future<void> later() {
    final later = state.page.later;
    return later == null ? Future.value() : open(later);
  }

  /// Shows [page], e.g. a week tapped on the long view.
  Future<void> open(InsightsPage page) {
    if (page == state.page) return Future.value();
    emit(InsightsState(page: page, view: state.view));
    return refresh();
  }

  /// Reads and computes again for the current page.
  Future<void> refresh() async {
    final generation = ++_generation;
    final page = state.page;
    final now = inputs.clock();
    final data = await inputs.load(loadSpan(page, now));
    if (isClosed || generation != _generation) return;
    final view = InsightsView.compute(
      series: data.series,
      page: page,
      now: now,
      settings: data.settings,
      meals: data.meals,
      activities: data.activities,
      samples: data.samples,
      use24h: use24h,
    );
    emit(InsightsState(page: page, view: view));
  }

  /// What [page] needs read: the period before it through the page's end,
  /// and at least [minimumSpan] before that end.
  @visibleForTesting
  static TimeRange loadSpan(InsightsPage page, DateTime now) {
    final end = page.spanAt(now).end;
    var start = page.previousAt(now).start;
    final floor = end.subtract(minimumSpan);
    if (floor.isBefore(start)) start = floor;
    return TimeRange(start, end);
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
