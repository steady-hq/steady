import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/background_log.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';

void main() {
  late Directory dir;
  late FakeClock clock;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('bg_log');
    clock = FakeClock(DateTime(2026, 12, 22, 3, 15));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a wake-up\'s widget lines come back in the next app start', () async {
    final file = File('${dir.path}/background_log.txt');

    // A short-lived background copy of the app.
    final background = DiagnosticsLog(clock: clock.call);
    final kept = BackgroundLogFile(file)..follow(background);
    background
      ..add('storage', 'opened')
      ..add('widgets', 'wake in a background copy of the app');
    clock.advance(const Duration(seconds: 2));
    background.add('widgets', 'background: widgets redrawn');
    await kept.take().then((lines) async {
      // take() empties the file; put the lines back for the app below.
      await file.writeAsString('${lines.join('\n')}\n');
    });

    // The app starts later.
    clock.advance(const Duration(hours: 1));
    final app = DiagnosticsLog(clock: clock.call);
    await BackgroundLogFile(file).restoreInto(app);

    expect(app.lines.map((l) => '${l.tag}: ${l.message}'), [
      'background: 2026-12-22 03:15:00 wake in a background copy of the app',
      'background: 2026-12-22 03:15:02 background: widgets redrawn',
    ]);
    expect(file.existsSync(), isFalse);
  });

  test('keeps only the newest lines', () async {
    final file = File('${dir.path}/background_log.txt');
    final log = DiagnosticsLog(clock: clock.call);
    final kept = BackgroundLogFile(file, keep: 3)..follow(log);
    for (var i = 0; i < 5; i++) {
      log.add('widgets', 'line $i');
    }
    final lines = await kept.take();
    expect(lines.map((l) => l.split(' ').last), ['2', '3', '4']);
  });

  test('without a file there is nothing to restore', () async {
    final log = DiagnosticsLog(clock: clock.call);
    await BackgroundLogFile(File('${dir.path}/none.txt')).restoreInto(log);
    expect(log.lines, isEmpty);
  });
}
