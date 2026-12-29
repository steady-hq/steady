import 'dart:async';

import 'package:meta/meta.dart';

import '../util/latest.dart';
import 'glucose_source.dart';

/// What the person is asked for in a credentials step.
enum SetupFieldKind { text, email, password, choice }

@immutable
final class SetupField {
  const SetupField({
    required this.key,
    required this.label,
    this.kind = SetupFieldKind.text,
    this.options = const [],
    this.initialValue,
    this.optional = false,
  });

  /// Key of this field in [SetupFieldsInput.values].
  final String key;
  final String label;
  final SetupFieldKind kind;

  /// The allowed values of a [SetupFieldKind.choice] field.
  final List<String> options;
  final String? initialValue;

  /// Whether the step may be answered with this field left empty.
  final bool optional;
}

/// One screen of a source's setup. The app renders every kind with one
/// generic screen, so a new source needs no new UI.
@immutable
sealed class SetupStep {
  const SetupStep({required this.title, this.body});

  final String title;
  final String? body;
}

/// Explains something. Answer with [SetupContinue].
final class SetupInfo extends SetupStep {
  const SetupInfo({
    required super.title,
    super.body,
    this.actionLabel = 'Continue',
    this.isWarning = false,
  });

  final String actionLabel;

  /// True for a step the person must read carefully, such as "this replaces
  /// the official app".
  final bool isWarning;
}

/// Explains a system permission. [SetupContinue] makes the source request
/// it.
final class SetupPermission extends SetupStep {
  const SetupPermission({
    required super.title,
    super.body,
    this.actionLabel = 'Allow',
  });

  final String actionLabel;
}

/// Asks for typed input. Answer with [SetupFieldsInput].
final class SetupCredentials extends SetupStep {
  const SetupCredentials({
    required super.title,
    super.body,
    required this.fields,
    this.actionLabel = 'Sign In',
    this.errorText,
    this.helpTitle,
    this.helpSteps = const [],
  });

  final List<SetupField> fields;
  final String actionLabel;

  /// A heading under the fields for people who have no account yet, with
  /// [helpSteps] numbered under it; null for none.
  final String? helpTitle;
  final List<String> helpSteps;

  /// Why the previous attempt was not accepted, if there was one.
  final String? errorText;
}

/// Asks the person to hold the phone to the sensor. [SetupContinue] starts
/// the scan.
final class SetupScanSensor extends SetupStep {
  const SetupScanSensor({
    required super.title,
    super.body,
    this.actionLabel = 'Scan',
  });

  final String actionLabel;
}

/// The source is working; there is nothing to answer. The person can only
/// cancel.
final class SetupSearching extends SetupStep {
  const SetupSearching({required super.title, super.body});
}

/// Setup succeeded and the source is connected. Terminal.
final class SetupDone extends SetupStep {
  const SetupDone({required super.title, super.body});
}

/// Setup failed. Answer with [SetupRetry] when [canRetry] is true.
final class SetupFailed extends SetupStep {
  const SetupFailed({
    required super.title,
    super.body,
    this.kind = SourceErrorKind.unknown,
    this.canRetry = true,
  });

  final SourceErrorKind kind;
  final bool canRetry;
}

/// The person's answer to a step.
@immutable
sealed class SetupInput {
  const SetupInput();
}

final class SetupContinue extends SetupInput {
  const SetupContinue();
}

final class SetupRetry extends SetupInput {
  const SetupRetry();
}

final class SetupFieldsInput extends SetupInput {
  const SetupFieldsInput(this.values);

  /// Field key to entered value.
  final Map<String, String> values;
}

/// A source's setup as a pure Dart state machine.
abstract interface class SourceSetupFlow {
  /// The step to show now.
  SetupStep get current;

  /// Emits [current] to every new listener, then each new step. Closes
  /// after [cancel].
  Stream<SetupStep> get steps;

  /// Answers the current step. Completes when the flow has moved to its
  /// next resting step. Failures never throw; they become a [SetupFailed]
  /// step. Throws [StateError] after [SetupDone] or [cancel].
  Future<void> submit(SetupInput input);

  /// Abandons the flow and releases what it holds. Safe to call twice.
  Future<void> cancel();
}

/// Decides the next step from the current one and the person's answer.
/// Call [emit] to show an intermediate step, such as [SetupSearching],
/// while the work runs.
typedef SetupHandler = FutureOr<SetupStep> Function(
  SetupStep current,
  SetupInput input,
  void Function(SetupStep step) emit,
);

/// A [SourceSetupFlow] driven by one [SetupHandler] function. Sources use
/// it instead of writing the stream plumbing again.
///
/// A [SourceException] thrown by the handler becomes a [SetupFailed] step
/// of that kind; any other error becomes one of kind `unknown`.
final class HandlerSetupFlow implements SourceSetupFlow {
  HandlerSetupFlow({
    required SetupStep initial,
    required this.onInput,
    this.onCancel,
    this.failureTitle = 'Something went wrong',
  }) : _step = Latest(initial);

  final Latest<SetupStep> _step;
  final SetupHandler onInput;
  final FutureOr<void> Function()? onCancel;
  final String failureTitle;
  bool _cancelled = false;
  bool _busy = false;

  @override
  SetupStep get current => _step.value;

  @override
  Stream<SetupStep> get steps => _step.stream;

  void _emit(SetupStep step) {
    if (!_cancelled) _step.value = step;
  }

  @override
  Future<void> submit(SetupInput input) async {
    if (_cancelled) throw StateError('Setup flow was cancelled');
    if (current is SetupDone) throw StateError('Setup flow is done');
    if (_busy) throw StateError('Setup flow is busy with the previous input');
    _busy = true;
    try {
      _emit(await onInput(current, input, _emit));
    } on SourceException catch (e) {
      _emit(SetupFailed(title: failureTitle, body: e.message, kind: e.kind));
    } on Object catch (e) {
      _emit(SetupFailed(title: failureTitle, body: e.toString()));
    } finally {
      _busy = false;
    }
  }

  @override
  Future<void> cancel() async {
    if (_cancelled) return;
    _cancelled = true;
    await onCancel?.call();
    await _step.close();
  }
}
