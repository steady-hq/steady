import 'package:flutter/services.dart';
import 'package:source_health/source_health.dart';
import 'package:steady_core/steady_core.dart';

/// `steady/health`: saves glucose to Apple Health with sync tags
/// (`registerHealthChannel` in ios/Runner/AppDelegate.swift).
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
