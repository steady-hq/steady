import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import '../diagnostics/diagnostics_log.dart';
import '../sources/source_catalog.dart';
import 'support_report.dart';

/// How the email left the app.
enum MailOutcome {
  /// The person sent it from the mail sheet.
  sent,

  /// Saved as a draft in Mail.
  saved,

  /// Closed without sending.
  cancelled,

  /// Handed to a mail app that does not say what happened (Android).
  opened,

  /// No mail app can take the email with its attachment: the person
  /// shares the report instead.
  unavailable,
}

/// Opens the phone's own email composer and, when there is none, the
/// share sheet. Lives in the app, which owns the plugins.
abstract interface class SupportMailer {
  /// Opens a new email, filled in. Nothing is sent until the person
  /// presses Send there.
  Future<MailOutcome> compose(SupportEmail email);

  /// Shares the zip (or the text) with any app the person picks.
  Future<void> share(SupportEmail email);
}

/// What the support screen shows.
@immutable
final class SupportState {
  const SupportState({
    this.message = '',
    this.choices = const SupportChoices(),
    this.files = const [],
    this.busy = false,
    this.outcome,
    this.error,
  });

  final String message;
  final SupportChoices choices;

  /// Exactly what goes with the email, for the preview.
  final List<SupportFile> files;
  final bool busy;

  /// How the last attempt ended; null before the first.
  final MailOutcome? outcome;
  final String? error;

  bool get canSend => message.trim().isNotEmpty && !busy;

  /// The mail sheet could not open: offer the share sheet and the address.
  bool get needsShare => outcome == MailOutcome.unavailable;

  SupportState copyWith({
    String? message,
    SupportChoices? choices,
    List<SupportFile>? files,
    bool? busy,
    MailOutcome? Function()? outcome,
    String? Function()? error,
  }) => SupportState(
    message: message ?? this.message,
    choices: choices ?? this.choices,
    files: files ?? this.files,
    busy: busy ?? this.busy,
    outcome: outcome != null ? outcome() : this.outcome,
    error: error != null ? error() : this.error,
  );
}

/// Send feedback: the person writes a message,
/// chooses what goes with it, can read every file, and the phone's mail
/// app opens with it all filled in. Nothing leaves the phone otherwise.
final class SupportCubit extends Cubit<SupportState> {
  SupportCubit({
    required this.device,
    required this.mailer,
    required this.settings,
    required this.catalog,
    required this.log,
    required this.clock,
  }) : super(const SupportState());

  final DeviceFacts device;
  final SupportMailer mailer;
  final SettingsStore settings;
  final SourceCatalog catalog;
  final DiagnosticsLog log;
  final Clock clock;
  AppSettings? _settings;

  SupportReportBuilder get _builder => SupportReportBuilder(device: device);

  Future<void> start() async {
    try {
      _settings = await settings.read();
    } on Object {
      _settings = null;
    }
    _rebuild();
  }

  void setMessage(String text) {
    emit(state.copyWith(message: text, outcome: () => null));
    _rebuild();
  }

  void setDevice(bool on) => _choose(state.choices.copyWith(device: on));
  void setLog(bool on) => _choose(state.choices.copyWith(log: on));
  void setSettings(bool on) => _choose(state.choices.copyWith(settings: on));

  void _choose(SupportChoices choices) {
    emit(state.copyWith(choices: choices, outcome: () => null));
    _rebuild();
  }

  void _rebuild() {
    if (isClosed) return;
    final s = _settings;
    emit(
      state.copyWith(
        files: _builder.files(
          message: state.message,
          choices: state.choices,
          now: clock(),
          log: [for (final l in log.lines) l.toString()],
          settings: s,
          sourceName: s?.activeSource == null
              ? null
              : catalog.byId(s!.activeSource)?.name,
        ),
      ),
    );
  }

  SupportEmail _email() => _builder.email(
    message: state.message,
    choices: state.choices,
    files: state.files,
    now: clock(),
  );

  /// Opens the mail sheet. Falls back to [needsShare] when there is none.
  Future<void> send() async {
    if (!state.canSend) return;
    _rebuild();
    emit(state.copyWith(busy: true, error: () => null));
    try {
      final outcome = await mailer.compose(_email());
      if (isClosed) return;
      // Sent or saved: start over, so the same report is not sent twice.
      final done = outcome == MailOutcome.sent || outcome == MailOutcome.saved;
      emit(
        state.copyWith(
          busy: false,
          outcome: () => outcome,
          message: done ? '' : null,
        ),
      );
      if (done) _rebuild();
    } on Object catch (e) {
      log.add('support', 'could not open email: ${e.runtimeType}');
      if (isClosed) return;
      emit(state.copyWith(busy: false, outcome: () => MailOutcome.unavailable));
    }
  }

  /// The share sheet, when the mail sheet could not open.
  Future<void> share() async {
    if (state.busy) return;
    emit(state.copyWith(busy: true, error: () => null));
    try {
      await mailer.share(_email());
      if (isClosed) return;
      emit(state.copyWith(busy: false));
    } on Object catch (e) {
      log.add('support', 'could not share the report: ${e.runtimeType}');
      if (isClosed) return;
      emit(state.copyWith(busy: false, error: () => SupportCopy.shareFailed));
    }
  }
}

/// Every word of the support screens.
abstract final class SupportCopy {
  static const row = 'Send feedback';
  static const title = 'Send feedback';

  static const messageHeader = 'Your message';
  static const placeholder =
      'A question, an idea, or what went wrong and what you expected';
  static const messageFooter =
      'Please leave out health details you would rather not share.';

  static const includeHeader = 'Include';
  static const device = 'App and phone';
  static const deviceDetail = 'Version, build, phone model, system';
  static const log = 'Diagnostics log';
  static const logDetail = 'Recent sync and connection events';
  static const settings = 'Settings';
  static const settingsDetail = 'Units, target range, data source';
  static const includeFooter =
      'If something went wrong, adding the log helps find the cause. No '
      'glucose readings or Health data are included.';

  static const preview = "See what's included";
  static const previewTitle = "What's included";
  static const previewEmpty =
      'Only your message goes, in the body of the email. No files are '
      'attached.';
  static const noMessage = 'No message yet.';
  static String previewIntro(String name) =>
      'These files go with your email as $name.';

  /// Opens the phone's mail app with the email filled in.
  static const send = 'Continue in Mail';
  static const sendFooter =
      'Mail opens with everything filled in. Nothing is sent until you '
      'press Send there.';
  static const sent = 'Thanks. Your email is on its way.';
  static const saved = 'Saved to your drafts in Mail.';
  static const opened = 'Finish and send the email in your email app.';

  static const fallbackHeader = 'Email not set up';
  static const fallbackFooter =
      'Mail has no account set up. Share the report with the email app '
      'you use, and send it to this address.';
  static const address = supportAddress;
  static const copy = 'Copy';
  static const copied = 'Copied';
  static const share = 'Share report';
  static const shareFailed = 'Could not open the share sheet. Try again.';
}
