import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/file_key_value_store.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('kv'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('values survive a new instance', () async {
    final file = File('${dir.path}/sub/flags.json');
    final a = FileKeyValueStore(file);
    expect(await a.read('x'), isNull);
    await a.write('x', 'true');
    await a.write('y', '1');
    await a.delete('y');
    final b = FileKeyValueStore(file);
    expect(await b.read('x'), 'true');
    expect(await b.read('y'), isNull);
  });

  test('a damaged file reads as empty', () async {
    final file = File('${dir.path}/flags.json')..writeAsStringSync('{oops');
    final store = FileKeyValueStore(file);
    expect(await store.read('x'), isNull);
    await store.write('x', 'v');
    expect(await FileKeyValueStore(file).read('x'), 'v');
  });

  test('a file that cannot be read throws and is not replaced', () async {
    // A directory in its place: unreadable for any user.
    final file = File('${dir.path}/flags.json');
    Directory(file.path).createSync();
    final store = FileKeyValueStore(file);
    await expectLater(store.read('x'), throwsA(isA<FileSystemException>()));
    await expectLater(
      store.write('x', 'v'),
      throwsA(isA<FileSystemException>()),
    );
    Directory(file.path).deleteSync();
    file.writeAsStringSync('{"kept":"yes"}');
    await store.write('x', 'v');
    expect(await FileKeyValueStore(file).read('kept'), 'yes');
  });
}
