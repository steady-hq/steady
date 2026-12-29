import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:test/test.dart';

void main() {
  test('reads a receiver id the ways apps show it', () {
    for (final text in [
      '0x1a2b3c4d',
      ' 0X1A2B3C4D ',
      '0x1a2b3c4d / 4d3c2b1a',
      '439041101',
    ]) {
      expect(parseReceiverId(text), 0x1a2b3c4d, reason: text);
    }
    expect(parseReceiverId('0x00000007'), 7);
    expect(parseReceiverId(formatReceiverId(7)), 7);
    expect(parseReceiverId('4294967295'), 0xffffffff);
  });

  test('refuses anything else', () {
    for (final text in [
      '',
      '0x1a2b3c',
      '0x1a2b3c4d5e',
      '1a2b3c4d',
      '4294967296',
      '-1',
      'hello',
    ]) {
      expect(parseReceiverId(text), isNull, reason: text);
    }
  });
}
