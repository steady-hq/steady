import 'dart:async';

import 'package:steady_core/steady_core.dart';

import 'glucose_mapping.dart';
import 'health_diagnostics.dart';
import 'health_gateway.dart';
import 'setup_texts.dart';

/// Glucose from Apple Health (iOS) or Health Connect (Android), written
/// there by the sensor's own app.
///
/// Not live: the store has no minute values and no push into a running
/// Flutter app, so `watch()` is empty and the sync fetches on start, on
/// resume and on its foreground timer. Every reading is history.
///
/// Call [restore] once after creating it; it brings back an earlier
/// connection without showing any permission sheet.
final class HealthGlucoseSource implements GlucoseHistorySource {
  HealthGlucoseSource({
    required this.gateway,
    required this.clock,
    required this.store,
    this.staleAfter = const Duration(minutes: 30),
    this.includeUserEntered = false,
  }) : _status = Latest(const SourceStatus.needsSetup()),
       _diagnostics = Latest(
         HealthDiagnostics(
           platform: gateway.platform,
           status: const SourceStatus.needsSetup(),
         ),
       );

  /// Key in [store] that remembers a finished setup across restarts.
  static const connectedKey = 'source_health.connected';

  final HealthGateway gateway;
  final Clock clock;

  /// Remembers that setup finished. HealthKit never says whether read
  /// access was granted, so this flag is how a restart knows.
  final SecretStore store;

  /// With no reading newer than this, a fetch that reaches "now" marks the
  /// source stale.
  final Duration staleAfter;

  /// Whether typed-in values (fingersticks) join the curve.
  final bool includeUserEntered;

  final Latest<SourceStatus> _status;
  final Latest<HealthDiagnostics> _diagnostics;
  GlucoseReading? _newest;

  @override
  SourceId get id => SourceId.health;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(live: false);

  @override
  Stream<SourceStatus> get status => _status.stream;

  /// The source's diagnostics: the current value to every new listener,
  /// then each change.
  Stream<HealthDiagnostics> get diagnostics => _diagnostics.stream;

  HealthDiagnostics get currentDiagnostics => _diagnostics.value;

  void _setStatus(SourceStatus next) {
    final current = _status.value;
    if (next == current) return;
    if (next.state == SourceState.stale &&
        current.state != SourceState.connected) {
      // Stale may only follow connected: pass through it first.
      _status.value = const SourceStatus.connected();
    }
    _status.value = next;
    _diagnostics.value = _diagnostics.value.copyWith(status: next);
  }

  void _note({
    HealthAvailability? availability,
    bool? Function()? access,
    String? Function()? error,
  }) {
    _diagnostics.value = _diagnostics.value.copyWith(
      availability: availability,
      access: access,
      lastError: error,
    );
  }

  /// Restores an earlier connection: connected when setup finished before
  /// and the store has not since said that access is gone.
  Future<void> restore() async {
    try {
      if (await store.read(connectedKey) != 'true') {
        _setStatus(const SourceStatus.needsSetup());
        return;
      }
      final availability = await gateway.availability();
      _note(availability: availability);
      if (availability != HealthAvailability.available) {
        _setStatus(
          SourceStatus.error(
            SourceErrorKind.unavailable,
            detail: '${gateway.platform.label}: ${availability.name}',
          ),
        );
        return;
      }
      final access = await gateway.hasGlucoseAccess();
      _note(access: () => access);
      _setStatus(
        access == false
            ? const SourceStatus.error(
                SourceErrorKind.permissionDenied,
                detail: 'Read access to blood glucose is off',
              )
            : const SourceStatus.connected(),
      );
    } on SourceException catch (e) {
      _note(error: () => e.toString());
      _setStatus(SourceStatus.error(e.kind, detail: e.message));
    }
  }

