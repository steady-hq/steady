import 'package:flutter/services.dart';
import 'package:source_health/source_health.dart';
import 'package:steady_core/steady_core.dart';

/// `steady/health`: on iOS saves glucose to Apple Health with sync tags
/// (`registerHealthChannel` in ios/Runner/AppDelegate.swift); on Android
/// asks Health Connect for access in one sheet and opens its permissions
/// page (MainActivity.kt).
///
/// The health plugin saves no `HKMetadataKeySyncIdentifier` or
/// `HKMetadataKeySyncVersion`, and without them Apple Health keeps a
/// second copy of a reading saved twice. With them it replaces the first.
const healthChannel = MethodChannel('steady/health');

/// Saves [saves] in one call to `saveGlucose`. The native side answers an
/// error code: `denied` when saving glucose is not allowed, `invalid` for
/// a malformed sample, `failed` for anything else.
Future<void> saveGlucoseOverChannel(
  List<GlucoseSave> saves, {
  MethodChannel channel = healthChannel,
}) async {
  if (saves.isEmpty) return;
  try {
    await channel.invokeMethod<void>('saveGlucose', [
      for (final s in saves) s.toMap(),
    ]);
  } on PlatformException catch (e) {
    throw SourceException(switch (e.code) {
      'denied' => SourceErrorKind.permissionDenied,
      'unavailable' => SourceErrorKind.unavailable,
      _ => SourceErrorKind.unknown,
    }, e.message ?? e.code);
  } on MissingPluginException catch (e) {
    throw SourceException(
      SourceErrorKind.unavailable,
      e.message ?? 'no channel',
    );
  }
}

/// Android: asks Health Connect for [permissions] in one sheet
/// (`requestPermissions` in MainActivity.kt) and answers those granted.
/// The native side drops older history and background reads where this
/// Health Connect lacks them.
Future<Set<String>> requestHealthConnectPermissions(
  List<String> permissions, {
  MethodChannel channel = healthChannel,
}) async {
  final granted = await channel.invokeListMethod<String>(
    'requestPermissions',
    permissions,
  );
  return {...?granted};
}

/// Android: opens Health Connect's page for apps' access, where access is
/// changed once it was asked for. Answers whether it opened.
Future<bool> openHealthConnectAccess({
  MethodChannel channel = healthChannel,
}) async {
  try {
    return await channel.invokeMethod<bool>('openHealthAccess') ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
