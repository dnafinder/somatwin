import 'dart:async';

import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:polar/polar.dart';

import 'core/ecg_rec.dart';
import 'core/hr_profile.dart';

const bool hrSupported = true;

final _ble = FlutterReactiveBle();
final _hrs = Uuid.parse('180D'); // Heart Rate Service
final _hrm = Uuid.parse('2A37'); // Heart Rate Measurement

/// Fasce nei dintorni che offrono il servizio standard di frequenza cardiaca (qualunque marca).
/// I permessi Bluetooth li chiede il plugin Polar, già presente nell'app.
Stream<EcgDev> hrScan() async* {
  await Polar().requestPermissions();
  await for (final d in _ble.scanForDevices(withServices: [_hrs], scanMode: ScanMode.lowLatency)) {
    yield EcgDev(d.id, d.name.isEmpty ? d.id : d.name, d.rssi);
  }
}

/// Si collega e consegna le misure finché l'ascolto resta aperto; chiuderlo scollega la fascia.
Stream<HrSample> hrStream(String id) {
  late StreamController<HrSample> c;
  StreamSubscription<ConnectionStateUpdate>? con;
  StreamSubscription<List<int>>? sub;
  c = StreamController<HrSample>(
    onListen: () {
      var connessa = false;
      con = _ble.connectToDevice(id: id, connectionTimeout: const Duration(seconds: 15)).listen((u) {
        if (u.connectionState == DeviceConnectionState.connected && !connessa) {
          connessa = true;
          sub = _ble
              .subscribeToCharacteristic(QualifiedCharacteristic(serviceId: _hrs, characteristicId: _hrm, deviceId: id))
              .listen((v) {
            final s = hrParseMeasurement(v);
            if (s != null) c.add(s);
          }, onError: c.addError);
        } else if (u.connectionState == DeviceConnectionState.disconnected) {
          c.addError(connessa ? 'Fascia scollegata.' : 'Collegamento non riuscito.');
        }
      }, onError: c.addError);
    },
    onCancel: () async {
      await sub?.cancel();
      await con?.cancel();
    },
  );
  return c.stream;
}
