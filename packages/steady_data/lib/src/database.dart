import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' show Database;

/// The Steady SQLite database.
///
/// Drift is used without code generation: every table is plain SQL in
/// [migrations], and the repositories in this package issue their own
/// statements. That keeps the package free of generated files while still
/// using Drift's background isolate, transactions and migration hooks.
///
/// Times are stored as microseconds since the epoch (UTC) and durations as
/// microseconds, so every value reads back exactly equal to what was
/// written.
final class SteadyDatabase extends GeneratedDatabase {
  SteadyDatabase(super.executor);

  /// Opens the database file on a background isolate, so queries never
  /// block a frame.
  factory SteadyDatabase.file(File file) => SteadyDatabase(
    NativeDatabase.createInBackground(file, setup: _setupFile),
  );

  /// Opens the database file on the calling isolate. For tools and tests.
  factory SteadyDatabase.fileOnThisIsolate(File file) =>
      SteadyDatabase(NativeDatabase(file, setup: _setupFile));

  /// A fresh, empty database that lives only in memory. For tests.
  factory SteadyDatabase.memory() => SteadyDatabase(NativeDatabase.memory());

  /// How long a statement waits for another copy of the app (the
  /// short-lived background one) to let go of the file. Without it SQLite
  /// answers "database is locked" at once, also while opening.
  static const busyTimeout = Duration(seconds: 5);

  static void _setupFile(Database db) {
    db.execute('PRAGMA busy_timeout = ${busyTimeout.inMilliseconds}');
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA synchronous = NORMAL');
  }

  /// Schema steps. Step `i` moves the schema from version `i` to `i + 1`.
  /// A new database runs every step, so a fresh install and an upgraded one
  /// always end with the same schema. Never edit a shipped step; append a
  /// new one and a test that opens the previous version.
  static const migrations = <List<String>>[
    // 0 -> 1: the source-of-truth tables.
    [
      '''
      CREATE TABLE readings (
        source TEXT NOT NULL,
        kind TEXT NOT NULL,
        time INTEGER NOT NULL,
        mgdl REAL NOT NULL,
        trend TEXT,
        PRIMARY KEY (source, kind, time)
      ) WITHOUT ROWID''',
      'CREATE INDEX readings_by_time ON readings (time)',
      '''
      CREATE TABLE log_entries (
        id TEXT NOT NULL PRIMARY KEY,
        type TEXT NOT NULL,
        time INTEGER NOT NULL,
        utc_offset INTEGER NOT NULL,
        note TEXT,
        title TEXT,
        photo_path TEXT,
        tags TEXT,
        activity_kind TEXT,
        duration INTEGER,
        origin TEXT
      )''',
      'CREATE INDEX log_entries_by_time ON log_entries (time)',
      '''
      CREATE TABLE activity_samples (
        kind TEXT NOT NULL,
        start INTEGER NOT NULL,
        "end" INTEGER NOT NULL,
        value REAL NOT NULL,
        PRIMARY KEY (kind, start)
      ) WITHOUT ROWID''',
      'CREATE INDEX activity_samples_by_start ON activity_samples (start)',
      '''
      CREATE TABLE derived_cache (
        kind TEXT NOT NULL,
        key TEXT NOT NULL,
        covers_start INTEGER NOT NULL,
        covers_end INTEGER NOT NULL,
        value TEXT NOT NULL,
        PRIMARY KEY (kind, key)
      ) WITHOUT ROWID''',
      '''
      CREATE TABLE sync_state (
        source TEXT NOT NULL PRIMARY KEY,
        cursor INTEGER,
        last_success INTEGER,
        last_error TEXT
      )''',
      '''
      CREATE TABLE settings (
        key TEXT NOT NULL PRIMARY KEY,
        value TEXT NOT NULL
      )''',
    ],
    // 1 -> 2: the resolution pyramid, a per-day cache of the coarse levels.
    [
      '''
      CREATE TABLE reading_levels (
        level TEXT NOT NULL,
        day INTEGER NOT NULL,
        points TEXT NOT NULL,
        PRIMARY KEY (level, day)
      ) WITHOUT ROWID''',
    ],
  ];

  @override
  int get schemaVersion => migrations.length;

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => _runSteps(0, schemaVersion),
    onUpgrade: (m, from, to) => _runSteps(from, to),
  );

  Future<void> _runSteps(int from, int to) async {
    for (var v = from; v < to; v++) {
      for (final sql in migrations[v]) {
        await customStatement(sql);
      }
    }
  }

  /// The tables that exist, for tests and the diagnostics screen.
  Future<List<String>> tableNames() async {
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
    ).get();
    return [for (final r in rows) r.read<String>('name')];
  }
}

/// Microseconds since the epoch.
int encodeTime(DateTime t) => t.microsecondsSinceEpoch;

DateTime decodeTime(int us) =>
    DateTime.fromMicrosecondsSinceEpoch(us, isUtc: true);

DateTime? decodeTimeOrNull(int? us) => us == null ? null : decodeTime(us);
