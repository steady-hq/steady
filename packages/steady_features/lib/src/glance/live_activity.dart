import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import '../sources/sources_cubit.dart';
import 'glance_feed.dart';

/// Keeps the live glucose view on the Lock Screen and in the Dynamic
/// Island (an iOS Live Activity), or in a quiet ongoing notification on
/// Android, in step with the person's choice in Settings.
///
/// The view can only be started while the app is in front, so it is
/// started when the switch is turned on and whenever the app comes to the
/// front, which also brings it back after the system ends it (eight hours
/// after it started). New readings reach a running view through the
/// widgets' snapshot ([GlanceFeed]), also while the app is closed.
final class LiveActivityKeeper {
  LiveActivityKeeper({
    required this.settings,
    required this.host,
    required this.feed,
    this.log,
  });

  final SettingsStore settings;
  final LiveActivityHost host;
  final GlanceFeed feed;
  final DiagnosticsSink? log;

  StreamSubscription<AppSettings>? _sub;
  bool? _enabled;
  Future<void> _work = Future.value();

  /// Whether the person turned the view on, once the settings are read.
  bool get enabled => _enabled ?? false;

  /// Completes when the work started so far is done. For tests.
  Future<void> get idle => _work;

  /// Follows the switch in Settings: shows the view when it is on at
  /// start or turned on, ends it when it is turned off.
  void start() {
    _sub ??= settings.watch().listen((s) {
      final was = _enabled;
      _enabled = s.liveActivity;
      if (s.liveActivity && was != true) {
        _queue(_show);
      } else if (!s.liveActivity && was == true) {
        _queue(_end);
      }
    });
  }

  /// The app came to the front: shows the view again if it is on.
  Future<void> resumed() {
    if (_enabled == true) _queue(_show);
    return _work;
  }

  void _queue(Future<void> Function() step) {
    _work = _work.then((_) => step());
  }

  Future<void> _show() async {
    try {
      final support = await host.support();
      if (support != LiveActivitySupport.available) {
        if (support == LiveActivitySupport.turnedOffInSystem) {
          log?.add('live view', 'turned off in the system settings');
        }
        return;
      }
      await feed.update();
      await feed.idle;
      final snapshot = feed.last;
      if (snapshot == null || !enabled) return;
      final did = await host.show(snapshot);
      if (did != null) {
        log?.add('live view', '$did, reading ${snapshot.valueText}');
      }
    } on Object catch (e) {
      log?.add('live view', 'could not show: $e');
    }
  }

  Future<void> _end() async {
    try {
      await host.end();
      log?.add('live view', 'ended');
    } on Object catch (e) {
      log?.add('live view', 'could not end: $e');
    }
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    await _work;
  }
}

/// Wording for the live view's switch in Settings, per system: a Live
/// Activity on iOS, a quiet ongoing notification on Android.
@immutable
final class LiveActivityCopy {
  const LiveActivityCopy._({
    required this.header,
    required this.subtitle,
    required this.turnedOff,
    required this.footer,
  });

  static const ios = LiveActivityCopy._(
    header: 'Lock Screen',
    subtitle: 'Also in the Dynamic Island',
    turnedOff: 'Turned off in iOS Settings',
    footer:
        'Shows your latest reading and its trend on the Lock Screen. It '
        'updates when Steady gets new readings, which iOS may delay while '
        'Steady is closed.',
  );

  static const android = LiveActivityCopy._(
    header: 'Lock screen',
    subtitle: 'A quiet notification, never a sound',
    turnedOff: 'Notifications are off for Steady',
    footer:
        'Shows your latest reading and its trend on the lock screen and in '
        'your notifications. It updates when Steady gets new readings, '
        'which Android may delay while Steady is closed.',
  );

  /// The section's header.
  final String header;

  static const title = 'Live reading';

  /// Under the title.
  final String subtitle;

  /// Under the title when the system has the view off for Steady.
  final String turnedOff;

  /// Under the section.
  final String footer;
}

/// The switch's state.
@immutable
final class LiveActivityView {
  const LiveActivityView({
    this.support = LiveActivitySupport.unsupported,
    this.loaded = false,
    this.enabled = false,
  });

  final LiveActivitySupport support;

  /// False until both the phone and the settings have answered.
  final bool loaded;
  final bool enabled;

  /// The row is hidden where the phone has no live view.
  bool get available => support != LiveActivitySupport.unsupported;

  /// What goes under the title, in [copy]'s wording.
  String subtitle(LiveActivityCopy copy) => switch (support) {
    LiveActivitySupport.turnedOffInSystem => copy.turnedOff,
    LiveActivitySupport.available => copy.subtitle,
    LiveActivitySupport.unsupported => '',
  };

  @override
  bool operator ==(Object other) =>
      other is LiveActivityView &&
      other.support == support &&
      other.loaded == loaded &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(support, loaded, enabled);
}

/// The live view's switch in Settings. Turning it on or off only changes
/// the setting; [LiveActivityKeeper] shows or ends the view.
final class LiveActivityCubit extends Cubit<LiveActivityView> {
  LiveActivityCubit({required this.settings, required this.host})
    : super(const LiveActivityView()) {
    unawaited(_load());
  }

  final SettingsStore settings;
  final LiveActivityHost host;
  StreamSubscription<AppSettings>? _sub;

  Future<void> _load() async {
    final support = await host.support();
    if (isClosed || support == LiveActivitySupport.unsupported) return;
    _sub = settings.watch().listen((s) {
      if (isClosed) return;
      emit(
        LiveActivityView(
          support: support,
          loaded: true,
          enabled: s.liveActivity,
        ),
      );
    });
  }

  /// Checks again whether the system allows the view, e.g. after the
  /// person came back from the system settings.
  Future<void> recheck() async {
    final support = await host.support();
    if (isClosed || !state.loaded) return;
    emit(
      LiveActivityView(support: support, loaded: true, enabled: state.enabled),
    );
  }

  Future<void> setEnabled(bool on) async {
    final s = await settings.read();
    await settings.write(s.copyWith(liveActivity: on));
    await recheck();
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
