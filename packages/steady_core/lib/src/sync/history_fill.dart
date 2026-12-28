import 'dart:async';

import 'package:meta/meta.dart';

import '../clock.dart';
import '../model/source_id.dart';
import '../model/sync_state.dart';
import '../ports/glucose_source.dart';
import '../ports/repositories.dart';
import 'glucose_sync.dart';

/// What one [HistoryFill.run] did.
@immutable
final class HistoryFillResult {
  const HistoryFillResult({
    this.fetched = 0,
    this.reachedBack,
    this.finished = false,
    this.error,
  });

  /// How many readings the source returned (changed or not).
  final int fetched;

  /// How far back the fill has read, over all its runs.
  final DateTime? reachedBack;

  /// True when this run got to the source's oldest reading.
  final bool finished;

  /// Set when the source failed; the next run goes on from there.
  final Object? error;

  bool get ok => error == null;
}

/// Brings a source's whole history into the [GlucoseRepository], where
/// [GlucoseSync] only fetches the last two weeks and what is new.
///
/// It walks back from now to [GlucoseHistorySource.oldestTime] in
/// [window]-sized pieces, newest first, so the days most likely to be
/// looked at arrive first and stretches without readings do not end it.
/// Between pieces it waits [pause], which leaves the screens room to draw.
///
/// How far back it got is kept in the [SyncStateStore] under [stateId]
/// after each piece, so a closed app goes on where it stopped. Once
/// finished it asks at most once per [every] whether the source has
/// anything older by now (access to older data given later, a store still
/// restoring its own data) and reads just that.
final class HistoryFill {
  HistoryFill({
    required this.source,
    required this.repository,
    required this.state,
    required this.clock,
    this.window = const Duration(days: 14),
    this.pause = const Duration(milliseconds: 250),
    this.every = const Duration(days: 1),
  });

  final GlucoseHistorySource source;
  final GlucoseRepository repository;
  final SyncStateStore state;
  final Clock clock;
  final Duration window;
  final Duration pause;
  final Duration every;

  Future<HistoryFillResult?>? _running;
  var _stopped = false;

  /// Where the progress of [source] is kept: a [SyncState] of its own,
  /// whose cursor is the oldest time read and whose last success is when
  /// the oldest reading was last reached.
  static SourceId stateId(SourceId source) =>
      SourceId('${source.value}.history');

  /// Reads what is still missing. Returns null when nothing was due. Calls
  /// made while one runs share its result. Source failures do not throw.
  Future<HistoryFillResult?> run() =>
      _running ??= _run().whenComplete(() => _running = null);

  Future<HistoryFillResult?> _run() async {
    if (_stopped) return null;
    final id = stateId(source.id);
    final now = clock().toUtc();
    final before = await state.read(id);
    final last = before?.lastSuccess;
    if (last != null && now.difference(last) < every) return null;

    var reached = before?.cursor;
    var fetched = 0;
    try {
      final oldest = (await source.oldestTime())?.toUtc();
      // Nothing there, or reading is not allowed: ask again next time.
      if (oldest == null) return null;
      var end = reached ?? now;
      while (end.isAfter(oldest)) {
        if (_stopped) {
          return HistoryFillResult(fetched: fetched, reachedBack: reached);
        }
        final start = end.subtract(window);
        final readings = await source.fetch(start, end);
        fetched += readings.length;
        await repository.upsert(readings);
        reached = end = start;
        await state.write(SyncState(source: id, cursor: reached));
        if (end.isAfter(oldest)) await Future<void>.delayed(pause);
      }
      await state.write(
        SyncState(source: id, cursor: reached, lastSuccess: now),
      );
      return HistoryFillResult(
        fetched: fetched,
        reachedBack: reached,
        finished: true,
      );
    } on Exception catch (e) {
      await state.write(
        SyncState(source: id, cursor: reached, lastError: e.toString()),
      );
      return HistoryFillResult(
        fetched: fetched,
        reachedBack: reached,
        error: e,
      );
    }
  }

  /// Waits for a run under way.
  Future<void> get idle async => _running;

  /// Ends a run under way after its current piece; later runs do nothing.
  Future<void> stop() async {
    _stopped = true;
    await _running;
  }
}
