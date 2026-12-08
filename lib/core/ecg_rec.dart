/// Registrazione ECG grezza da fascia toracica (Polar H10: 130 Hz, microvolt).
///
/// Il tempo si legge dall'ordine dei campioni (n / 130 s): i timestamp sono
/// salvati cosi' come arrivano, ma nei file del Logix Pulse alcuni erano
/// corrotti, quindi l'analisi non deve dipendere da loro.
library;

const double kEcgFs = 130.0;
const int kEcgSecondi = 180;

/// Oltre questo valore assoluto (microvolt) il segnale e' saturo, di solito per
/// contatto scarso degli elettrodi (nel file del Logix i primi 3,9 s erano
/// fermi a 19930).
const int kEcgSoglia = 15000;

class EcgDev {
  final String id;
  final String name;
  final int rssi;
  const EcgDev(this.id, this.name, this.rssi);
}

/// Un blocco di campioni, come lo consegna la fascia (circa 73 per volta).
class EcgChunk {
  final List<int> ts; // nanosecondi
  final List<int> uv; // microvolt
  const EcgChunk(this.ts, this.uv);
}

class EcgRec {
  final int target;
  final List<int> ts = [];
  final List<int> uv = [];

  EcgRec(this.target);

  int get n => uv.length;
  bool get done => uv.length >= target;
  double get seconds => uv.length / kEcgFs;

  /// Aggiunge i campioni di un blocco e si ferma al numero richiesto.
  void add(EcgChunk c) {
    final m = c.uv.length < c.ts.length ? c.uv.length : c.ts.length;
    for (var i = 0; i < m && uv.length < target; i++) {
      ts.add(c.ts[i]);
      uv.add(c.uv[i]);
    }
  }

  /// Quota (0..1) degli ultimi [last] campioni a valore saturo.
  double saturatedShare(int last) {
    if (uv.isEmpty) return 0;
    final from = uv.length > last ? uv.length - last : 0;
    var k = 0;
    for (var i = from; i < uv.length; i++) {
      if (uv[i].abs() >= kEcgSoglia) k++;
    }
    return k / (uv.length - from);
  }

  /// Stesso formato del file del Logix Pulse: `timestamp_ns,microvolts`.
  String toCsv() {
    final b = StringBuffer('timestamp_ns,microvolts\n');
    for (var i = 0; i < uv.length; i++) {
      b
        ..write(ts[i])
        ..write(',')
        ..writeln(uv[i]);
    }
    return b.toString();
  }
}

String ecgFileName(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return 'ecg_${d.year}-${two(d.month)}-${two(d.day)}_${two(d.hour)}-${two(d.minute)}-${two(d.second)}.csv';
}
