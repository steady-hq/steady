@Tags(['a11y'])
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady/app/routes.dart';

import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

/// Each main screen, at the default text size and at the largest
/// accessibility size iOS offers (AX5, about 3.1 times): nothing
/// overflows, every button has a name, and no button or row is folded
/// into a header, so VoiceOver reads each as its own item.
void main() {
  final now = DateTime(2026, 12, 13, 9, 30);
  AppDependencies demo([List<String> routes = const []]) =>
      AppDependencies.demo(clock: () => now, startRoutes: routes);

  final screens = <String, AppDependencies Function()>{
    'welcome': () => fakeDependencies(now: now),
    'home': demo,
    'insights': () => demo([Routes.insights]),
    'settings': () => demo([Routes.settings]),
    'data sources': () => demo([Routes.settings, Routes.sources]),
    'target range': () => demo([Routes.settings, Routes.targetRange]),
    'library': () => demo([Routes.settings, Routes.library]),
    'read': () => demo([Routes.settings, Routes.library, Routes.about]),
    'log': () => demo([Routes.logNew]),
    'feedback': () => demo([Routes.settings, Routes.support]),
  };

  for (final MapEntry(key: name, value: deps) in screens.entries) {
    for (final scale in [1.0, 3.1]) {
      testWidgets('$name at text size x$scale', (tester) async {
        await usePhoneSurface(tester);
        final handle = tester.ensureSemantics();
        await tester.pumpSteadyApp(dependencies: deps(), textScale: scale);
        // An overflow is reported as an exception: pumpSteadyApp would
        // already have failed the test.
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        final root = tester.semantics
            .find(find.byType(CupertinoApp))
            .owner!
            .rootSemanticsNode!;
        void walk(SemanticsNode n) {
          final d = n.getSemanticsData();
          final flags = d.flagsCollection;
          expect(
            flags.isHeader && flags.isButton,
            isFalse,
            reason: 'a button folded into a header: "${d.label}"',
          );
          if (d.label.isNotEmpty) {
            final lines = d.label.split('\n');
            expect(
              lines.toSet().length,
              lines.length,
              reason: 'a label says the same line twice: "${d.label}"',
            );
          }
          n.visitChildren((c) {
            walk(c);
            return true;
          });
        }

        walk(root);
        handle.dispose();
        await tester.unmountApp();
      });
    }
  }
}
