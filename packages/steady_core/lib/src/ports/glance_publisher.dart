import '../model/glance_snapshot.dart';

/// Sends the latest snapshot to the watch app and home-screen widgets.
abstract interface class GlancePublisher {
  /// Keeps [snapshot] for the widgets and the live view. With [redraw]
  /// false the widgets are not asked to redraw now: on iOS every redraw
  /// asked for while the app is not on screen spends the widgets' daily
  /// refresh budget, and once it is spent the system ignores them for
  /// hours. The widgets show the kept snapshot at their next redraw.
  Future<void> publish(GlanceSnapshot snapshot, {bool redraw = true});
}

/// Used until the watch and widgets exist.
final class NoopGlancePublisher implements GlancePublisher {
  const NoopGlancePublisher();

  @override
  Future<void> publish(GlanceSnapshot snapshot, {bool redraw = true}) async {}
}
