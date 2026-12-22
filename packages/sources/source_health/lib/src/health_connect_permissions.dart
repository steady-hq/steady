/// Health Connect permission names for what Steady reads, for asking them
/// all in one sheet on Android.
library;

/// Asks Health Connect for permission names in one sheet and answers
/// those granted (the app's `steady/health` channel).
typedef HealthConnectPermissionRequester = Future<Set<String>> Function(
  List<String> permissions,
);

/// One kind Steady reads from Health Connect.
enum HealthConnectRead { glucose, steps, workouts, sleep }

abstract final class HealthConnectPermissions {
  static const _prefix = 'android.permission.health.';

  static const glucose = '${_prefix}READ_BLOOD_GLUCOSE';
  static const steps = '${_prefix}READ_STEPS';

  /// Workouts are exercise sessions.
  static const workouts = '${_prefix}READ_EXERCISE';

  /// Every sleep stage is part of one sleep session.
  static const sleep = '${_prefix}READ_SLEEP';

  /// Readings from before the first grant. Without it Health Connect
  /// gives only the 30 days before Steady was connected, where Apple
  /// Health gives all.
  static const history = '${_prefix}READ_HEALTH_DATA_HISTORY';

  /// Reads while Steady is closed, so the background refresh can keep
  /// the widgets and the live reading fresh.
  static const background = '${_prefix}READ_HEALTH_DATA_IN_BACKGROUND';

  /// The permissions for [reads], then older history and background
  /// reads, which come with any read.
  static List<String> forReads(Iterable<HealthConnectRead> reads) {
    final names = [
      for (final r in reads)
        switch (r) {
          HealthConnectRead.glucose => glucose,
          HealthConnectRead.steps => steps,
          HealthConnectRead.workouts => workouts,
          HealthConnectRead.sleep => sleep,
        },
    ];
    if (names.isEmpty) return const [];
    return [
      ...{...names},
      history,
      background,
    ];
  }

  /// Whether [granted] holds any of the reads asked for, as the plugin
  /// answers its own sheet: true when something was allowed.
  static bool grantedAnyRead(Set<String> granted) =>
      granted.any((p) => p != history && p != background);
}
