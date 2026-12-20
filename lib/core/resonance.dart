/// Ricerca della frequenza di risonanza respiratoria: cinque gradini di respiro
/// guidato, da 6,5 a 4,5 atti/min a passi di 0,5, ciascuno di circa 3 minuti e fatto di
/// atti respiratori interi, cosi' il ritmo cambia a espirazione finita (protocollo a
/// gradini di Lehrer). Per ogni gradino si misurano la potenza LF e l'ampiezza
/// picco-valle della frequenza cardiaca; il ritmo che le rende entrambe massime
/// e' il candidato.
library;

import 'dart:math' as math;

import 'hrv.dart';

/// Ritmi dei gradini, in atti al minuto, nell'ordine in cui si fanno.
const List<double> kRisoRitmi = [6.5, 6.0, 5.5, 5.0, 4.5];

/// Durata nominale di un gradino (s): ogni gradino dura i cicli respiratori interi
/// necessari per arrivare ad almeno questo tempo, cosi' finisce a espirazione completata.
const double kRisoGradinoS = 180;

/// Secondi iniziali di ogni gradino che non entrano nell'analisi (assestamento al nuovo ritmo):
/// restano gli ultimi 130 s, cosi' la durata supera sempre i 120 s che LF richiede.
const double kRisoScartoS = 50;

/// Atti completi di un gradino a [atti] atti/min: i piu' piccoli che coprono almeno [gradinoS] s.
int risoCicli(double atti, {double gradinoS = kRisoGradinoS}) => (gradinoS * atti / 60 - 1e-9).ceil();

/// Durata effettiva (s) del gradino a [atti] atti/min: cicli interi, mai meno di [gradinoS].
double risoDurataGradinoS(double atti, {double gradinoS = kRisoGradinoS}) =>
    risoCicli(atti, gradinoS: gradinoS) * 60.0 / atti;

/// Istanti (s dall'inizio) in cui comincia ogni gradino di [ritmi], con in coda la fine dell'ultimo.
List<double> risoInizi(List<double> ritmi, {double gradinoS = kRisoGradinoS}) {
  final out = <double>[0];
  for (final r in ritmi) {
    out.add(out.last + risoDurataGradinoS(r, gradinoS: gradinoS));
  }
  return out;
}

/// Inizi dei gradini del protocollo (l'ultimo elemento e' la fine).
final List<double> kRisoInizi = risoInizi(kRisoRitmi);

/// Durata totale della registrazione utile (s).
double get kRisoTotaleS => kRisoInizi.last;

/// Indice del gradino in corso al secondo [t] dall'inizio della registrazione;
/// null se non e' ancora iniziata o e' finita.
int? risoGradinoAl(double t) {
  if (t < 0 || t >= kRisoTotaleS) return null;
  for (var k = 0; k < kRisoRitmi.length; k++) {
    if (t < kRisoInizi[k + 1]) return k;
  }
  return null;
}

/// Secondi di inspirazione (uguali a quelli di espirazione) per un ritmo in atti/min.
double risoMezzoCicloS(double atti) => 30.0 / atti;

double? _n(Object? v) => v == null ? null : (v as num).toDouble();

class RisoGradino {
  final double atti;

  /// Potenza LF (ms2) e ampiezza picco-valle della FC (bpm) nel tratto analizzato.
  final double? lf;
  final double? rsa;

  /// Frequenza (Hz) del picco dominante e respiro letto dal tacogramma (atti/min).
  final double? picco;
  final double? respiro;

  /// Secondi analizzati.
  final double durataS;

  /// Il respiro misurato e' entro 1 atto/min da quello guidato.
  final bool inLinea;

  /// Ha tutte le misure e la durata sufficiente per entrare nel confronto.
  final bool valido;
  const RisoGradino({
    required this.atti,
    required this.lf,
    required this.rsa,
    required this.picco,
    required this.respiro,
    required this.durataS,
    required this.inLinea,
    required this.valido,
  });

  Map<String, dynamic> toJson() => {
        'atti': atti,
        'lf': lf == null ? null : (lf! * 10).round() / 10,
        'rsa': rsa == null ? null : (rsa! * 100).round() / 100,
        'picco': picco == null ? null : (picco! * 1000).round() / 1000,
        'respiro': respiro == null ? null : (respiro! * 10).round() / 10,
        'durataS': (durataS * 10).round() / 10,
        'inLinea': inLinea,
        'valido': valido,
      };

