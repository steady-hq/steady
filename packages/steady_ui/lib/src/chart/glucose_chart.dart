import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../models/ui_models.dart';
import '../theme.dart';
import '../tokens/colors.dart';
import 'chart_scene.dart';

/// How much the chart shows around the line.
enum GlucoseChartDensity {
  /// Today: thicker line, full-height meal lines with labels, the now dot.
  full,

  /// Day and history: thinner line, meal ticks at the bottom, no now dot.
  compact,
}

/// The words on the chart. Logic supplies them, so the chart never
/// converts units or formats a time itself.
@immutable
class GlucoseChartLabels {
  const GlucoseChartLabels({
    required this.value,
    required this.time,
    required this.summary,
    this.tick,
  });

  /// A glucose value in the person's unit, e.g. `187` or `10.4`.
  final String Function(double mgdl) value;

  /// A time of day, e.g. `08:20` or `8:20 AM`.
  final String Function(DateTime time) time;

  /// A label under the time grid, e.g. `09:00`, or `28 Nov` at midnight.
  /// Falls back to [time].
  final String Function(DateTime time)? tick;

  /// What a screen reader says for the whole chart, e.g. "Glucose, last
  /// 12 hours. Now 115, steady. Peak 187 at 08:20."
  final String summary;
}

/// The glucose line for a window of time, with the target band, meals and
/// activity, and a scrub readout.
///
/// A controlled, presentational widget: it draws the [series] it is given
/// for [window] and reports gestures. It takes the height its parent gives
/// it.
///
/// The band, grid, line and markers are painted once and kept as a layer;
/// scrubbing repaints only a small overlay on top.
class GlucoseChart extends StatefulWidget {
  const GlucoseChart({
    super.key,
    required this.series,
    required this.window,
    required this.labels,
    this.band = const RangeBand(),
    this.events = const [],
    this.spikes = const [],
    this.now,
    this.staleAfter = const Duration(minutes: 15),
    this.density = GlucoseChartDensity.full,
    this.onScrub,
    this.onEventTap,
    this.onPan,
    this.scaleTop,
  });

  /// The top of the glucose scale in mg/dL, from logic, so the scale holds
  /// still while the chart is dragged. Null fits it to [series] in steps.
  final double? scaleTop;

  /// Gap-split and downsampled by logic. Every point is drawn; none is
  /// dropped or smoothed away.
  final ChartSeries series;
  final TimeWindow window;
  final GlucoseChartLabels labels;
  final RangeBand band;
  final List<ChartEvent> events;
  final List<SpikeSpan> spikes;

  /// The current time, from the app's clock. With it and
  /// [GlucoseChartDensity.full] the newest reading gets the now dot, dimmed
  /// once that reading is older than [staleAfter].
  final DateTime? now;
  final Duration staleAfter;
  final GlucoseChartDensity density;

  /// The time of the reading under the finger while scrubbing, then null
  /// when the finger lifts.
  final ValueChanged<DateTime?>? onScrub;

  /// The id of a tapped meal, activity or note.
  final ValueChanged<String>? onEventTap;

  /// Called while the chart is dragged sideways, and while it coasts after
  /// a flick, with how far to move the window: a positive duration goes
  /// back in time. The parent answers with a new [window]; when it stops
  /// answering (an end was reached) the coasting stops.
  ///
  /// With this set a drag moves the chart and reading a value takes a
  /// press and hold; without it a drag reads values.
  final ValueChanged<Duration>? onPan;

  /// How long a finger rests before it reads a value, when [onPan] is set.
  static const scrubHold = Duration(milliseconds: 250);

  /// How many times a scene (positions and paths) was built, and how many
  /// times the static layer was painted. Tests use these to prove that
  /// scrubbing does neither.
  @visibleForTesting
  static int debugSceneBuilds = 0;
  @visibleForTesting
  static int debugStaticPaints = 0;

  @override
  State<GlucoseChart> createState() => _GlucoseChartState();
}

class _Scrub {
  const _Scrub(this.x, this.point);
  final double x;
  final ScenePoint? point;
}

