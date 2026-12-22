/// Lettura del Heart Rate Measurement standard del Bluetooth (servizio 0x180D, caratteristica 0x2A37).
library;

/// Una misura: frequenza (battiti/min) e gli RR eventualmente presenti, in millisecondi.
class HrSample {
  final int hr;
  final List<double> rr;
  const HrSample(this.hr, this.rr);
}

/// Decodifica una notifica. Il primo byte dice cosa c'è: bit 0 frequenza a 16 bit, bit 3 energia spesa (2 byte),
/// bit 4 intervalli RR. Gli RR arrivano in unità di 1/1024 s. Null se il pacchetto è troppo corto.
HrSample? hrParseMeasurement(List<int> d) {
  if (d.length < 2) return null;
  final f = d[0];
  int hr;
  var i = 2;
  if ((f & 1) != 0) {
    if (d.length < 3) return null;
    hr = d[1] | (d[2] << 8);
    i = 3;
  } else {
    hr = d[1];
  }
  if ((f & 8) != 0) i += 2;
  final rr = <double>[];
  if ((f & 16) != 0) {
    while (i + 1 < d.length) {
      final v = d[i] | (d[i + 1] << 8);
      if (v > 0) rr.add(v * 1000 / 1024);
      i += 2;
    }
  }
  return HrSample(hr, rr);
}

/// Raccoglie gli RR fino a [targetS] secondi.
class HrRec {
  final double targetS;
  final List<double> rr = [];
  double _sum = 0;
  int hr = 0;
  HrRec(this.targetS);

  double get seconds => _sum / 1000;
  bool get done => _sum >= targetS * 1000;

  void add(HrSample s) {
    hr = s.hr;
    for (final v in s.rr) {
      if (done) return;
      rr.add(v);
      _sum += v;
    }
  }
}
