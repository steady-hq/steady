import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/app.dart';
import 'package:steady/app/dependencies.dart';

import 'fakes.dart';

extension PumpSteady on WidgetTester {
  /// Pumps the whole app with fake dependencies.
  Future<void> pumpSteadyApp({
    AppDependencies? dependencies,
    Brightness brightness = Brightness.dark,
    double textScale = 1,
  }) async {
    if (textScale != 1) {
      platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(platformDispatcher.clearTextScaleFactorTestValue);
    }
    await pumpWidget(
      SteadyApp(
        dependencies: dependencies ?? fakeDependencies(),
        brightness: brightness,
      ),
    );
    await pumpAndSettle();
  }

  /// Unmounts the app so its sources and sync stop.
  Future<void> unmountApp() async {
    await pumpWidget(const SizedBox());
    await pumpAndSettle();
  }

  Future<void> tapText(String text) async {
    await tap(find.text(text));
    await pumpAndSettle();
  }

  Future<void> tapKey(String key) async {
    final f = find.byKey(Key(key));
    // A row far down a long page (large text) is not built until the
    // page scrolls to it.
    final page = find.byKey(const Key('page.scroll'));
    if (f.evaluate().isEmpty && page.evaluate().isNotEmpty) {
      await scrollUntilVisible(
        f,
        200,
        scrollable: find
            .descendant(of: page.last, matching: find.byType(Scrollable))
            .first,
      );
    }
    await ensureVisible(f);
    await pumpAndSettle();
    await tap(f);
    await pumpAndSettle();
  }

  /// Lets real async work (font loading, PDF layout) run until [done].
  Future<void> pumpUntil(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await pump();
    }
    await pumpAndSettle();
  }
}

/// Phone-sized surface (iPhone 15 logical size) for goldens.
Future<void> usePhoneSurface(WidgetTester tester) async {
  tester.view.physicalSize = const Size(393, 852) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// A phone as tall as the longest page, so a test can look at everything
/// on it without scrolling (pages build their rows lazily).
Future<void> useTallSurface(WidgetTester tester) async {
  tester.view.physicalSize = const Size(393, 1600) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}
