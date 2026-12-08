import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:rating_moments/rating_moments.dart';
import 'package:steady_core/steady_core.dart';

import '../sources/sources_cubit.dart';

export 'package:rating_moments/rating_moments.dart'
    show
        InMemoryRatingStore,
        RatingBlock,
        RatingMoments,
        RatingPolicy,
        RatingRecord,
        RatingStanding,
        RatingStore,
        dayKey;

/// Shows the system's own rating prompt, or opens the store's
/// write-a-review page. Implemented in the app.
abstract interface class ReviewAsker {
  /// Asks the system to show its rating prompt. The system may show
  /// nothing, and never says whether it did.
  Future<void> ask();

  /// Opens the store page where the person can rate and review.
  Future<void> openReviewPage();
}

/// Records nothing and asks nothing. For tests.
final class FakeReviewAsker implements ReviewAsker {
  int asks = 0;
  int pages = 0;

  @override
  Future<void> ask() async => asks++;

  @override
  Future<void> openReviewPage() async => pages++;
}

/// Words for the rating rows in Settings.
abstract final class RatingCopy {
  static const rateRow = 'Rate Steady on the App Store';

  /// The test-build row and its switch.
  static const statusRow = 'Rating prompt';
  static const forceRow = 'Treat me as a regular';
  static const testFooter =
      'A regular has had readings in Steady on 8 of the last 14 days. '
      'Regulars are asked after sharing a report or on leaving Insights, '
      'at most once per version.';

  /// The note a test build shows where the store build asks: TestFlight
  /// never shows the system prompt.
  static const testNoticeTitle = 'Rating prompt';
  static const testNotice =
      'A store build would ask for a rating now. TestFlight never shows '
      "Apple's prompt.";

  static String status(RatingStanding s) => s.forced
      ? 'Regular (switch on)'
      : '${s.activeDays} of ${s.neededDays} days'
            '${s.oldEnough ? '' : ', under 2 weeks'}';
}

/// Feeds Steady's signals into [RatingMoments] and asks at the two good
/// moments: just after a report was shared, and on leaving Insights.
///
/// * An active day is a day with readings from the person's own source
///   (not the demo) stored in Steady, whether they were looked at in the
///   app, on a widget, the Watch or the Live Activity. Days before the
///   first run count only for someone who was already set up when the
///   rules arrived, so an update does not restart the count.
/// * Trouble is a latest reading outside the target range, seen while the
///   app was in front; it holds asks back for a day.
/// * A moment is calm when onboarding is done, the source is not the demo,
///   and the latest reading is under an hour old and in range.
/// * Closing the app while on Insights counts as leaving it: the ask
///   comes at the next tab change after the app is back.
final class RatingPrompter {
  RatingPrompter({
    required this.moments,
    required this.readings,
    required this.settings,
    required this.clock,
    required this.asker,
    this.afterShare = const Duration(seconds: 2),
    this.minInsightsStay = const Duration(seconds: 5),
    this.freshFor = const Duration(hours: 1),
    this.log,
  });

  /// The tab id of Insights, as [tabShown] gets it.
  static const insightsTab = 'insights';

  final RatingMoments moments;
  final GlucoseRepository readings;
  final SettingsStore settings;
  final Clock clock;
  final ReviewAsker asker;

  /// The pause after the share sheet closes, so the prompt does not land
  /// on top of it.
  final Duration afterShare;

  /// The least time on Insights before leaving it counts as a moment.
  final Duration minInsightsStay;

  /// How old the latest reading may be for a calm moment.
  final Duration freshFor;
  final DiagnosticsSink? log;

  DateTime? _openedAt;
  String? _tab;
  DateTime? _onInsightsSince;
  bool _owed = false;
  bool _started = false;
  StreamSubscription<TimeRange>? _changes;

  bool get inFront => _openedAt != null;

  /// Starts the record (once) and follows new readings, also while the
  /// app is in the background.
  Future<void> start() async {
    _changes ??= readings.changes.listen((_) => unawaited(look()));
    await look();
  }

  /// The app came to the front (launch or resume).
  Future<void> opened() {
    final now = clock();
    _openedAt = now;
    if (_tab == insightsTab) _onInsightsSince = now;
    return start();
  }

