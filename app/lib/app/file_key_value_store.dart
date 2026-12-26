import 'dart:convert';
import 'dart:io';

import 'package:steady_core/steady_core.dart';

/// A small JSON file of string values, for flags that must survive a
/// restart but are not secret, such as "Apple Health setup finished".
/// Real secrets (LibreLinkUp token, Bluetooth keys) need a Keychain or
/// Keystore implementation of [SecretStore] instead.
///
/// A file that exists but cannot be read (before the phone's first unlock)
/// throws, so a later write never replaces it with an empty one. Only a
/// missing or damaged file counts as empty.
final class FileKeyValueStore implements SecretStore {
  FileKeyValueStore(this.file);

  final File file;
  Map<String, String>? _cache;

  Future<Map<String, String>> _values() async {
    if (_cache != null) return _cache!;
    final String text;
    try {
      text = await file.readAsString();
    } on PathNotFoundException {
      return _cache = {};
    } on FileSystemException catch (e) {
      // Bytes that are not text: damaged, not unreadable.
      if (e.osError == null) return _cache = {};
      rethrow;
    }
    try {
      final decoded = jsonDecode(text) as Map;
      return _cache = {
        for (final e in decoded.entries) '${e.key}': '${e.value}',
      };
    } on Object {
      return _cache = {};
    }
  }

  Future<void> _save(Map<String, String> values) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(values), flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<String?> read(String key) async => (await _values())[key];

  @override
  Future<void> write(String key, String value) async {
    final values = await _values();
    values[key] = value;
    await _save(values);
  }

  @override
  Future<void> delete(String key) async {
    final values = await _values();
    if (values.remove(key) != null) await _save(values);
  }
}
