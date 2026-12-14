import 'package:source_demo/source_demo.dart';
import 'package:steady_core/steady_core.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 11, 30, 17, 41);

  test('one night per past day, from late evening to early morning', () {
    const model = DemoModel();
    final nights = sleepSessions(demoSleepLog(model, now, days: 7));
    expect(nights, hasLength(7));
    for (final n in nights) {
      expect(n.start.hour == 22 || n.start.hour == 23, isTrue, reason: '$n');
      expect(n.end.hour, inInclusiveRange(6, 7), reason: '$n');
      expect(n.asleep.inHours, inInclusiveRange(6, 8), reason: '$n');
      expect(n.interruptions, inInclusiveRange(0, 2));
    }
    expect(nights.any((n) => n.interruptions > 0), isTrue);
  });

  test('samples are sleep, in the window, with awake gaps left out', () {
    const model = DemoModel(utcOffset: Duration(hours: 5, minutes: 30));
    final log = demoSleepLog(model, now);
    expect(log, isNotEmpty);
    for (final s in log) {
      expect(s.kind, ActivitySampleKind.sleep);
      expect(s.end.isAfter(s.start), isTrue);
      expect(s.end.isAfter(now), isFalse);
      expect(now.difference(s.start).inDays, lessThan(15));
      expect(s.value, closeTo(s.duration.inMinutes, 1));
    }
    // Stretches of one night never touch, so awakenings stay visible.
    expect(sleepBlocks(log), hasLength(log.length));
  });

  test('a night still going on is left out', () {
    const model = DemoModel();
    final early = DateTime.utc(2026, 11, 30, 3);
    final nights = sleepSessions(demoSleepLog(model, early, days: 2));
    expect(nights, hasLength(1));
    expect(nights.single.end.day, 29);
  });

  test('the same nights at any later moment', () {
    const model = DemoModel();
    final a = demoSleepLog(model, now, days: 3);
    final b = demoSleepLog(model, now.add(const Duration(hours: 2)), days: 3);
    expect(b, a);
  });
}
