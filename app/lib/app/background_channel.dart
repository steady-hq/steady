import 'package:flutter/services.dart';

/// `steady/background`: how the phone's background wake-ups reach Dart
/// (`BackgroundWake` in ios/Runner/AppDelegate.swift, `RefreshJob` in
/// the Android app).
///
/// The native side calls `refresh({inFront, reason})` on the app's engine
/// when HealthKit has new glucose, iOS runs a background app refresh or
/// Android runs the periodic refresh job: `inFront` is whether the app is
/// open on screen, from the system (`UIApplication.applicationState`, the
/// activity's state on Android), and `reason` names the wake-up (`health`,
/// `task` or `job`). A short-lived background engine calls `done`
/// back when it has finished.
const backgroundChannel = MethodChannel('steady/background');

/// Answers `refresh` by running [refresh] and replying when it is done.
/// Without arguments (an older native side) the app counts as not in
/// front.
void answerBackgroundRefresh(
  Future<void> Function({required bool inFront, required String reason})
  refresh,
) {
  backgroundChannel.setMethodCallHandler((call) async {
    if (call.method != 'refresh') {
      throw MissingPluginException('No ${call.method} on steady/background');
    }
    final args = call.arguments is Map ? call.arguments as Map : const {};
    await refresh(
      inFront: args['inFront'] == true,
      reason: args['reason'] is String ? args['reason'] as String : 'wake',
    );
    return null;
  });
}

/// Tells the native side the background engine's work is done.
Future<void> reportBackgroundDone() async {
  try {
    await backgroundChannel.invokeMethod<void>('done');
  } on MissingPluginException {
    // No native side (tests).
  }
}