  /// The app went to the background. Leaving from Insights after a real
  /// look is owed a moment at the next tab change.
  void closed() {
    final since = _onInsightsSince;
    if (since != null && clock().difference(since) >= minInsightsStay) {
      _owed = true;
    }
    _onInsightsSince = null;
    _openedAt = null;
  }

  /// [tab] is now the shown tab (its id, e.g. `home` or `insights`).
  /// Leaving Insights, or any tab change owed one, is a moment; returns
  /// whether it asked.
  Future<bool> tabShown(String tab) async {
    final previous = _tab;
    _tab = tab;
    if (previous == tab) return false;
    final now = clock();
    final since = _onInsightsSince;
    _onInsightsSince = tab == insightsTab ? now : null;
    final stayed = previous == insightsTab && since != null
        ? now.difference(since)
        : Duration.zero;
    if (stayed < minInsightsStay && !_owed) return false;
    _owed = false;
    return _maybeAsk(stayed > Duration.zero ? 'left Insights' : 'reopened');
  }

  /// Counts the active days and notes trouble seen now.
  Future<void> look() async {
    try {
      final now = clock();
      final s = await settings.read();
      await _ensureRecord(s);
      final source = s.activeSource;
      if (source == null || source == SourceId.demo) return;
      final today = now.toLocal();
      final from = DateTime(today.year, today.month, today.day - 13);
      final own = await readings.raw(
        from,
        now.add(const Duration(minutes: 1)),
        source: source,
      );
      await moments.noteActiveDays(own.map((r) => r.time));
      if (!inFront) return;
      final latest = await readings.latest();
      if (latest != null &&
          _fresh(latest, now) &&
          s.targetRange.classify(latest.mgdl) != GlucoseBand.inRange) {
        await moments.noteTrouble();
      }
    } on Object catch (e) {
      log?.add('rating', 'could not note use: $e');
    }
  }

  /// The first call starts the record: someone already set up when the
  /// rules arrive counts from their oldest reading.
  Future<void> _ensureRecord(AppSettings s) async {
    if (_started) return;
    _started = true;
    await moments.record(
      firstSeenIfNew: s.onboardingComplete && s.activeSource != SourceId.demo
          ? await readings.earliestTime()
          : null,
    );
  }

  /// Something went wrong on screen (a failed sync or share).
  Future<void> troubleShown() => moments.noteTrouble();

  /// A report was just shared. Asks after [afterShare] when the moment
  /// allows; returns whether it asked.
  Future<bool> reportShared() => _maybeAsk('report shared', wait: afterShare);

  /// Asks when the moment allows. [wait] passes between the decision and
  /// the prompt, so a person who is not asked sees no delay at all.
  Future<bool> _maybeAsk(String moment, {Duration wait = Duration.zero}) async {
    try {
      if (!inFront) return false;
      await _ensureRecord(await settings.read());
      final verdict = await moments.check(
        calm: await _calm(),
        openedAt: _openedAt,
      );
      if (!verdict.ask) return false;
      if (wait > Duration.zero) {
        await Future<void>.delayed(wait);
        if (!inFront) return false;
      }
      await moments.noteAsked();
      log?.add('rating', 'asked for a rating ($moment)');
      await asker.ask();
      return true;
    } on Object catch (e) {
      log?.add('rating', 'could not ask: $e');
      return false;
    }
  }

  Future<bool> _calm() async {
    final s = await settings.read();
    if (!s.onboardingComplete) return false;
    if (s.activeSource == null || s.activeSource == SourceId.demo) {
      return false;
    }
    final latest = await readings.latest();
    if (latest == null || !_fresh(latest, clock())) return false;
    return s.targetRange.classify(latest.mgdl) == GlucoseBand.inRange;
  }

  bool _fresh(GlucoseReading r, DateTime now) =>
      now.difference(r.time) <= freshFor;

  Future<void> dispose() async {
    await _changes?.cancel();
    _changes = null;
  }
}

/// The test-build row: how close this phone is to being asked, and the
/// switch that treats the person as a regular.
final class RatingStatusCubit extends Cubit<RatingStanding?> {
  RatingStatusCubit(this.moments) : super(null);

  final RatingMoments moments;

  Future<void> load() async {
    final s = await moments.standing();
    if (!isClosed) emit(s);
  }

  Future<void> setForced(bool on) async {
    await moments.setForceQualified(on);
    await load();
  }
}
