/// Analisi di un ECG a una derivazione (fascia toracica, 130 Hz, microvolt).
///
/// Dal tracciato grezzo ricava: battiti (R), frequenza e variabilita' a breve
/// termine, battito medio con onda P, QRS, onda T, intervalli PR, QRS e QT,
/// ampiezze e frequenza del respiro (dalla variabilita' del ritmo e dall'ampiezza
/// di R). Misure descrittive: i punti caratteristici sono cercati con soglie di
/// pendenza sul battito medio, con la risoluzione di un campione a 130 Hz
/// (7,7 ms) migliorata solo in parte dall'interpolazione. Non e' un esame
/// diagnostico.
library;

import 'dart:math' as math;

import 'resonance.dart';

/// Fattore di sovracampionamento del battito medio.
const int kEcgUp = 4;

class EcgAnalisi {
  final double fs;
  final double durataS;
  final int battiti; // R trovate nel tratto analizzato
  final int rrValidi;
  final int battitiMedia; // battiti usati per il battito medio
  final double fc; // bpm, mediana
  final double fcQ1;
  final double fcQ3;
  final double rmssd;
  final double sdnn;
  final double pnn50;
  final double pnn20;
  final double? respRr; // atti/min dalla variabilita' del ritmo
  final double? respR; // atti/min dall'ampiezza di R

  /// Battito medio: campioni a fs*kEcgUp, microvolt, riga isoelettrica a 0.
  final List<double> media;

  /// Alcuni battiti singoli (stessa scala e allineamento della media), per mostrare la dispersione.
  final List<List<double>> sovrapposti;
  final double mediaFs;
  final int iR; // indice di R nella media
  final int? iPon;
  final int? iPpk;
  final int? iQon;
  final int? iJ;
  final int? iTpk;
  final int? iTend;

  final double? ampR;
  final double? ampP;
  final double? ampT;
  final double? pr; // ms
  final double qrs;
  final double? qt;
  final double? qtcB; // Bazett
  final double? qtcF; // Fridericia
  final double? ampJ; // uV rispetto alla riga isoelettrica
  final double? st60; // uV, 60 ms dopo J
  final double? tPositive; // % di battiti con onda T positiva
  final int rrScartati; // intervalli RR non usati (fuori campo o artefatti)
  final int atipici; // intervalli classificati come artefatto (Lipponen-Tarvainen)
  final int formaScartati; // battiti esclusi dal battito medio per forma
  final List<double> rrMs; // intervalli RR di tutti i battiti rilevati, in ordine (ms)
  final List<String> avvisi;

  const EcgAnalisi({
    required this.fs,
    required this.durataS,
    required this.battiti,
    required this.rrValidi,
    required this.battitiMedia,
    required this.fc,
    required this.fcQ1,
    required this.fcQ3,
    required this.rmssd,
    required this.sdnn,
    required this.pnn50,
    required this.pnn20,
    required this.respRr,
    required this.respR,
    required this.media,
    required this.sovrapposti,
    required this.mediaFs,
    required this.iR,
    required this.iPon,
    required this.iPpk,
    required this.iQon,
    required this.iJ,
    required this.iTpk,
    required this.iTend,
    required this.ampR,
    required this.ampP,
    required this.ampT,
    required this.pr,
    required this.qrs,
    required this.qt,
    required this.qtcB,
    required this.qtcF,
    required this.ampJ,
    required this.st60,
    required this.tPositive,
    required this.rrScartati,
    required this.atipici,
    required this.formaScartati,
    required this.rrMs,
    required this.avvisi,
  });

  static double? _e(double? v) => (v == null || v.isNaN || v.isInfinite) ? null : v;
  static double _d(dynamic v) => v == null ? double.nan : (v as num).toDouble();
  static double? _n(dynamic v) => v == null ? null : (v as num).toDouble();
  static int? _i(dynamic v) => v == null ? null : (v as num).toInt();

  /// Quante registrazioni singole si conservano nel grafico: bastano per la dispersione.
  static const int _maxSovrapposti = 30;