  factory RisoGradino.fromJson(Map<String, dynamic> j) => RisoGradino(
        atti: (j['atti'] as num).toDouble(),
        lf: _n(j['lf']),
        rsa: _n(j['rsa']),
        picco: _n(j['picco']),
        respiro: _n(j['respiro']),
        durataS: (j['durataS'] as num).toDouble(),
        inLinea: (j['inLinea'] as bool?) ?? false,
        valido: (j['valido'] as bool?) ?? false,
      );
}

class RisoEsito {
  final List<RisoGradino> gradini;

  /// Istanti (s) in cui comincia ogni gradino, con in coda la fine dell'ultimo.
  final List<double> inizi;

  /// Ritmo candidato (atti/min); null se i gradini validi sono meno di tre.
  final double? migliore;

  /// Ritmo con la potenza LF piu' alta e quello con l'ampiezza picco-valle piu' alta.
  final double? perLf;
  final double? perRsa;
  const RisoEsito(this.gradini, this.inizi, this.migliore, this.perLf, this.perRsa);

  bool get concordi => perLf != null && perLf == perRsa;

  /// Il candidato e' a un estremo del campo provato (6,5 o 4,5): la risonanza potrebbe stare oltre.
  bool get aEstremo {
    final m = migliore;
    if (m == null) return false;
    return m == kRisoRitmi.first || m == kRisoRitmi.last;
  }

  Map<String, dynamic> toJson() => {
        'gradini': [for (final g in gradini) g.toJson()],
        'inizi': [for (final v in inizi) (v * 100).round() / 100],
        'migliore': migliore,
        'perLf': perLf,
        'perRsa': perRsa,
      };

  /// Le sedute salvate prima dei gradini a cicli interi non hanno 'inizi': erano gradini da 180 s esatti.
  factory RisoEsito.fromJson(Map<String, dynamic> j) {
    final gr = [for (final g in (j['gradini'] as List)) RisoGradino.fromJson(g as Map<String, dynamic>)];
    final raw = j['inizi'] as List?;
    final inizi = raw != null
        ? [for (final v in raw) (v as num).toDouble()]
        : [for (var k = 0; k <= gr.length; k++) k * kRisoGradinoS];
    return RisoEsito(gr, inizi, _n(j['migliore']), _n(j['perLf']), _n(j['perRsa']));
  }

}

/// Gli RR di ogni gradino, senza i primi [scartoS] secondi di assestamento. Il tempo si ricostruisce
/// sommando gli RR; [inizi] ha un elemento in piu' dei gradini (in coda la fine dell'ultimo).
List<List<double>> risoTratti(List<double> rrMs, List<double> inizi, {double scartoS = kRisoScartoS}) {
  final fine = <double>[]; // tempo (s) in cui chiude ogni intervallo
  var c = 0.0;
  for (final v in rrMs) {
    c += v / 1000;
    fine.add(c);
  }
  return [
    for (var k = 0; k + 1 < inizi.length; k++)
      [
        for (var i = 0; i < rrMs.length; i++)
          if (fine[i] > inizi[k] + scartoS && fine[i] <= inizi[k + 1]) rrMs[i]
      ]
  ];
}

/// Semilarghezza (Hz) della banda attorno alla frequenza del pacer in cui si misura la potenza,
/// la stessa che l'analisi HRV usa per la coerenza.
const double kRisoBandaHz = 0.015;

/// Dettaglio di un gradino: variabilita' globale e a breve termine, spettro e potenza alla frequenza del pacer.
class RisoDettaglio {
  final double atti;

  /// Il tratto analizzato dura almeno 120 s e ha lo spettro.
  final bool valido;

  /// Il respiro misurato dal tacogramma e' entro 1 atto/min da quello guidato.
  final bool inLinea;

  /// RMSSD e SDNN (ms) del tratto, null se non sono validi per durata.
  final double? rmssd;
  final double? sdnn;

  /// Potenza (ms2) nella banda del pacer e sua quota (%) sulla potenza totale da 0,0033 a 0,4 Hz.
  final double? potPacer;
  final double? quotaPacer;

