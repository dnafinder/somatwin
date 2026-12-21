import 'dart:math' as math;

import 'hrv.dart';
import 'hrv_voss_ref.dart';

/// Soglia del coefficiente di bimodalità di Sarle (5/9): sopra, la distribuzione è compatibile con due picchi.
const double kBimodSoglia = 5 / 9;

/// Coefficiente di bimodalità di Sarle con asimmetria e curtosi corrette per il campione:
/// BC = (g1² + 1) / (G2 + 3(n-1)² / ((n-2)(n-3))). Una gaussiana dà 0.33, un'oscillazione sinusoidale 0.67.
/// Null con meno di 8 valori o senza variabilità. Indicativo: i battiti non sono indipendenti.
double? hrvBimodalita(List<double> x) {
  final n = x.length;
  if (n < 8) return null;
  var m = 0.0;
  for (final v in x) {
    m += v;
  }
  m /= n;
  var s2 = 0.0;
  for (final v in x) {
    s2 += (v - m) * (v - m);
  }
  s2 /= n - 1;
  if (!(s2 > 0)) return null;
  final sd = math.sqrt(s2);
  var z3 = 0.0, z4 = 0.0;
  for (final v in x) {
    final z = (v - m) / sd;
    z3 += z * z * z;
    z4 += z * z * z * z;
  }
  final g1 = n / ((n - 1) * (n - 2)) * z3;
  final den = n * (n + 1) / ((n - 1) * (n - 2) * (n - 3)) * z4;
  return (g1 * g1 + 1) / den;
}

/// Forma della distribuzione degli RR confrontata con quella attesa da un'oscillazione regolare.
/// Si adatta ai battiti una sinusoide (0,04-0,40 Hz) più deriva lineare; con i residui, ricampionati a blocchi
/// di 10 battiti (conservano l'autocorrelazione), si costruiscono serie finte. Per Sarle, profondità della valle
/// tra i due picchi e distanza tra i picchi si danno valore osservato e intervallo atteso al 95%.
class HrvForma {
  final double freq, r2;
  final double sarle, valle, dist;
  final List<double> sarleI, valleI, distI;
  const HrvForma(this.freq, this.r2, this.sarle, this.valle, this.dist, this.sarleI, this.valleI, this.distI);

  static bool fuori(double v, List<double> i) => v < i[0] || v > i[1];
  bool get sarleFuori => fuori(sarle, sarleI);
  bool get valleFuori => fuori(valle, valleI);
  bool get distFuori => fuori(dist, distI);
  bool get compatibile => !sarleFuori && !valleFuori && !distFuori;
}

/// [Sarle, profondità della valle, distanza tra i picchi] di una serie; null se non calcolabili.
/// Densità con nucleo gaussiano (larghezza 0,3 SD) su 200 classi. Valle = minimo tra i due picchi più alti
/// diviso il più basso dei due (1 = nessuna valle).
List<double>? _formaStat(List<double> x) {
  final n = x.length;
  final bc = hrvBimodalita(x);
  if (bc == null) return null;
  var m = 0.0, lo = x[0], hi = x[0];
  for (final v in x) {
    m += v;
    if (v < lo) lo = v;
    if (v > hi) hi = v;
  }
  m /= n;
  var s2 = 0.0;
  for (final v in x) {
    s2 += (v - m) * (v - m);
  }
  s2 /= n - 1;
  const nb = 200;
  final w = (hi - lo) / (nb - 1);
  if (!(w > 0)) return null;
  final h = 0.3 * math.sqrt(s2);
  final kw = (4 * h / w).ceil();
  final ker = [for (var k = -kw; k <= kw; k++) math.exp(-0.5 * (k * w / h) * (k * w / h))];
  final cnt = List<double>.filled(nb, 0);
  for (final v in x) {
    cnt[((v - lo) / w).round()] += 1;
  }
  final y = List<double>.filled(nb, 0);
  for (var i = 0; i < nb; i++) {
    if (cnt[i] == 0) continue;
    for (var k = -kw; k <= kw; k++) {
      final j = i + k;
      if (j < 0 || j >= nb) continue;
      y[j] += cnt[i] * ker[k + kw];
    }
  }
  final pk = <int>[];
  for (var i = 1; i < nb - 1; i++) {
    if (y[i] > y[i - 1] && y[i] >= y[i + 1]) pk.add(i);
  }
  if (pk.length < 2) return [bc, 1.0, 0.0];
  pk.sort((a, b) => y[b].compareTo(y[a]));
  final a = math.min(pk[0], pk[1]), b = math.max(pk[0], pk[1]);
  var vmin = y[a];
  for (var i = a; i <= b; i++) {
    if (y[i] < vmin) vmin = y[i];
  }
  return [bc, vmin / math.min(y[a], y[b]), (b - a) * w];
}

