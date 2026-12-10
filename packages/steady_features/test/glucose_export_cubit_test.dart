import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

final _now = DateTime.utc(2026, 12, 2, 12);

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeGlucoseExportTarget target;
  late InMemoryWorkoutImportStore store;
  late InMemoryGlucoseRepository readings;
  late GlucoseExporter exporter;

  setUp(() async {
    target = FakeGlucoseExportTarget();
    store = InMemoryWorkoutImportStore();
    readings = InMemoryGlucoseRepository();
    await readings.upsert([
      for (var i = 0; i < 6; i++)
        GlucoseReading(
          time: _now.subtract(Duration(minutes: 5 * i)),
          mgdl: 110,
          source: SourceId.libre3Ble,
        ),
    ]);
    exporter = GlucoseExporter(
      target: target,
      readings: readings,
      settings: InMemorySettingsStore(
        const AppSettings(activeSource: SourceId.libre3Ble),
      ),
      store: store,
      clock: () => _now,
    );
  });

  test('without a health store the row is hidden', () async {
    final cubit = GlucoseExportCubit(exporter: null, store: store);
    expect(cubit.state.available, isFalse);
    await cubit.setEnabled(true);
    expect((await store.read()).enabled, isFalse);
    await cubit.close();
  });

  test('turning it on asks to save and saves the stored readings', () async {
    final cubit = GlucoseExportCubit(exporter: exporter, store: store);
    await _flush();
    expect(cubit.storeName, 'Apple Health');
    expect(cubit.state.footer, GlucoseExportCopy.footer('Apple Health'));
    await cubit.setEnabled(true);
    await _flush();
    expect(target.accessRequests, 1);
    expect(cubit.state.enabled, isTrue);
    expect(cubit.hasProblem, isFalse);
    expect(target.saved, hasLength(6));
    await cubit.close();
  });

  test('a declined sheet says where to allow it', () async {
    target.grant = false;
    final cubit = GlucoseExportCubit(exporter: exporter, store: store);
    await _flush();
    await cubit.setEnabled(true);
    expect(cubit.state.enabled, isFalse);
    expect(cubit.state.footer, GlucoseExportCopy.declined('Apple Health'));
    expect(cubit.hasProblem, isTrue);
    await cubit.close();
  });

  test('a store that refuses saving shows the switch off', () async {
    await store.write(WorkoutImportState(enabled: true));
    target.writeAllowed = false;
    final cubit = GlucoseExportCubit(exporter: exporter, store: store);
    await _flush();
    await _flush();
    expect(cubit.state.enabled, isTrue);
    expect(cubit.state.refused, isTrue);
    expect(cubit.state.showsOn, isFalse);
    expect(cubit.state.footer, GlucoseExportCopy.declined('Apple Health'));

    // Allowed again in Apple Health, checked on resume.
    target.writeAllowed = true;
    await cubit.checkAccess();
    expect(cubit.state.refused, isFalse);
    expect(cubit.state.showsOn, isTrue);
    expect(cubit.state.footer, GlucoseExportCopy.footer('Apple Health'));

    // A store that does not tell changes nothing.
    target.writeAllowed = null;
    await cubit.checkAccess();
    expect(cubit.state.refused, isFalse);
    await cubit.close();
  });

  test('a refusal does not count while the switch is off', () async {
    target.writeAllowed = false;
    final cubit = GlucoseExportCubit(exporter: exporter, store: store);
    await _flush();
    await cubit.checkAccess();
    expect(cubit.state.refused, isFalse);
    expect(cubit.state.footer, GlucoseExportCopy.footer('Apple Health'));
    await cubit.close();
  });

  test('a failed save says it will try again', () async {
    target.writeFailure = const SourceException(SourceErrorKind.unavailable);
    final cubit = GlucoseExportCubit(exporter: exporter, store: store);
    await _flush();
    await cubit.setEnabled(true);
    await _flush();
    expect(cubit.state.enabled, isTrue);
    expect(cubit.state.footer, GlucoseExportCopy.failed('Apple Health'));
    await cubit.close();
  });

  test('turning it off keeps what was saved', () async {
    final cubit = GlucoseExportCubit(exporter: exporter, store: store);
    await _flush();
    await cubit.setEnabled(true);
    await cubit.setEnabled(false);
    await _flush();
    expect(cubit.state.enabled, isFalse);
    expect(target.saved, hasLength(6));
    await cubit.close();
  });
}
