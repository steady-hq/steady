@Tags(['golden'])
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_health/source_health.dart';
import 'package:source_librelinkup/source_librelinkup.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_ui/steady_ui.dart' show Disclaimer;

import '../../integration_test/flows/data_sources_flow.dart';
import '../../integration_test/flows/e2e_dependencies.dart';
import '../../integration_test/flows/flow_helpers.dart' show reveal;
import '../helpers/pump_app.dart';

/// Settings > Glucose source and From Apple Health, and the glucose
/// source page, in their states: LibreLinkUp fresh with Apple Health next
/// to it, off, signed out, saving refused; Apple Health only; nothing
/// connected; Health Connect; large text.
void main() {
  Future<void> shot(WidgetTester tester, String name) => expectLater(
    find.byType(CupertinoApp),
    matchesGoldenFile('sources/$name.png'),
  );

  const lluOn = AppSettings(
    activeSource: SourceId.libreLinkUp,
    disclaimerAccepted: true,
    onboardingComplete: true,
  );

  /// Opens Settings on a tall phone with LibreLinkUp (signed in unless
  /// [signedIn] is false) and Apple Health as described.
  Future<(AppDependencies, LibreLinkUpSource, HealthGlucoseSource)> open(
    WidgetTester tester, {
    AppSettings settings = lluOn,
    bool signedIn = true,
    bool healthConnected = true,
    bool everything = true,
    bool saving = false,
    bool? writeAllowed,
    Duration healthEndsAgo = const Duration(days: 1),
    HealthPlatform platform = HealthPlatform.appleHealth,
    double textScale = 1,
    bool tall = true,
  }) async {
    final clock = FakeClock(e2eNow);
    final llu = signedIn
        ? await signedInLibreLinkUp(clock)
        : LibreLinkUpSource(
            clock: clock.call,
            store: InMemorySecretStore(),
            pollEvery: const Duration(days: 1),
          );
    final (health, gateway) = await appleHealth(
      clock,
      connected: healthConnected,
      endsAgo: healthEndsAgo,
      platform: platform,
    );
    if (writeAllowed != null) gateway.writeAccess = writeAllowed;
    if (everything) {
      gateway.activity.addAll([
        HealthActivityRecord(
          id: 'night',
          kind: ActivitySampleKind.sleep,
          start: DateTime(2026, 11, 29, 23, 20),
          end: DateTime(2026, 11, 30, 6, 30),
          value: 430,
          sourceId: 'com.apple.health',
        ),
        HealthActivityRecord(
          id: 'run',
          kind: ActivitySampleKind.workout,
          start: DateTime(2026, 11, 29, 18),
          end: DateTime(2026, 11, 29, 18, 40),
          value: 0,
          sourceId: 'com.apple.health',
          workoutType: 'RUNNING',
        ),
      ]);
    }
    WorkoutImportStore on() =>
        InMemoryWorkoutImportStore(WorkoutImportState(enabled: everything));
    final deps = e2eDependencies(
      clock: clock,
      settings: settings,
      extraSources: [libreLinkUpOption(llu)],
      health: health,
      healthAccessUrl: Uri.parse('app-settings:'),
      workoutImport: on(),
      sleepImport: on(),
      stepsImport: on(),
      glucoseExport: InMemoryWorkoutImportStore(
        WorkoutImportState(enabled: saving),
      ),
    );
    if (tall) {
      await useTallSurface(tester);
    } else {
      await usePhoneSurface(tester);
    }
    await tester.pumpSteadyApp(dependencies: deps, textScale: textScale);
    await deps.refresh();
    await tester.pumpAndSettle();
    await tester.tapKey('tab.settings');
    return (deps, llu, health);
  }

  Future<void> close(
    WidgetTester tester,
    LibreLinkUpSource llu,
    HealthGlucoseSource health,
  ) async {
    await tester.unmountApp();
    await llu.dispose();
    await health.dispose();
  }

  group('settings', () {
    testWidgets('LibreLinkUp with Apple Health next to it', (tester) async {
      final (_, llu, health) = await open(tester, saving: true);
      await shot(tester, 'settings_glucose');
      await close(tester, llu, health);
    });

    testWidgets('large text', (tester) async {
      final (_, llu, health) = await open(tester, saving: true, textScale: 1.6);
      await shot(tester, 'settings_glucose_large');
      await close(tester, llu, health);
    });

    testWidgets('LibreLinkUp off: no saving', (tester) async {
      final (_, llu, health) = await open(
        tester,
        settings: lluOn.copyWith(activeSourceOn: false),
        saving: true,
      );
      await shot(tester, 'settings_glucose_off');
      await close(tester, llu, health);
    });

    testWidgets('signed out', (tester) async {
      final (_, llu, health) = await open(tester, signedIn: false);
      await shot(tester, 'settings_glucose_signed_out');
      await close(tester, llu, health);
    });

    testWidgets('saving refused in Apple Health', (tester) async {
      final (_, llu, health) = await open(
        tester,
        saving: true,
        writeAllowed: false,
      );
      await shot(tester, 'settings_save_refused');
      await close(tester, llu, health);
    });

    testWidgets('Apple Health only, some kinds missing', (tester) async {
      final (_, llu, health) = await open(
        tester,
        settings: lluOn.copyWith(activeSource: () => null),
        everything: false,
        healthEndsAgo: const Duration(minutes: 14),
      );
      await shot(tester, 'settings_health_only');
      await close(tester, llu, health);
    });

    testWidgets('Apple Health never asked, nothing connected', (tester) async {
      final (_, llu, health) = await open(
        tester,
        settings: lluOn.copyWith(activeSource: () => null),
        healthConnected: false,
        everything: false,
      );
      await shot(tester, 'settings_nothing_connected');
      await close(tester, llu, health);
    });

    testWidgets('Health Connect wording', (tester) async {
      final (_, llu, health) = await open(
        tester,
        platform: HealthPlatform.healthConnect,
      );
      await shot(tester, 'settings_health_connect');
      await close(tester, llu, health);
    });
  });

  group('glucose source page', () {
    testWidgets('LibreLinkUp in use, then the Sign Out sheet', (tester) async {
      final (_, llu, health) = await open(tester, tall: false);
      await tester.tapKey('settings.source');
      await shot(tester, 'glucose_source');
      await reveal(tester, find.byKey(const Key('sources.signout')));
      await tester.tapKey('sources.signout');
      await shot(tester, 'glucose_source_sign_out');
      await close(tester, llu, health);
    });

    testWidgets('off', (tester) async {
      final (_, llu, health) = await open(
        tester,
        settings: lluOn.copyWith(activeSourceOn: false),
        tall: false,
      );
      await tester.tapKey('settings.source');
      await shot(tester, 'glucose_source_off');
      await close(tester, llu, health);
    });

    testWidgets('signed out', (tester) async {
      final (_, llu, health) = await open(tester, signedIn: false, tall: false);
      await tester.tapKey('settings.source');
      await shot(tester, 'glucose_source_signed_out');
      await close(tester, llu, health);
    });

    testWidgets('no primary', (tester) async {
      final (_, llu, health) = await open(
        tester,
        settings: lluOn.copyWith(activeSource: () => null),
        signedIn: false,
        tall: false,
      );
      await tester.tapKey('settings.source');
      await shot(tester, 'glucose_source_none');
      await close(tester, llu, health);
    });

    testWidgets('large text', (tester) async {
      final (_, llu, health) = await open(tester, textScale: 1.6, tall: false);
      await tester.tapKey('settings.source');
      await shot(tester, 'glucose_source_large');
      await close(tester, llu, health);
    });
  });

  testWidgets('Insights: where this comes from', (tester) async {
    final (_, llu, health) = await open(tester, tall: false);
    await tester.tapKey('tab.insights');
    await tester.scrollUntilVisible(
      find.byType(Disclaimer),
      300,
      // The page's list: the period picker above scrolls away.
      scrollable: find
          .descendant(
            of: find.byKey(const Key('page.scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.drag(find.byType(Disclaimer), const Offset(0, -600));
    await tester.pumpAndSettle();
    await shot(tester, 'insights_sources');
    await close(tester, llu, health);
  });
}
