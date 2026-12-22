import 'package:flutter/services.dart';

/// The version Settings shows, read from the installed app at launch.
///
/// The release pipeline may give an upload a newer version than the one in
/// `pubspec.yaml` (when the App Store has already closed that one), and it
/// writes that version into the app bundle. Reading the bundle at runtime
/// keeps Settings in step with what testers and the App Store see, so the
/// source never needs a version bump after a release.
///
/// iOS answers from `CFBundleShortVersionString` / `CFBundleVersion`
/// (`AppDelegate.swift`), Android from `versionName` / `versionCode`
/// (`MainActivity.kt`), over `steady/app`.
const appChannel = MethodChannel('steady/app');

/// "26.12.1 (2612022045)" from the installed app. When the platform has no
/// answer (tests, web), falls back to [defined] (the `STEADY_VERSION`
/// build define), then to "local build".
Future<String> installedVersion({
  MethodChannel channel = appChannel,
  String defined = const String.fromEnvironment('STEADY_VERSION'),
}) async {
  Map<Object?, Object?>? info;
  try {
    info = await channel.invokeMapMethod<Object?, Object?>('version');
  } on Object {
    info = null;
  }
  return versionLabel(info) ?? (defined.isEmpty ? 'local build' : defined);
}

/// "version (build)" from the platform's answer, or null when it has no
/// version. A missing or empty build number shows the version alone.
String? versionLabel(Map<Object?, Object?>? info) {
  final version = _text(info?['version']);
  if (version == null) return null;
  final build = _text(info?['build']);
  return build == null ? version : '$version ($build)';
}

String? _text(Object? value) {
  final s = value?.toString().trim();
  return s == null || s.isEmpty ? null : s;
}

/// The phone, for support reports: "iOS 18.1" and "iPhone16,2" from the
/// platform (`device()` on `steady/app`), or what Dart knows when it has
/// no answer (tests, older builds).
Future<({String system, String model})> installedDevice({
  MethodChannel channel = appChannel,
  String fallbackSystem = '',
}) async {
  Map<Object?, Object?>? info;
  try {
    info = await channel.invokeMapMethod<Object?, Object?>('device');
  } on Object {
    info = null;
  }
  return (
    system:
        _text(info?['system']) ??
        (fallbackSystem.isEmpty ? 'unknown' : fallbackSystem),
    model: _text(info?['model']) ?? 'unknown',
  );
}

/// Whether the app is open on screen, as the system says
/// (`UIApplication.applicationState == .active`, `inFront()` on
/// `steady/app`). Flutter's own lifecycle state can be wrong after a
/// background launch or when the system skips a scene transition, and a
/// wrong "in front" spends the widgets' refresh budget and skips syncs.
/// False when the platform has no answer (tests, Android, a background
/// copy of the app).
Future<bool> appInFront({MethodChannel channel = appChannel}) async {
  try {
    return await channel.invokeMethod<bool>('inFront') ?? false;
  } on Object {
    return false;
  }
}