class _GlucoseChartState extends State<GlucoseChart>
    with SingleTickerProviderStateMixin {
  final _scrub = ValueNotifier<_Scrub?>(null);

  /// Runs the coasting after a flick.
  late final AnimationController _fling = AnimationController.unbounded(
    vsync: this,
  )..addListener(_onFling);
  double _flingAt = 0;
  TimeWindow? _flingWindow;
  bool _flingMoved = false;

  ChartScene? _scene;
  ChartSeries? _series;
  RangeBand? _band;
  double? _scaleTop;
  TimeWindow? _window;
  Size? _size;
  double? _gutter;
  int? _hapticStep;

  @override
  void dispose() {
    _fling.dispose();
    _scrub.dispose();
    super.dispose();
  }

  /// Moves the window by [dx] pixels of finger travel to the right.
  void _panBy(double dx) {
    final scene = _scene;
    final onPan = widget.onPan;
    if (scene == null || onPan == null || dx == 0) return;
    final width = scene.geometry.plot.width;
    final us = (dx / width * widget.window.duration.inMicroseconds).round();
    if (us != 0) onPan(Duration(microseconds: us));
  }

  void _panEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (v.abs() < 80 || MediaQuery.disableAnimationsOf(context)) return;
    _flingAt = 0;
    _flingWindow = widget.window;
    _flingMoved = false;
    _fling.animateWith(FrictionSimulation(0.135, 0, v));
  }

  /// A sideways drag moves the chart when the parent listens for it, and
  /// reads values otherwise.
  void _bindDrag(HorizontalDragGestureRecognizer r) {
    if (widget.onPan != null) {
      r.onDown = (_) => _fling.stop();
      r.onStart = null;
      r.onUpdate = (d) => _panBy(d.delta.dx);
      r.onEnd = _panEnd;
      r.onCancel = null;
    } else {
      r.onDown = null;
      r.onStart = (d) => _scrubTo(d.localPosition);
      r.onUpdate = (d) => _scrubTo(d.localPosition);
      r.onEnd = (_) => _endScrub();
      r.onCancel = _endScrub;
    }
  }

  void _bindHold(LongPressGestureRecognizer r) {
    r.onLongPressStart = (d) {
      _fling.stop();
      _scrubTo(d.localPosition);
    };
    r.onLongPressMoveUpdate = (d) => _scrubTo(d.localPosition);
    r.onLongPressEnd = (_) => _endScrub();
    r.onLongPressCancel = _endScrub;
  }

  void _onFling() {
    // The parent stopped moving the window: an end was reached.
    if (_flingMoved && widget.window == _flingWindow) {
      _fling.stop();
      return;
    }
    final x = _fling.value;
    final dx = x - _flingAt;
    _flingAt = x;
    _flingWindow = widget.window;
    _flingMoved = dx.abs() > 0.5;
    _panBy(dx);
  }

  ChartScene _sceneFor(Size size, double gutter) {
    final w = widget;
    final current = _scene;
    if (current != null &&
        (identical(_series, w.series) || _series == w.series) &&
        _band == w.band &&
        _scaleTop == w.scaleTop &&
        _window == w.window &&
        _size == size &&
        _gutter == gutter) {
      return current;
    }
    GlucoseChart.debugSceneBuilds++;
    _series = w.series;
    _band = w.band;
    _scaleTop = w.scaleTop;
    _window = w.window;
    _size = size;
    _gutter = gutter;
    // Whatever was under the finger is gone.
    _scrub.value = null;
    return _scene = ChartScene.build(
      series: w.series,
      band: w.band,
      window: w.window,
      size: size,
      gutter: gutter,
      yMax: w.scaleTop,
    );
  }

  void _scrubTo(Offset local) {
    final scene = _scene;
    if (scene == null) return;
    final plot = scene.geometry.plot;
    final x = local.dx.clamp(plot.left, plot.right);
    final hit = scene.nearest(x);
    final previous = _scrub.value?.point;
    _scrub.value = _Scrub(hit?.x ?? x, hit);
    if (hit == null) {
      if (previous != null) widget.onScrub?.call(null);
      return;
    }
    if (identical(previous, hit)) return;
    widget.onScrub?.call(hit.point.time);
    // One tick per five-minute step, so one-minute data does not buzz.
    final step = hit.point.time.millisecondsSinceEpoch ~/ 300000;
    if (step != _hapticStep) {
      _hapticStep = step;
      HapticFeedback.selectionClick();
    }
  }

  void _endScrub() {
    if (_scrub.value == null) return;
    final hadPoint = _scrub.value!.point != null;
    _scrub.value = null;
    _hapticStep = null;
    if (hadPoint) widget.onScrub?.call(null);
  }

  void _tap(Offset local) {
    final scene = _scene;
    final onTap = widget.onEventTap;
    if (scene == null || onTap == null) return;
    final geo = scene.geometry;
    ChartEvent? best;
    var bestDistance = 22.0; // half a 44 px touch target
    for (final e in widget.events) {
      final x0 = geo.xOf(e.time);
      final x1 = e.end == null ? x0 : geo.xOf(e.end!);
      final d = local.dx < x0
          ? x0 - local.dx
          : (local.dx > x1 ? local.dx - x1 : 0.0);
      if (d <= bestDistance) {
        bestDistance = d;
        best = e;
      }
    }
    if (best != null) onTap(best.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.steady;
    final w = widget;
    // Labels grow with the text size setting, up to a point the fixed
    // insets can hold.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);
    final micro = theme.type.micro.copyWith(color: theme.colors.labelTertiary);
    final lowLabel = w.labels.value(w.band.low);
    final highLabel = w.labels.value(w.band.high);

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (size.isEmpty || !size.isFinite) return const SizedBox.shrink();

        var gutter = 30.0;
        for (final s in [lowLabel, highLabel]) {
          final tp = _layout(s, micro, scaler);
          if (tp.width + 8 > gutter) gutter = tp.width + 8;
          tp.dispose();
        }
        final scene = _sceneFor(size, gutter);

        final ticks = [
          for (final t in chartTicks(w.window))
            _Tick(scene.geometry.xOf(t), (w.labels.tick ?? w.labels.time)(t)),
        ];
        final latest = scene.latest;
        final now = w.now;
        final _NowDot nowDot;
        if (w.density != GlucoseChartDensity.full ||
            now == null ||
            latest == null) {
          nowDot = _NowDot.none;
        } else {
          nowDot = now.difference(latest.point.time) > w.staleAfter
              ? _NowDot.stale
              : _NowDot.live;
        }
        final peak = scene.peak;

        return Semantics(
          container: true,
          image: true,
          label: w.labels.summary,
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: {
              HorizontalDragGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    HorizontalDragGestureRecognizer
                  >(HorizontalDragGestureRecognizer.new, _bindDrag),
              LongPressGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    LongPressGestureRecognizer
                  >(
                    () => LongPressGestureRecognizer(
                      duration: w.onPan != null ? GlucoseChart.scrubHold : null,
                    ),
                    _bindHold,
                  ),
              if (w.onEventTap != null)
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      TapGestureRecognizer.new,
                      (r) => r.onTapUp = (d) => _tap(d.localPosition),
                    ),
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _StaticPainter(
                      scene: scene,
                      colors: theme.colors,
                      micro: micro,
                      scaler: scaler,
                      density: w.density,
                      events: w.events,
                      spikes: w.spikes,
                      ticks: ticks,
                      lowLabel: lowLabel,
                      highLabel: highLabel,
                      peakLabel: peak == null
                          ? null
                          : w.labels.value(peak.point.mgdl),
                      nowDot: nowDot,
                      eventLabels:
                          w.density == GlucoseChartDensity.full &&
                          w.window.duration <= const Duration(hours: 12),
                    ),
                  ),
                ),
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _ScrubPainter(
                      scrub: _scrub,
                      scene: scene,
                      colors: theme.colors,
                      text: theme.type.footnote,
                      scaler: scaler,
                      labels: w.labels,
                      hairline: theme.radii.hairline,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

enum _NowDot { none, live, stale }

@immutable
class _Tick {
  const _Tick(this.x, this.label);
  final double x;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is _Tick && other.x == x && other.label == label;

  @override
  int get hashCode => Object.hash(x, label);
}

TextPainter _layout(String text, TextStyle style, TextScaler scaler) =>
    TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();

/// The colour of the line and of markers at [mgdl]: amber above the band,
/// red below it, ink inside.
Color _inkFor(double mgdl, RangeBand band, SteadyColors c) => mgdl > band.high
    ? c.glucoseHigh
    : (mgdl < band.low ? c.glucoseLow : c.glucoseInRange);

/// Where the shading of a rise ends: the x at which the curve, followed on
/// from [from], is first back at or under [baseline]. With no such point
/// it runs to the last reading.
@visibleForTesting
double spikeFillEnd(List<ScenePoint> points, double from, double baseline) {
  var end = from;
  ScenePoint? before;
  for (final p in points) {
    if (p.x < from) {
      before = p;
      continue;
    }
    if (p.point.mgdl <= baseline) {
      // Between the last reading above and this one, where the straight
      // line between them meets the baseline.
      final a = before;
      if (a == null || a.point.mgdl <= baseline) return end;
      final f = (a.point.mgdl - baseline) / (a.point.mgdl - p.point.mgdl);
      final x = a.x + (p.x - a.x) * f;
      return x < from ? from : x;
    }
    before = p;
    end = p.x;
  }
  return end;
}

/// Band, grid, labels, spikes, the line, events, peak marker and now dot.
class _StaticPainter extends CustomPainter {
  _StaticPainter({
    required this.scene,
    required this.colors,
    required this.micro,
    required this.scaler,
    required this.density,
    required this.events,
    required this.spikes,
    required this.ticks,
    required this.lowLabel,
    required this.highLabel,
    required this.peakLabel,
    required this.nowDot,
    required this.eventLabels,
  });

  final ChartScene scene;
  final SteadyColors colors;
  final TextStyle micro;
  final TextScaler scaler;
  final GlucoseChartDensity density;
  final List<ChartEvent> events;
  final List<SpikeSpan> spikes;
  final List<_Tick> ticks;
  final String lowLabel;
  final String highLabel;
  final String? peakLabel;
  final _NowDot nowDot;
  final bool eventLabels;

  @override
  void paint(Canvas canvas, Size size) {
    GlucoseChart.debugStaticPaints++;
    final geo = scene.geometry;
    final plot = geo.plot;
    final band = scene.band;
    final yHigh = geo.yOf(band.high), yLow = geo.yOf(band.low);
    final full = density == GlucoseChartDensity.full;
    final span = geo.window.end.difference(geo.window.start);
    final wide = span > const Duration(days: 2);

    // Time asleep: a faint column behind everything, and a thin line
    // along the bottom.
    final sleepLine = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = colors.sleep.withValues(alpha: 0.55);
    final sleepFill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          colors.sleep.withValues(alpha: 0),
          colors.sleep.withValues(alpha: 0.08),
        ],
      ).createShader(plot);
    for (final e in events) {
      if (e.kind != EventKind.sleep || e.end == null) continue;
      final a = geo.xOf(e.time).clamp(plot.left, plot.right);
      final b = geo.xOf(e.end!).clamp(plot.left, plot.right);
      if (b - a < 1) continue;
      canvas.drawRect(Rect.fromLTRB(a, plot.top, b, plot.bottom), sleepFill);
      canvas.drawLine(
        Offset(a + 1, plot.bottom - 1),
        Offset(b - 1 < a + 1 ? a + 1 : b - 1, plot.bottom - 1),
        sleepLine,
      );
    }

    // Target band.
    canvas.drawRect(
      Rect.fromLTRB(plot.left, yHigh, plot.right, yLow),
      Paint()..color = colors.rangeBandFill,
    );
    canvas.drawPath(
      scene.bandEdges,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = colors.rangeBandEdge,
    );

    // Time grid and its labels.
    final grid = Paint()
      ..strokeWidth = 1
      ..color = colors.gridLine;
    var labelEnd = double.negativeInfinity;
    for (final tick in ticks) {
      if (tick.x < plot.left - 0.5 || tick.x > plot.right + 0.5) continue;
      canvas.drawLine(
        Offset(tick.x, plot.top),
        Offset(tick.x, plot.bottom),
        grid,
      );
      final tp = _layout(tick.label, micro, scaler);
      final max = size.width - tp.width;
      final x = (tick.x - tp.width / 2).clamp(0.0, max < 0 ? 0.0 : max);
      if (x >= labelEnd + 6) {
        tp.paint(canvas, Offset(x, plot.bottom + 6));
        labelEnd = x + tp.width;
      }
      tp.dispose();
    }

    // Band limits, right-aligned in the gutter.
    for (final (label, y) in [(highLabel, yHigh), (lowLabel, yLow)]) {
      final tp = _layout(label, micro, scaler);
      tp.paint(canvas, Offset(size.width - tp.width, y - tp.height / 2));
      tp.dispose();
    }

    // Meals and notes behind the line (full) and activity bars.
    final eventPaint = Paint()
      ..strokeWidth = 1
      ..color = colors.eventLine;
    final activityPaint = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = colors.activity;
    var eventLabelEnd = double.negativeInfinity;
    for (final e in events) {
      if (e.kind == EventKind.sleep) continue;
      final x = geo.xOf(e.time);
      if (e.kind == EventKind.activity) {
        final x1 = e.end == null ? x : geo.xOf(e.end!);
        if (x1 < plot.left || x > plot.right) continue;
        final a = x.clamp(plot.left + 1.5, plot.right - 1.5);
        final b = x1.clamp(plot.left + 1.5, plot.right - 1.5);
        canvas.drawLine(
          Offset(a, plot.bottom - 1.5),
          Offset(b < a + 3 ? a + 3 : b, plot.bottom - 1.5),
          activityPaint,
        );
        continue;
      }
      if (x < plot.left || x > plot.right) continue;
      canvas.drawLine(
        Offset(x, full ? plot.top : plot.bottom - 8),
        Offset(x, plot.bottom),
        eventPaint,
      );
      if (eventLabels && e.label.isNotEmpty) {
        final tp = _layout(e.label.toUpperCase(), micro, scaler);
        final max = plot.right - tp.width;
        final lx = (x - tp.width / 2).clamp(0.0, max < 0 ? 0.0 : max);
        if (lx >= eventLabelEnd + 6) {
          tp.paint(canvas, Offset(lx, plot.top - tp.height - 2));
          eventLabelEnd = lx + tp.width;
        }
        tp.dispose();
      }
    }

    // Everything that follows the curve stays inside the plot.
    canvas.save();
    canvas.clipRect(plot.inflate(2).intersect(Offset.zero & size));

    // A soft fill under the whole curve, fading out towards the bottom,
    // so the line has some body.
    final ink = colors.glucoseInRange;
    canvas.drawPath(
      scene.area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            ink.withValues(alpha: ink.a * (wide ? 0.07 : 0.13)),
            ink.withValues(alpha: 0),
          ],
        ).createShader(plot),
    );

    // Spike shading: the area under the curve, down to the baseline.
    // Left out once the window is longer than half a day: there it would
    // only be smudges under every peak.
    if (spikes.isNotEmpty && span <= const Duration(hours: 12)) {
      final fill = Paint()..color = colors.spikeFill;
      for (var n = 0; n < spikes.length; n++) {
        final s = spikes[n];
        final x0 = geo.xOf(s.start);
        // To where the curve is back at the baseline, not only to where
        // the rise was counted as over: otherwise the fill stops partway
        // down the far side. Never into the next rise.
        var x1 = spikeFillEnd(scene.points, geo.xOf(s.end), s.baseline);
        if (n + 1 < spikes.length) {
          final next = geo.xOf(spikes[n + 1].start);
          if (next > x0 && next < x1) x1 = next;
        }
        if (x1 <= plot.left || x0 >= plot.right) continue;
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(x0, plot.top, x1, geo.yOf(s.baseline)));
        canvas.drawPath(scene.area, fill);
        canvas.restore();
      }
    }

    // The line, drawn once per colour zone and clipped at the band limits,
    // so the colour changes exactly where the curve crosses a limit.
    // Thinner as more time is squeezed in, so a week is not a thick scribble.
    final lineWidth = wide
        ? 1.1
        : (span > const Duration(hours: 12) || !full ? 1.5 : 1.75);
    final zones = [
      (
        Rect.fromLTRB(plot.left - 4, plot.top - 4, plot.right + 4, yHigh),
        colors.glucoseHigh,
      ),
      (
        Rect.fromLTRB(plot.left - 4, yHigh, plot.right + 4, yLow),
        colors.glucoseInRange,
      ),
      (
        Rect.fromLTRB(plot.left - 4, yLow, plot.right + 4, plot.bottom + 4),
        colors.glucoseLow,
      ),
    ];
    for (final (zone, color) in zones) {
      canvas.save();
      canvas.clipRect(zone, doAntiAlias: false);
      canvas.drawPath(
        scene.extents,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = color.withValues(alpha: color.a * 0.5),
      );
      canvas.drawPath(
        scene.line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lineWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color,
      );
      canvas.drawPath(
        scene.bridges,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lineWidth
          ..color = color,
      );
      canvas.restore();
    }
    canvas.restore();

    // Peak marker: a ring on the highest reading, its value above.
    final peak = scene.peak;
    final latest = scene.latest;
    // Not when it is the newest reading, or so close that the label would
    // sit on the now dot.
    final peakIsNow =
        nowDot != _NowDot.none &&
        latest != null &&
        peak != null &&
        (identical(peak, latest) || (latest.x - peak.x).abs() < 24);
    if (peak != null && peakLabel != null && !peakIsNow) {
      final ink = _inkFor(peak.point.mgdl, band, colors);
      final c = Offset(peak.x, peak.y);
      canvas.drawCircle(c, 2.5, Paint()..color = colors.background);
      canvas.drawCircle(
        c,
        2.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25
          ..color = ink,
      );
      final tp = _layout(
        peakLabel!,
        micro.copyWith(fontWeight: FontWeight.w600, color: ink),
        scaler,
      );
      final max = plot.right - tp.width;
      final x = (peak.x - tp.width / 2).clamp(0.0, max < 0 ? 0.0 : max);
      final y = peak.y - 6 - tp.height;
      tp.paint(canvas, Offset(x, y < 0 ? 0 : y));
      tp.dispose();
    }

    // Now dot on the newest reading.
    if (nowDot != _NowDot.none && latest != null) {
      final c = Offset(latest.x, latest.y);
      if (nowDot == _NowDot.live) {
        final dot = colors.labelPrimary;
        canvas.drawCircle(
          c,
          8,
          Paint()..color = dot.withValues(alpha: dot.a * 0.15),
        );
        canvas.drawCircle(c, 3.5, Paint()..color = dot);
      } else {
        canvas.drawCircle(c, 3.5, Paint()..color = colors.labelTertiary);
      }
    }
  }

  @override
  bool shouldRepaint(_StaticPainter old) =>
      !identical(old.scene, scene) ||
      old.colors != colors ||
      old.micro != micro ||
      old.scaler != scaler ||
      old.density != density ||
      old.lowLabel != lowLabel ||
      old.highLabel != highLabel ||
      old.peakLabel != peakLabel ||
      old.nowDot != nowDot ||
      old.eventLabels != eventLabels ||
      !listEquals(old.events, events) ||
      !listEquals(old.spikes, spikes) ||
      !listEquals(old.ticks, ticks);
}

