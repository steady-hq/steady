import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/glance_channel.dart';
import 'package:steady_core/steady_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sends the snapshot as JSON over steady/glance', () async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ChannelGlancePublisher.glanceChannel, (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        ChannelGlancePublisher.glanceChannel,
        null,
      ),
    );

    final snapshot = GlanceSnapshot(
      generatedAt: DateTime(2026, 12, 2, 9, 41),
      readingTime: DateTime(2026, 12, 2, 9, 40),
      mgdl: 112,
      valueText: '112',
      unitLabel: 'mg/dL',
      trend: Trend.flat,
      band: GlucoseBand.inRange,
      isStale: false,
      targetLow: 70,
      targetHigh: 180,
      moments: [
        GlanceMoment(DateTime(2026, 12, 2, 9, 41), '1 min ago', isStale: false),
      ],
    );
    await const ChannelGlancePublisher().publish(snapshot);

    expect(calls.single.method, 'publish');
    final json = jsonDecode(calls.single.arguments as String);
    expect(GlanceSnapshot.fromJson(json as Map<String, Object?>), snapshot);
  });

  test('without redraw, only stores the snapshot', () async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ChannelGlancePublisher.glanceChannel, (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        ChannelGlancePublisher.glanceChannel,
        null,
      ),
    );

    await const ChannelGlancePublisher().publish(
      GlanceSnapshot(
        generatedAt: DateTime(2026, 12, 2),
        valueText: '--',
        unitLabel: 'mg/dL',
        isStale: true,
        targetLow: 70,
        targetHigh: 180,
      ),
      redraw: false,
    );

    expect(calls.single.method, 'store');
  });

  test('a missing native side surfaces as an error', () async {
    await expectLater(
      const ChannelGlancePublisher().publish(
        GlanceSnapshot(
          generatedAt: DateTime(2026, 12, 2),
          valueText: '--',
          unitLabel: 'mg/dL',
          isStale: true,
          targetLow: 70,
          targetHigh: 180,
        ),
      ),
      throwsA(isA<MissingPluginException>()),
    );
  });
}
