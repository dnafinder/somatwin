// Sul web non c'e' il Bluetooth del plugin Polar: li' si usa il sostituto vuoto.
export 'ecg_source_stub.dart' if (dart.library.io) 'ecg_source_polar.dart';
