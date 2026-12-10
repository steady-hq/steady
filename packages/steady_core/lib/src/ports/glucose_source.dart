import 'package:meta/meta.dart';

import '../model/glucose_reading.dart';
import '../model/source_id.dart';
import 'setup_flow.dart';

/// What a source can do, so the app can explain it and schedule sync.
@immutable
final class SourceCapabilities {
  const SourceCapabilities({
    required this.live,
    this.historyDepth,
    this.needsLogin = false,
    this.needsBluetooth = false,
    this.background = false,
  });

  /// True when [GlucoseSource.watch] delivers current values.
  final bool live;

  /// How far back [GlucoseSource.fetch] can reach, or null for no limit.
  final Duration? historyDepth;
  final bool needsLogin;
  final bool needsBluetooth;

  /// True when the source can deliver while the app is in the background.
  final bool background;
}

enum SourceState { needsSetup, connecting, connected, stale, error }

enum SourceErrorKind {
  permissionDenied,
  authFailed,
  network,
  rateLimited,
  bluetoothOff,
  sensorNotFound,
  sensorEnded,
  unavailable,
  unknown,
}

/// The connection state of a source.
@immutable
final class SourceStatus {
  const SourceStatus.needsSetup()
    : state = SourceState.needsSetup,
      error = null,
      detail = null;
  const SourceStatus.connecting()
    : state = SourceState.connecting,
      error = null,
      detail = null;
  const SourceStatus.connected()
    : state = SourceState.connected,
      error = null,
      detail = null;

  /// Connected, but no new reading has arrived for longer than expected.
  const SourceStatus.stale()
    : state = SourceState.stale,
      error = null,
      detail = null;
  const SourceStatus.error(SourceErrorKind kind, {this.detail})
    : state = SourceState.error,
      error = kind;

  final SourceState state;

  /// Set only when [state] is [SourceState.error].
  final SourceErrorKind? error;

  /// Technical detail for the diagnostics screen. Never shown as advice.
  final String? detail;

  /// Whether a source may report [next] right after this status.
  ///
  /// A source can only go stale from connected, and never repeats an equal
  /// status. Everything else is allowed.
  bool canBeFollowedBy(SourceStatus next) {
    if (next == this) return false;
    if (next.state == SourceState.stale) {
      return state == SourceState.connected;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is SourceStatus &&
      other.state == state &&
      other.error == error &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(state, error, detail);

  @override
  String toString() =>
      'SourceStatus(${state.name}${error == null ? '' : ', ${error!.name}'})';
}

/// Thrown by [GlucoseSource.fetch] and by source internals when the source
/// cannot deliver.
final class SourceException implements Exception {
  const SourceException(this.kind, [this.message]);

  final SourceErrorKind kind;
  final String? message;

  @override
  String toString() =>
      'SourceException(${kind.name}${message == null ? '' : ': $message'})';
}

/// A place glucose readings come from. Every source implements this and
/// passes `glucoseSourceContract()`.
///
/// A source restores its own earlier connection (permission, stored token,
/// paired sensor) when it is created; the app never has to run setup again
/// after a restart.
abstract interface class GlucoseSource {
  SourceId get id;

  SourceCapabilities get capabilities;

  /// Emits the current status to every new listener, then each change.
  /// Consecutive statuses obey [SourceStatus.canBeFollowedBy].
  Stream<SourceStatus> get status;

  /// Starts a new setup flow. When the flow reaches `SetupDone` the source
  /// is connected.
  SourceSetupFlow createSetupFlow();

  /// Readings with `from <= time < to`, oldest first, with no two readings
  /// sharing a kind and a time. Calling it again returns the same readings
  /// (it has no cursor and no side effects on stored data), and a source
  /// with nothing in the window returns an empty list.
  ///
  /// Throws [SourceException] when the source is not connected or fails.
  Future<List<GlucoseReading>> fetch(DateTime from, DateTime to);

  /// Batches of new readings as they arrive, each oldest first. A source
  /// that is not [SourceCapabilities.live] returns an empty stream.
  Stream<List<GlucoseReading>> watch();

  /// Forgets the connection (tokens, pairing). The status becomes
  /// needsSetup. Stored readings are not touched.
  Future<void> disconnect();
}

/// The account a signed-in source reads with, for its settings page.
/// Empty strings mean the service did not say.
@immutable
final class SourceAccount {
  const SourceAccount({required this.email, this.sharedBy = ''});

  /// The email the source signed in with.
  final String email;

  /// The name of the person whose glucose the account follows; empty
  /// when the service gave none.
  final String sharedBy;

  @override
  bool operator ==(Object other) =>
      other is SourceAccount &&
      other.email == email &&
      other.sharedBy == sharedBy;

  @override
  int get hashCode => Object.hash(email, sharedBy);
}

/// A [GlucoseSource] that signs in to an account and can say which.
abstract interface class AccountSource {
  /// The signed-in account; null while signed out.
  SourceAccount? get account;
}
