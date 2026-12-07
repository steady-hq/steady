import 'dart:async';

import 'package:steady_core/steady_core.dart';

import '../sources/source_catalog.dart';
import '../sources/sources_cubit.dart';
import 'glance_feed.dart';

/// What the app does when the phone wakes it in the background because
/// the health store has new glucose: one sync of the active source, then
/// a fresh snapshot for the Home Screen and Lock Screen widgets.
///
/// It runs in a short-lived copy of the app with no screen, so it does
/// not wait for the usual start-up: it syncs once if the active source is
/// set up, and publishes either way so the widgets' age words start over
/// from what is stored.
final class WidgetRefresh {
  WidgetRefresh({
    required this.catalog,
    required this.settings,
    required this.readings,
    required this.syncState,
    required this.clock,
    required this.feed,
    this.log,
    this.statusWait = const Duration(seconds: 3),
  });

  final SourceCatalog catalog;
  final SettingsStore settings;
  final GlucoseRepository readings;
  final SyncStateStore syncState;
  final Clock clock;
  final GlanceFeed feed;
  final DiagnosticsSink? log;

  /// How long to wait for the active source to say whether it is set up.
  final Duration statusWait;

  /// Syncs and publishes. With [inFront] (the app is open on screen) a
  /// source that delivers live readings is not synced again: the open app
  /// already follows it, and the wake-up most likely came from Steady's
  /// own save to the health store.
  Future<void> run({bool inFront = false}) async {
    final active = (await settings.read()).activeSource;
    final source = catalog.byId(active)?.source;
    final followed = inFront && (source?.capabilities.live ?? false);
    if (followed) {
      log?.add('widgets', 'wake while open: ${source!.id} already followed');
    }
    if (source != null && !followed && await _ready(source)) {
      final r = await GlucoseSync(
        source: source,
        repository: readings,
        state: syncState,
        clock: clock,
      ).syncNow();
      log?.add(
        'widgets',
        r.ok
            ? 'background: ${source.id} fetched ${r.fetched} readings'
            : 'background: ${source.id} fetched ${r.fetched}, ${r.error}',
      );
    }
    await feed.update();
    await feed.idle;
  }

  Future<bool> _ready(GlucoseSource source) async {
    try {
      final status = await source.status
          .firstWhere((s) => s.state != SourceState.needsSetup)
          .timeout(statusWait);
      return status.state != SourceState.needsSetup;
    } on TimeoutException {
      log?.add('widgets', 'background: ${source.id} is not set up');
      return false;
    }
  }
}
