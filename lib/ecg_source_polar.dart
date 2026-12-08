import 'dart:async';

import 'package:polar/polar.dart';

import 'core/ecg_rec.dart';

const bool ecgSupported = true;

/// Fasce Polar nei dintorni. Chiede i permessi Bluetooth se mancano.
Stream<EcgDev> ecgScan() async* {
  final p = Polar();
  await p.requestPermissions();
  await for (final d in p.searchForDevice()) {
    yield EcgDev(d.deviceId, d.name, d.rssi);
  }
}

/// Si collega alla fascia e consegna i blocchi di ECG finche' lo stream resta
/// aperto. Chiudere l'ascolto ferma lo streaming.
Stream<EcgChunk> ecgStream(String id) async* {
  final p = Polar();
  await p.requestPermissions();
  final ready = p.sdkFeatureReady.firstWhere(
    (e) => e.identifier == id && e.feature == PolarSdkFeature.onlineStreaming,
  );
  await p.connectToDevice(id);
  await ready.timeout(const Duration(seconds: 30));
  await for (final d in p.startEcgStreaming(id)) {
    yield EcgChunk(
      [for (final s in d.samples) s.timeStamp.microsecondsSinceEpoch * 1000],
      [for (final s in d.samples) s.voltage],
    );
  }
}

Future<void> ecgStop(String id) => Polar().disconnectFromDevice(id);