/// Sinusoide a frequenza [f] più costante e deriva lineare, ai minimi quadrati; null se il sistema è singolare.
List<double>? _sinFit(List<double> t, List<double> y, double f, double tm) {
  final n = t.length;
  final sn = List<double>.filled(n, 0), cs = List<double>.filled(n, 0);
  final a = List.generate(4, (_) => List<double>.filled(5, 0));
  final row = List<double>.filled(4, 0);
  for (var i = 0; i < n; i++) {
    final ph = 2 * math.pi * f * t[i];
    sn[i] = math.sin(ph);
    cs[i] = math.cos(ph);
    row[0] = sn[i];
    row[1] = cs[i];
    row[2] = 1;
    row[3] = t[i] - tm;
    for (var p = 0; p < 4; p++) {
      for (var q = 0; q < 4; q++) {
        a[p][q] += row[p] * row[q];
      }
      a[p][4] += row[p] * y[i];
    }
  }
  for (var c = 0; c < 4; c++) {
    var piv = c;
    for (var r = c + 1; r < 4; r++) {
      if (a[r][c].abs() > a[piv][c].abs()) piv = r;
    }
    if (a[piv][c].abs() < 1e-12) return null;
    final tmp = a[c];
    a[c] = a[piv];
    a[piv] = tmp;
    for (var r = c + 1; r < 4; r++) {
      final k = a[r][c] / a[c][c];
      for (var q = c; q < 5; q++) {
        a[r][q] -= k * a[c][q];
      }
    }
  }
  final b = List<double>.filled(4, 0);
  for (var r = 3; r >= 0; r--) {
    var s = a[r][4];
    for (var q = r + 1; q < 4; q++) {
      s -= a[r][q] * b[q];
    }
    b[r] = s / a[r][r];
  }
  return [for (var i = 0; i < n; i++) b[0] * sn[i] + b[1] * cs[i] + b[2] + b[3] * (t[i] - tm)];
}

/// Forma attesa degli RR: vedi [HrvForma]. Null con meno di 64 battiti o senza variabilità.
HrvForma? hrvForma(List<double> rr, {int nsur = 300}) {
  final n = rr.length;
  if (n < 64) return null;
  final t = List<double>.filled(n, 0);
  var acc = 0.0, tm = 0.0;
  for (var i = 0; i < n; i++) {
    acc += rr[i] / 1000;
    t[i] = acc;
    tm += acc;
  }
  tm /= n;
  List<double>? fit;
  var bestRss = double.infinity, bestF = 0.0;
  for (var q = 80; q <= 800; q++) {
    final f = q * 0.0005;
    final y = _sinFit(t, rr, f, tm);
    if (y == null) continue;
    var rss = 0.0;
    for (var i = 0; i < n; i++) {
      rss += (rr[i] - y[i]) * (rr[i] - y[i]);
    }
    if (rss < bestRss) {
      bestRss = rss;
      bestF = f;
      fit = y;
    }
  }
  if (fit == null) return null;
  final res = [for (var i = 0; i < n; i++) rr[i] - fit[i]];
  final obs = _formaStat(rr);
  if (obs == null) return null;
  var mr = 0.0;
  for (final v in rr) {
    mr += v;
  }
  mr /= n;
  var vr = 0.0;
  for (final v in rr) {
    vr += (v - mr) * (v - mr);
  }
  final r2 = 1 - bestRss / vr;
  final rng = math.Random(1);
  final sa = <double>[], va = <double>[], da = <double>[];
  final x = List<double>.filled(n, 0);
  for (var s = 0; s < nsur; s++) {
    var k = 0;
    while (k < n) {
      final st = rng.nextInt(n);
      for (var j = 0; j < 10 && k < n; j++, k++) {
        x[k] = fit[k] + res[(st + j) % n];
      }
    }
    final z = _formaStat(x);
    if (z == null) continue;
    sa.add(z[0]);
    va.add(z[1]);
    da.add(z[2]);
  }
  if (sa.length < nsur ~/ 2) return null;
  List<double> iv(List<double> l) {
    l.sort();
    return [l[((l.length - 1) * 0.025).floor()], l[((l.length - 1) * 0.975).ceil()]];
  }

  return HrvForma(bestF, r2, obs[0], obs[1], obs[2], iv(sa), iv(va), iv(da));
}

