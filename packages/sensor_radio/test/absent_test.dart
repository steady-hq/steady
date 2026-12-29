import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sensor_radio/sensor_radio.dart' as real;
import 'package:sensor_radio/src/absent.dart' as absent;

/// Builds without direct sensor connections swap `sensor_radio.dart` for
/// `src/absent.dart`, so the two must stay interchangeable.
void main() {
  test('both offer the same functions', () {
    expect(
      absent.createBleCentral.runtimeType,
      real.createBleCentral.runtimeType,
    );
    expect(
      absent.createLibre3NfcReader.runtimeType,
      real.createLibre3NfcReader.runtimeType,
    );
    expect(absent.createBleCentral(), isNull);
    expect(absent.createLibre3NfcReader(prompt: ''), isNull);
    expect(real.createLibre3NfcReader(prompt: ''), isNotNull);
  });

  test('the absent one names no plugin', () {
    final text = File('lib/src/absent.dart').readAsStringSync();
    expect(text, isNot(contains('package:nfc_manager')));
    expect(text, isNot(contains('package:universal_ble')));
    expect(text, isNot(contains("import 'src/")));
  });
}