  /// Serializzazione per il salvataggio: battito medio a 0,1 uV, battiti singoli a 1 uV.
  Map<String, dynamic> toJson() {
    final passo = sovrapposti.length > _maxSovrapposti ? (sovrapposti.length / _maxSovrapposti).ceil() : 1;
    return {
      'fs': fs,
      'durataS': durataS,
      'battiti': battiti,
      'rrValidi': rrValidi,
      'battitiMedia': battitiMedia,
      'fc': _e(fc),
      'fcQ1': _e(fcQ1),
      'fcQ3': _e(fcQ3),
      'rmssd': _e(rmssd),
      'sdnn': _e(sdnn),
      'pnn50': _e(pnn50),
      'pnn20': _e(pnn20),
      'respRr': _e(respRr),
      'respR': _e(respR),
      'media': [for (final v in media) (v * 10).round() / 10],
      'sovrapposti': [
        for (var q = 0; q < sovrapposti.length; q += passo) [for (final v in sovrapposti[q]) v.round()]
      ],
      'mediaFs': mediaFs,
      'iR': iR,
      'iPon': iPon,
      'iPpk': iPpk,
      'iQon': iQon,
      'iJ': iJ,
      'iTpk': iTpk,
      'iTend': iTend,
      'ampR': _e(ampR),
      'ampP': _e(ampP),
      'ampT': _e(ampT),
      'pr': _e(pr),
      'qrs': _e(qrs),
      'qt': _e(qt),
      'qtcB': _e(qtcB),
      'qtcF': _e(qtcF),
      'ampJ': _e(ampJ),
      'st60': _e(st60),
      'tPositive': _e(tPositive),
      'rrScartati': rrScartati,
      'atipici': atipici,
      'formaScartati': formaScartati,
      'rrMs': [for (final v in rrMs) (v * 10).round() / 10],
      'avvisi': avvisi,
    };
  }

  factory EcgAnalisi.fromJson(Map<String, dynamic> j) => EcgAnalisi(
        fs: _d(j['fs']),
        durataS: _d(j['durataS']),
        battiti: (j['battiti'] as num).toInt(),
        rrValidi: (j['rrValidi'] as num).toInt(),
        battitiMedia: (j['battitiMedia'] as num).toInt(),
        fc: _d(j['fc']),
        fcQ1: _d(j['fcQ1']),
        fcQ3: _d(j['fcQ3']),
        rmssd: _d(j['rmssd']),
        sdnn: _d(j['sdnn']),
        pnn50: _d(j['pnn50']),
        pnn20: _d(j['pnn20']),
        respRr: _n(j['respRr']),
        respR: _n(j['respR']),
        media: [for (final v in j['media'] as List) (v as num).toDouble()],
        sovrapposti: [
          for (final b in j['sovrapposti'] as List) [for (final v in b as List) (v as num).toDouble()]
        ],
        mediaFs: _d(j['mediaFs']),
        iR: (j['iR'] as num).toInt(),
        iPon: _i(j['iPon']),
        iPpk: _i(j['iPpk']),
        iQon: _i(j['iQon']),
        iJ: _i(j['iJ']),
        iTpk: _i(j['iTpk']),
        iTend: _i(j['iTend']),
        ampR: _n(j['ampR']),
        ampP: _n(j['ampP']),
        ampT: _n(j['ampT']),
        pr: _n(j['pr']),
        qrs: _d(j['qrs']),
        qt: _n(j['qt']),
        qtcB: _n(j['qtcB']),
        qtcF: _n(j['qtcF']),
        ampJ: _n(j['ampJ']),
        st60: _n(j['st60']),
        tPositive: _n(j['tPositive']),
        rrScartati: (j['rrScartati'] as num).toInt(),
        atipici: (j['atipici'] as num).toInt(),
        formaScartati: (j['formaScartati'] as num).toInt(),
        rrMs: [for (final v in (j['rrMs'] as List? ?? const [])) (v as num).toDouble()],
        avvisi: [for (final v in j['avvisi'] as List) v as String],
      );
}

/// Un'analisi salvata, con la data della registrazione.
class EcgSalvato {
  final DateTime quando;
  final EcgAnalisi ris;

  /// true: registrazione con respiro guidato a 6 atti/min (fasico).
  final bool fasico;

  /// Esito della ricerca della frequenza di risonanza; non nullo solo per quella registrazione.
  final RisoEsito? riso;

  /// Nome dello schema di biofeedback, se la registrazione e' di una sessione di biofeedback.
  final String? bio;

  /// true: registrazione lunga (circa 20 minuti, respiro libero) per la frammentazione.
  final bool fram;
  const EcgSalvato(this.quando, this.ris, {this.fasico = false, this.riso, this.bio, this.fram = false});