/// Confronto tonico-fasico, classe della FC a riposo e riferimento Voss 2015.
/// Porta in Dart hrv_tf.py, hrv_voss.py e le tabelle di hrv_referto.py della skill hrv-tonico-fasico.

const double kRpmTarget = 6.0; // atti/min del test fasico (5 s in, 5 s out)
const double kRpmTol = 1.0;
const double kRrLo = 400, kRrHi = 1500; // campo di plausibilità degli RR (ms)
const double kTonicoS = 300, kFasicoS = 60, kFasicoBuonoS = 120, kFasicoIdealeS = 300;

/// Metriche del respiro guidato: non si riportano nel tonico (respiro libero).
const Set<String> kRespiroKeys = {
  'RSA_cicli_n', 'RSA_ampiezza_bpm', 'RSA_ampiezza_sd', 'Durata_ciclo_s', 'Cicli_respiro_min_(da_tacogramma)', 'E/I_ratio',
  'Respiro_stimato_atti/min', 'Coerenza_picco_Hz', 'Coerenza_rapporto', 'Coerenza_finestre_mediana', 'Coerenza_finestre_n',
};
const Set<String> kMetaKeys = {'RMSSD_1a_meta', 'RMSSD_2a_meta', 'FC_1a_meta', 'FC_2a_meta'};

/// True se la metrica si può riportare: valida per durata e sensata per il tipo di lettura.
bool hrvReportable(HrvResult r, String k, {String? role}) {
  final v = r.v[k] ?? 'valida';
  if (v.startsWith('indicativa') || v.startsWith('non valida')) return false;
  if (kRespiroKeys.contains(k) && role == 'tonico') return false;
  if (kMetaKeys.contains(k) && r.durata / 2 < 60) return false;
  if (k == 'HF_nu_%' && !(r.v['LF_ms2'] ?? 'valida').startsWith('valida')) return false;
  final x = r.m[k];
  return x != null && !x.isNaN;
}

double? hrvRespiroMisurato(HrvResult r) {
  final x = r.m['Cicli_respiro_min_(da_tacogramma)'];
  return x == null || x.isNaN ? null : x;
}

bool? hrvRespiroOk(HrvResult r) {
  final x = hrvRespiroMisurato(r);
  return x == null ? null : (x - kRpmTarget).abs() <= kRpmTol;
}

int hrvOutOfRange(List<double> raw) => raw.where((x) => x < kRrLo || x > kRrHi).length;

/// Percentuale di potenza per banda: la VLF entra nel totale solo con almeno 300 s.
({double? vlf, double lf, double hf, bool vlfOk}) hrvBandPercent(HrvResult r) {
  final vlfOk = r.durata >= 300;
  final tot = (vlfOk ? r.m['VLF_ms2']! : 0) + r.m['LF_ms2']! + r.m['HF_ms2']!;
  return (vlf: vlfOk ? 100 * r.m['VLF_ms2']! / tot : null, lf: 100 * r.m['LF_ms2']! / tot, hf: 100 * r.m['HF_ms2']! / tot, vlfOk: vlfOk);
}

// ------------------------------------------------------------------ classe della FC a riposo (tabelle di Pino Di Ionna)

const List<String> kFcClassi = [
  'Ottima economia', 'Buon equilibrio', 'Equilibrio funzionale', 'Attivazione neutra', 'Maggiore attivazione', 'Alta attivazione', 'Critico (IHR)',
];

// (da, a, limiti inferiori delle 7 classi, banda critica)
const Map<String, List<(int, int, List<int>, (int, int))>> kFcRiposo = {
  'M': [
    (18, 25, [56, 62, 66, 70, 74, 82, 104], (104, 108)),
    (26, 35, [55, 62, 66, 71, 75, 82, 99], (99, 104)),
    (36, 45, [57, 63, 67, 71, 76, 83, 93], (93, 98)),
    (46, 55, [58, 64, 68, 72, 77, 84, 88], (88, 93)),
    (56, 65, [57, 62, 68, 72, 75, 80, 82], (82, 87)),
    (66, 200, [56, 62, 66, 70, 74, 78, 80], (80, 82)),
  ],
  'F': [
    (18, 25, [61, 66, 70, 74, 79, 85, 104], (104, 108)),
    (26, 35, [60, 65, 69, 73, 77, 83, 98], (98, 103)),
    (36, 45, [60, 65, 70, 74, 79, 85, 92], (92, 97)),
    (46, 55, [61, 66, 70, 74, 78, 84, 85], (85, 91)),
  ],
};

