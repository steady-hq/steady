import 'package:steady_core/steady_core.dart' as core;
import 'package:steady_ui/steady_ui.dart' as ui;

/// The design system's state for a source state.
ui.SourceState uiSourceState(core.SourceState s) => switch (s) {
  core.SourceState.needsSetup => ui.SourceState.needsSetup,
  core.SourceState.connecting => ui.SourceState.connecting,
  core.SourceState.connected => ui.SourceState.connected,
  core.SourceState.stale => ui.SourceState.stale,
  core.SourceState.error => ui.SourceState.error,
};
