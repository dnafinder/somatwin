// Frammentazione della frequenza cardiaca (Costa MD, Davis RB, Goldberger AL. Front Physiol 2017;8:255,
// doi:10.3389/fphys.2017.00255; versione per battiti sinusali di Costa 2024, PhysioNet heart-rate-fragmentation-code).
// Scelte operative di questa implementazione, dichiarate nelle Note:
//  - incrementi D[i] = NN[i+1] - NN[i]; punto di inflessione i se D[i-1] * D[i] <= 0 (1 <= i <= n-2);
//  - segmento = serie consecutiva di incrementi dello stesso segno, lunga k incrementi; corto se k < 3;
//  - attorno a un battito corretto si escludono i punti tra il punto di inflessione precedente e il successivo;
//  - IC di PIP: bootstrap a blocchi mobili di 100 punti (al massimo un quinto della serie), 2000 ripetizioni, generatore con seme fisso;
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

  /// Intervallo al 95 % di PIP con bootstrap a blocchi mobili (blocchi consecutivi di [lunghezzaBlocco] punti),
  /// che tiene conto della dipendenza tra punti vicini. Senza IC richiesto coincidono con [pip].
  final double pipLo, pipHi;

  /// Lunghezza dei blocchi usata per l'IC, in punti (0 se l'IC non è stato calcolato).
  final int lunghezzaBlocco;

  /// Autocorrelazione della serie 0/1 dei punti di inflessione ai ritardi 1..[kFragAcfRitardi] (indice 0 = ritardo 1).
  /// Le coppie con un punto escluso non entrano; media e varianza sono quelle dei punti valutabili.
  final List<double> acf;

  /// Numero di segmenti per lunghezza: indici 0..6 = lunghezza 1..7, indice 7 = 8 o più.
  final List<int> istogramma;
  const HrvFrag(this.punti, this.inflessioni, this.segmenti, this.incrementi, this.pip, this.ials, this.pss, this.pipLo, this.pipHi,
      this.istogramma, this.lunghezzaBlocco, this.acf);
}

const int kFragMinBeats = 200;

/// Durata della registrazione ECG per la frammentazione, in secondi.
const int kFragSecondi = 1200;

/// Ripetizioni del bootstrap e lunghezza massima dei blocchi (punti).
const int kFragBootstrap = 2000;
const int kFragBlocco = 100;

/// Numero di ritardi dell'autocorrelogramma.
const int kFragAcfRitardi = 30;

/// [ic]: calcola l'intervallo di PIP con il bootstrap (da disattivare per le finestre mobili).
HrvFrag? hrvFragmentation(List<double> nn, List<bool> bad, {bool ic = true}) {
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
  var den = 0.0;
  for (var i = 1; i <= n - 2; i++) {
    if (ex[i]) continue;
    final e = (ip[i] ? 1.0 : 0.0) - p;
    den += e * e;
  }
  final acf = <double>[];
  for (var k = 1; k <= kFragAcfRitardi; k++) {
    var num = 0.0;
    for (var i = 1; i + k <= n - 2; i++) {
      if (ex[i] || ex[i + k]) continue;
      num += ((ip[i] ? 1.0 : 0.0) - p) * ((ip[i + k] ? 1.0 : 0.0) - p);
    }
    acf.add(den > 0 ? num / den : 0.0);
  }
  var lo = p, hi = p, blocco = 0;
  if (ic) {
    // serie dei punti 1..n-2 (esclusi contati come non valutabili), somme cumulate per blocchi in O(1)
    final m = n - 2;
    final cv = List<int>.filled(m + 1, 0), ci = List<int>.filled(m + 1, 0);
    for (var k = 0; k < m; k++) {
      final i = k + 1;
      cv[k + 1] = cv[k] + (ex[i] ? 0 : 1);
      ci[k + 1] = ci[k] + ((!ex[i] && ip[i]) ? 1 : 0);
    }
    blocco = kFragBlocco < m ~/ 5 ? kFragBlocco : m ~/ 5;
    if (blocco < 1) blocco = 1;
    final nb = (m + blocco - 1) ~/ blocco;
    final starts = m - blocco + 1;
    var seed = 12345;
    int next() {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed;
    }

    final stime = <double>[];
    for (var r = 0; r < kFragBootstrap; r++) {
      var sv = 0, si = 0;
      for (var b = 0; b < nb; b++) {
        final st = (next() >> 8) % starts;
        sv += cv[st + blocco] - cv[st];
        si += ci[st + blocco] - ci[st];
      }
      if (sv > 0) stime.add(si / sv);
    }
    if (stime.length >= 100) {
      stime.sort();
      lo = stime[((stime.length - 1) * 0.025).round()];
      hi = stime[((stime.length - 1) * 0.975).round()];
    }
  }
  return HrvFrag(punti, infl, segs, incr, 100 * p, segs / incr, 100 * corti / incr, 100 * lo, 100 * hi, hist, blocco, acf);
}
