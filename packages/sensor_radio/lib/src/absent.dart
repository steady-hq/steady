/// Replaces `sensor_radio.dart` in builds without direct sensor
/// connections: no radios, and no plugin code.
library;

import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:steady_core/steady_core.dart';

BleCentral? createBleCentral({void Function(String message)? log}) => null;

Libre3NfcReader? createLibre3NfcReader({
  required String prompt,
  void Function(String message)? log,
}) => null;
