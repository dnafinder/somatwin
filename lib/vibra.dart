// Sul web il plugin della vibrazione non c'e': li' si usa il sostituto vuoto.
export 'vibra_stub.dart' if (dart.library.io) 'vibra_io.dart';