/// (classe, fascia di età) dalla FC mediana a riposo; null se sesso/età mancano o la fascia non è tabellata (donne oltre 55 anni).
({String classe, String fascia})? hrvClasseFcRiposo(double fc, String? sesso, int? eta) {
  if (eta == null || sesso == null || sesso.isEmpty) return null;
  final s = sesso.trim().toUpperCase().substring(0, 1);
  final tab = kFcRiposo[s];
  if (tab == null) return null;
  for (final (lo, hi, inf, _) in tab) {
    if (eta >= lo && eta <= hi) {
      final fascia = hi < 200 ? '$lo-$hi' : '$lo+';
      if (fc < inf[0]) return (classe: 'sotto il campo tabellato (< ${inf[0]})', fascia: fascia);
      var i = 0;
      for (var j = 0; j < inf.length; j++) {
        if (fc >= inf[j]) i = j;
      }
      return (classe: kFcClassi[i], fascia: fascia);
    }
  }
  return null;
}

// ------------------------------------------------------------------ confronto tonico → fasico

class HrvRow {
  final String label, key, unit;
  final int dec;
  final double tonico, fasico, assoluta;
  final double? percento;
  const HrvRow(this.label, this.key, this.unit, this.dec, this.tonico, this.fasico, this.assoluta, this.percento);
  String get lettura => percento == null ? 'n/d' : (percento!.abs() < 5 ? 'stabile (entro 5%)' : (percento! > 0 ? 'aumenta' : 'diminuisce'));
}

const List<(String, String, String, int)> kConfronto = [
  ('FC mediana', 'FC_mediana', 'bpm', 0),
  ('RR medio', 'RR_medio', 'ms', 0),
  ('RR mediano', 'RR_mediano', 'ms', 0),
  ('SDNN', 'SDNN', 'ms', 1),
  ('RMSSD', 'RMSSD', 'ms', 1),
  ('pNN50', 'pNN50_%', '%', 0),
  ('SD1/SD2', 'SD1/SD2', '', 2),
  ('Eccentricità', 'Eccentricita', '', 3),
  ('Potenza HF', 'HF_ms2', 'ms²', 0),
];

List<HrvRow> hrvConfronto(HrvResult t, HrvResult p) {
  final out = <HrvRow>[];
  for (final (lab, k, u, d) in kConfronto) {
    if (!hrvReportable(t, k, role: 'tonico') || !hrvReportable(p, k, role: 'fasico')) continue;
    final a = t.m[k]!, b = p.m[k]!;
    if (!a.isFinite || !b.isFinite) continue;
    out.add(HrvRow(lab, k, u, d, a, b, b - a, a != 0 ? 100 * (b - a) / a : null));
  }
  return out;
}

/// Sovrapposizione delle ellissi di Poincaré a 1 SD (Jaccard: area comune / unione) su griglia fine. Null se SD2 non è valida in entrambe.
({double jaccard, double comune, double unione})? hrvOverlap(HrvResult t, HrvResult p, {int grid = 700}) {
  if (!hrvReportable(t, 'SD2', role: 'tonico') || !hrvReportable(p, 'SD2', role: 'fasico')) return null;
  final es = [
    (t.m['RR_medio']!, t.m['SD1']!, t.m['SD2']!),
    (p.m['RR_medio']!, p.m['SD1']!, p.m['SD2']!),
  ];
  final r = math.max(es[0].$3, es[1].$3);
  final lo = math.min(es[0].$1, es[1].$1) - r, hi = math.max(es[0].$1, es[1].$1) + r;
  final dg = (hi - lo) / (grid - 1);
  var inter = 0, uni = 0;
  final s2 = math.sqrt2;
  for (var i = 0; i < grid; i++) {
    final x = lo + i * dg;
    for (var j = 0; j < grid; j++) {
      final y = lo + j * dg;
      bool inside((double, double, double) e) {
        final u = ((x - e.$1) + (y - e.$1)) / s2, v = (-(x - e.$1) + (y - e.$1)) / s2;
        return (u / e.$3) * (u / e.$3) + (v / e.$2) * (v / e.$2) <= 1;
      }

      final a = inside(es[0]), b = inside(es[1]);
      if (a && b) inter++;
      if (a || b) uni++;
    }
  }
  final da = dg * dg;
  return (jaccard: uni == 0 ? 0.0 : inter / uni, comune: inter * da, unione: uni * da);
}

