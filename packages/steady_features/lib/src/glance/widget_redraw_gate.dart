import 'dart:convert';

import 'package:steady_core/steady_core.dart';

import '../sources/sources_cubit.dart';

/// Decides when a new snapshot asks the widgets to redraw, so that they
/// keep updating while the app is closed.
///
/// On iOS each widget has a daily refresh budget (Apple: typically 40 to
/// 70 redraws a day). Redraws asked for while the app is on screen are
/// free; every other one spends the budget, and once it is spent the
/// system ignores further redraws for hours, so the widgets stop
/// updating until the app is opened. Background wake-ups (new glucose in
/// the health store, including Steady's own saves, and background app
/// refresh) can come every few minutes, so redrawing on each one spent
/// the budget early in the day.
///
/// The rules:
///
/// - a snapshot whose content (all but its time and age words, see
///   [GlanceSnapshot.sameContentAs]) the widgets already show never
///   redraws them: their age words move on by themselves;
/// - in front, a new snapshot always redraws;
/// - in the background, at most one redraw every [backgroundGap]. A held
///   snapshot is still kept for the widgets, and the next wake-up after
///   the gap redraws with whatever is newest then.
///
/// What the widgets were last asked to show, and when the last background
/// redraw was, is kept in [store], because each background wake-up may
/// run in a new short-lived copy of the app.
final class WidgetRedrawGate {
  WidgetRedrawGate({
    required this.store,
    required this.clock,
    this.backgroundGap = defaultBackgroundGap,
  });

  /// Up to 48 background redraws a day: inside the budget, with room for
  /// the redraws the system makes on its own.
  static const defaultBackgroundGap = Duration(minutes: 30);

  static const _contentKey = 'widgetRedraw.content';
  static const _backgroundKey = 'widgetRedraw.backgroundAt';

  final SecretStore store;
  final Clock clock;
  final Duration backgroundGap;

  /// Whether publishing [snapshot] should redraw the widgets; with true
  /// the redraw is counted as done.
  Future<bool> allow(GlanceSnapshot snapshot, {required bool inFront}) async {
    final content = contentOf(snapshot);
    if (await _read(_contentKey) == content) return false;
    final now = clock().toUtc();
    if (!inFront) {
      final last = DateTime.tryParse(await _read(_backgroundKey) ?? '');
      // A clock set back makes [last] look ahead of now: allow then.
      if (last != null &&
          !last.isAfter(now) &&
          now.difference(last) < backgroundGap) {
        return false;
      }
      await _write(_backgroundKey, now.toIso8601String());
    }
    await _write(_contentKey, content);
    return true;
  }

  /// What the widgets show of [snapshot], as compared by [allow].
  static String contentOf(GlanceSnapshot snapshot) => jsonEncode(
    snapshot.toJson()
      ..remove('generatedAt')
      ..remove('moments'),
  );

  Future<String?> _read(String key) async {
    try {
      return await store.read(key);
    } on Object {
      return null;
    }
  }

  Future<void> _write(String key, String value) async {
    try {
      await store.write(key, value);
    } on Object {
      // Not kept: the next snapshot may redraw once more than needed.
    }
  }
}

/// A [GlancePublisher] that asks [inner] to redraw the widgets only when
/// [gate] allows it; every snapshot is still handed over, so the live
/// view and the widgets' stored snapshot stay current.
final class GatedGlancePublisher implements GlancePublisher {
  GatedGlancePublisher({
    required this.inner,
    required this.gate,
    required this.inFront,
    this.log,
  });

  final GlancePublisher inner;
  final WidgetRedrawGate gate;

  /// Whether the app is open on screen right now, as the system says.
  final Future<bool> Function() inFront;
  final DiagnosticsSink? log;

  @override
  Future<void> publish(GlanceSnapshot snapshot, {bool redraw = true}) async {
    final front = redraw && await inFront();
    final allowed = redraw && await gate.allow(snapshot, inFront: front);
    if (redraw && !front) {
      log?.add(
        'widgets',
        allowed
            ? 'background: widgets redrawn'
            : 'background: no redraw (unchanged or too soon)',
      );
    }
    await inner.publish(snapshot, redraw: allowed);
  }
}
