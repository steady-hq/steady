import 'dart:io';

import 'package:steady_features/steady_features.dart';

/// Keeps what background wake-ups did (the `widgets` lines of the
/// diagnostics log) in a file, because a wake-up often runs in a
/// short-lived copy of the app whose in-memory log is gone when it ends.
/// The app brings the lines into its diagnostics log when it starts, as
/// `background` lines with their own times, so a test build shows when
/// the widgets were last refreshed while it was closed.
final class BackgroundLogFile {
  BackgroundLogFile(this.file, {this.keep = 200});

  final File file;

  /// The most lines kept; older ones are dropped.
  final int keep;

  Future<void> _writing = Future.value();

  /// Follows [log] and keeps each of its `widgets` lines.
  void follow(DiagnosticsLog log) {
    log.changes.listen((_) {
      final line = log.lines.last;
      if (line.tag == 'widgets') {
        _writing = _writing.then((_) => _append(line));
      }
    });
  }

  Future<void> _append(LogLine line) async {
    try {
      final old = await file.exists()
          ? await file.readAsLines()
          : const <String>[];
      final lines = [...old, '${formatTimestamp(line.time)} ${line.message}'];
      final kept = lines.length > keep
          ? lines.sublist(lines.length - keep)
          : lines;
      await file.writeAsString('${kept.join('\n')}\n', flush: true);
    } on Object {
      // Diagnostics only: a lost line is fine.
    }
  }

  /// The kept lines, oldest first, emptying the file.
  Future<List<String>> take() async {
    await _writing;
    try {
      if (!await file.exists()) return const [];
      final lines = (await file.readAsLines())
          .where((l) => l.isNotEmpty)
          .toList();
      await file.delete();
      return lines;
    } on Object {
      return const [];
    }
  }

  /// Copies the kept lines into [log] and empties the file.
  Future<void> restoreInto(DiagnosticsLog log) async {
    for (final line in await take()) {
      log.add('background', line);
    }
  }
}
