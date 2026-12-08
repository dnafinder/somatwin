import 'core/ecg_rec.dart';

const bool ecgSupported = false;

Stream<EcgDev> ecgScan() => const Stream<EcgDev>.empty();

Stream<EcgChunk> ecgStream(String id) => const Stream<EcgChunk>.empty();

Future<void> ecgStop(String id) async {}