class HrvProfile {
  final double bc, db, dbSpostamento, dbForma, r, dRrMedio, dRrMediano, dLnSd1, dLnSd2;
  final double? q, pesoSpostamento, dEntropia;
  const HrvProfile(this.bc, this.db, this.dbSpostamento, this.dbForma, this.q, this.r, this.dRrMedio, this.dRrMediano, this.pesoSpostamento, this.dLnSd1, this.dLnSd2,
      this.dEntropia);
}

/// Distanza di Bhattacharyya tra le due nuvole di Poincaré (gaussiane 2D sulla bisettrice), scomposta in spostamento e forma.
HrvProfile? hrvProfile(HrvResult t, HrvResult p, {({double jaccard, double comune, double unione})? overlap}) {
  if (!hrvReportable(t, 'SD2', role: 'tonico') || !hrvReportable(p, 'SD2', role: 'fasico')) return null;
  final mt = t.m, mp = p.m;
  final dRr = mp['RR_medio']! - mt['RR_medio']!;
  final l1 = math.log(mp['SD1']! / mt['SD1']!), l2 = math.log(mp['SD2']! / mt['SD2']!);
  final dbSp = dRr * dRr / (2 * (mt['SD2']! * mt['SD2']! + mp['SD2']! * mp['SD2']!));
  double lncosh(double x) => math.log((math.exp(x) + math.exp(-x)) / 2);
  final dbFo = 0.5 * (lncosh(l1) + lncosh(l2));
  final db = dbSp + dbFo;
  const se = 'SampEn_(m2,r0.2)';
  double? dEnt;
  if (hrvReportable(t, se, role: 'tonico') && hrvReportable(p, se, role: 'fasico')) dEnt = mp[se]! - mt[se]!;
  final aT = math.pi * mt['SD1']! * mt['SD2']!, aP = math.pi * mp['SD1']! * mp['SD2']!;
  return HrvProfile(math.exp(-db), db, dbSp, dbFo, overlap == null ? null : math.min(1.0, overlap.comune / aT), aP / aT, dRr,
      mp['RR_mediano']! - mt['RR_mediano']!, db > 0 ? 100 * dbSp / db : null, l1, l2, dEnt);
}

// ------------------------------------------------------------------ Voss et al. 2015

double _vMean(List<double> x) {
  var s = 0.0;
  for (final v in x) {
    s += v;
  }
  return s / x.length;
}

/// Entropie di Shannon e di Rényi (α = 4) dell'istogramma degli NN, classi da 8 ms, log2.
(double, double) hrvShannonRenyi4(List<double> nn, {double w = 8.0}) {
  final mn = nn.reduce(math.min), mx = nn.reduce(math.max);
  final edges = <double>[];
  for (var k = 0; mn + k * w < mx + w; k++) {
    edges.add(mn + k * w);
  }
  final h = List<int>.filled(edges.length - 1, 0);
  for (final x in nn) {
    var lo = 0, hi = edges.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) ~/ 2;
      if (edges[mid] <= x) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    h[math.min(lo, h.length - 1)]++;
  }
  final tot = h.fold<int>(0, (a, b) => a + b);
  var hs = 0.0, p4 = 0.0;
  for (final c in h) {
    if (c == 0) continue;
    final p = c / tot;
    hs -= p * math.log(p) / math.ln2;
    p4 += p * p * p * p;
  }
  return (hs, -(math.log(p4) / math.ln2) / 3);
}

/// DFA con tutte le scale intere tra lo e hi (come Voss 2015).
double hrvDfaVoss(List<double> nn, int lo, int hi) => _dfaSlopeInts(nn, [for (var n = lo; n <= hi; n++) n]);

double _dfaSlopeInts(List<double> rr, List<int> ns) {
  final mu = _vMean(rr);
  final y = List<double>.filled(rr.length, 0);
  var acc = 0.0;
  for (var i = 0; i < rr.length; i++) {
    acc += rr[i] - mu;
    y[i] = acc;
  }
  final lx = <double>[], ly = <double>[];
  for (final n in ns) {
    final k = y.length ~/ n;
    if (k < 1) continue;
    final tm = (n - 1) / 2.0;
    var sxx = 0.0;
    for (var i = 0; i < n; i++) {
      sxx += (i - tm) * (i - tm);
    }
    var tot = 0.0;
    for (var s = 0; s < k; s++) {
      var ym = 0.0;
      for (var i = 0; i < n; i++) {
        ym += y[s * n + i];
      }
      ym /= n;
      var sxy = 0.0;
      for (var i = 0; i < n; i++) {
        sxy += (i - tm) * (y[s * n + i] - ym);
      }
      final sl = sxy / sxx;
      var ss = 0.0;
      for (var i = 0; i < n; i++) {
        final e = y[s * n + i] - (ym + sl * (i - tm));
        ss += e * e;
      }
      tot += ss / n;
    }
    lx.add(math.log(n.toDouble()));
    ly.add(math.log(math.sqrt(tot / k)));
  }
  if (lx.length < 2) return double.nan;
  final mx = _vMean(lx), my = _vMean(ly);
  var sxy = 0.0, sxx = 0.0;
  for (var i = 0; i < lx.length; i++) {
    sxy += (lx[i] - mx) * (ly[i] - my);
    sxx += (lx[i] - mx) * (lx[i] - mx);
  }
  return sxy / sxx;
}

