import 'dart:convert';

/// How an Abbott app turns a LibreView account id into the 4-byte receiver
/// id a sensor is activated with. A sensor only accepts the id it was
/// started with, so taking over a sensor needs the fold of the app that
/// started it. An app that activates sensors itself can use any stable
/// 32-bit value instead.
enum ReceiverIdDerivation {
  /// The classic FreeStyle Libre 3 app.
  freeStyleLibre3,

  /// The US "Libre by Abbott" app up to 1.3.0.
  libreByAbbott,
}

/// The receiver id for [accountId] (the dashed UUID LibreView issues).
int receiverIdFor(String accountId, ReceiverIdDerivation derivation) {
  final bytes = ascii.encode(accountId.toLowerCase());
  var h = 0;
  switch (derivation) {
    case ReceiverIdDerivation.freeStyleLibre3:
      for (final b in bytes) {
        h = ((h * 0x811c9dc5) & 0xffffffff) ^ b;
      }
    case ReceiverIdDerivation.libreByAbbott:
      for (var i = 0; i + 4 <= bytes.length; i += 4) {
        final word =
            (bytes[i] << 24) |
            (bytes[i + 1] << 16) |
            (bytes[i + 2] << 8) |
            bytes[i + 3];
        h = (h + word) & 0xffffffff;
      }
  }
  return h;
}

/// Reads a receiver id a person typed or pasted: `0x` and eight hex digits,
/// or a decimal number. Apps that show it may add the same id in reversed
/// byte order after a slash (`0x1a2b3c4d / 4d3c2b1a`); that part is ignored.
/// Null when it is neither.
int? parseReceiverId(String text) {
  final id = text.split('/').first.trim().toLowerCase();
  if (RegExp(r'^0x[0-9a-f]{8}$').hasMatch(id)) {
    return int.parse(id.substring(2), radix: 16);
  }
  if (!RegExp(r'^[0-9]{1,10}$').hasMatch(id)) return null;
  final value = int.parse(id);
  return value <= 0xffffffff ? value : null;
}

/// [id] the way [parseReceiverId] reads it.
String formatReceiverId(int id) => '0x${id.toRadixString(16).padLeft(8, '0')}';
