import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

final _now = DateTime.utc(2026, 11, 30, 12);

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeSleepSource source;
  late InMemoryWorkoutImportStore store;
  late InMemoryActivityRepository activity;
  late SleepImporter importer;

  setUp(() {
    source = FakeSleepSource(
      stored: [
        ActivitySample(
          start: _now.subtract(const Duration(hours: 13)),
          end: _now.subtract(const Duration(hours: 6)),
          kind: ActivitySampleKind.sleep,
          value: 400,
        ),
      ],
    );
    store = InMemoryWorkoutImportStore();
    activity = InMemoryActivityRepository();
    importer = SleepImporter(
      source: source,
      activity: activity,
      store: store,
      clock: () => _now,
    );
  });

  test('without a health store the row is hidden', () async {
    final cubit = SleepImportCubit(importer: null, store: store);
    expect(cubit.state.available, isFalse);
    await cubit.setEnabled(true);
    expect((await store.read()).enabled, isFalse);
    await cubit.close();
  });

  test('turning it on asks for sleep and reads the last two weeks', () async {
    final cubit = SleepImportCubit(importer: importer, store: store);
    await _flush();
    expect(cubit.state.footer, SleepImportCopy.footer('Apple Health'));
    await cubit.setEnabled(true);
    await _flush();
    expect(source.accessRequests, 1);
    expect(cubit.state.enabled, isTrue);
    expect(cubit.hasProblem, isFalse);
    expect(
      await activity.range(_now.subtract(const Duration(days: 1)), _now),
      hasLength(1),
    );
    await cubit.close();
  });

  test('declined access says where to allow it', () async {
    source.grant = false;
    final cubit = SleepImportCubit(importer: importer, store: store);
    await cubit.setEnabled(true);
    expect(cubit.state.footer, SleepImportCopy.declined('Apple Health'));
    expect(cubit.hasProblem, isTrue);
    await cubit.close();
  });

  test('a failed read says it will try again', () async {
    source.failure = StateError('offline');
    final cubit = SleepImportCubit(importer: importer, store: store);
    await cubit.setEnabled(true);
    expect(cubit.state.footer, SleepImportCopy.failed('Apple Health'));
    await cubit.close();
  });
}
