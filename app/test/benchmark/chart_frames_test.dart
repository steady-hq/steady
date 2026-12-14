@Tags(['benchmark'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_ui/steady_ui.dart';

import '../helpers/pump_app.dart';

/// Frame cost of the Home chart while it is dragged through the sample
/// history and scrubbed: build, layout and paint of each frame, as the
/// test binding runs them (debug mode, no raster). The architecture's
/// device budget is a p95 frame build under 8 ms; debug mode is several
/// times slower than a release build, so the limit here is loose and the
/// printed numbers are the result.
void main() {
  final now = DateTime(2026, 12, 13, 9, 30);

  Future<List<int>> drag(WidgetTester tester, {required bool hold}) async {
    final chart = find.byKey(const Key('today.chart'));
    final center = tester.getCenter(chart);
    final gesture = await tester.startGesture(center);
    if (hold) await tester.pump(const Duration(milliseconds: 400));
    final times = <int>[];
    for (var i = 0; i < 120; i++) {
      await gesture.moveBy(Offset(i.isEven ? 3 : 2, 0) * (hold ? -1 : 1));
      final sw = Stopwatch()..start();
      await tester.pump(const Duration(milliseconds: 16));
      sw.stop();
      times.add(sw.elapsedMicroseconds);
    }
    await gesture.up();
    await tester.pumpAndSettle();
    return times;
  }

  String stats(List<int> us) {
    final s = [...us]..sort();
    int p(double q) => s[((s.length - 1) * q).round()];
    return 'p50 ${(p(.5) / 1000).toStringAsFixed(2)} ms, '
        'p95 ${(p(.95) / 1000).toStringAsFixed(2)} ms, '
        'max ${(s.last / 1000).toStringAsFixed(2)} ms';
  }

  for (final window in ['12H', '7D']) {
    testWidgets('home chart frames, $window', (tester) async {
      await usePhoneSurface(tester);
      await tester.pumpSteadyApp(
        dependencies: AppDependencies.demo(clock: () => now),
      );
      await tester.tap(find.text(window));
      await tester.pumpAndSettle();

      // Warm up once so first-use compilation is not counted.
      await drag(tester, hold: false);
      final builds = GlucoseChart.debugSceneBuilds;
      final pan = await drag(tester, hold: false);
      final panBuilds = GlucoseChart.debugSceneBuilds - builds;
      final scrubStart = GlucoseChart.debugSceneBuilds;
      final scrub = await drag(tester, hold: true);
      final scrubBuilds = GlucoseChart.debugSceneBuilds - scrubStart;

      // ignore: avoid_print
      print(
        'chart $window drag: ${stats(pan)} ($panBuilds scene builds); '
        'scrub: ${stats(scrub)} ($scrubBuilds scene builds)',
      );
      expect(scrubBuilds, 0, reason: 'scrubbing must not rebuild the line');
      final sorted = [...pan, ...scrub]..sort();
      expect(sorted[(sorted.length * .95).floor()], lessThan(50000));
      await tester.unmountApp();
    });
  }
}
