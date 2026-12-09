// Frammentazione della frequenza cardiaca (Costa MD, Davis RB, Goldberger AL. Front Physiol 2017;8:255,
// doi:10.3389/fphys.2017.00255; versione per battiti sinusali di Costa 2024, PhysioNet heart-rate-fragmentation-code).
// Scelte operative di questa implementazione, dichiarate nelle Note:
//  - incrementi D[i] = NN[i+1] - NN[i]; punto di inflessione i se D[i-1] * D[i] <= 0 (1 <= i <= n-2);
//  - segmento = serie consecutiva di incrementi dello stesso segno, lunga k incrementi; corto se k < 3;
//  - attorno a un battito corretto si escludono i punti tra il punto di inflessione precedente e il successivo;
//  - PAS (segmenti di alternanza) non è implementata: la definizione operativa non è univoca nelle fonti lette.

class HrvFrag {
  /// Punti valutabili, punti di inflessione, segmenti e incrementi in segmenti.
  final int punti, inflessioni, segmenti, incrementi;

  /// Percentuale di punti di inflessione.
  final double pip;

  /// Inverso della lunghezza media dei segmenti (in incrementi).
  final double ials;

  /// Percentuale di incrementi in segmenti corti (meno di 3 incrementi).
  final double pss;

  /// Intervallo al 95 % di PIP con approssimazione binomiale: assume punti indipendenti, quindi è ottimistico.
  final double pipLo, pipHi;

  /// Numero di segmenti per lunghezza: indici 0..6 = lunghezza 1..7, indice 7 = 8 o più.
  final List<int> istogramma;
  const HrvFrag(this.punti, this.inflessioni, this.segmenti, this.incrementi, this.pip, this.ials, this.pss, this.pipLo, this.pipHi,
      this.istogramma);
}

const int kFragMinBeats = 200;

/// Durata della registrazione ECG per la frammentazione, in secondi.
const int kFragSecondi = 1200;

HrvFrag? hrvFragmentation(List<double> nn, List<bool> bad) {
  final n = nn.length;
  if (n < kFragMinBeats || bad.length != n) return null;
  final d = [for (var i = 0; i < n - 1; i++) nn[i + 1] - nn[i]];
  // punti di inflessione, indici 1..n-2
  final ip = List<bool>.filled(n, false);
  for (var i = 1; i <= n - 2; i++) {
    ip[i] = d[i - 1] * d[i] <= 0;
  }
  // punti esclusi attorno ai battiti corretti
  final ex = List<bool>.filled(n, false);
  ex[0] = true;
  ex[n - 1] = true;
  for (var b = 0; b < n; b++) {
    if (!bad[b]) continue;
    var l = b;
    while (l > 0 && !ip[l]) {
      l--;
    }
    var r = b;
    while (r < n - 1 && !ip[r]) {
      r++;
    }
    for (var i = l; i <= r; i++) {
      ex[i] = true;
    }
  }
  var punti = 0, infl = 0;
  for (var i = 1; i <= n - 2; i++) {
    if (ex[i]) continue;
    punti++;
    if (ip[i]) infl++;
  }
  if (punti < kFragMinBeats - 2 - 2) return null;
  // segmenti: incrementi i validi se i punti i e i+1 non sono esclusi
  var segs = 0, incr = 0, corti = 0, run = 0, runSign = 0;
  final hist = List<int>.filled(8, 0);
  void chiudi() {
    if (run > 0) {
      hist[run >= 8 ? 7 : run - 1]++;
      segs++;
      incr += run;
      if (run < 3) corti += run;
    }
    run = 0;
    runSign = 0;
  }

  for (var i = 0; i < n - 1; i++) {
    final valido = !ex[i] && !ex[i + 1];
    final s = d[i] > 0 ? 1 : (d[i] < 0 ? -1 : 0);
    if (!valido || s == 0) {
      chiudi();
      continue;
    }
    if (run > 0 && s != runSign) chiudi();
    run++;
    runSign = s;
  }
  chiudi();
  if (segs == 0) return null;
  final p = infl / punti;
  final se = _sqrt(p * (1 - p) / punti);
  final lo = (p - 1.96 * se).clamp(0.0, 1.0).toDouble();
  final hi = (p + 1.96 * se).clamp(0.0, 1.0).toDouble();
  return HrvFrag(punti, infl, segs, incr, 100 * p, segs / incr, 100 * corti / incr, 100 * lo, 100 * hi, hist);
}

double _sqrt(double x) {
  if (x <= 0) return 0;
  var g = x > 1 ? x : 1.0;
  for (var i = 0; i < 40; i++) {
    g = 0.5 * (g + x / g);
  }
  return g;
}