  /// Spettro di Welch del tratto, fino a 0,25 Hz: frequenze (Hz) e densita' (ms2/Hz).
  final List<double> f;
  final List<double> p;

  /// Intervalli RR del tratto dopo la correzione degli artefatti (ms), e i due assi dell'ellisse di Poincare (ms).
  final List<double> rr;
  final double? sd1;
  final double? sd2;
  const RisoDettaglio({
    required this.atti,
    required this.valido,
    required this.inLinea,
    required this.rmssd,
    required this.sdnn,
    required this.potPacer,
    required this.quotaPacer,
    required this.f,
    required this.p,
    required this.rr,
    required this.sd1,
    required this.sd2,
  });
}

double? _finito(double? v) => (v == null || v.isNaN || v.isInfinite) ? null : v;

/// Per ogni gradino di [e], dagli RR [rrMs] della registrazione: RMSSD, SDNN, spettro e potenza nella
/// banda del pacer (frequenza guidata, +/- [kRisoBandaHz]). La frequenza del respiro e' imposta e nota,
/// quindi si misura la potenza li', senza cercare il picco: con circa 130 s la risoluzione dello spettro
/// (circa 0,008 Hz) e' pari alla distanza fra due ritmi vicini e i picchi non si separerebbero.
List<RisoDettaglio> risoDettaglio(List<double> rrMs, RisoEsito e, {double scartoS = kRisoScartoS}) {
  final tratti = risoTratti(rrMs, e.inizi, scartoS: scartoS);
  final out = <RisoDettaglio>[];
  for (var k = 0; k < e.gradini.length && k < tratti.length; k++) {
    final g = e.gradini[k];
    final h = tratti[k].length >= 20 ? analyzeHrv(tratti[k]) : null;
    if (h == null || h.durata < 120 || h.fr.length < 2) {
      out.add(RisoDettaglio(
          atti: g.atti,
          valido: false,
          inLinea: g.inLinea,
          rmssd: null,
          sdnn: null,
          potPacer: null,
          quotaPacer: null,
          f: const [],
          p: const [],
          rr: const [],
          sd1: null,
          sd2: null));
      continue;
    }
    final df = h.fr[1] - h.fr[0];
    double somma(double lo, double hi) {
      var s = 0.0;
      for (var i = 0; i < h.fr.length; i++) {
        if (h.fr[i] >= lo && h.fr[i] <= hi) s += h.p[i];
      }
      return s * df;
    }

    final f0 = g.atti / 60;
    final pot = somma(f0 - kRisoBandaHz, f0 + kRisoBandaHz);
    final tot = somma(0.0033, 0.4);
    out.add(RisoDettaglio(
      atti: g.atti,
      valido: true,
      inLinea: g.inLinea,
      rmssd: h.isValid('RMSSD') ? _finito(h.m['RMSSD']) : null,
      sdnn: h.isValid('SDNN') ? _finito(h.m['SDNN']) : null,
      potPacer: _finito(pot),
      quotaPacer: tot > 0 ? _finito(100 * pot / tot) : null,
      f: [for (var i = 0; i < h.fr.length; i++) if (h.fr[i] <= 0.25) h.fr[i]],
      p: [for (var i = 0; i < h.fr.length; i++) if (h.fr[i] <= 0.25) h.p[i]],
      rr: h.rr,
      sd1: h.isValid('SD1') ? _finito(h.m['SD1']) : null,
      sd2: h.isValid('SD2') ? _finito(h.m['SD2']) : null,
    ));
  }
  return out;
}

/// Spettrogramma dell'intera seduta e istante (s dall'inizio della registrazione) del primo campione.
class RisoSpettrogramma {
  final HrvSpectrogram sg;
  final double t0;
  const RisoSpettrogramma(this.sg, this.t0);
}

