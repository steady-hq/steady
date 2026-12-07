import 'dart:math';

import 'package:steady_core/steady_core.dart';
import 'package:test/test.dart';

final _t0 = DateTime.utc(2026, 11, 30);
const _src = SourceId.demo;

GlucoseReading _r(
  int minute,
  double mgdl, {
  ReadingKind kind = ReadingKind.history,
  int second = 0,
}) => GlucoseReading(
  time: _t0.add(Duration(minutes: minute, seconds: second)),
  mgdl: mgdl,
  source: _src,
  kind: kind,
);

TimeRange _window(int fromMinute, int toMinute) => TimeRange(
  _t0.add(Duration(minutes: fromMinute)),
  _t0.add(Duration(minutes: toMinute)),
);

/// A wandering series: one reading per [stepMinutes], some of them live.
GlucoseSeries _random(
  Random rnd, {
  required int minutes,
  int stepMinutes = 1,
  double liveShare = 0,
  double gapChance = 0,
}) {
  final out = <GlucoseReading>[];
  var v = 120.0;
  for (var m = 0; m < minutes; m += stepMinutes) {
    if (rnd.nextDouble() < gapChance) m += 30 + rnd.nextInt(120);
    v = (v + rnd.nextDouble() * 16 - 8).clamp(40, 400);
    out.add(
      _r(
        m,
        v.roundToDouble(),
        kind: rnd.nextDouble() < liveShare
            ? ReadingKind.live
            : ReadingKind.history,
      ),
    );
  }
  return GlucoseSeries(out);
}

