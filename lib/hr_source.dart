// Sul web non c'e' il Bluetooth: li' si usa il sostituto vuoto.
export 'hr_source_stub.dart' if (dart.library.io) 'hr_source_ble.dart';