/// Spettrogramma del tacogramma ricampionato a 4 Hz, con finestre di [finestraS] secondi sovrapposte al 90%.
/// Null se la registrazione e' troppo corta. Con 64 s la risoluzione in frequenza e' di 0,016 Hz, il doppio
/// della distanza fra due ritmi vicini: mostra l'andamento lungo i gradini, non separa i ritmi adiacenti.
RisoSpettrogramma? risoSpettrogramma(List<double> rrMs, {double finestraS = 64}) {
  if (rrMs.length < 40) return null;
  final h = analyzeHrv(rrMs);
  if (h == null) return null;
  final nper = (finestraS * kHrvFs).round();
  if (h.x.length < 2 * nper) return null;
  final sg = hrvSpectrogram(h.x, kHrvFs, nper, (nper * 0.9).round());
  if (sg.t.length < 2) return null;
  return RisoSpettrogramma(sg, h.tt.first);
}

/// Analizza gli intervalli RR [rrMs] (ms, consecutivi, il primo parte dall'inizio della
/// registrazione) dividendoli nei gradini, ciascuno di cicli respiratori interi (vedi
/// [risoDurataGradinoS]). Il tempo si ricostruisce sommando gli RR.
/// Null se gli RR coprono meno di due gradini.
RisoEsito? risoAnalizza(
  List<double> rrMs, {
  List<double> ritmi = kRisoRitmi,
  double gradinoS = kRisoGradinoS,
  double scartoS = kRisoScartoS,
}) {
  if (rrMs.length < 40) return null;
  var c = 0.0;
  for (final v in rrMs) {
    c += v / 1000;
  }
  if (c < 2 * gradinoS) return null;

  final inizi = risoInizi(ritmi, gradinoS: gradinoS);
  final tratti = risoTratti(rrMs, inizi, scartoS: scartoS);
  final out = <RisoGradino>[];
  for (var k = 0; k < ritmi.length; k++) {
    final tratto = tratti[k];
    final atti = ritmi[k];
    final h = tratto.length >= 20 ? analyzeHrv(tratto) : null;
    if (h == null) {
      out.add(RisoGradino(atti: atti, lf: null, rsa: null, picco: null, respiro: null, durataS: 0, inLinea: false, valido: false));
      continue;
    }
    double? get(String key) {
      final v = h.m[key];
      return (v == null || v.isNaN || v.isInfinite) ? null : v;
    }

    final lf = h.isValid('LF_ms2') ? get('LF_ms2') : null;
    final rsa = get('RSA_ampiezza_bpm');
    final picco = h.isValid('Picco_dominante_Hz') ? get('Picco_dominante_Hz') : null;
    final resp = get('Cicli_respiro_min_(da_tacogramma)');
    final dur = h.durata;
    final linea = resp != null && (resp - atti).abs() <= 1.0;
    out.add(RisoGradino(
      atti: atti,
      lf: lf,
      rsa: rsa,
      picco: picco,
      respiro: resp,
      durataS: dur,
      inLinea: linea,
      valido: lf != null && rsa != null && dur >= 120 && linea,
    ));
  }

  final ok = [for (final g in out) if (g.valido) g];
  if (ok.length < 3) return RisoEsito(out, inizi, null, null, null);
  var maxLf = 0.0, maxRsa = 0.0;
  for (final g in ok) {
    if (g.lf! > maxLf) maxLf = g.lf!;
    if (g.rsa! > maxRsa) maxRsa = g.rsa!;
  }
  if (maxLf <= 0 || maxRsa <= 0) return RisoEsito(out, inizi, null, null, null);
  RisoGradino best = ok.first, bestLf = ok.first, bestRsa = ok.first;
  var bestScore = -1.0;
  for (final g in ok) {
    final s = g.lf! / maxLf + g.rsa! / maxRsa;
    if (s > bestScore) {
      bestScore = s;
      best = g;
    }
    if (g.lf! > bestLf.lf!) bestLf = g;
    if (g.rsa! > bestRsa.rsa!) bestRsa = g;
  }
  return RisoEsito(out, inizi, best.atti, bestLf.atti, bestRsa.atti);
}

/// Misure di un ciclo respiratorio: ampiezza picco-valle della FC (bpm) e varianza della FC nel ciclo (bpm2),
/// che sta al posto della potenza LF, calcolabile solo su tutto il tratto.
class RisoCiclo {
  final double amp;
  final double varianza;
  const RisoCiclo(this.amp, this.varianza);
}

