import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the iOS setup that keeps the widgets, the live view and the
/// chart updating while Steady is closed (BackgroundWake in
/// ios/Runner/AppDelegate.swift). None of it fails a build when it goes
/// missing: the app only quietly stops refreshing in the background.
void main() {
  final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
  final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
  final entitlements = File('ios/Runner/Runner.entitlements')
      .readAsStringSync();
  final mainDart = File('lib/main.dart').readAsStringSync();
  final flags = File('feature_flags.json').readAsStringSync();

  String? plistArray(String key) => RegExp(
    '<key>$key</key>\\s*<array>(.*?)</array>',
    dotAll: true,
  ).firstMatch(infoPlist)?.group(1);

  test('the refresh task is permitted in Info.plist', () {
    final id = RegExp(r'static let refreshTaskID = "([^"]+)"')
        .firstMatch(appDelegate)
        ?.group(1);
    expect(id, isNotNull, reason: 'refreshTaskID in AppDelegate.swift');
    expect(
      plistArray('BGTaskSchedulerPermittedIdentifiers'),
      contains('<string>$id</string>'),
    );
  });

  test('background app refresh is declared (needed by BGAppRefreshTask)', () {
    expect(plistArray('UIBackgroundModes'), contains('<string>fetch</string>'));
  });

  test('no feature flag strips the background setup from a build', () {
    expect(flags, isNot(contains('"fetch"')));
    expect(flags, isNot(contains('BGTaskSchedulerPermittedIdentifiers')));
    expect(flags, isNot(contains('background-delivery')));
  });

  test('HealthKit background delivery is entitled', () {
    expect(
      entitlements,
      matches(
        RegExp(
          r'<key>com\.apple\.developer\.healthkit\.background-delivery</key>\s*<true/>',
        ),
      ),
    );
  });

  test('every launch registers and schedules the wake-ups', () {
    expect(appDelegate, contains('wake.start()'));
    expect(
      appDelegate,
      contains('BGTaskScheduler.shared.register(forTaskWithIdentifier:'),
    );
    expect(appDelegate, contains('BGTaskScheduler.shared.submit('));
    // Rescheduled each time the app goes to the background and each run.
    expect(appDelegate, contains('didEnterBackgroundNotification'));
    expect(appDelegate, contains('self.scheduleRefreshTask()'));
    expect(
      appDelegate,
      contains('enableBackgroundDelivery(for: glucose, frequency: .immediate)'),
    );
  });

  test('the headless engine has its Dart entry point', () {
    expect(appDelegate, contains('withEntrypoint: "backgroundRefresh"'));
    expect(
      mainDart,
      matches(
        RegExp(
          r"@pragma\('vm:entry-point'\)\s*Future<void> backgroundRefresh\(",
        ),
      ),
    );
  });

  test('whether the app is open comes from the system, not Flutter', () {
    // Flutter's lifecycle state can stay "resumed" in the background;
    // trusting it skipped the background sync and spent the widgets'
    // refresh budget.
    final deps = File('lib/app/dependencies.dart').readAsStringSync();
    expect(deps, isNot(contains('lifecycleState ==')));
    expect(deps, contains('inFront: appInFront'));
    expect(
      appDelegate,
      contains('arguments: ["inFront": state == .active, "reason": reason]'),
    );
    expect(
      appDelegate,
      matches(
        RegExp(
          r'case "inFront":\s*result\(UIApplication\.shared\.applicationState == \.active\)',
        ),
      ),
    );
  });

  test('widgets are reloaded only on publish, never on store', () {
    // Unconditional reloads spend the widgets' refresh budget; see
    // WidgetRedrawGate in steady_features.
    final reloads = 'reloadTimelines'.allMatches(appDelegate).length;
    expect(reloads, 1);
    expect(
      appDelegate,
      matches(
        RegExp(
          r'if call\.method == "publish" \{\s*WidgetCenter\.shared\.reloadTimelines',
        ),
      ),
    );
  });
}
