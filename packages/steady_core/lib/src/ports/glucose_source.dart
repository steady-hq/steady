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

/// A source that keeps a long history of its own, such as a health store,
/// and can say where it begins. `HistoryFill` reads all of it.
abstract interface class GlucoseHistorySource implements GlucoseSource {
  /// The time of the oldest reading [fetch] could return, or a little
  /// before it; null when there is none or reading is not allowed.
  Future<DateTime?> oldestTime();
}

/// A person whose glucose an account follows (LibreLinkUp can follow
/// several). [id] is the service's own id for them; [name] is what the
/// service calls them, empty when it gave none.
@immutable
final class SharedPerson {
  const SharedPerson({required this.id, required this.name});

  final String id;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is SharedPerson && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'SharedPerson($id)';
}

/// The account a signed-in source reads with, for its settings page.
/// Empty strings mean the service did not say.
@immutable
final class SourceAccount {
  const SourceAccount({
    required this.email,
    this.sharedBy = '',
    this.people = const [],
    this.personId,
  });

  /// The email the source signed in with.
  final String email;

  /// The name of the person whose glucose the account follows; empty
  /// when the service gave none.
  final String sharedBy;

  /// Everyone the account follows, as last seen; empty for a source that
  /// does not say.
  final List<SharedPerson> people;

  /// The id of the person in [people] whose glucose is shown.
  final String? personId;

  /// True when the account follows more than one person, so there is a
  /// choice of whose glucose to show.
  bool get canChoosePerson => people.length > 1;

  @override
  bool operator ==(Object other) =>
      other is SourceAccount &&
      other.email == email &&
      other.sharedBy == sharedBy &&
      other.personId == personId &&
      _samePeople(other.people, people);

  @override
  int get hashCode =>
      Object.hash(email, sharedBy, personId, Object.hashAll(people));
}

bool _samePeople(List<SharedPerson> a, List<SharedPerson> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A [GlucoseSource] that signs in to an account and can say which.
abstract interface class AccountSource {
  /// The signed-in account; null while signed out.
  SourceAccount? get account;
}

/// An [AccountSource] whose account can follow several people, one of
/// whom is shown at a time.
abstract interface class PersonChoiceSource implements AccountSource {
  /// Asks the service again whom the account follows, so
  /// [SourceAccount.people] is current. Failures are quiet: the list
  /// stays as it was.
  Future<void> refreshPeople();

  /// Shows the glucose of the person with [personId] from now on. Readings
  /// already delivered were someone else's: the caller drops them and
  /// syncs again. Throws [ArgumentError] for an id not in
  /// [SourceAccount.people].
  Future<void> choosePerson(String personId);
}