/// AS1 (Porta), AS2 (Guzik), AS3 (Ehlers) sul grafico di Poincaré degli NN.
(double, double, double) hrvAsymmetries(List<double> nn) {
  final d = [for (var i = 1; i < nn.length; i++) nn[i] - nn[i - 1]];
  var nz = 0, down = 0;
  var sqUp = 0.0, sq = 0.0, cube = 0.0;
  for (final x in d) {
    if (x != 0) nz++;
    if (x < 0) down++;
    if (x > 0) sqUp += x * x;
    sq += x * x;
    cube += x * x * x;
  }
  return (100.0 * down / nz, 100.0 * sqUp / sq, cube / math.pow(sq, 1.5));
}

/// Frequenza delle parole di 6 simboli sulla differenza tra NN successivi: phvar5 (111111 con limite 5 ms) e plvar20 (000000 con limite 20 ms).
double hrvWord6(List<double> nn, double limite, int bit) {
  final b = [for (var i = 1; i < nn.length; i++) (nn[i] - nn[i - 1]).abs() >= limite ? 1 : 0];
  var cnt = 0;
  final n = b.length - 5;
  for (var i = 0; i < n; i++) {
    var all = true;
    for (var k = 0; k < 6; k++) {
      if (b[i + k] != bit) {
        all = false;
        break;
      }
    }
    if (all) cnt++;
  }
  return cnt / n;
}

/// Rapporti spettrali con la pipeline dell'articolo: interpolazione lineare a 10 Hz, 2 Hz, Blackman-Harris, FFT unica.
Map<String, double> hrvVossSpectral(List<double> nn, {double fs = 2.0}) {
  final t = List<double>.filled(nn.length, 0);
  var c = 0.0;
  for (var i = 0; i < nn.length; i++) {
    c += nn[i];
    t[i] = c / 1000.0;
  }
  final t0 = t.first;
  for (var i = 0; i < t.length; i++) {
    t[i] -= t0;
  }
  final n10 = (t.last / 0.1).ceil();
  final x2 = <double>[];
  for (var k = 0; k < n10; k += 5) {
    final q = k * 0.1;
    x2.add(_interp(t, nn, q));
  }
  final mu = _vMean(x2);
  final N = x2.length;
  final w = [
    for (var i = 0; i < N; i++)
      0.35875 -
          0.48829 * math.cos(2 * math.pi * i / N) +
          0.14128 * math.cos(4 * math.pi * i / N) -
          0.01168 * math.cos(6 * math.pi * i / N)
  ];
  final z = [for (var i = 0; i < N; i++) (x2[i] - mu) * w[i]];
  var mw2 = 0.0;
  for (final v in w) {
    mw2 += v * v;
  }
  mw2 /= N;
  final nb = N ~/ 2 + 1;
  final cs = [for (var i = 0; i < N; i++) math.cos(2 * math.pi * i / N)];
  final sn = [for (var i = 0; i < N; i++) math.sin(2 * math.pi * i / N)];
  final psd = List<double>.filled(nb, 0);
  for (var k = 0; k < nb; k++) {
    var re = 0.0, im = 0.0;
    for (var i = 0; i < N; i++) {
      final idx = (k * i) % N;
      re += z[i] * cs[idx];
      im -= z[i] * sn[idx];
    }
    psd[k] = (re * re + im * im) / (fs * N * mw2);
  }
  for (var k = 1; k < nb - 1; k++) {
    psd[k] *= 2;
  }
  final f = [for (var k = 0; k < nb; k++) k / (N * (1.0 / fs))];
  final df = f[1] - f[0];
  double band(double a, double b) {
    var s = 0.0;
    for (var k = 0; k < nb; k++) {
      if (f[k] >= a && f[k] < b) s += psd[k];
    }
    return s * df;
  }

  final lf = band(0.04, 0.15), hf = band(0.15, 0.40), p = band(1e-9, 1.0001);
  return {'LF/HF': lf / hf, 'LFn': lf / (lf + hf), 'HFn': hf / (lf + hf), 'LF/P': lf / p, 'HF/P': hf / p};
}

