import 'dart:math' as math;

import 'hrv.dart';
import 'hrv_import.dart';

/// Storico delle letture di durata da tonico (almeno 270 s) di un soggetto: solo misure del dominio del tempo,
/// calcolate con la stessa correzione degli artefatti dell'analisi completa.
const double kHrvStoricoMinS = 270;

/// Giorni della finestra mobile e numero minimo di letture per mediarla (Plews et al., Int J Sports Physiol Perform 2014:
/// almeno 3 dati validi a settimana per la media settimanale di ln RMSSD).
const int kHrvFinestraGiorni = 7;
const int kHrvFinestraMinN = 3;

class HrvPoint {
  final DateTime start;
  final double durata, lnRmssd, rmssd, fc, sdnn;
  const HrvPoint(this.start, this.durata, this.lnRmssd, this.rmssd, this.fc, this.sdnn);

  Map<String, dynamic> toJson() => {
        's': start.toIso8601String(),
        'd': durata,
        'l': lnRmssd,
        'r': rmssd,
        'f': fc,
        'n': sdnn,
      };

  factory HrvPoint.fromJson(Map<String, dynamic> j) => HrvPoint(
        DateTime.parse(j['s'] as String),
        (j['d'] as num).toDouble(),
        (j['l'] as num).toDouble(),
        (j['r'] as num).toDouble(),
        (j['f'] as num).toDouble(),
        (j['n'] as num).toDouble(),
      );
}

/// Misure di una lettura per lo storico, o null se manca l'ora di inizio, dura meno di 270 s o i dati non bastano.
HrvPoint? hrvQuickPoint(HrvReading r) {
  final start = r.start;
  if (start == null || r.rr.length < 20) return null;
  final bad = hrvDetectArtifacts(r.rr);
  final rr = hrvCorrect(r.rr, bad);
  final dur = rr.fold<double>(0, (a, b) => a + b) / 1000.0;
  if (dur < kHrvStoricoMinS) return null;
  var ss = 0.0;
  for (var i = 1; i < rr.length; i++) {
    final d = rr[i] - rr[i - 1];
    ss += d * d;
  }
  final rmssd = math.sqrt(ss / (rr.length - 1));
  if (!(rmssd > 0)) return null;
  final fc = hrvMedian([for (final x in rr) 60000 / x]);
  return HrvPoint(start, dur, math.log(rmssd), rmssd, fc, hrvStd(rr));
}

/// Unisce due elenchi senza doppioni (stessa ora di inizio) e ordina per data.
List<HrvPoint> hrvMergePoints(List<HrvPoint> a, List<HrvPoint> b) {
  final m = <int, HrvPoint>{};
  for (final p in [...a, ...b]) {
    m[p.start.millisecondsSinceEpoch] = p;
  }
  return m.values.toList()..sort((x, y) => x.start.compareTo(y.start));
}

/// Media dei valori delle letture nei 7 giorni che finiscono alla data di ciascuna lettura (inclusa),
/// riportata solo se ci sono almeno 3 letture nella finestra.
List<({DateTime t, double mean, int n})> hrvRolling(List<HrvPoint> pts, double Function(HrvPoint) value) {
  final out = <({DateTime t, double mean, int n})>[];
  for (final p in pts) {
    final from = p.start.subtract(const Duration(days: kHrvFinestraGiorni));
    final w = [for (final q in pts) if (q.start.isAfter(from) && !q.start.isAfter(p.start)) value(q)];
    if (w.length >= kHrvFinestraMinN) {
      out.add((t: p.start, mean: w.reduce((a, b) => a + b) / w.length, n: w.length));
    }
  }
  return out;
}

/// Indici delle sessioni da mostrare nel menu: le ultime [n] (dalla più recente) e, in coda, quella selezionata se è più vecchia.
List<int> hrvRecenti(int totale, int selezionata, {int n = 5}) {
  final out = <int>[for (var i = totale - 1; i >= 0 && i >= totale - n; i--) i];
  if (selezionata >= 0 && selezionata < totale && !out.contains(selezionata)) out.add(selezionata);
  return out;
}
