import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_core/steady_core.dart';

/// `feature_flags.json` (read by the build) and [SteadyFlags] (read by
/// the app) list the same flags.
void main() {
  final manifest =
      jsonDecode(File('feature_flags.json').readAsStringSync()) as Map;
  final flags = (manifest['flags'] as Map).cast<String, Map<String, Object?>>();

  test('the build manifest and the registry name the same flags', () {
    expect(flags.keys.toSet(), SteadyFlags.all.map((f) => f.key).toSet());
  });

  test('every flag is built into test builds', () {
    for (final e in flags.entries) {
      expect((e.value['built'] as Map)['test'], isTrue, reason: e.key);
    }
  });

  test('without a define, tests run as a test build (debug)', () {
    expect(buildProfile, BuildProfile.test);
  });

  test('the diagnostics line names the profile and each flag', () {
    expect(
      describeFlags(FeatureFlags(profile: BuildProfile.test)),
      'test build: librelinkup=on, libre3_ble=on',
    );
    expect(
      describeFlags(
        FeatureFlags(
          profile: BuildProfile.test,
          overrides: {'librelinkup': false},
        ),
      ),
      'test build: librelinkup=off (changed), libre3_ble=on',
    );
    expect(
      describeFlags(FeatureFlags.store()),
      'store build: librelinkup=on, libre3_ble=off',
    );
  });
}
