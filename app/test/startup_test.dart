import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady/app/startup.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_data/steady_data.dart';

import 'helpers/pump_app.dart';

/// A launch that cannot read the saved data must never look like a new
/// install, and must leave the data as it is.
void main() {
  group('saved data that cannot be read', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    late Directory support;
    late File db;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final at = DateTime.utc(2026, 3, 1, 12);

    setUp(() async {
      support = Directory.systemTemp.createTempSync('startup');
      db = File('${support.path}/db/${SteadyStorage.fileName}');
      messenger.setMockMethodCallHandler(channel, (_) async => support.path);
      final storage = await SteadyStorage.open(db.parent);
      await storage.settings.write(
        const AppSettings(disclaimerAccepted: true, onboardingComplete: true),
      );
      await storage.glucose.upsert([
        GlucoseReading(time: at, mgdl: 101, source: SourceId.health),
      ]);
      await storage.close();
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      support.deleteSync(recursive: true);
    });

    // A directory in the file's place cannot be opened as a database, for
    // any user the tests run as.
    void lock() {
      db.renameSync('${support.path}/kept');
      Directory(db.path).createSync();
    }

    void unlock() {
      Directory(db.path).deleteSync();
      File('${support.path}/kept').renameSync(db.path);
    }

    test('fails instead of starting empty, and writes nothing', () async {
      lock();
      final before = File('${support.path}/kept').readAsBytesSync();
      await expectLater(
        AppDependencies.production(),
        throwsA(isA<StorageUnavailable>()),
      );
      expect(File('${support.path}/kept').readAsBytesSync(), before);
      expect(
        support.listSync().map((f) => f.uri.pathSegments.last),
        isNot(contains('source_flags.json')),
      );
    });

    test('opens with setup and history once readable', () async {
      lock();
      var waits = 0;
      final deps = await openWhenReadable(
        AppDependencies.production,
        onWaiting: () {
          waits++;
          unlock();
        },
        retryEvery: Duration.zero,
      );
      // Only the storage was used; nothing else was started.
      addTearDown(deps.onDispose!);
      expect(waits, 1);
      expect((await deps.settings.read()).onboardingComplete, isTrue);
      final kept = await deps.readings.latest();
      expect(kept?.mgdl, 101);
    });
  });

  test('other errors are not retried', () async {
    await expectLater(
      openWhenReadable<int>(
        () async => throw StateError('bug'),
        onWaiting: () => fail('should not wait'),
      ),
      throwsStateError,
    );
  });

  testWidgets('waiting explains itself only after a moment', (tester) async {
    await tester.pumpWidget(const WaitingForDataApp());
    expect(find.text(WaitingForDataApp.title), findsNothing);
    await tester.pump(WaitingForDataApp.quietFor);
    expect(find.text(WaitingForDataApp.title), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('waiting, ${brightness.name}', tags: 'golden', (tester) async {
      await usePhoneSurface(tester);
      await tester.pumpWidget(WaitingForDataApp(brightness: brightness));
      await tester.pump(WaitingForDataApp.quietFor);
      await expectLater(
        find.byType(WaitingForDataApp),
        matchesGoldenFile('goldens/shell/waiting_${brightness.name}.png'),
      );
    });
  }
}