  Map<String, dynamic> toJson() => {
        'quando': quando.toIso8601String(),
        'ris': ris.toJson(),
        'fasico': fasico,
        if (riso != null) 'riso': riso!.toJson(),
        if (bio != null) 'bio': bio,
        if (fram) 'fram': true,
      };

  factory EcgSalvato.fromJson(Map<String, dynamic> j) => EcgSalvato(
        DateTime.parse(j['quando'] as String),
        EcgAnalisi.fromJson(j['ris'] as Map<String, dynamic>),
        fasico: (j['fasico'] as bool?) ?? false,
        riso: j['riso'] == null ? null : RisoEsito.fromJson(j['riso'] as Map<String, dynamic>),
        bio: j['bio'] as String?,
        fram: (j['fram'] as bool?) ?? false,
      );
}

// ---------------------------------------------------------------- utilita'

/// Media mobile centrata (finestra [w], bordi con finestra ridotta).
List<double> _ma(List<double> x, int w) {
  final n = x.length;
  final h = w ~/ 2;
  final c = List<double>.filled(n + 1, 0);
  for (var i = 0; i < n; i++) {
    c[i + 1] = c[i] + x[i];
  }
  final out = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    final a = i - h < 0 ? 0 : i - h;
    final b = i + h + 1 > n ? n : i + h + 1;
    out[i] = (c[b] - c[a]) / (b - a);
  }
  return out;
}

double _quant(List<double> v, double q) {
  if (v.isEmpty) return double.nan;
  final s = [...v]..sort();
  final p = q * (s.length - 1);
  final lo = p.floor();
  final hi = p.ceil();
  return s[lo] + (s[hi] - s[lo]) * (p - lo);
}

double _median(List<double> v) => _quant(v, 0.5);

/// Interpolazione cubica (Catmull-Rom) alla posizione frazionaria [p].
double _cubic(List<double> x, double p) {
  final i = p.floor();
  final t = p - i;
  double g(int k) => x[k < 0 ? 0 : (k >= x.length ? x.length - 1 : k)];
  final p0 = g(i - 1), p1 = g(i), p2 = g(i + 1), p3 = g(i + 2);
  return p1 +
      0.5 *
          t *
          (p2 - p0 + t * (2 * p0 - 5 * p1 + 4 * p2 - p3 + t * (3 * (p1 - p2) + p3 - p0)));
}

double _corr(List<double> a, List<double> b, int from, int to) {
  var ma = 0.0, mb = 0.0;
  final n = to - from;
  for (var i = from; i < to; i++) {
    ma += a[i];
    mb += b[i];
  }
  ma /= n;
  mb /= n;
  var sab = 0.0, saa = 0.0, sbb = 0.0;
  for (var i = from; i < to; i++) {
    final da = a[i] - ma, db = b[i] - mb;
    sab += da * db;
    saa += da * da;
    sbb += db * db;
  }
  if (saa <= 0 || sbb <= 0) return 0;
  return sab / math.sqrt(saa * sbb);
}

/// Frequenza (atti/min) del picco spettrale tra [fmin] (0,15 Hz: 9 atti/min) e 0,60 Hz di una serie
/// irregolare (tempi [t] in secondi, valori [v]). Ricampiona a 4 Hz, toglie
/// l'andamento lento, finestra di Hann, scansione di Fourier. Null se il picco
/// non emerge dal resto dello spettro.
double? _respirazione(List<double> t, List<double> v,
    {double fmin = 0.15, double fmax = 0.60, double lentaS = 12}) {
  if (t.length < 20) return null;
  const fr = 4.0;
  final t0 = t.first, t1 = t.last;
  final m = ((t1 - t0) * fr).floor();
  if (m < 16 * fr) return null;
  final g = List<double>.filled(m, 0);
  var j = 0;
  for (var i = 0; i < m; i++) {
    final ti = t0 + i / fr;
    while (j + 2 < t.length && t[j + 1] < ti) {
      j++;
    }
    final a = t[j], b = t[j + 1];
    final u = b > a ? (ti - a) / (b - a) : 0.0;
    g[i] = v[j] + (v[j + 1] - v[j]) * u.clamp(0.0, 1.0).toDouble();
  }
  final lenta = _ma(g, (lentaS * fr).round() | 1);
  for (var i = 0; i < m; i++) {
    g[i] -= lenta[i];
    g[i] *= 0.5 - 0.5 * math.cos(2 * math.pi * i / (m - 1));
  }
  final freqs = <double>[];
  final pw = <double>[];
  for (var f = fmin; f <= fmax + 1e-9; f += 0.005) {
    var re = 0.0, im = 0.0;
    for (var i = 0; i < m; i++) {
      final ph = 2 * math.pi * f * i / fr;
      re += g[i] * math.cos(ph);
      im += g[i] * math.sin(ph);
    }
    freqs.add(f);
    pw.add(re * re + im * im);
  }
  var k = 0;
  for (var i = 1; i < pw.length; i++) {
    if (pw[i] > pw[k]) k = i;
  }
  if (pw[k] < 4 * _median(pw)) return null;
  return freqs[k] * 60;
}