double _interp(List<double> t, List<double> y, double q) {
  if (q <= t.first) return y.first;
  if (q >= t.last) return y.last;
  var lo = 0, hi = t.length - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) ~/ 2;
    if (t[mid] <= q) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return y[lo] + (y[hi] - y[lo]) * (q - t[lo]) / (t[hi] - t[lo]);
}

Map<String, double> hrvVossIndices(List<double> nn) {
  final (sh, r4) = hrvShannonRenyi4(nn);
  final (as1, as2, as3) = hrvAsymmetries(nn);
  return {
    'shannon_h': sh,
    'renyi4': r4,
    'alpha1': hrvDfaVoss(nn, 4, 16),
    'alpha2': hrvDfaVoss(nn, 16, 64),
    'AS1': as1,
    'AS2': as2,
    'AS3': as3,
    'phvar5': hrvWord6(nn, 5.0, 1),
    'plvar20': hrvWord6(nn, 20.0, 0),
    ...hrvVossSpectral(nn),
  };
}

const double kVossDurataMinS = 285.0;

/// (etichetta, chiave del riferimento, sorgente 'M' = metrica della pipeline o 'V' = indice Voss, chiave, unità)
const List<(String, String, String, String, String)> kVossRighe = [
  ('RR medio', 'meanNN', 'M', 'RR_medio', 'ms'),
  ('SDNN', 'sdNN', 'M', 'SDNN', 'ms'),
  ('RMSSD', 'rmssd', 'M', 'RMSSD', 'ms'),
  ('pNN50', 'pNN50', 'M', 'pNN50_%', '%'),
  ('SD1', 'SD1', 'M', 'SD1', 'ms'),
  ('SD2', 'SD2', 'M', 'SD2', 'ms'),
  ('SD1/SD2', 'SD1/SD2', 'M', 'SD1/SD2', ''),
  ('Entropia di Shannon (Voss)', 'shannon_h', 'V', 'shannon_h', 'bit'),
  ('Entropia di Rényi α = 4 (Voss)', 'renyi4', 'V', 'renyi4', 'bit'),
  ('DFA α1 (Voss, 4–16 battiti)', 'alpha1', 'V', 'alpha1', ''),
  ('DFA α2 (Voss, 16–64 battiti)', 'alpha2', 'V', 'alpha2', ''),
  ('Asimmetria AS1 (Voss)', 'AS1', 'V', 'AS1', '%'),
  ('Asimmetria AS2 (Voss)', 'AS2', 'V', 'AS2', '%'),
  ('Asimmetria AS3 (Voss)', 'AS3', 'V', 'AS3', ''),
  ('phvar5 (Voss, variabilità alta, ≥ 5 ms)', 'phvar5', 'V', 'phvar5', ''),
  ('plvar20 (Voss, variabilità bassa, < 20 ms)', 'plvar20', 'V', 'plvar20', ''),
  ('LF/HF (Voss)', 'LF/HF', 'V', 'LF/HF', ''),
  ('LFn (Voss)', 'LFn', 'V', 'LFn', ''),
  ('HFn (Voss)', 'HFn', 'V', 'HFn', ''),
  ('LF/P (Voss)', 'LF/P', 'V', 'LF/P', ''),
  ('HF/P (Voss)', 'HF/P', 'V', 'HF/P', ''),
];

/// Dominio di ogni indice nella schermata: chiave del riferimento → gruppo.
const Map<String, List<String>> kVossGruppi = {
  'tempo': ['meanNN', 'sdNN', 'rmssd', 'pNN50'],
  'frequenza': ['LF/HF', 'LFn', 'HFn', 'LF/P', 'HF/P'],
  'poincare': ['SD1', 'SD2', 'SD1/SD2'],
  'entropia': ['shannon_h', 'renyi4'],
  'nonlineare': ['alpha1', 'alpha2', 'AS1', 'AS2', 'AS3', 'phvar5', 'plvar20'],
};

class VossRow {
  final String label, key, unit, posizione;
  final double valore, med, q1, q3;
  final int dec;
  const VossRow(this.label, this.key, this.unit, this.valore, this.med, this.q1, this.q3, this.dec, this.posizione);
}

class VossResult {
  final String sesso, decade;
  final int n;
  final List<VossRow> righe;
  const VossResult(this.sesso, this.decade, this.n, this.righe);
}

int? vossDecadeIdx(int? eta) => eta != null && eta >= 25 && eta <= 74 ? (eta - 25) ~/ 10 : null;

