import 'dart:async';

import 'package:steady_core/steady_core.dart';

import 'source_catalog.dart';
import 'sources_cubit.dart';

/// Runs a [GlucoseSync] for the primary source and one for the
/// [secondary] (Apple Health or Health Connect glucose).
///
/// The primary is the active source in the settings while it is on.
/// Switching sources stops the old sync and starts one for the new
/// source; turning the source off stops it. The secondary syncs whenever
/// it is connected, alongside a primary or with none. Each source keeps
/// its own sync cursor, and their readings meet in the repository, where
/// [GlucoseSeries.resolve] keeps the primary wherever both have one.
///
/// After each good sync of the secondary, a [HistoryFill] brings in the
/// rest of its history in the background, all the way back.
///
/// A source that becomes connected (after setup or a permission grant)
/// syncs at once.
final class ActiveSourceSync {
  ActiveSourceSync({
    required this.catalog,
    required this.settings,
    required this.readings,
    required this.syncState,
    required this.clock,
    this.secondary,
    this.log,
    this.every = const Duration(minutes: 5),
  });

  final SourceCatalog catalog;
  final SettingsStore settings;
  final GlucoseRepository readings;
  final SyncStateStore syncState;
  final Clock clock;

  /// The health store's glucose source, or null where there is none. When
  /// the active source is this one ("Apple Health as the source", from
  /// before it became secondary), there is no primary.
  final GlucoseSource? secondary;
  final DiagnosticsSink? log;

  /// How often to sync while running, or null for only on demand.
  final Duration? every;

  StreamSubscription<AppSettings>? _settingsSub;
  _Follower? _primary;
  _Follower? _secondary;
  HistoryFill? _history;
  var _filling = false;
  SourceId? _current;
  Future<void> _stopping = Future.value();

  /// Completes when the work triggered so far is done. For tests.
  Future<void> get idle async {
    await _stopping;
    await _primary?.idle;
    await _secondary?.idle;
    await _history?.idle;
  }

  void start() {
    final health = secondary;
    if (health is GlucoseHistorySource) {
      _history ??= HistoryFill(
        source: health,
        repository: readings,
        state: syncState,
        clock: clock,
      );
    }
    if (health != null) _secondary ??= _follow(health);
    _settingsSub ??= settings.watch().listen((s) => _choose(primaryOf(s)));
  }

  /// The source to follow as primary for [s]: the active source while it
  /// is on, unless it is the [secondary], which is followed anyway.
  SourceId? primaryOf(AppSettings s) {
    final active = s.activeSource;
    if (active == null || !s.activeSourceOn) return null;
    if (secondary != null && active == secondary!.id) return null;
    return active;
  }

  _Follower _follow(GlucoseSource source) => _Follower(
    source,
    GlucoseSync(
      source: source,
      repository: readings,
      state: syncState,
      clock: clock,
    ),
    every,
    _report,
  )..listen();

  void _choose(SourceId? id) {
    if (id == _current) return;
    _current = id;
    final old = _primary;
    _primary = null;
    if (old != null) {
      final stopped = old.stop();
      _stopping = _stopping.then((_) => stopped);
    }
    final source = catalog.byId(id)?.source;
    if (source == null) return;
    _primary = _follow(source);
  }

  void _report(SourceId id, SyncResult r) {
    log?.add(
      'sync',
      r.ok
          ? '$id: fetched ${r.fetched} readings'
          : '$id: fetched ${r.fetched}, ${r.error}',
    );
    if (r.ok && id == secondary?.id) unawaited(_fillHistory());
  }

  Future<void> _fillHistory() async {
    final fill = _history;
    // One run logs once, however many syncs finish while it goes on.
    if (fill == null || _filling) return;
    _filling = true;
    try {
      final r = await fill.run();
      if (r == null) return;
      final back = r.reachedBack?.toIso8601String().substring(0, 10);
      log?.add(
        'sync',
        '${secondary!.id}: history back to $back, ${r.fetched} readings'
            '${r.finished ? '' : ', to be continued'}'
            '${r.ok ? '' : ', ${r.error}'}',
      );
    } on Object catch (e) {
      log?.add('sync', '${secondary!.id}: history failed: $e');
    } finally {
      _filling = false;
    }
  }

  /// Syncs the primary and the secondary now, e.g. on app resume.
  Future<void> refresh() async {
    await Future.wait([?_primary?.refresh(), ?_secondary?.refresh()]);
  }

  /// Starts [id] over after it began reading someone else's glucose
  /// (another person a LibreLinkUp account follows): waits for work under
  /// way, deletes every stored reading from it, forgets its sync cursor
  /// and, while it is the primary, syncs it again from the start.
  Future<void> restart(SourceId id) async {
    await idle;
    final gone = await readings.deleteSource(id);
    await syncState.write(SyncState(source: id));
    log?.add('sync', '$id: restarted, $gone readings deleted');
    if (_current == id) await _primary?.refresh();
  }

  Future<void> stop() async {
    final sub = _settingsSub;
    _settingsSub = null;
    // Timers and live subscriptions end at once; awaits come after.
    final stopped = [?_primary?.stop(), ?_secondary?.stop(), ?_history?.stop()];
    _primary = null;
    _secondary = null;
    _history = null;
    _current = null;
    await sub?.cancel();
    await _stopping;
    await Future.wait(stopped);
  }
}

/// Follows one source: starts its sync when it is connected, and syncs
/// again each time it connects anew.
final class _Follower {
  _Follower(this.source, this.sync, this.every, this.report);

  final GlucoseSource source;
  final GlucoseSync sync;
  final Duration? every;
  final void Function(SourceId id, SyncResult r) report;

  StreamSubscription<SourceStatus>? _status;
  var _started = false;
  var _stopped = false;
  Future<void> _pending = Future.value();

  void listen() {
    _status = source.status.listen((s) {
      if (s.state != SourceState.connected || _stopped) return;
      _pending = _pending.then((_) async {
        if (_stopped) return;
        final result = _started
            ? await sync.syncNow()
            : await sync.start(every: every);
        _started = true;
        report(source.id, result);
      });
    });
  }

  Future<void> refresh() {
    if (!_started || _stopped) return _pending;
    return _pending = _pending.then((_) async {
      if (_stopped) return;
      report(source.id, await sync.syncNow());
    });
  }

  Future<void> get idle async {
    await _pending;
    await sync.idle;
  }

  /// Ends the sync's timer and live subscription at once, then waits for
  /// work under way.
  Future<void> stop() async {
    _stopped = true;
    final stopped = sync.stop();
    await _status?.cancel();
    await _pending;
    await stopped;
  }
}