/// Per ogni gradino di [det] i cicli compresi tra due picchi consecutivi della FC; vuoto per i gradini non validi.
List<List<RisoCiclo>> risoCicliMisure(List<RisoDettaglio> det) {
  final out = <List<RisoCiclo>>[];
  for (final d in det) {
    final h = d.valido ? analyzeHrv(d.rr) : null;
    if (h == null) {
      out.add(const []);
      continue;
    }
    final hrx = h.hrx, pks = h.peaks;
    final cs = <RisoCiclo>[];
    for (var i = 0; i + 1 < pks.length; i++) {
      int? tr;
      for (final q in h.troughs) {
        if (q > pks[i] && q < pks[i + 1]) {
          tr = q;
          break;
        }
      }
      final n = pks[i + 1] - pks[i];
      if (tr == null || n < 2) continue;
      var s = 0.0;
      for (var j = pks[i]; j < pks[i + 1]; j++) {
        s += hrx[j];
      }
      final m = s / n;
      var v = 0.0;
      for (var j = pks[i]; j < pks[i + 1]; j++) {
        v += (hrx[j] - m) * (hrx[j] - m);
      }
      cs.add(RisoCiclo((hrx[pks[i]] + hrx[pks[i + 1]]) / 2 - hrx[tr], v / (n - 1)));
    }
    out.add(cs);
  }
  return out;
}

/// Un ritmo e' compatibile con il massimo se, ricampionando i cicli, ne e' il massimo almeno in questa quota dei casi.
const double kRisoSogliaMax = 0.05;

/// Sedute di risonanza necessarie per stimare i ritmi compatibili ricampionando le sedute.
const int kRisoSeduteMin = 8;

const int kRisoRicampioni = 2000;

double _perc(List<double> ordinati, double p) => ordinati[((ordinati.length - 1) * p).round()];

/// Incertezza di una seduta: per ogni gradino valido e in linea con il pacer, ampiezza media dei cicli con il suo
/// intervallo al 95% e probabilita' che quel ritmo abbia il punteggio piu' alto (somma di ampiezza e varianza,
/// ciascuna rapportata al massimo tra i gradini, come il criterio della risonanza), ricampionando i cicli.
class RisoIncertezza {
  final List<double> atti;
  final List<int> cicli;
  final List<double> ampMedia;
  final List<double> ampLo;
  final List<double> ampHi;
  final List<double> pMax;

  /// Punteggio osservato di ogni ritmo, da 0 a 1.
  final List<double> punteggio;

  /// Ritmi con pMax non inferiore a [kRisoSogliaMax].
  final List<double> compatibili;
  const RisoIncertezza(this.atti, this.cicli, this.ampMedia, this.ampLo, this.ampHi, this.pMax, this.punteggio, this.compatibili);
}

/// Null se i gradini utilizzabili (almeno 4 cicli) sono meno di tre.
RisoIncertezza? risoIncertezza(List<RisoDettaglio> det, {int ricampioni = kRisoRicampioni, int seed = 1}) {
  final mis = risoCicliMisure(det);
  final idx = [
    for (var k = 0; k < det.length; k++)
      if (det[k].valido && det[k].inLinea && mis[k].length >= 4) k
  ];
  final m = idx.length;
  if (m < 3) return null;
  final rnd = math.Random(seed);
  final ampOss = List<double>.filled(m, 0), varOss = List<double>.filled(m, 0);
  for (var i = 0; i < m; i++) {
    final c = mis[idx[i]];
    for (final x in c) {
      ampOss[i] += x.amp / c.length;
      varOss[i] += x.varianza / c.length;
    }
  }
  final maxA = ampOss.reduce(math.max), maxV = varOss.reduce(math.max);
  final punteggio = [for (var i = 0; i < m; i++) ((maxA > 0 ? ampOss[i] / maxA : 0.0) + (maxV > 0 ? varOss[i] / maxV : 0.0)) / 2];

  final vittorie = List<int>.filled(m, 0);
  final ampCampioni = [for (var i = 0; i < m; i++) <double>[]];
  final a = List<double>.filled(m, 0), v = List<double>.filled(m, 0);
  for (var b = 0; b < ricampioni; b++) {
    for (var i = 0; i < m; i++) {
      final c = mis[idx[i]];
      var sa = 0.0, sv = 0.0;
      for (var j = 0; j < c.length; j++) {
        final x = c[rnd.nextInt(c.length)];
        sa += x.amp;
        sv += x.varianza;
      }
      a[i] = sa / c.length;
      v[i] = sv / c.length;
      ampCampioni[i].add(a[i]);
    }
    final ma = a.reduce(math.max), mv = v.reduce(math.max);
    var best = 0;
    var bs = -1.0;
    for (var i = 0; i < m; i++) {
      final s = (ma > 0 ? a[i] / ma : 0.0) + (mv > 0 ? v[i] / mv : 0.0);
      if (s > bs) {
        bs = s;
        best = i;
      }
    }
    vittorie[best]++;
  }
  final pMax = [for (final w in vittorie) w / ricampioni];
  final lo = <double>[], hi = <double>[];
  for (final c in ampCampioni) {
    c.sort();
    lo.add(_perc(c, 0.025));
    hi.add(_perc(c, 0.975));
  }
  return RisoIncertezza(
    [for (final k in idx) det[k].atti],
    [for (final k in idx) mis[k].length],
    ampOss,
    lo,
    hi,
    pMax,
    punteggio,
    [for (var i = 0; i < m; i++) if (pMax[i] >= kRisoSogliaMax) det[idx[i]].atti],
  );
}

