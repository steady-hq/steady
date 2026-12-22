import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/app_version.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void answer(Future<Object?>? Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(appChannel, handler);
    addTearDown(() => messenger.setMockMethodCallHandler(appChannel, null));
  }

  group('installedVersion', () {
    test('shows the version and build the installed app reports', () async {
      final calls = <String>[];
      answer((call) async {
        calls.add(call.method);
        return {'version': '26.12.2', 'build': '2612022045'};
      });

      // The bundle wins over the build define: the release pipeline may
      // have moved the upload to a newer version than the source says.
      expect(
        await installedVersion(defined: '26.12.1 (2612022045)'),
        '26.12.2 (2612022045)',
      );
      expect(calls, ['version']);
    });

    test('falls back to the build define when no platform answers', () async {
      expect(
        await installedVersion(defined: '26.12.1 (2612022045)'),
        '26.12.1 (2612022045)',
      );
    });

    test('says local build when nothing is known', () async {
      expect(await installedVersion(defined: ''), 'local build');
    });

    test('falls back when the platform call fails', () async {
      answer((call) async => throw PlatformException(code: 'boom'));
      expect(await installedVersion(defined: ''), 'local build');
    });

    test('falls back when the platform has no version', () async {
      answer((call) async => {'version': '', 'build': '1'});
      expect(await installedVersion(defined: 'x'), 'x');
    });
  });

  group('versionLabel', () {
    test('joins version and build', () {
      expect(versionLabel({'version': '26.12.1', 'build': '7'}), '26.12.1 (7)');
    });

    test('shows the version alone without a build', () {
      expect(versionLabel({'version': '26.12.1'}), '26.12.1');
      expect(versionLabel({'version': '26.12.1', 'build': ' '}), '26.12.1');
    });

    test('is null without a version', () {
      expect(versionLabel(null), isNull);
      expect(versionLabel({'build': '7'}), isNull);
    });
  });

  group('appInFront', () {
    test('is what the system says', () async {
      answer((call) async => call.method == 'inFront' ? false : null);
      expect(await appInFront(), isFalse);
      answer((call) async => call.method == 'inFront' ? true : null);
      expect(await appInFront(), isTrue);
    });

    test('is false without a native side', () async {
      expect(await appInFront(), isFalse);
    });
  });
}
