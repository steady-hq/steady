# source_libre3_ble

Prototype of a direct Libre 3 Bluetooth source in pure Dart. It is not
registered in the app yet and has never talked to a real sensor. The
Bluetooth and NFC plugin adapters are in `packages/sensor_radio`.

It was written from public protocol notes (RoundWhiteDiscKit's
`protocol.md`, MIT) and is tested against fake sensors: the NFC pairing
step, the pairing and reconnect handshake, and the data plane after it.
The handshake needs an app credential. This repo contains none and will
not; `Libre3CredentialSource` is the port where the app supplies one at
run time.

- `lib/src/protocol/`: AES-CCM, fragment framing, data-plane frames, record
  parsers, NFC payloads, receiver ids, handshake message formats.
- `lib/src/handshake.dart`: `Libre3Handshake`, the pairing and reconnect
  handshake (certificates, P-256 key agreement, challenge and reply).
- `lib/src/ports.dart`: `Libre3BleTransport`, `Libre3Pairer` (NFC),
  `Libre3CredentialSource` and `Libre3PairingStore`. The package ships no
  app credential; the app supplies one at run time.
- `lib/src/nfc_pairer.dart`: `NfcLibre3Pairer`, the NFC step over the
  `Libre3NfcReader` port. It refuses to start a new sensor unless asked.
- `lib/src/libre3_ble_source.dart`: `GlucoseSource` over those ports.
- `test/support/`: fake sensors for the data plane and for the handshake.

Not from Abbott, and not affiliated with or endorsed by Abbott. FreeStyle
Libre is a trademark of Abbott, used only to name the sensor.
