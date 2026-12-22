import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_health/source_health.dart';
import 'package:steady/app/health_channel.dart';
import 'package:steady_core/steady_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(healthChannel, null));

  final saves = glucoseSaves([
    GlucoseReading(
      time: DateTime(2026, 12, 9, 8),
      mgdl: 104,
      source: SourceId.libreLinkUp,
    ),
    GlucoseReading(
      time: DateTime(2026, 12, 9, 8, 5),
      mgdl: 110,
      source: SourceId.libreLinkUp,
    ),
  ], DateTime(2026, 12, 9, 9));

  test('sends all samples with their sync tags in one call', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(healthChannel, (call) async {
      calls.add(call);
      return null;
    });
    await saveGlucoseOverChannel(saves);
    expect(calls.single.method, 'saveGlucose');
    expect(calls.single.arguments, [for (final s in saves) s.toMap()]);
  });

  test('sends nothing for no samples', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(healthChannel, (call) async {
      calls++;
      return null;
    });
    await saveGlucoseOverChannel(const []);
    expect(calls, 0);
  });

  test('turns native errors into source errors', () async {
    messenger.setMockMethodCallHandler(healthChannel, (call) async {
      throw PlatformException(code: 'denied', message: 'Not authorized');
    });
    await expectLater(
      saveGlucoseOverChannel(saves),
      throwsA(
        isA<SourceException>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.permissionDenied,
        ),
      ),
    );
  });

  group('Android', () {
    test('asks Health Connect for all permissions in one call', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(healthChannel, (call) async {
        calls.add(call);
        return [HealthConnectPermissions.glucose];
      });
      final granted = await requestHealthConnectPermissions(
        HealthConnectPermissions.forReads([HealthConnectRead.glucose]),
      );
      expect(calls.single.method, 'requestPermissions');
      expect(calls.single.arguments, [
        HealthConnectPermissions.glucose,
        HealthConnectPermissions.history,
        HealthConnectPermissions.background,
      ]);
      expect(granted, {HealthConnectPermissions.glucose});
    });

    test('opens Health Connect, and a refusal is no crash', () async {
      messenger.setMockMethodCallHandler(healthChannel, (call) async {
        expect(call.method, 'openHealthAccess');
        return true;
      });
      expect(await openHealthConnectAccess(), isTrue);

      messenger.setMockMethodCallHandler(healthChannel, (call) async {
        throw PlatformException(code: 'error', message: 'Permission Denial');
      });
      expect(await openHealthConnectAccess(), isFalse);
    });
  });
}