/// Classificazione degli intervalli RR artefatti secondo Lipponen e Tarvainen
/// (J Med Eng Technol 2019;43:173-181), con le costanti dell'articolo
/// (alpha 5,2, c1 0,13, c2 0,17, finestra 91, mediana su 11). [rr] in secondi.
/// Per ogni intervallo: 0 normale, 1 ectopico, 2 lungo o corto, 3 extra, 4 mancato.
List<int> _lt2019(List<double> rr,
    {double alpha = 5.2, double c1 = 0.13, double c2 = 0.17, int win = 91, int med = 11}) {
  final n = rr.length;
  final lab = List<int>.filled(n, 0);
  if (n < 12) return lab;

  List<double> soglia(List<double> x) {
    final h = win ~/ 2;
    final out = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final a = i - h < 0 ? 0 : i - h;
      final b = i + h + 1 > n ? n : i + h + 1;
      final w = [for (var k = a; k < b; k++) x[k].abs()];
      out[i] = alpha * (_quant(w, 0.75) - _quant(w, 0.25)) / 2;
    }
    return out;
  }

  final d = List<double>.filled(n, 0);
  for (var i = 1; i < n; i++) {
    d[i] = rr[i] - rr[i - 1];
  }
  var md = 0.0;
  for (var i = 1; i < n; i++) {
    md += d[i];
  }
  d[0] = md / (n - 1);

  final th1 = soglia(d);
  final h = med ~/ 2;
  final mr = List<double>.filled(n, 0);
  final medRr = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    final a = i - h < 0 ? 0 : i - h;
    final b = i + h + 1 > n ? n : i + h + 1;
    medRr[i] = _median(rr.sublist(a, b));
    final v = rr[i] - medRr[i];
    mr[i] = v < 0 ? 2 * v : v;
  }
  final th2 = soglia(mr);
  for (var i = 0; i < n; i++) {
    if (th1[i] <= 0 || th2[i] <= 0) return lab;
  }
  final dn = [for (var i = 0; i < n; i++) d[i] / th1[i]];
  final mn = [for (var i = 0; i < n; i++) mr[i] / th2[i]];

  // Padding speculare di due campioni per i vicini dei bordi.
  double g(int i) => dn[i < 0 ? -i : (i >= n ? 2 * (n - 1) - i : i)];
  final s12 = List<double>.filled(n, 0);
  final s22 = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    if (dn[i] > 0) {
      s12[i] = math.max(g(i - 1), g(i + 1));
    } else if (dn[i] < 0) {
      s12[i] = math.min(g(i - 1), g(i + 1));
    }
    s22[i] = dn[i] >= 0 ? math.min(g(i + 1), g(i + 2)) : math.max(g(i + 1), g(i + 2));
  }

  for (var i = 0; i < n - 2; i++) {
    final di = dn[i];
    if (di.abs() <= 1) continue;
    if ((di > 1 && s12[i] < -c1 * di - c2) || (di < -1 && s12[i] > -c1 * di + c2)) {
      if (lab[i] == 0) lab[i] = 1;
      continue;
    }
    final cand = <int>[i];
    if (dn[i + 1].abs() < dn[i + 2].abs()) cand.add(i + 1);
    for (final j in cand) {
      final eq3 = dn[j] > 1 && s22[j] < -1;
      final eq4 = mn[j].abs() > 3;
      final eq5 = dn[j] < -1 && s22[j] > 1;
      if (!(eq3 || eq4 || eq5) || lab[j] != 0) continue;
      final eq6 = (rr[j] / 2 - medRr[j]).abs() < th2[j];
      final eq7 = j + 1 < n && (rr[j] + rr[j + 1] - medRr[j]).abs() < th2[j];
      if (eq5 && eq7) {
        lab[j] = 3;
      } else if (eq3 && eq6) {
        lab[j] = 4;
      } else {
        lab[j] = 2;
      }
    }
  }
  return lab;
}

