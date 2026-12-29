/// The phone's radios. Everything is null in a build that leaves direct
/// sensor connections out; see the package README.
library;

import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:steady_core/steady_core.dart';

import 'src/nfc_manager_reader.dart';
import 'src/universal_ble_central.dart';

/// The phone's Bluetooth. Create one for the whole app.
BleCentral? createBleCentral({void Function(String message)? log}) =>
    UniversalBleCentral(log: log);

/// The phone's NFC reader. [prompt] is what the iPhone's scan sheet says.
Libre3NfcReader? createLibre3NfcReader({
  required String prompt,
  void Function(String message)? log,
}) => NfcManagerReader(prompt: prompt, log: log);
