/// Registrazione ECG grezza da fascia toracica (Polar H10: 130 Hz, microvolt).
///
/// Il tempo si legge dall'ordine dei campioni (n / 130 s): i timestamp sono
/// salvati cosi' come arrivano, ma nei file del Logix Pulse alcuni erano
/// corrotti, quindi l'analisi non deve dipendere da loro.
library;

const double kEcgFs = 130.0;
const int kEcgSecondi = 300;

/// Secondi in piu' registrati dopo i 300 richiesti: la somma degli RR di una
/// registrazione di 300 s dura qualche secondo meno, e per l'HRV da 5 minuti
/// servono almeno 300 s di intervalli.
const int kEcgMargine = 5;

/// Secondi consecutivi senza saturazione prima che parta il conteggio.
const int kEcgStabileS = 10;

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
  final int _stabileN;
  final List<int> ts = [];
  final List<int> uv = [];
  final List<int> _recenti = [];
  int _run = 0;
  bool _stabile;

  /// [target]: campioni da registrare dopo la stabilizzazione. [stabileS]: secondi
  /// consecutivi non saturi dopo i quali il segnale e' considerato stabile e parte
  /// la registrazione (0: parte subito). I campioni prima di quel momento si scartano.
  EcgRec(this.target, {int stabileS = 0})
      : _stabileN = (stabileS * kEcgFs).round(),
        _stabile = stabileS <= 0;

  static const int _maxRecenti = 650; // 5 s

  int get n => uv.length;
  bool get done => uv.length >= target;
  double get seconds => uv.length / kEcgFs;

  /// true finche' il segnale non e' stabile.
  bool get inAttesa => !_stabile;

  /// Secondi consecutivi non saturi finora (solo durante l'attesa).
  double get secondiPuliti => _stabile ? 0 : _run / kEcgFs;

  /// Ultimi 5 s ricevuti, anche prima della stabilizzazione, per mostrare la traccia.
  List<int> get recenti => _recenti;

  /// Aggiunge i campioni di un blocco e si ferma al numero richiesto.
  void add(EcgChunk c) {
    final m = c.uv.length < c.ts.length ? c.uv.length : c.ts.length;
    for (var i = 0; i < m; i++) {
      final v = c.uv[i];
      _recenti.add(v);
      if (_recenti.length > _maxRecenti) _recenti.removeAt(0);
      if (!_stabile) {
        _run = v.abs() < kEcgSoglia ? _run + 1 : 0;
        if (_run >= _stabileN) _stabile = true;
        continue;
      }
      if (uv.length >= target) continue;
      ts.add(c.ts[i]);
      uv.add(v);
    }
  }

  /// Quota (0..1) degli ultimi [last] campioni ricevuti a valore saturo.
  double saturatedShare(int last) {
    if (_recenti.isEmpty) return 0;
    final from = _recenti.length > last ? _recenti.length - last : 0;
    var k = 0;
    for (var i = from; i < _recenti.length; i++) {
      if (_recenti[i].abs() >= kEcgSoglia) k++;
    }
    return k / (_recenti.length - from);
  }
}