// --------------------------------------------------------------- analisi

/// Analizza [uv] (microvolt, campionato a [fs] Hz). Scarta i primi [skipS]
/// secondi (assestamento del contatto). Null se il tratto utile e' troppo
/// breve o non ci sono abbastanza battiti.
EcgAnalisi? ecgAnalizza(List<int> uv, {double fs = 130, double skipS = 5, bool guidato = false}) {
  final n = uv.length;
  var x = [for (final v in uv) v.toDouble()];
  final s0 = (skipS * fs).round();
  if (n - s0 < (20 * fs).round()) return null;

  // 1. Rilevazione dei complessi QRS: energia della derivata, due passaggi.
  var sm = _ma(x, 3);
  List<double> energia(List<double> s) {
    final d = List<double>.filled(n, 0);
    for (var i = 1; i < n - 1; i++) {
      d[i] = s[i + 1] - s[i - 1];
    }
    return _ma([for (final v in d) v * v], 11);
  }

  final w = energia(sm);
  final dist = (0.3 * fs).round();
  List<int> picchi(double thr) {
    final out = <int>[];
    for (var i = s0 + 1; i < n - 1; i++) {
      if (w[i] < thr || w[i] < w[i - 1] || w[i] < w[i + 1]) continue;
      if (out.isNotEmpty && i - out.last < dist) {
        if (w[i] > w[out.last]) out[out.length - 1] = i;
      } else {
        out.add(i);
      }
    }
    return out;
  }

  final p95 = _quant(w.sublist(s0), 0.95);
  var pk = picchi(0.25 * p95);
  if (pk.length < 10) return null;
  pk = picchi(0.3 * _median([for (final i in pk) w[i]]));
  if (pk.length < 10) return null;

  // 2. Polarita' di R e posizione fine (parabola sul massimo).
  final hw = (0.06 * fs).round();
  var pos = 0, neg = 0;
  for (final p in pk) {
    final a = p - hw < 0 ? 0 : p - hw;
    final b = p + hw >= n ? n - 1 : p + hw;
    final win = sm.sublist(a, b + 1);
    final md = _median(win);
    final mx = win.reduce(math.max) - md;
    final mn = md - win.reduce(math.min);
    if (mx >= mn) {
      pos++;
    } else {
      neg++;
    }
  }
  if (neg > pos) {
    x = [for (final v in x) -v];
    sm = _ma(x, 3);
  }
  final ri = <double>[];
  for (final p in pk) {
    final a = p - hw < 1 ? 1 : p - hw;
    final b = p + hw >= n - 1 ? n - 2 : p + hw;
    var k = a;
    for (var i = a; i <= b; i++) {
      if (sm[i] > sm[k]) k = i;
    }
    final y0 = sm[k - 1], y1 = sm[k], y2 = sm[k + 1];
    final den = y0 - 2 * y1 + y2;
    final dl = den.abs() < 1e-9 ? 0.0 : 0.5 * (y0 - y2) / den;
    ri.add(k + dl.clamp(-0.5, 0.5).toDouble());
  }

  // 3. Intervalli RR validi.
  final rr = <double>[]; // ms, rr[i] tra ri[i] e ri[i+1]
  for (var i = 0; i + 1 < ri.length; i++) {
    rr.add((ri[i + 1] - ri[i]) / fs * 1000);
  }
  final plaus = [
    for (final v in rr)
      if (v > 400 && v < 1500) v
  ];
  if (plaus.length < 10) return null;
  final mRr = _median(plaus);
  final lab = _lt2019([for (final v in rr) v / 1000]);
  final ok = [for (var i = 0; i < rr.length; i++) rr[i] > 400 && rr[i] < 1500 && lab[i] == 0];
  final atipici = lab.where((v) => v != 0).length;
  final rrOk = [
    for (var i = 0; i < rr.length; i++)
      if (ok[i]) rr[i]
  ];
  if (rrOk.length < 10) return null;

  final hrs = [for (final v in rrOk) 60000 / v];
  final fc = 60000 / _median(rrOk);
  final fcQ1 = _quant(hrs, 0.25);
  final fcQ3 = _quant(hrs, 0.75);
  var s2 = 0.0, nd = 0, n50 = 0, n20 = 0;
  for (var i = 0; i + 1 < rr.length; i++) {
    if (ok[i] && ok[i + 1]) {
      final d = rr[i + 1] - rr[i];
      s2 += d * d;
      nd++;
      if (d.abs() > 50) n50++;
      if (d.abs() > 20) n20++;
    }
  }
  final rmssd = nd > 0 ? math.sqrt(s2 / nd) : double.nan;
  final pnn50 = nd > 0 ? 100.0 * n50 / nd : double.nan;
  final pnn20 = nd > 0 ? 100.0 * n20 / nd : double.nan;
  final mean = rrOk.reduce((a, b) => a + b) / rrOk.length;
  var sv = 0.0;
  for (final v in rrOk) {
    sv += (v - mean) * (v - mean);
  }
  final sdnn = math.sqrt(sv / (rrOk.length - 1));

  // Respirazione dalla variabilita' del ritmo (tempo = R che chiude l'intervallo).
  final tRr = <double>[];
  final vRr = <double>[];
  for (var i = 0; i < rr.length; i++) {
    if (ok[i]) {
      tRr.add(ri[i + 1] / fs);
      vRr.add(rr[i]);
    }
  }
  // Con respiro guidato a 6 atti/min (0,1 Hz) la banda di ricerca scende e il filtro dell'andamento lento si allarga.
  final respRr = guidato
      ? _respirazione(tRr, vRr, fmin: 0.05, fmax: 0.30, lentaS: 40)
      : _respirazione(tRr, vRr);

  // 4. Battito medio: segmenti allineati su R (sovracampionati), baseline
  // lineare tra i tratti isoelettrici (60 ms prima di R) di due battiti.
  const up = kEcgUp;
  final a = (0.32 * fs).round();
  final b = (0.5 * fs).round();
  final nn = (a + b) * up + 1;
  final ra = a * up;
  final tfs = fs * up;
  double iso(double r) {
    var s = 0.0;
    for (var k = 0; k < 5; k++) {
      s += _cubic(x, r + (-0.07 + 0.005 * k) * fs);
    }
    return s / 5;
  }

  final segs = <List<double>>[];
  final ampR = <double>[];
  final tAmp = <double>[];
  for (var i = 1; i + 1 < ri.length; i++) {
    if (!ok[i - 1] || !ok[i] || rr[i] < 620) continue;
    if (ri[i] < a + 2 || ri[i] > n - b - 3) continue;
    final l0 = iso(ri[i]);
    final l1 = iso(ri[i + 1]);
    final t0 = -0.06;
    final t1 = rr[i] / 1000 - 0.06;
    final seg = List<double>.filled(nn, 0);
    for (var j = 0; j < nn; j++) {
      final ts = (j - ra) / tfs;
      final bl = l0 + (l1 - l0) * (ts - t0) / (t1 - t0);
      seg[j] = _cubic(x, ri[i] + (j - ra) / up) - bl;
    }
    segs.add(seg);
    ampR.add(seg[ra]);
    tAmp.add(ri[i] / fs);
  }
  if (segs.length < 10) return null;

  final med = List<double>.filled(nn, 0);
  for (var j = 0; j < nn; j++) {
    med[j] = _median([for (final s in segs) s[j]]);
  }
  final c0 = ra - (0.1 * tfs).round();
  final c1 = ra + (0.4 * tfs).round();
  final keep = <int>[];
  for (var i = 0; i < segs.length; i++) {
    if (_corr(segs[i], med, c0, c1) >= 0.85) keep.add(i);
  }
  if (keep.length < 10) return null;
  final media = List<double>.filled(nn, 0);
  for (final i in keep) {
    for (var j = 0; j < nn; j++) {
      media[j] += segs[i][j];
    }
  }
  for (var j = 0; j < nn; j++) {
    media[j] /= keep.length;
  }
  final respR = guidato
      ? _respirazione([for (final i in keep) tAmp[i]], [for (final i in keep) ampR[i]], fmin: 0.05, fmax: 0.30, lentaS: 40)
      : _respirazione([for (final i in keep) tAmp[i]], [for (final i in keep) ampR[i]]);

  // 5. Punti caratteristici sul battito medio (pendenza in uV/s).
  final s = _ma(media, 5);
  final sl = List<double>.filled(nn, 0);
  for (var i = 1; i < nn - 1; i++) {
    sl[i] = (s[i + 1] - s[i - 1]) * tfs / 2;
  }
  int ms(double v) => (v / 1000 * tfs).round();
  final run = ms(15);

  double maxAbs(int from, int to) {
    var m = 0.0;
    for (var i = from < 1 ? 1 : from; i <= to && i < nn - 1; i++) {
      if (sl[i].abs() > m) m = sl[i].abs();
    }
    return m;
  }

  final thrQ = 0.12 * maxAbs(ra - ms(80), ra + ms(80));

  // Inizio QRS: dal punto di massima salita prima di R, indietro finche' la
  // pendenza resta sotto soglia per [run] campioni.
  var im = ra;
  for (var i = ra - ms(60); i <= ra; i++) {
    if (i > 0 && sl[i] > sl[im]) im = i;
  }
  int walk(int start, int dir, double thr, int rn) {
    var i = start;
    var low = 0;
    var last = start;
    while (i > 1 && i < nn - 2) {
      if (sl[i].abs() > thr) {
        low = 0;
        last = i;
      } else {
        low++;
        if (low >= rn) return last;
      }
      i += dir;
    }
    return last;
  }

  final qon = walk(im, -1, thrQ, run);

  // Fine QRS (J): dal punto di massima discesa dopo R, avanti.
  var id = ra;
  for (var i = ra; i <= ra + ms(70) && i < nn - 1; i++) {
    if (sl[i] < sl[id]) id = i;
  }
  final jp = walk(id, 1, thrQ, run);

  // Riga isoelettrica: tratto prima di QRS.
  var iso0 = 0.0;
  {
    var c = 0;
    for (var i = qon - ms(45); i <= qon - ms(15); i++) {
      if (i >= 0) {
        iso0 += s[i];
        c++;
      }
    }
    if (c > 0) iso0 /= c;
  }

  // Onda P: massimo nella finestra [qon-260, qon-40] ms.
  int? ppk;
  int? pon;
  double? ampP;
  {
    final lo = qon - ms(260) < 2 ? 2 : qon - ms(260);
    final hi = qon - ms(40);
    if (hi > lo) {
      var k = lo;
      for (var i = lo; i <= hi; i++) {
        if (s[i] > s[k]) k = i;
      }
      final h = s[k] - iso0;
      if (h > 25 && k > lo + ms(10) && k < hi) {
        ppk = k;
        ampP = h;
        // Tangente nel punto di massima salita prima del picco, fino alla riga isoelettrica.
        var ku = k;
        for (var i = k - ms(80); i <= k; i++) {
          if (i > 1 && sl[i] > sl[ku]) ku = i;
        }
        if (ku == k || sl[ku] <= 1e-6) {
          pon = null;
        } else {
          final te = ku - (s[ku] - iso0) / sl[ku] * tfs;
          pon = (te > 0 && te < ku) ? te.round() : null;
        }
      }
    }
  }

  // Onda T: massimo assoluto nella finestra [J+50, J+450] ms (non oltre meta' RR).
  int? tpk;
  int? tend;
  double? ampT;
  {
    final lo = jp + ms(50);
    final cap = (0.55 * mRr).round();
    var hi = jp + ms(cap < 450 ? cap.toDouble() : 450.0);
    if (hi > nn - 4) hi = nn - 4;
    if (hi > lo) {
      var k = lo;
      for (var i = lo; i <= hi; i++) {
        if ((s[i] - iso0).abs() > (s[k] - iso0).abs()) k = i;
      }
      final sg = (s[k] - iso0) >= 0 ? 1.0 : -1.0;
      final h = (s[k] - iso0).abs();
      if (h > 20 && k > lo && k < hi) {
        tpk = k;
        ampT = sg * h;
        // Tangente nel punto di massima discesa dopo il picco.
        var kd = k;
        final limit = k + ms(150) < nn - 2 ? k + ms(150) : nn - 2;
        for (var i = k; i <= limit; i++) {
          if (sg * sl[i] < sg * sl[kd]) kd = i;
        }
        final m = sl[kd];
        if (sg * m < -1e-6) {
          final te = kd + (iso0 - s[kd]) / m * tfs;
          if (te > kd && te < nn - 1) tend = te.round();
        }
      }
    }
  }

  // Punto J e tratto ST (60 ms dopo J), rispetto alla riga isoelettrica.
  final double ampJ = s[jp] - iso0;
  final int i60 = jp + ms(60);
  final double? st60 = i60 < nn ? s[i60] - iso0 : null;

  // Onda T battito per battito: polarita' del valore medio attorno al picco
  // della T del battito medio, rispetto al tratto isoelettrico del battito stesso.
  double? tPositive;
  if (tpk != null) {
    final t0 = tpk - ms(20) < 0 ? 0 : tpk - ms(20);
    final t1 = tpk + ms(20) >= nn ? nn - 1 : tpk + ms(20);
    final i0 = qon - ms(45) < 0 ? 0 : qon - ms(45);
    final i1 = qon - ms(15) < i0 ? i0 : qon - ms(15);
    var pos = 0;
    for (final q in keep) {
      var b0 = 0.0;
      for (var i = i0; i <= i1; i++) {
        b0 += segs[q][i];
      }
      b0 /= (i1 - i0 + 1);
      var tv = 0.0;
      for (var i = t0; i <= t1; i++) {
        tv += segs[q][i];
      }
      tv /= (t1 - t0 + 1);
      if (tv - b0 > 0) pos++;
    }
    tPositive = 100.0 * pos / keep.length;
  }

  double msOf(int i0, int i1) => (i1 - i0) / tfs * 1000;
  final prMs = (pon != null) ? msOf(pon, qon) : null;
  final qrsMs = msOf(qon, jp);
  final qtMs = (tend != null) ? msOf(qon, tend) : null;
  final rrS = _median(rrOk) / 1000;
  final qtcB = qtMs == null ? null : qtMs / math.sqrt(rrS);
  final qtcF = qtMs == null ? null : qtMs / math.pow(rrS, 1 / 3);

  final avvisi = <String>[];
  if (keep.length < 60) {
    avvisi.add('Battiti usati per il battito medio: ${keep.length}. Pochi, la forma e gli intervalli sono meno stabili.');
  }
  final scartati = 1 - keep.length / (ri.length > 2 ? ri.length - 2 : 1);
  if (scartati > 0.25) {
    avvisi.add('Più di un quarto dei battiti è stato escluso per rumore o battiti anomali.');
  }
  if (pon == null) avvisi.add('Onda P non riconosciuta: PR non misurato.');
  if (tend == null) avvisi.add('Fine dell\'onda T non riconosciuta: QT non misurato.');
  if (rr.length - rrOk.length > rr.length * 0.1) {
    avvisi.add('Più del 10% degli intervalli RR è fuori dal campo plausibile e non è stato usato.');
  }

  return EcgAnalisi(
    fs: fs,
    durataS: (n - s0) / fs,
    battiti: ri.length,
    rrValidi: rrOk.length,
    battitiMedia: keep.length,
    fc: fc,
    fcQ1: fcQ1,
    fcQ3: fcQ3,
    rmssd: rmssd,
    sdnn: sdnn,
    pnn50: pnn50,
    pnn20: pnn20,
    respRr: respRr,
    respR: respR,
    media: [for (final v in media) v - iso0],
    sovrapposti: [
      for (var q = 0; q < keep.length; q += keep.length > 50 ? keep.length ~/ 50 : 1)
        [for (final v in segs[keep[q]]) v - iso0]
    ],
    mediaFs: tfs,
    iR: ra,
    iPon: pon,
    iPpk: ppk,
    iQon: qon,
    iJ: jp,
    iTpk: tpk,
    iTend: tend,
    ampR: media[ra] - iso0,
    ampP: ampP,
    ampT: ampT,
    pr: prMs,
    qrs: qrsMs,
    qt: qtMs,
    qtcB: qtcB,
    qtcF: qtcF,
    ampJ: ampJ,
    st60: st60,
    tPositive: tPositive,
    rrScartati: rr.length - rrOk.length,
    atipici: atipici,
    formaScartati: segs.length - keep.length,
    rrMs: rr,
    avvisi: avvisi,
  );
}
