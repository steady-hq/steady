import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

/// The first-run steps, in order. Connecting a source is the last one; it
/// completes onboarding through `SourcesCubit.activate`.
/// Welcome (with what the app shows), disclaimer, units, source.
enum OnboardingStep { welcome, disclaimer, units, source }

@immutable
final class OnboardingState {
  const OnboardingState({required this.step, required this.unit});

  final OnboardingStep step;
  final GlucoseUnit unit;

  int get index => step.index;
  static int get count => OnboardingStep.values.length;

  @override
  bool operator ==(Object other) =>
      other is OnboardingState && other.step == step && other.unit == unit;

  @override
  int get hashCode => Object.hash(step, unit);
}

final class OnboardingCubit extends Cubit<OnboardingState> {
  OnboardingCubit({
    required this.store,
    AppSettings initial = const AppSettings(),
  }) : super(
         OnboardingState(
           step: initial.disclaimerAccepted
               ? OnboardingStep.units
               : OnboardingStep.welcome,
           unit: initial.unit,
         ),
       );

  final SettingsStore store;

  /// From the welcome, which also shows what the app does, to the
  /// disclaimer.
  void start() {
    if (state.step == OnboardingStep.welcome) {
      emit(OnboardingState(step: OnboardingStep.disclaimer, unit: state.unit));
    }
  }

  Future<void> acceptDisclaimer() async {
    final s = await store.read();
    await store.write(s.copyWith(disclaimerAccepted: true));
    emit(OnboardingState(step: OnboardingStep.units, unit: state.unit));
  }

  /// Highlights [unit] on the units step without moving on.
  void selectUnit(GlucoseUnit unit) =>
      emit(OnboardingState(step: state.step, unit: unit));

  Future<void> confirmUnit() async {
    final s = await store.read();
    await store.write(s.copyWith(unit: state.unit));
    emit(OnboardingState(step: OnboardingStep.source, unit: state.unit));
  }

  /// Goes one step back. Returns false on the first step.
  bool back() {
    if (state.step == OnboardingStep.welcome) return false;
    emit(
      OnboardingState(
        step: OnboardingStep.values[state.step.index - 1],
        unit: state.unit,
      ),
    );
    return true;
  }
}
