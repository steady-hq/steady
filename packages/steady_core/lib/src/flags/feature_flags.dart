import 'dart:convert';

import '../ports/repositories.dart';

/// What a build is for, fixed when it is made
/// (`--dart-define=STEADY_PROFILE=test|store`).
///
/// Test builds go to TestFlight: new work is on by default and can be
/// switched on the phone. Store builds are the ones sent to App Review:
/// they use the store defaults and cannot be changed on the phone.
enum BuildProfile {
  test,
  store;

  /// The profile named by [name]; anything else is [store], so a build
  /// made with a missing or mistyped define never shows test features.
  static BuildProfile parse(String name) =>
      name.trim().toLowerCase() == 'test' ? test : store;
}

/// One switchable feature.
///
/// [builtIn] says whether the feature is in this binary at all. It comes
/// from a build-time define, so when it is false the code behind the flag
/// is unreachable and the native setup it needs (Info.plist keys,
/// entitlements) is left out of the build by `scripts/build_flags.py`.
final class FeatureFlag {
  const FeatureFlag({
    required this.key,
    required this.title,
    required this.description,
    required this.testDefault,
    required this.storeDefault,
    this.builtIn = true,
  });

  /// Stable id, the same as in `app/feature_flags.json`.
  final String key;
  final String title;
  final String description;
  final bool testDefault;
  final bool storeDefault;
  final bool builtIn;

  bool defaultFor(BuildProfile profile) => switch (profile) {
    BuildProfile.test => testDefault,
    BuildProfile.store => storeDefault,
  };
}

/// Every flag in the app. Add a flag here and in `app/feature_flags.json`
/// (a test keeps the two in step).
abstract final class SteadyFlags {
  /// New setups can pick LibreLinkUp. A phone already connected to it
  /// keeps it whatever this says.
  static const libreLinkUp = FeatureFlag(
    key: 'librelinkup',
    title: 'LibreLinkUp',
    description: 'Glucose source in setup',
    testDefault: true,
    storeDefault: true,
    builtIn: bool.fromEnvironment(
      'STEADY_FLAG_LIBRELINKUP',
      defaultValue: true,
    ),
  );

  /// New setups can connect to a Libre 3 sensor over Bluetooth. Left out
  /// of store builds, with its plugins and permissions.
  static const libre3Ble = FeatureFlag(
    key: 'libre3_ble',
    title: 'Libre 3 over Bluetooth',
    description: 'Glucose source in setup',
    testDefault: true,
    storeDefault: false,
    builtIn: bool.fromEnvironment('STEADY_FLAG_LIBRE3_BLE', defaultValue: true),
  );

  static const all = [libreLinkUp, libre3Ble];
}

/// The value of every flag for this run of the app.
///
/// A flag is off when its feature is not built in. Otherwise a test build
/// uses the on-device override if there is one, then the test default; a
/// store build always uses the store default and ignores overrides.
final class FeatureFlags {
  FeatureFlags({
    required this.profile,
    this.flags = SteadyFlags.all,
    Map<String, bool> overrides = const {},
  }) : overrides = profile == BuildProfile.test
           ? Map.unmodifiable(overrides)
           : const {};

  /// Store defaults, no overrides: what tests and App Review see.
  factory FeatureFlags.store() => FeatureFlags(profile: BuildProfile.store);

  final BuildProfile profile;
  final List<FeatureFlag> flags;

  /// The overrides in effect (always empty in a store build).
  final Map<String, bool> overrides;

  /// Whether flags can be changed on this phone.
  bool get editable => profile == BuildProfile.test;

  bool isOn(FeatureFlag flag) {
    if (!flag.builtIn) return false;
    return overrides[flag.key] ?? flag.defaultFor(profile);
  }

  /// Whether [flag] differs from its default because of an override.
  bool isOverridden(FeatureFlag flag) =>
      flag.builtIn &&
      overrides.containsKey(flag.key) &&
      overrides[flag.key] != flag.defaultFor(profile);
}

/// Where on-device flag overrides are kept. Local only: never synced,
/// backed up to a server or sent anywhere.
abstract interface class FeatureFlagStore {
  /// The overrides, by flag key; empty when there are none or they can't
  /// be read.
  Future<Map<String, bool>> read();

  /// Sets [key] to [value], or removes its override when [value] is null.
  Future<void> write(String key, bool? value);

  /// Removes every override.
  Future<void> clear();
}

/// A [FeatureFlagStore] kept as one JSON value in a key-value store.
final class KeyValueFeatureFlagStore implements FeatureFlagStore {
  KeyValueFeatureFlagStore(this.store, {this.key = 'feature_flags'});

  final SecretStore store;
  final String key;

  @override
  Future<Map<String, bool>> read() async {
    try {
      final raw = await store.read(key);
      if (raw == null) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.value is bool) '${e.key}': e.value as bool,
      };
    } on Object {
      return {};
    }
  }

  @override
  Future<void> write(String flag, bool? value) async {
    final values = await read();
    if (value == null) {
      values.remove(flag);
    } else {
      values[flag] = value;
    }
    if (values.isEmpty) {
      await store.delete(key);
    } else {
      await store.write(key, jsonEncode(values));
    }
  }

  @override
  Future<void> clear() => store.delete(key);
}
