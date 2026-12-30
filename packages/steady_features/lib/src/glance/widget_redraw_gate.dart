import 'dart:convert';

import 'package:steady_core/steady_core.dart';

import '../sources/sources_cubit.dart';

/// Why [WidgetRedrawGate] did or did not redraw the widgets.
enum RedrawReason {
  /// The app is on screen: redraws are free.
  inFront('app open'),

  /// Nothing was drawn yet, or the snapshot has no reading on one side.
  firstOrMissing('first or no reading'),

  /// The reading is in another range band (another colour).
  colourChange('colour change'),

  /// The reading moved by at least the current step.
  bigMove('big move'),

  /// The drawn reading is old and the value changed.
  gettingOld('getting old'),

  /// The widgets already show this content.
  unchanged('unchanged'),

  /// A change too small to spend a background redraw on.
  smallChange('small change');

  const RedrawReason(this.label);
  final String label;

  bool get redraws => switch (this) {
    unchanged || smallChange => false,
    _ => true,
  };
}

/// Decides when a new snapshot asks the widgets to redraw, so that the
/// few redraws iOS allows while the app is closed go to the changes that
/// matter most.
///
/// On iOS a widget's background redraws come from a budget the system
/// works out from how often the widget is seen; on a device log it was
/// about 8 a day, refilled slowly. Redraws while the app is on screen are
/// free, and a request the system refuses costs nothing. The Live
/// Activity is not limited and updates on every wake-up regardless.
///
/// The rules:
///
/// - a snapshot whose content (all but its time and age words) the
///   widgets already show never redraws them: their age words move on by
///   themselves;
/// - in front, a new snapshot always redraws;
/// - in the background, compared with what the widgets show now, it
///   redraws on a range band change, on a move of at least the step
///   ([stepFor], which grows with the background redraws of the last 24
///   hours), or when the shown reading is older than [oldAfter] and the
///   value changed. Anything else is kept for the widgets without a
///   redraw.
///
/// What the widgets were last asked to show, and when the background
/// redraws were, is kept in [store], because each background wake-up may
/// run in a new short-lived copy of the app.
final class WidgetRedrawGate {
  WidgetRedrawGate({required this.store, required this.clock});

  /// Background redraws of the last 24 hours up to which [smallStep]
  /// applies (exclusive).
  static const relaxedUntil = 6;

  /// Background redraws of the last 24 hours from which only a band
  /// change or an old reading redraws.
  static const savingFrom = 10;

  /// The step while few redraws were used, in mg/dL.
  static const smallStep = 20.0;

  /// The step once [relaxedUntil] redraws were used, in mg/dL.
  static const largeStep = 35.0;

  /// From this age of the shown reading, any change redraws.
  static const oldAfter = Duration(hours: 2);

  static const _contentKey = 'widgetRedraw.content';
  static const _drawnKey = 'widgetRedraw.drawn';
  static const _timesKey = 'widgetRedraw.backgroundTimes';

  final SecretStore store;
  final Clock clock;

  /// The step a background change must reach, in mg/dL, after [used]
  /// background redraws in the last 24 hours; null when no step is enough.
  static double? stepFor(int used) => used < relaxedUntil
      ? smallStep
      : used < savingFrom
      ? largeStep
      : null;

  /// Whether publishing [snapshot] should redraw the widgets; with true
  /// the redraw is counted as done.
  Future<bool> allow(GlanceSnapshot snapshot, {required bool inFront}) async =>
      (await decide(snapshot, inFront: inFront)).redraws;

  /// Like [allow], with the reason.
  Future<RedrawReason> decide(
    GlanceSnapshot snapshot, {
    required bool inFront,
  }) async {
    final content = contentOf(snapshot);
    if (await _read(_contentKey) == content) return RedrawReason.unchanged;
    final now = clock().toUtc();
    if (inFront) {
      await _remember(snapshot, content);
      return RedrawReason.inFront;
    }
    final times = await _recentTimes(now);
    final reason = _backgroundReason(
      snapshot,
      await _drawn(),
      times.length,
      now,
    );
    if (reason.redraws) {
      await _remember(snapshot, content);
      await _write(
        _timesKey,
        jsonEncode([
          for (final t in [...times, now]) t.toIso8601String(),
        ]),
      );
    }
    return reason;
  }

  RedrawReason _backgroundReason(
    GlanceSnapshot next,
    _Drawn? shown,
    int used,
    DateTime now,
  ) {
    final value = next.mgdl;
    if (shown == null || shown.mgdl == null || value == null) {
      return RedrawReason.firstOrMissing;
    }
    if (next.band != shown.band) return RedrawReason.colourChange;
    final move = (value - shown.mgdl!).abs();
    final step = stepFor(used);
    if (step != null && move >= step) return RedrawReason.bigMove;
    final at = shown.readingTime;
    if (move > 0 && at != null && now.difference(at) > oldAfter) {
      return RedrawReason.gettingOld;
    }
    return RedrawReason.smallChange;
  }

  /// What the widgets show of [snapshot], as compared by [allow].
  static String contentOf(GlanceSnapshot snapshot) => jsonEncode(
    snapshot.toJson()
      ..remove('generatedAt')
      ..remove('moments'),
  );

  Future<void> _remember(GlanceSnapshot s, String content) async {
    await _write(_contentKey, content);
    await _write(
      _drawnKey,
      jsonEncode({
        'mgdl': s.mgdl,
        'band': s.band?.name,
        'readingTime': s.readingTime?.toUtc().toIso8601String(),
      }),
    );
  }

  Future<_Drawn?> _drawn() async {
    try {
      final m = (jsonDecode(await _read(_drawnKey) ?? 'null') as Map?)
          ?.cast<String, Object?>();
      if (m == null) return null;
      final band = m['band'] as String?;
      return _Drawn(
        mgdl: (m['mgdl'] as num?)?.toDouble(),
        band: band == null ? null : GlucoseBand.values.byName(band),
        readingTime: DateTime.tryParse(m['readingTime'] as String? ?? ''),
      );
    } on Object {
      return null;
    }
  }

  /// Background redraw times within the last 24 hours. A time ahead of
  /// now (a clock set back) is dropped, so it never blocks redraws.
  Future<List<DateTime>> _recentTimes(DateTime now) async {
    try {
      final list = jsonDecode(await _read(_timesKey) ?? '[]') as List;
      return [
        for (final t in list.cast<String>().map(DateTime.parse))
          if (!t.isAfter(now) && now.difference(t) < const Duration(days: 1)) t,
      ];
    } on Object {
      return [];
    }
  }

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

final class _Drawn {
  const _Drawn({this.mgdl, this.band, this.readingTime});
  final double? mgdl;
  final GlucoseBand? band;
  final DateTime? readingTime;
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
    final reason = redraw ? await gate.decide(snapshot, inFront: front) : null;
    final allowed = reason?.redraws ?? false;
    if (reason != null && !front) {
      log?.add(
        'widgets',
        allowed
            ? 'background: widgets redrawn (${reason.label})'
            : 'background: no redraw (${reason.label})',
      );
    }
    await inner.publish(snapshot, redraw: allowed);
  }
}