/// The scrub line, dot and readout. The only thing that repaints while a
/// finger moves across the chart.
class _ScrubPainter extends CustomPainter {
  _ScrubPainter({
    required this.scrub,
    required this.scene,
    required this.colors,
    required this.text,
    required this.scaler,
    required this.labels,
    required this.hairline,
  }) : super(repaint: scrub);

  final ValueListenable<_Scrub?> scrub;
  final ChartScene scene;
  final SteadyColors colors;
  final TextStyle text;
  final TextScaler scaler;
  final GlucoseChartLabels labels;
  final double hairline;

  static const _bubbleRadius = Radius.circular(8);

  @override
  void paint(Canvas canvas, Size size) {
    final s = scrub.value;
    if (s == null) return;
    final plot = scene.geometry.plot;
    canvas.drawLine(
      Offset(s.x, plot.top),
      Offset(s.x, plot.bottom),
      Paint()
        ..strokeWidth = 1
        ..color = colors.labelTertiary,
    );
    final hit = s.point;
    if (hit == null) return;

    final ink = _inkFor(hit.point.mgdl, scene.band, colors);
    final c = Offset(hit.x, hit.y);
    canvas.drawCircle(c, 5, Paint()..color = colors.background);
    canvas.drawCircle(c, 3.5, Paint()..color = ink);

    final tp = TextPainter(
      text: TextSpan(
        children: [
          TextSpan(
            text: labels.value(hit.point.mgdl),
            style: text.copyWith(color: ink, fontWeight: FontWeight.w600),
          ),
          TextSpan(
            text: '  ${labels.time(hit.point.time)}',
            style: text.copyWith(color: colors.labelSecondary),
          ),
        ],
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    const padX = 8.0, padY = 4.0;
    final w = tp.width + padX * 2, h = tp.height + padY * 2;
    final max = size.width - w;
    final left = (s.x - w / 2).clamp(0.0, max < 0 ? 0.0 : max);
    // Pinned to the top edge, clear of the curve and of the finger.
    const top = 0.0;
    final box = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, w, h),
      _bubbleRadius,
    );
    canvas.drawRRect(box, Paint()..color = colors.surfaceRaised);
    canvas.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hairline
        ..color = colors.separator,
    );
    tp.paint(canvas, Offset(left + padX, top + padY));
    tp.dispose();
  }

  @override
  bool shouldRepaint(_ScrubPainter old) =>
      !identical(old.scene, scene) ||
      old.colors != colors ||
      old.text != text ||
      old.scaler != scaler;
}
