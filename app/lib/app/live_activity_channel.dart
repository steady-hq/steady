import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:steady_core/steady_core.dart';

import 'glance_channel.dart';

/// The live glucose view (`LiveGlanceActivity` on iOS, the quiet ongoing
/// notification `LiveGlanceNotification` on Android), over the widgets'
/// `steady/glance` channel:
///
/// - `liveSupport()` answers `unsupported`, `turnedOff` or `available`;
/// - `liveShow(json)` updates the running view with the snapshot, or
///   starts one (on Android first asking to post notifications), and
///   answers what it did;
/// - `liveEnd()` ends it.
///
/// Every `publish` on the same channel also updates a running view, so
/// background wake-ups keep it fresh without the app in front.
final class ChannelLiveActivityHost implements LiveActivityHost {
  const ChannelLiveActivityHost([
    this.channel = ChannelGlancePublisher.glanceChannel,
  ]);

  final MethodChannel channel;

  @override
  Future<LiveActivitySupport> support() async {
    try {
      return switch (await channel.invokeMethod<String>('liveSupport')) {
        'available' => LiveActivitySupport.available,
        'turnedOff' => LiveActivitySupport.turnedOffInSystem,
        _ => LiveActivitySupport.unsupported,
      };
    } on MissingPluginException {
      return LiveActivitySupport.unsupported;
    }
  }

  @override
  Future<String?> show(GlanceSnapshot snapshot) =>
      channel.invokeMethod<String>('liveShow', jsonEncode(snapshot.toJson()));

  @override
  Future<void> end() => channel.invokeMethod<void>('liveEnd');
}
