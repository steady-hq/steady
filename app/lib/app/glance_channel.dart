import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:steady_core/steady_core.dart';

/// Hands each [GlanceSnapshot] to the native side over `steady/glance`,
/// as the JSON of [GlanceSnapshot.toJson]: `publish` keeps it and redraws
/// the widgets, `store` (a publish with `redraw` false) only keeps it.
///
/// iOS keeps it in the keychain group shared with the widget extension,
/// updates the live view, and on `publish` reloads the widgets
/// (`AppDelegate.swift`); Android keeps it in the widget's preferences
/// and redraws it either way (`GlanceWidgetProvider.kt`).
final class ChannelGlancePublisher implements GlancePublisher {
  const ChannelGlancePublisher([this.channel = glanceChannel]);

  static const glanceChannel = MethodChannel('steady/glance');

  final MethodChannel channel;

  @override
  Future<void> publish(GlanceSnapshot snapshot, {bool redraw = true}) =>
      channel.invokeMethod<void>(
        redraw ? 'publish' : 'store',
        jsonEncode(snapshot.toJson()),
      );
}