String vossPosizione(double v, (double, double, double, int) r) {
  final u = math.pow(10.0, -r.$4).toDouble();
  return v < r.$2 - u ? 'sotto Q1' : (v > r.$3 + u ? 'sopra Q3' : 'tra Q1 e Q3');
}

/// Posizione del tonico rispetto a Voss et al. 2015: (risultato, motivo se non applicabile).
(VossResult?, String?) hrvVossReference(HrvResult tonico, String? sesso, int? eta) {
  final s = (sesso ?? '').trim().toUpperCase();
  if (s.isEmpty || (s[0] != 'M' && s[0] != 'F')) return (null, 'sesso non indicato');
  final i = vossDecadeIdx(eta);
  if (i == null) return (null, 'età non indicata o fuori dal campo 25–74 anni dello studio');
  if (tonico.durata < kVossDurataMinS) {
    return (null, 'il tonico dura meno di ${kVossDurataMinS.round()} s e il riferimento è per registrazioni di 5 minuti');
  }
  final V = hrvVossIndices(tonico.rr);
  final rows = <VossRow>[];
  for (final (et, k, src, key, u) in kVossRighe) {
    final v = src == 'M' ? tonico.m[key] : V[key];
    if (v == null || !v.isFinite) continue;
    final r = kVossRef[s[0]]![k]![i];
    rows.add(VossRow(et, k, u, v, r.$1, r.$2, r.$3, r.$4, vossPosizione(v, r)));
  }
  return (VossResult(s[0], kVossDecadi[i], kVossN[s[0]]![i], rows), null);
}

// ------------------------------------------------------------------ testo di lettura (descrittivo, nessuna lettura simpato-vagale)

String hrvFx(double v, int d) => v.toStringAsFixed(d).replaceAll('-', '−');
String _sg(double v, int d) => v < 0 ? hrvFx(v, d) : '+${hrvFx(v, d)}';

/// Righe (etichetta, testo) generate dagli stessi numeri del profilo: sovrapposizione, scomposizione, spostamento, forma, entropia.
List<(String, String)> hrvReadingLines(HrvProfile? prof, ({double jaccard, double comune, double unione})? ovl) {
  if (prof == null) return const [];
  final out = <(String, String)>[];
  out.add(('Sovrapposizione', 'BC ${hrvFx(prof.bc, 2)}${ovl != null ? ', Jaccard ${hrvFx(ovl.jaccard, 2)}' : ''}.'));
  if (prof.db > 0) {
    final peso = 100 * prof.dbSpostamento / prof.db;
    out.add(('Scomposizione', 'spostamento ${hrvFx(prof.dbSpostamento, 3)} e forma ${hrvFx(prof.dbForma, 3)}, quindi lo spostamento pesa circa il ${hrvFx(peso, 0)}%.'));
  }
  final dm = prof.dRrMediano;
  out.add(('Spostamento', 'ΔRR medio ${hrvFx(prof.dRrMedio, 0)} ms, mediano ${hrvFx(dm, dm == dm.roundToDouble() ? 0 : 1)} ms.'));
  final l1 = prof.dLnSd1, l2 = prof.dLnSd2;
  const lungo = 'lungo la bisettrice', traverso = 'perpendicolarmente alla bisettrice';
  final dom = l2.abs() >= l1.abs() ? lungo : traverso;
  String chiusa;
  if (l1 * l2 > 0 && (l2 - l1).abs() < 0.1) {
    chiusa = "quindi l'ellisse ${l1 > 0 ? 'si ingrandisce' : 'si rimpicciolisce'} in proporzione, senza cambiare forma";
  } else if (l1 >= 0 && l2 >= 0) {
    chiusa = "quindi l'ellisse ${dom == lungo ? 'si allunga' : 'si allarga'} soprattutto $dom";
  } else if (l1 <= 0 && l2 <= 0) {
    chiusa = "quindi l'ellisse si restringe soprattutto $dom";
  } else {
    final a = l2 > 0 ? lungo : traverso, b = l2 > 0 ? traverso : lungo;
    chiusa = "quindi l'ellisse ${a == lungo ? 'si allunga' : 'si allarga'} $a e si restringe $b";
  }
  out.add(('Forma', 'Δ ln SD2 ${_sg(l2, 2)} e Δ ln SD1 ${_sg(l1, 2)}, $chiusa.'));
  if (prof.dEntropia != null) out.add(('Entropia', 'Δ entropia campionaria ${hrvFx(prof.dEntropia!, 2)}.'));
  return out;
}
