# sensor_radio

The one place that touches the Bluetooth and NFC plugins. It implements
`BleCentral` (`steady_core`) with `universal_ble` and `Libre3NfcReader`
(`source_libre3_ble`) with `nfc_manager`.

Builds that leave direct sensor connections out must not contain Bluetooth
or NFC code at all. For those, `tools/build_flags strip` removes both
plugins from `pubspec.yaml` and replaces `lib/sensor_radio.dart` with
`lib/src/absent.dart`, where every function returns null. Keep the two
files' functions the same.