void main() {
  group('buildPlotSeries', () {
    test('is empty for no readings, an empty window or no width', () {
      final s = GlucoseSeries([_r(0, 100), _r(5, 110)]);
      expect(
        buildPlotSeries(
          GlucoseSeries.empty,
          window: _window(0, 60),
          pixelWidth: 300,
        ).isEmpty,
        isTrue,
      );
      expect(
        buildPlotSeries(s, window: _window(5, 5), pixelWidth: 300).isEmpty,
        isTrue,
      );
      expect(
        buildPlotSeries(s, window: _window(0, 60), pixelWidth: 0).isEmpty,
        isTrue,
      );
      expect(
        buildPlotSeries(s, window: _window(600, 660), pixelWidth: 300).isEmpty,
        isTrue,
      );
    });

    test('keeps every reading when there are fewer than pixels', () {
      final s = GlucoseSeries([
        for (var m = 0; m < 180; m += 5) _r(m, 100 + m % 40),
      ]);
      final plot = buildPlotSeries(s, window: _window(0, 180), pixelWidth: 360);
      expect(plot.segments, hasLength(1));
      expect(plot.segments.single.map((p) => p.mgdl), [
        for (final r in s.readings) r.mgdl,
      ]);
      expect(plot.segments.single.every((p) => p.bucketMin == null), isTrue);
    });

    test('breaks the line at gaps longer than maxGap', () {
      final s = GlucoseSeries([
        _r(0, 100),
        _r(5, 105),
        _r(25, 110), // exactly 20 min: same run
        _r(46, 120), // 21 min: new run
        _r(50, 125),
      ]);
      final plot = buildPlotSeries(s, window: _window(0, 60), pixelWidth: 300);
      expect(plot.segments.map((seg) => seg.map((p) => p.mgdl).toList()), [
        [100, 105, 110],
        [120, 125],
      ]);
    });

    List<(double, double)> bridges(PlotSeries plot) => [
      for (final (a, b) in plot.bridges) (a.mgdl, b.mgdl),
    ];

    test(
      'live readings ahead of the history get a bridge across a late gap',
      () {
        final s = GlucoseSeries([
          _r(0, 100),
          _r(15, 110),
          // History stops at 15; the current value came 22 and 23 min later.
          _r(37, 130, kind: ReadingKind.live),
          _r(38, 131, kind: ReadingKind.live),
        ]);
        final plot = buildPlotSeries(
          s,
          window: _window(0, 60),
          pixelWidth: 300,
        );
        expect(plot.segments.map((seg) => seg.map((p) => p.mgdl).toList()), [
          [100, 110],
          [130, 131],
        ]);
        expect(bridges(plot), [(110, 130)]);
      },
    );

    test('a live reading the history passed by gets no bridge', () {
      final s = GlucoseSeries([
        _r(0, 100),
        _r(25, 120, kind: ReadingKind.live), // 25 min, history follows
        _r(30, 122),
      ]);
      final plot = buildPlotSeries(s, window: _window(0, 60), pixelWidth: 300);
      expect(plot.segments.map((seg) => seg.map((p) => p.mgdl).toList()), [
        [100],
        [120, 122],
      ]);
      expect(plot.bridges, isEmpty);
    });

    test('no bridge past catchUpGap', () {
      final s = GlucoseSeries([
        _r(0, 100),
        _r(31, 130, kind: ReadingKind.live), // 31 min: too far
      ]);
      final plot = buildPlotSeries(s, window: _window(0, 60), pixelWidth: 300);
      expect(plot.segments, hasLength(2));
      expect(plot.bridges, isEmpty);
    });

    test('a short gap before live readings stays solid', () {
      final s = GlucoseSeries([
        _r(0, 100),
        _r(15, 130, kind: ReadingKind.live),
      ]);
      final plot = buildPlotSeries(s, window: _window(0, 60), pixelWidth: 300);
      expect(plot.segments.single.map((p) => p.mgdl), [100, 130]);
      expect(plot.bridges, isEmpty);
    });

    test(
      'a window between the history and the live reading has the bridge',
      () {
        final s = GlucoseSeries([
          _r(0, 100),
          _r(25, 130, kind: ReadingKind.live),
        ]);
        final plot = buildPlotSeries(
          s,
          window: _window(5, 20),
          pixelWidth: 300,
        );
        expect(plot.segments, isEmpty);
        expect(bridges(plot), [(100, 130)]);
      },
    );

    test('a window ending before the live reading reaches for it', () {
      final s = GlucoseSeries([
        _r(0, 100),
        _r(5, 105),
        _r(30, 130, kind: ReadingKind.live),
      ]);
      final plot = buildPlotSeries(s, window: _window(0, 20), pixelWidth: 300);
      expect(bridges(plot), [(105, 130)]);
    });

    test('adds one neighbour outside each edge of the window', () {
      final s = GlucoseSeries([
        for (var m = 0; m <= 120; m += 5) _r(m, 100.0 + m),
      ]);
      final plot = buildPlotSeries(s, window: _window(31, 59), pixelWidth: 300);
      final times = plot.segments.single
          .map((p) => p.time.difference(_t0).inMinutes)
          .toList();
      expect(times, [30, 35, 40, 45, 50, 55, 60]);
    });

    test('does not reach across a gap for a neighbour', () {
      final s = GlucoseSeries([_r(0, 100), _r(40, 110), _r(45, 115)]);
      final plot = buildPlotSeries(s, window: _window(30, 60), pixelWidth: 300);
      expect(plot.segments.single.map((p) => p.mgdl), [110, 115]);
    });

    test('draws the line through a window that falls between readings', () {
      final s = GlucoseSeries([_r(0, 100), _r(5, 110)]);
      final plot = buildPlotSeries(s, window: _window(1, 4), pixelWidth: 300);
      expect(plot.segments.single.map((p) => p.mgdl), [100, 110]);
    });

    test('a dense column keeps its lowest and highest reading in order', () {
      // 60 one-minute readings on a 6 px chart: 10 per column.
      final s = GlucoseSeries([
        for (var m = 0; m < 60; m++)
          _r(m, m == 13 ? 240 : (m == 17 ? 60 : 100.0 + m % 3)),
      ]);
      final plot = buildPlotSeries(s, window: _window(0, 60), pixelWidth: 6);
      final seg = plot.segments.single;
      expect(seg.length, 12);
      final second = seg.where((p) {
        final m = p.time.difference(_t0).inMinutes;
        return m >= 10 && m < 20;
      }).toList();
      expect(second.map((p) => p.mgdl), [240, 60]);
      expect(
        second.every((p) => p.bucketMin == 60 && p.bucketMax == 240),
        isTrue,
      );
    });

    test('live readings are never dropped, however dense', () {
      final s = GlucoseSeries([
        for (var m = 0; m < 600; m++)
          _r(
            m,
            100.0 + m % 7,
            kind: m % 3 == 0 ? ReadingKind.live : ReadingKind.history,
          ),
      ]);
      final plot = buildPlotSeries(s, window: _window(0, 600), pixelWidth: 20);
      final live = plot.points.where((p) => p.kind == ReadingKind.live);
      expect(live.length, 200);
    });

    test('a live peak between history readings survives at any width', () {
      final s = GlucoseSeries([
        for (var m = 0; m < 1440; m += 5) _r(m, 110),
        _r(722, 231, kind: ReadingKind.live),
      ]);
      for (final width in [2.0, 40.0, 360.0, 2000.0]) {
        final plot = buildPlotSeries(
          s,
          window: _window(0, 1440),
          pixelWidth: width,
        );
        expect(plot.peak!.mgdl, 231, reason: 'width $width');
        expect(plot.peak!.kind, ReadingKind.live);
      }
    });

    test('keepLive: false reduces live readings like history', () {
      final s = GlucoseSeries([
        for (var m = 0; m < 600; m++)
          _r(m, 100.0 + m % 7, kind: ReadingKind.live),
      ]);
      final plot = buildPlotSeries(
        s,
        window: _window(0, 600),
        pixelWidth: 20,
        keepLive: false,
      );
      expect(plot.pointCount, lessThanOrEqualTo(2 * 21));
      expect(plot.peak!.mgdl, 106);
    });

    test('a reading at the same instant as the previous one is skipped', () {
      final s = GlucoseSeries([
        _r(0, 100),
        _r(5, 110),
        _r(5, 112, kind: ReadingKind.live),
        _r(10, 120),
      ]);
      final plot = buildPlotSeries(s, window: _window(0, 60), pixelWidth: 300);
      expect(plot.segments.single.map((p) => p.mgdl), [100, 110, 120]);
    });
  });

  group('buildPlotSeries properties', () {
    for (var seed = 0; seed < 40; seed++) {
      test('seed $seed', () {
        final rnd = Random(seed);
        final minutes = 60 + rnd.nextInt(60 * 24 * 4);
        final series = _random(
          rnd,
          minutes: minutes,
          stepMinutes: rnd.nextBool() ? 1 : 5,
          liveShare: rnd.nextDouble() * 0.3,
          gapChance: rnd.nextDouble() * 0.01,
        );
        final from = rnd.nextInt(minutes ~/ 2);
        final to = from + 30 + rnd.nextInt(minutes - from);
        final window = _window(from, to);
        final width = 1 + rnd.nextInt(800).toDouble();
        final plot = buildPlotSeries(series, window: window, pixelWidth: width);

        final inWindow = series.within(window).readings;
        final byTime = {for (final r in series.readings) r.time: r};
        final kept = plot.points.toList();

        // Every point is a real reading, unmoved.
        for (final p in kept) {
          expect(byTime[p.time]?.mgdl, p.mgdl);
          expect(byTime[p.time]?.kind, p.kind);
        }
        // Times strictly increase across the whole series.
        for (var i = 1; i < kept.length; i++) {
          expect(kept[i].time.isAfter(kept[i - 1].time), isTrue);
        }
        // No segment spans a gap, and segments are split only at gaps.
        for (final seg in plot.segments) {
          expect(seg, isNotEmpty);
        }
        final rawRuns = series
            .segments()
            .where((run) => run.readings.any((r) => window.contains(r.time)))
            .length;
        expect(plot.segments.length, rawRuns);

        // Live readings in the window are all there.
        final keptTimes = {for (final p in kept) p.time};
        for (final r in inWindow) {
          if (r.kind == ReadingKind.live) {
            expect(keptTimes.contains(r.time), isTrue, reason: '$r dropped');
          }
        }

        // The lowest and highest reading of every pixel column survive.
        final startMs = window.start.millisecondsSinceEpoch;
        final spanMs = window.duration.inMilliseconds;
        int col(DateTime t) =>
            ((t.millisecondsSinceEpoch - startMs) * width / spanMs).floor();
        final rawMin = <int, double>{}, rawMax = <int, double>{};
        for (final r in inWindow) {
          final c = col(r.time);
          rawMin[c] = min(rawMin[c] ?? r.mgdl, r.mgdl);
          rawMax[c] = max(rawMax[c] ?? r.mgdl, r.mgdl);
        }
        final keptMin = <int, double>{}, keptMax = <int, double>{};
        for (final p in kept) {
          if (!window.contains(p.time)) continue;
          final c = col(p.time);
          keptMin[c] = min(keptMin[c] ?? p.mgdl, p.mgdl);
          keptMax[c] = max(keptMax[c] ?? p.mgdl, p.mgdl);
        }
        expect(keptMin, rawMin);
        expect(keptMax, rawMax);
        // At most two history points per column of each run.
        for (final seg in plot.segments) {
          final perCol = <int, int>{};
          for (final p in seg) {
            if (p.kind != ReadingKind.history) continue;
            perCol[col(p.time)] = (perCol[col(p.time)] ?? 0) + 1;
          }
          expect(perCol.values.every((n) => n <= 2), isTrue);
        }
        // And the overall peak is the true peak.
        if (inWindow.isNotEmpty) {
          expect(plot.peak!.mgdl, inWindow.map((r) => r.mgdl).reduce(max));
        }
      });
    }
  });

  test('90 days of one-minute readings build in under 30 ms', () {
    final series = _random(Random(7), minutes: 90 * 24 * 60);
    expect(series.length, 129600);
    final window = _window(0, 90 * 24 * 60);
    var best = const Duration(days: 1);
    late PlotSeries plot;
    for (var i = 0; i < 8; i++) {
      final sw = Stopwatch()..start();
      plot = buildPlotSeries(series, window: window, pixelWidth: 360);
      sw.stop();
      if (sw.elapsed < best) best = sw.elapsed;
    }
    expect(plot.pointCount, lessThanOrEqualTo(720));
    expect(best.inMicroseconds, lessThan(30000), reason: 'took $best');
  });
}