/// Confronto tra le sedute di risonanza di una persona.
class RisoConfronto {
  /// Sedute con una stima (almeno tre gradini utilizzabili).
  final int sedute;

  /// Ritmi compatibili in tutte le sedute (intersezione degli insiemi di ogni seduta); vuoto se non ce n'e'.
  final List<double> comuni;

  /// Da [kRisoSeduteMin] sedute con tutti i gradini: ritmo con il punteggio medio piu' alto e ritmi la cui differenza
  /// da quello, ricampionando le sedute, ha un intervallo al 95% che contiene lo zero. Null sotto la soglia.
  final double? migliore;
  final List<double>? compatibili;

  /// Sedute usate per la stima ricampionando le sedute.
  final int seduteComplete;
  const RisoConfronto(this.sedute, this.comuni, this.migliore, this.compatibili, this.seduteComplete);
}

RisoConfronto risoConfronta(List<RisoIncertezza?> sedute, {int ricampioni = kRisoRicampioni, int seed = 1}) {
  final ok = [for (final s in sedute) if (s != null) s];
  Set<double>? comuni;
  for (final s in ok) {
    final c = s.compatibili.toSet();
    comuni = comuni == null ? c : comuni.intersection(c);
  }
  final comuniOrd = (comuni ?? <double>{}).toList()..sort();

  final complete = <List<double>>[];
  for (final s in ok) {
    final riga = <double>[];
    for (final r in kRisoRitmi) {
      final i = s.atti.indexOf(r);
      if (i < 0) break;
      riga.add(s.punteggio[i]);
    }
    if (riga.length == kRisoRitmi.length) complete.add(riga);
  }
  if (complete.length < kRisoSeduteMin) return RisoConfronto(ok.length, comuniOrd, null, null, complete.length);

  final n = complete.length, r = kRisoRitmi.length;
  final medie = List<double>.filled(r, 0);
  for (final c in complete) {
    for (var j = 0; j < r; j++) {
      medie[j] += c[j] / n;
    }
  }
  var best = 0;
  for (var j = 1; j < r; j++) {
    if (medie[j] > medie[best]) best = j;
  }
  final rnd = math.Random(seed);
  final diff = [for (var j = 0; j < r; j++) <double>[]];
  final mm = List<double>.filled(r, 0);
  for (var b = 0; b < ricampioni; b++) {
    for (var j = 0; j < r; j++) {
      mm[j] = 0;
    }
    for (var i = 0; i < n; i++) {
      final c = complete[rnd.nextInt(n)];
      for (var j = 0; j < r; j++) {
        mm[j] += c[j] / n;
      }
    }
    for (var j = 0; j < r; j++) {
      diff[j].add(mm[best] - mm[j]);
    }
  }
  final compat = <double>[];
  for (var j = 0; j < r; j++) {
    diff[j].sort();
    if (j == best || _perc(diff[j], 0.025) <= 0) compat.add(kRisoRitmi[j]);
  }
  return RisoConfronto(ok.length, comuniOrd, kRisoRitmi[best], compat, n);
}
