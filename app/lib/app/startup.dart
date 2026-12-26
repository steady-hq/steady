import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:steady_ui/steady_ui.dart';

/// The saved data is on the phone but cannot be read right now: before the
/// first unlock after a restart, or while another copy of the app holds
/// the file.
final class StorageUnavailable implements Exception {
  const StorageUnavailable(this.cause);

  final Object cause;

  @override
  String toString() => 'StorageUnavailable: $cause';
}

/// Runs [open] until the saved data can be read, every [retryEvery].
/// [onWaiting] is called once, after the first failed try. Any other error
/// goes to the caller.
Future<T> openWhenReadable<T>(
  Future<T> Function() open, {
  required void Function() onWaiting,
  Duration retryEvery = const Duration(seconds: 1),
}) async {
  var waiting = false;
  while (true) {
    try {
      return await open();
    } on StorageUnavailable {
      if (!waiting) {
        waiting = true;
        onWaiting();
      }
      await Future<void>.delayed(retryEvery);
    }
  }
}

/// What shows while [openWhenReadable] waits: the plain background, then,
/// if it takes more than a moment, one line saying the data is still
/// there. Never onboarding.
class WaitingForDataApp extends StatefulWidget {
  const WaitingForDataApp({super.key, this.brightness});

  /// Overrides the platform's, for goldens.
  final Brightness? brightness;

  static const title = 'Waiting for your data';
  static const message =
      'Steady can’t read your saved data yet. It keeps trying, and '
      'nothing has been deleted.';

  /// Long enough that a short wait shows no words at all.
  static const quietFor = Duration(seconds: 3);

  @override
  State<WaitingForDataApp> createState() => _WaitingForDataAppState();
}

class _WaitingForDataAppState extends State<WaitingForDataApp> {
  bool _explain = false;
  late final Timer _timer = Timer(
    WaitingForDataApp.quietFor,
    () => setState(() => _explain = true),
  );

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = SteadyThemeData.forBrightness(
      widget.brightness ??
          WidgetsBinding.instance.platformDispatcher.platformBrightness,
    );
    return CupertinoApp(
      title: 'Steady',
      debugShowCheckedModeBanner: false,
      theme: theme.cupertino,
      home: SteadyTheme(
        data: theme,
        child: ColoredBox(
          color: theme.colors.background,
          child: SafeArea(
            child: Center(
              child: _explain
                  ? Padding(
                      padding: EdgeInsets.symmetric(horizontal: theme.space.xl),
                      child: const EmptyState(
                        title: WaitingForDataApp.title,
                        message: WaitingForDataApp.message,
                      ),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
