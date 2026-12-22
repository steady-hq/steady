import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:source_health/source_health.dart';
import 'package:steady_core/steady_core.dart';

/// The plugin, with only the call the Health Connect sheet path makes.
final class _QuietHealth extends Fake implements Health {
  @override
  Future<void> configure() async {}
}

void main() {
  group('HealthConnectPermissions.forReads', () {
    test('asks each read, then older history and background reads', () {
      expect(HealthConnectPermissions.forReads(HealthConnectRead.values), [
        'android.permission.health.READ_BLOOD_GLUCOSE',
        'android.permission.health.READ_STEPS',
        'android.permission.health.READ_EXERCISE',
        'android.permission.health.READ_SLEEP',
        'android.permission.health.READ_HEALTH_DATA_HISTORY',
        'android.permission.health.READ_HEALTH_DATA_IN_BACKGROUND',
      ]);
    });

    test('glucose alone still brings older history', () {
      expect(HealthConnectPermissions.forReads([HealthConnectRead.glucose]), [
        HealthConnectPermissions.glucose,
        HealthConnectPermissions.history,
        HealthConnectPermissions.background,
      ]);
    });

    test('nothing to read asks nothing', () {
      expect(HealthConnectPermissions.forReads(const []), isEmpty);
    });
  });

  group('HealthConnectPermissions.grantedAnyRead', () {
    test('only history or background is not access to any data', () {
      expect(
        HealthConnectPermissions.grantedAnyRead({
          HealthConnectPermissions.history,
          HealthConnectPermissions.background,
        }),
        isFalse,
      );
      expect(HealthConnectPermissions.grantedAnyRead({}), isFalse);
    });

    test('any read counts', () {
      expect(
        HealthConnectPermissions.grantedAnyRead({
          HealthConnectPermissions.sleep,
        }),
        isTrue,
      );
    });
  });

  group('PluginHealthGateway on Android', () {
    late List<List<String>> asked;
    late Set<String> answer;

    PluginHealthGateway gateway() => PluginHealthGateway(
      health: _QuietHealth(),
      ios: false,
      healthConnectRequester: (permissions) async {
        asked.add(permissions);
        return answer;
      },
    );

    setUp(() {
      asked = [];
      answer = {};
    });

    test('connecting glucose asks one sheet with older history', () async {
      answer = {HealthConnectPermissions.glucose};
      expect(await gateway().requestAccess(), isTrue);
      expect(asked, [
        [
          HealthConnectPermissions.glucose,
          HealthConnectPermissions.history,
          HealthConnectPermissions.background,
        ],
      ]);
    });

    test('everything Steady reads goes in one sheet', () async {
      answer = {HealthConnectPermissions.steps};
      expect(await gateway().requestReadAccess(), isTrue);
      expect(
        asked.single,
        HealthConnectPermissions.forReads(HealthConnectRead.values),
      );
    });

    test('a sheet closed with nothing allowed answers false', () async {
      answer = {HealthConnectPermissions.history};
      expect(await gateway().requestReadAccess(), isFalse);
    });

    test('a channel failure becomes a SourceException', () async {
      final failing = PluginHealthGateway(
        health: _QuietHealth(),
        ios: false,
        healthConnectRequester: (_) async =>
            throw PlatformException(code: 'failed'),
      );
      expect(failing.requestAccess(), throwsA(isA<SourceException>()));
    });
  });
}