  @override
  SourceSetupFlow createSetupFlow() {
    final texts = HealthSetupTexts(gateway.platform);
    return HandlerSetupFlow(
      initial: texts.permission,
      failureTitle: texts.failureTitle,
      onInput: (current, input, emit) async {
        if (current is SetupFailed && input is! SetupRetry) return current;
        emit(texts.connecting);

        final availability = await gateway.availability();
        _note(availability: availability);
        if (availability != HealthAvailability.available) {
          return texts.unavailable(availability);
        }

        final granted = await gateway.requestAccess();
        if (!granted) {
          _note(access: () => false);
          return texts.denied;
        }

        final now = clock();
        final probe = await gateway.readGlucose(
          now.subtract(const Duration(days: 1)),
          now,
        );
        if (probe.permissionDenied) {
          _note(access: () => false);
          return texts.denied;
        }
        _note(access: () => true, error: () => null);
        await store.write(connectedKey, 'true');
        _setStatus(const SourceStatus.connected());
        final found = mapGlucoseSamples(
          probe.samples,
          from: now.subtract(const Duration(days: 1)),
          to: now,
          includeUserEntered: includeUserEntered,
        ).readings.length;
        return texts.done(found);
      },
    );
  }

  @override
  Future<List<GlucoseReading>> fetch(DateTime from, DateTime to) async {
    if (_status.value.state == SourceState.needsSetup) {
      throw SourceException(
        SourceErrorKind.unavailable,
        '${gateway.platform.label} is not connected',
      );
    }
    if (!from.isBefore(to)) return const [];

    final HealthGlucoseRead read;
    try {
      read = await gateway.readGlucose(from, to);
    } on SourceException catch (e) {
      _note(error: () => e.toString());
      _setStatus(SourceStatus.error(e.kind, detail: e.message));
      rethrow;
    }
    if (read.permissionDenied) {
      const e = SourceException(
        SourceErrorKind.permissionDenied,
        'Read access to blood glucose is off',
      );
      _note(access: () => false, error: () => e.toString());
      _setStatus(SourceStatus.error(e.kind, detail: e.message));
      throw e;
    }

    final mapping = mapGlucoseSamples(
      read.samples,
      from: from,
      to: to,
      includeUserEntered: includeUserEntered,
    );
    final readings = mapping.readings;
    if (readings.isNotEmpty &&
        (_newest == null || readings.last.time.isAfter(_newest!.time))) {
      _newest = readings.last;
    }
    final now = clock();
    _diagnostics.value = _diagnostics.value.copyWith(
      lastFetchAt: now,
      lastWindow: TimeRange(from, to),
      lastReport: mapping.report,
      newestReading: _newest,
      lastError: () => null,
    );
    _setStatus(_freshness(to, now));
    return readings;
  }

  @override
  Future<DateTime?> oldestTime() => gateway.oldestGlucoseTime();

  /// Connected, or stale when a window that reaches "now" shows nothing
  /// recent. A window wholly in the past says nothing about freshness, so
  /// it keeps a stale status as it is.
  SourceStatus _freshness(DateTime to, DateTime now) {
    final reachesNow = !to.isBefore(now.subtract(staleAfter));
    final current = _status.value.state;
    if (!reachesNow) {
      return current == SourceState.stale
          ? const SourceStatus.stale()
          : const SourceStatus.connected();
    }
    final newest = _newest;
    final fresh = newest != null && now.difference(newest.time) <= staleAfter;
    return fresh ? const SourceStatus.connected() : const SourceStatus.stale();
  }

  @override
  Stream<List<GlucoseReading>> watch() => const Stream.empty();

  /// Forgets the finished setup. Access granted in the system settings
  /// stays as the person left it; setup asks again next time.
  @override
  Future<void> disconnect() async {
    await store.delete(connectedKey);
    _newest = null;
    _setStatus(const SourceStatus.needsSetup());
  }

  /// Closes the status and diagnostics streams.
  Future<void> dispose() async {
    await _status.close();
    await _diagnostics.close();
  }
}
