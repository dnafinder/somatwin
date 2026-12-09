import 'dart:math' as math;

/// Monitoraggio continuo della glicemia: lettura dei file e metriche descrittive.
/// Le formule sono quelle di GVC-Calc, come nello script di riferimento MEDyLAB.
/// Solo Dart puro, nessuna dipendenza da Flutter.

const int kCgmStep = 5; // minuti, passo della griglia
const int kCgmMaxGap = 15; // minuti, lacuna massima interpolata
const int kCgmPerDay = 288; // letture al giorno
const double kCgmMinDayCov = 0.70; // copertura minima di un giorno
const int kCgmMinDays = 14; // durata minima del periodo (consenso internazionale)
const double kCgmMinCov = 0.70; // copertura minima del periodo
const int kCgmMinDaysDaily = 3; // giorni validi minimi per il MAGE

/// Serie grezza letta da un file. Gli orari sono quelli scritti nel file,
/// senza fuso orario: `t` conta i minuti da un'origine fissa.
class CgmSeries {
  final List<double> t;
  final List<double> g;
  final String? sensor;
  final List<String> notes;

  const CgmSeries(this.t, this.g, {this.sensor, this.notes = const []});

  int get length => t.length;

  Map<String, dynamic> toJson() => {
        't': [for (final x in t) (x * 60).round()],
        'g': g,
        if (sensor != null) 's': sensor,
        'n': notes,
      };

  factory CgmSeries.fromJson(Map<String, dynamic> j) => CgmSeries(
        [for (final x in j['t'] as List<dynamic>) (x as num).toDouble() / 60.0],
        [for (final x in j['g'] as List<dynamic>) (x as num).toDouble()],
        sensor: j['s'] as String?,
        notes: [for (final x in (j['n'] as List<dynamic>? ?? const [])) x as String],
      );
}

// ---------------------------------------------------------------- lettura dei file

List<String> _splitLine(String line, String sep) {
  final out = <String>[];
  final sb = StringBuffer();
  var q = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '"') {
      if (q && i + 1 < line.length && line[i + 1] == '"') {
        sb.write('"');
        i++;
      } else {
        q = !q;
      }
    } else if (c == sep && !q) {
      out.add(sb.toString());
      sb.clear();
    } else {
      sb.write(c);
    }
  }
  out.add(sb.toString());
  return out;
}

List<String> _lines(String text) {
  var s = text;
  if (s.startsWith('﻿')) s = s.substring(1);
  // BOM UTF-8 letto come Latin-1 (file Clarity aperti e salvati altrove)
  if (s.startsWith('ï»¿')) s = s.substring(3);
  return s.split(RegExp(r'\r\n|\n|\r')).where((l) => l.trim().isNotEmpty).toList();
}

// L'ora può avere una cifra sola (LibreView scrive "0:14", non "00:14").
final RegExp _isoDate = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})[ T](\d{1,2}):(\d{2})(?::(\d{2}))?');
final RegExp _itDate = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})[ T](\d{1,2}):(\d{2})(?::(\d{2}))?');

/// Minuti dall'origine (con i secondi come frazione), oppure null.
double? parseCgmTime(String raw) {
  final s = raw.trim();
  final iso = _isoDate.firstMatch(s);
  final RegExpMatch m;
  final int y, mo, d;
  if (iso != null) {
    m = iso;
    y = int.parse(m.group(1)!);
    mo = int.parse(m.group(2)!);
    d = int.parse(m.group(3)!);
  } else {
    final it = _itDate.firstMatch(s);
    if (it == null) return null;
    m = it;
    d = int.parse(m.group(1)!);
    mo = int.parse(m.group(2)!);
    y = int.parse(m.group(3)!);
  }
  final h = int.parse(m.group(4)!);
  final mi = int.parse(m.group(5)!);
  final se = m.group(6) == null ? 0 : int.parse(m.group(6)!);
  if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || se > 59) return null;
  final ms = DateTime.utc(y, mo, d, h, mi, se).millisecondsSinceEpoch;
  return ms / 60000.0;
}

double? _num(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

int _col(List<String> head, List<String> prefixes, String fileKind) {
  for (var i = 0; i < head.length; i++) {
    final l = head[i].trim().toLowerCase();
    for (final p in prefixes) {
      if (l.startsWith(p)) return i;
    }
  }
  throw FormatException('$fileKind: colonna non trovata (${prefixes.first}...).');
}

String _cell(List<String> row, int i) => i < row.length ? row[i].trim() : '';

double _median(List<double> v) {
  final s = [...v]..sort();
  final n = s.length;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
}

/// Ordina per tempo, toglie gli istanti ripetuti (resta il primo).
CgmSeries _finish(List<double> t, List<double> g, String? sensor, List<String> notes) {
  final idx = List<int>.generate(t.length, (i) => i)..sort((a, b) => t[a].compareTo(t[b]));
  final tt = <double>[], gg = <double>[];
  for (final i in idx) {
    if (tt.isNotEmpty && tt.last == t[i]) continue;
    tt.add(t[i]);
    gg.add(g[i]);
  }
  if (tt.length < 2) throw const FormatException('Il file non contiene letture glicemiche utilizzabili.');
  return CgmSeries(tt, gg, sensor: sensor, notes: notes);
}

/// Unisce due serie: letture con lo stesso istante contano una volta (vale la prima), il resto si somma.
/// Così si possono importare file di periodi o sensori diversi senza perdere lo storico.
CgmSeries mergeCgm(CgmSeries old, CgmSeries add) {
  final t = <double>[...old.t, ...add.t];
  final g = <double>[...old.g, ...add.g];
  final sensors = <String>[
    for (final x in [old.sensor, add.sensor])
      if (x != null && x.isNotEmpty) x
  ];
  final uniq = <String>[
    for (var i = 0; i < sensors.length; i++)
      if (!sensors.sublist(0, i).contains(sensors[i])) sensors[i]
  ];
  final notes = <String>[
    for (final n in [...old.notes, ...add.notes])
      if (!n.startsWith('Dati uniti da'))  n
  ];
  final seen = <String>{};
  final outNotes = <String>[for (final n in notes) if (seen.add(n)) n];
  final merged = _finish(t, g, uniq.isEmpty ? null : uniq.join(' + '), outNotes);
  return CgmSeries(merged.t, merged.g, sensor: merged.sensor, notes: [
    'Dati uniti da più importazioni: ${merged.length} letture in totale.',
    ...outNotes,
  ]);
}

/// Legge un export Dexcom Clarity, un export Abbott LibreView o un CSV semplice
/// con colonne `datetime` e `glucose_mg_dL`. Lancia FormatException con un testo leggibile.
CgmSeries parseCgm(String text) {
  final lines = _lines(text);
  if (lines.isEmpty) throw const FormatException('File vuoto.');
  final first = lines.first.toLowerCase();
  if (first.startsWith('rapporto paziente') || first.startsWith('patient report')) {
    return _parseLibre(lines);
  }
  if ((first.contains('indice') || first.contains('index')) &&
      (first.contains('tipo di evento') || first.contains('event type'))) {
    return _parseClarity(lines);
  }
  return _parsePlain(lines);
}

CgmSeries _parsePlain(List<String> lines) {
  final sep = lines.first.contains(';') && !lines.first.contains(',') ? ';' : ',';
  final head = _splitLine(lines.first, sep).map((e) => e.trim().toLowerCase()).toList();
  final ci = head.indexOf('datetime');
  final cg = head.indexOf('glucose_mg_dl');
  if (ci < 0 || cg < 0) {
    throw const FormatException(
        'Formato non riconosciuto. Servono un export Dexcom Clarity, un export Abbott LibreView, '
        'oppure un CSV con colonne datetime e glucose_mg_dL (in mg/dL).');
  }
  final t = <double>[], g = <double>[];
  var scartate = 0;
  for (final l in lines.skip(1)) {
    final r = _splitLine(l, sep);
    final tm = parseCgmTime(_cell(r, ci));
    final v = _num(_cell(r, cg));
    if (tm == null || v == null) {
      scartate++;
      continue;
    }
    t.add(tm);
    g.add(v);
  }
  final notes = <String>['CSV semplice: ${t.length} letture.'];
  if (scartate > 0) notes.add('$scartate righe senza data o valore valido scartate.');
  return _finish(t, g, null, notes);
}

CgmSeries _parseClarity(List<String> lines) {
  const k = 'Clarity';
  // separatore ';' (Clarity italiano storico) o ',' (export recenti)
  final sep = lines.first.split(';').length > lines.first.split(',').length ? ';' : ',';
  final head = _splitLine(lines.first, sep);
  final cTs = _col(head, ['data e ora', 'timestamp'], k);
  final cTp = _col(head, ['tipo di evento', 'event type'], k);
  final cGl = _col(head, ['valore del glucosio', 'glucose value'], k);
  if (!head[cGl].toLowerCase().contains('mg/dl')) {
    throw const FormatException('Clarity: l\'unità non è mg/dL. L\'app non converte.');
  }
  int cInf = -1;
  for (var i = 0; i < head.length; i++) {
    final l = head[i].trim().toLowerCase();
    if (l.startsWith('info dispositivo') || l.startsWith('device info')) cInf = i;
  }
  final t = <double>[], g = <double>[];
  var senzaValore = 0;
  String? dev, sen;
  for (final l in lines.skip(1)) {
    final r = _splitLine(l, sep);
    final tp = _cell(r, cTp).toLowerCase();
    if (cInf >= 0) {
      final inf = _cell(r, cInf);
      if (inf.isNotEmpty) {
        if ((tp == 'dispositivo' || tp == 'device') && dev == null) dev = inf;
        if ((tp == 'sensore' || tp == 'sensor') && sen == null) sen = inf;
      }
    }
    if (tp != 'egv') continue;
    final v = _num(_cell(r, cGl));
    final tm = parseCgmTime(_cell(r, cTs));
    if (tm == null) continue;
    if (v == null) {
      senzaValore++;
      continue;
    }
    t.add(tm);
    g.add(v);
  }
  String? sensor;
  if (dev != null) {
    sensor = (dev.toLowerCase().contains('dexcom') ? dev : 'Dexcom $dev') + (sen != null ? ' (sensore $sen)' : '');
  }
  final notes = <String>['File Dexcom Clarity: ${t.length} letture del sensore.'];
  if (senzaValore > 0) {
    notes.add('$senzaValore letture senza valore numerico (Basso/Alto) scartate: contano come dato mancante.');
  }
  return _finish(t, g, sensor, notes);
}

CgmSeries _parseLibre(List<String> lines) {
  const k = 'LibreView';
  if (lines.length < 4) throw const FormatException('LibreView: file troppo corto.');
  final head = _splitLine(lines[2], ',');
  final cDev = _col(head, ['dispositivo', 'device'], k);
  final cSer = _col(head, ['numero di serie', 'serial number'], k);
  final cTs = _col(head, ['timestamp del dispositivo', 'device timestamp'], k);
  final cTp = _col(head, ['tipo di documento', 'record type'], k);
  final cGl = _col(head, ['storico del glucosio', 'historic glucose'], k);
  if (!head[cGl].toLowerCase().contains('mg/dl')) {
    throw const FormatException('LibreView: l\'unità non è mg/dL. L\'app non converte.');
  }
  final bySerial = <String, List<List<double>>>{}; // seriale -> [t, g]
  final devOf = <String, String>{};
  var scansioni = 0, righeStorico = 0, dateKo = 0;
  for (final l in lines.skip(3)) {
    final r = _splitLine(l, ',');
    final tp = _cell(r, cTp);
    if (tp == '1') scansioni++;
    if (tp != '0') continue;
    final v = _num(_cell(r, cGl));
    if (v == null) continue;
    righeStorico++;
    final tm = parseCgmTime(_cell(r, cTs));
    if (tm == null) {
      dateKo++;
      continue;
    }
    final ser = _cell(r, cSer);
    devOf[ser] = _cell(r, cDev);
    (bySerial[ser] ??= []).add([tm, v]);
  }
  if (righeStorico > 0 && dateKo / righeStorico > 0.05) {
    throw const FormatException('LibreView: le date non sono nel formato GG-MM-AAAA hh:mm.');
  }
  final tenuti = <String>[];
  final esclusi = <String, int>{};
  bySerial.forEach((ser, rows) {
    final ts = rows.map((e) => e[0]).toList()..sort();
    final diffs = <double>[for (var i = 1; i < ts.length; i++) ts[i] - ts[i - 1]];
    final med = diffs.isEmpty ? double.infinity : _median(diffs);
    if (med <= 6) {
      tenuti.add(ser);
    } else {
      final d = devOf[ser] ?? '';
      esclusi[d] = (esclusi[d] ?? 0) + rows.length;
    }
  });
  if (tenuti.isEmpty) {
    throw const FormatException(
        'LibreView: nessun sensore con letture ogni 5 minuti. L\'app gestisce solo il passo di 5 minuti '
        '(Libre 3); i sensori a 15 minuti non sono supportati.');
  }
  final sum = <double, double>{}, cnt = <double, int>{};
  var doppi = 0;
  for (final ser in tenuti) {
    for (final e in bySerial[ser]!) {
      if (cnt.containsKey(e[0])) doppi++;
      sum[e[0]] = (sum[e[0]] ?? 0) + e[1];
      cnt[e[0]] = (cnt[e[0]] ?? 0) + 1;
    }
  }
  final t = sum.keys.toList()..sort();
  final g = [for (final x in t) sum[x]! / cnt[x]!];
  final nomi = <String>{for (final s in tenuti) devOf[s] ?? ''}.toList()..sort();
  final sensor = nomi.map((n) => n.toLowerCase().startsWith('abbott') ? n : 'Abbott $n').join(' / ');
  final notes = <String>['File Abbott LibreView: ${t.length} letture di storico (${nomi.join(', ')}).'];
  if (esclusi.isNotEmpty) {
    notes.add('Esclusi i sensori con letture ogni 15 minuti: '
        '${esclusi.entries.map((e) => '${e.key} (${e.value} letture)').join('; ')}.');
  }
  if (doppi > 0) notes.add('$doppi istanti presenti due volte (due numeri di serie): valori mediati.');
  if (scansioni > 0) notes.add('$scansioni scansioni manuali ignorate (non fanno parte dello storico continuo).');
  return _finish(t, g, sensor.isEmpty ? null : sensor, notes);
}

// ---------------------------------------------------------------- griglia

class CgmGrid {
  final List<double> time; // minuti
  final List<double> g; // NaN dove manca
  final int nRaw;
  const CgmGrid(this.time, this.g, this.nRaw);
}

int _lowerBound(List<double> a, double x) {
  var lo = 0, hi = a.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (a[mid] < x) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// Griglia regolare [t0, t1) a 5 minuti. Lacune fino a 15 minuti interpolate, oltre vuote.
CgmGrid cgmGrid(List<double> t, List<double> g, double t0, double t1) {
  final a = _lowerBound(t, t0), b = _lowerBound(t, t1);
  final tt = t.sublist(a, b), gg = g.sublist(a, b);
  final n = ((t1 - t0) / kCgmStep).floor();
  final grid = List<double>.generate(n, (i) => t0 + kCgmStep * i);
  final gi = List<double>.filled(n, double.nan);
  if (tt.length >= 2) {
    for (var k = 0; k < n; k++) {
      final x = grid[k];
      final idx = _lowerBound(tt, x);
      if (idx < tt.length && tt[idx] == x) {
        gi[k] = gg[idx];
      } else if (idx > 0 && idx < tt.length) {
        final gap = tt[idx] - tt[idx - 1];
        if (gap <= kCgmMaxGap) {
          gi[k] = gg[idx - 1] + (gg[idx] - gg[idx - 1]) * (x - tt[idx - 1]) / gap;
        }
      }
    }
  }
  return CgmGrid(grid, gi, b - a);
}

// ---------------------------------------------------------------- funzioni pure

List<double> _finite(List<double> g) => [for (final x in g) if (x.isFinite) x];

double _mean(List<double> x) => x.reduce((a, b) => a + b) / x.length;

double cgmSd(List<double> x) {
  final v = _finite(x);
  if (v.length < 2) return double.nan;
  final m = _mean(v);
  var s = 0.0;
  for (final e in v) {
    s += (e - m) * (e - m);
  }
  return math.sqrt(s / (v.length - 1));
}

/// Percentile con interpolazione lineare (come numpy), p in [0, 100].
double cgmPercentile(List<double> sorted, double p) {
  final pos = (sorted.length - 1) * p / 100.0;
  final lo = pos.floor();
  final hi = math.min(lo + 1, sorted.length - 1);
  return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - lo);
}

/// Coppie (precedente, corrente) a distanza `lag`, solo se entrambe presenti.
(List<double>, List<double>) _pairs(List<double> g, int lag) {
  final p = <double>[], c = <double>[];
  for (var i = lag; i < g.length; i++) {
    final a = g[i - lag], b = g[i];
    if (a.isFinite && b.isFinite) {
      p.add(a);
      c.add(b);
    }
  }
  return (p, c);
}

double _fRisk(double g) => 1.509 * (math.pow(math.log(g), 1.084) - 5.381);

// ---------------------------------------------------------------- analisi

/// Esito di una segnalazione: titolo e frase già pronta.
class CgmFlag {
  final String title;
  final String text;
  const CgmFlag(this.title, this.text);
}

/// Un giorno di calendario con almeno il 70 % di copertura.
class CgmDay {
  final int day; // giorni dall'origine
  final List<double> tm; // minuto del giorno di ogni punto della griglia
  final List<double> g; // NaN dove manca
  final double mean;
  final double sd;
  final double tir; // % tra 70 e 180
  final double tbr; // % sotto 70
  const CgmDay({
    required this.day,
    required this.tm,
    required this.g,
    required this.mean,
    required this.sd,
    required this.tir,
    required this.tbr,
  });
}

/// Un passo di 5 minuti contato come escursione dal MAGE: più ampio della deviazione standard del suo giorno.
class CgmMageStep {
  final double t0, g0, t1, g1; // minuti dall'origine e glicemia (mg/dL) agli estremi
  const CgmMageStep(this.t0, this.g0, this.t1, this.g1);
  bool get up => g1 > g0;
}

/// Passi che entrano nel MAGE, con la stessa regola del calcolo: giorni di calendario validi (almeno tre),
/// coppie consecutive sulla griglia, differenza oltre la SD del giorno. Vuota se il MAGE non è calcolabile.
List<CgmMageStep> cgmMageSteps(CgmAnalysis a) {
  if (!a.v.containsKey('MAGE_n+') || a.calDays.length < kCgmMinDaysDaily) return const [];
  final out = <CgmMageStep>[];
  for (final d in a.calDays) {
    final sdd = cgmSd(d.g);
    if (!sdd.isFinite) continue;
    final o = d.day * 1440.0;
    for (var i = 1; i < d.g.length; i++) {
      final p = d.g[i - 1], c = d.g[i];
      if (p.isFinite && c.isFinite && (c - p).abs() > sdd) out.add(CgmMageStep(o + d.tm[i - 1], p, o + d.tm[i], c));
    }
  }
  return out;
}

/// Uno spike glicemico (definizione di Ginart e Loesche, preprint 2026).
class CgmSpike {
  final double base;
  final double height;
  final double width; // minuti, NaN se non risolto
  final List<double> trace; // 55 punti ogni 5 minuti, da -90 a +180 minuti dal picco, relativi alla base
  const CgmSpike(this.base, this.height, this.width, this.trace);
}

/// Misure di un periodo di 14 giorni, per l'andamento nel tempo.
class CgmWindowStat {
  final double end;
  final double mean;
  final double cv;
  final double tir;
  final double tbr;
  const CgmWindowStat(this.end, this.mean, this.cv, this.tir, this.tbr);
}

class CgmAnalysis {
  final double start;
  final double end;
  final Map<String, double> v; // metriche, chiavi come nello script di riferimento
  final bool valid; // almeno 14 giorni e 70 % di copertura
  final List<double> gridTime;
  final List<double> grid; // NaN dove manca
  final List<List<double>> agp; // 48 fasce di 30 minuti: P5, P25, P50, P75, P95
  final int gapsOver15; // lacune oltre 15 minuti
  final double maxGapMin;
  final List<String> notes;
  final List<CgmFlag> flags;
  final List<CgmDay> calDays;
  final List<List<double>> markov; // probabilità di transizione 5x5
  final List<List<double>> markovCounts;
  final List<double> poincare; // media x, media y, a, b, angolo (rad)
  final List<CgmSpike> spikes;
  final List<CgmWindowStat> trend;

  const CgmAnalysis({
    required this.start,
    required this.end,
    required this.v,
    required this.valid,
    required this.gridTime,
    required this.grid,
    required this.agp,
    required this.gapsOver15,
    required this.maxGapMin,
    required this.notes,
    required this.flags,
    this.calDays = const [],
    this.markov = const [],
    this.markovCounts = const [],
    this.poincare = const [],
    this.spikes = const [],
    this.trend = const [],
  });

  CgmAnalysis withTrend(List<CgmWindowStat> t) => CgmAnalysis(
        start: start, end: end, v: v, valid: valid, gridTime: gridTime, grid: grid, agp: agp,
        gapsOver15: gapsOver15, maxGapMin: maxGapMin, notes: notes, flags: flags, calDays: calDays,
        markov: markov, markovCounts: markovCounts, poincare: poincare, spikes: spikes, trend: t,
      );

  bool get hasMetrics => v.containsKey('Media');
  double get days => (end - start) / 1440.0;
}

/// Ultima finestra di `days` giorni con copertura di almeno `covMin`, oppure null.
(double, double)? cgmBestWindow(List<double> t, {int days = kCgmMinDays, double covMin = 0.95}) {
  var e = t.last;
  final tmin = t.first;
  while (e - days * 1440 >= tmin) {
    final s = e - days * 1440;
    final n = _lowerBound(t, e) - _lowerBound(t, s);
    if (n / (days * kCgmPerDay) >= covMin) return (s, e);
    e -= 60;
  }
  return null;
}

/// Analizza una serie: sceglie il periodo, calcola le metriche, prepara i grafici e le segnalazioni.
CgmAnalysis analyzeCgm(CgmSeries s) {
  final notes = <String>[...s.notes];
  final w = cgmBestWindow(s.t);
  late double t0, t1;
  if (w == null) {
    t0 = s.t.first;
    t1 = s.t.last + kCgmStep;
    final d = ((t1 - t0) / 1440.0).toStringAsFixed(1).replaceAll('.', ',');
    notes.add('Nessuna finestra di $kCgmMinDays giorni con copertura di almeno 95 %: analizzato tutto il record ($d giorni).');
  } else {
    t0 = w.$1;
    t1 = w.$2;
  }
  final an = analyzeCgmWindow(s, t0, t1, notes);
  return an.hasMetrics ? an.withTrend(cgmTrend(s, t1)) : an;
}

/// Periodi di 14 giorni consecutivi, all'indietro dalla fine di quello analizzato,
/// con copertura di almeno 70 %. Il più vecchio per primo.
List<CgmWindowStat> cgmTrend(CgmSeries s, double endRef) {
  const len = kCgmMinDays * 1440.0;
  final out = <CgmWindowStat>[];
  var e = endRef;
  final tmin = s.t.first;
  while (e >= tmin) {
    final st = e - len;
    final n = _lowerBound(s.t, e) - _lowerBound(s.t, st);
    if (n / (kCgmMinDays * kCgmPerDay) >= kCgmMinCov) {
      final x = _finite(cgmGrid(s.t, s.g, st, e).g);
      if (x.length >= 2 * kCgmPerDay) {
        final m = _mean(x);
        out.add(CgmWindowStat(
          e,
          m,
          cgmSd(x) / m * 100,
          100.0 * x.where((q) => q >= 70 && q < 180).length / x.length,
          100.0 * x.where((q) => q < 70).length / x.length,
        ));
      }
    }
    e = st;
  }
  out.sort((a, b) => a.end.compareTo(b.end));
  return out;
}

CgmAnalysis analyzeCgmWindow(CgmSeries s, double t0, double t1, List<String> notes) {
  final gr = cgmGrid(s.t, s.g, t0, t1);
  final gi = gr.g;
  final days = (t1 - t0) / 1440.0;
  final x = _finite(gi);
  final v = <String, double>{};
  v['giorni_periodo'] = days;
  v['n_letture'] = gr.nRaw.toDouble();
  v['n_griglia'] = x.length.toDouble();
  v['copertura_%'] = 100.0 * gr.nRaw / (days * kCgmPerDay);
  final valid = days >= kCgmMinDays - 0.01 && v['copertura_%']! >= 100 * kCgmMinCov;

  // lacune oltre 15 minuti tra letture grezze del periodo
  final a = _lowerBound(s.t, t0), b = _lowerBound(s.t, t1);
  var gaps = 0;
  var maxGap = 0.0;
  for (var i = a + 1; i < b; i++) {
    final d = s.t[i] - s.t[i - 1];
    if (d > kCgmMaxGap) gaps++;
    if (d > maxGap) maxGap = d;
  }

  if (x.length < 2 * kCgmPerDay) {
    return CgmAnalysis(
      start: t0, end: t1, v: v, valid: false, gridTime: gr.time, grid: gi, agp: const [],
      gapsOver15: gaps, maxGapMin: maxGap, notes: notes,
      flags: const [],
    );
  }

  final n = x.length;
  final sorted = [...x]..sort();
  final mean = _mean(x);
  final sd = cgmSd(x);
  v['Media'] = mean;
  v['Mediana'] = cgmPercentile(sorted, 50);
  v['Min'] = sorted.first;
  v['Max'] = sorted.last;
  v['P5'] = cgmPercentile(sorted, 5);
  v['P25'] = cgmPercentile(sorted, 25);
  v['P75'] = cgmPercentile(sorted, 75);
  v['P95'] = cgmPercentile(sorted, 95);
  v['IQR'] = v['P75']! - v['P25']!;
  v['SD'] = sd;
  v['CV_%'] = sd / mean * 100;
  v['GMI_%'] = 3.31 + 0.02392 * mean;

  int cnt(bool Function(double) f) => x.where(f).length;
  v['TBR_<54_%'] = 100.0 * cnt((e) => e < 54) / n;
  v['TBR_54-70_%'] = 100.0 * cnt((e) => e >= 54 && e < 70) / n;
  v['TIR_70-180_%'] = 100.0 * cnt((e) => e >= 70 && e < 180) / n;
  v['TAR_180-250_%'] = 100.0 * cnt((e) => e >= 180 && e < 250) / n;
  v['TAR_>=250_%'] = 100.0 * cnt((e) => e >= 250) / n;
  v['TBR_<70_%'] = v['TBR_<54_%']! + v['TBR_54-70_%']!;
  v['TAR_>180_%'] = v['TAR_180-250_%']! + v['TAR_>=250_%']!;

  // variabilità sulla griglia
  final (p1, c1) = _pairs(gi, 1);
  if (p1.isNotEmpty) {
    var sumAbs = 0.0, len = 0.0;
    for (var i = 0; i < p1.length; i++) {
      final d = c1[i] - p1[i];
      sumAbs += d.abs();
      len += math.sqrt(kCgmStep * kCgmStep + d * d);
    }
    v['MAG'] = sumAbs / (p1.length * kCgmStep / 60.0);
    v['GVP_%'] = (len / (kCgmStep * p1.length) - 1) * 100;
  }
  // Lability Index, versione rGV con k = 60 minuti: coppie a 12 passi, 60 / (n * k) * somma dei quadrati
  final (pl, cl) = _pairs(gi, 60 ~/ kCgmStep);
  if (pl.isNotEmpty) {
    var sq = 0.0;
    for (var i = 0; i < pl.length; i++) {
      final d = cl[i] - pl[i];
      sq += d * d;
    }
    v['LI_rGV_k60'] = sq / pl.length;
  }
  v['J-index'] = 0.001 * (mean + sd) * (mean + sd);
  final (pm, cm) = _pairs(gi, kCgmPerDay);
  if (pm.isNotEmpty) {
    var sm = 0.0;
    for (var i = 0; i < pm.length; i++) {
      sm += (cm[i] - pm[i]).abs();
    }
    v['MODD_paper'] = sm / pm.length;
  }
  for (final h in const [1, 2, 4]) {
    final (pc, cc) = _pairs(gi, h * 12);
    if (pc.length > 1) {
      v['CONGA${h}_paper'] = cgmSd([for (var i = 0; i < pc.length; i++) cc[i] - pc[i]]);
    }
  }

  // giorni di calendario con almeno il 70 % di copertura
  final calKeys = [for (final t in gr.time) (t / 1440.0).floor()];
  final calDays = <CgmDay>[];
  for (final r in _runs(calKeys)) {
    final gd = gi.sublist(r.$2, r.$3);
    final fin = _finite(gd);
    if (fin.length < kCgmMinDayCov * kCgmPerDay) continue;
    calDays.add(CgmDay(
      day: r.$1,
      tm: [for (var i = r.$2; i < r.$3; i++) gr.time[i] - r.$1 * 1440.0],
      g: gd,
      mean: _mean(fin),
      sd: cgmSd(fin),
      tir: 100.0 * fin.where((e) => e >= 70 && e < 180).length / fin.length,
      tbr: 100.0 * fin.where((e) => e < 70).length / fin.length,
    ));
  }
  final valids = [for (final d in calDays) d.g];
  v['giorni_validi_calendario'] = valids.length.toDouble();
  if (valids.length >= kCgmMinDaysDaily) {
    final pos = <double>[], neg = <double>[];
    for (final d in valids) {
      final sdd = cgmSd(d);
      final (pp, cc) = _pairs(d, 1);
      for (var i = 0; i < pp.length; i++) {
        final dd = cc[i] - pp[i];
        if (dd > sdd) pos.add(dd);
        if (dd < -sdd) neg.add(dd);
      }
    }
    v['MAGE_n+'] = pos.length.toDouble();
    v['MAGE_n-'] = neg.length.toDouble();
    if (pos.isNotEmpty) v['MAGE+'] = _mean(pos);
    if (neg.isNotEmpty) v['MAGE-'] = _mean(neg);
    if (pos.isNotEmpty && neg.isNotEmpty) v['MAGE'] = (v['MAGE+']! + v['MAGE-']!.abs()) / 2;
  }

  // ADRR: giorni di 24 ore trascorse dall'inizio del periodo (versione rGV)
  final elKeys = [for (final t in gr.time) ((t - t0) / 1440.0).floor()];
  final elValid = <List<double>>[];
  for (final r in _runs(elKeys)) {
    final gd = gi.sublist(r.$2, r.$3);
    if (_finite(gd).length >= kCgmMinDayCov * kCgmPerDay) elValid.add(gd);
  }
  if (elValid.length >= kCgmMinDaysDaily) {
    var lr = 0.0, hr = 0.0;
    for (final d in elValid) {
      var ml = 0.0, mh = 0.0;
      for (final e in d) {
        if (!e.isFinite) continue;
        final f = _fRisk(e);
        final rr = 10 * f * f;
        if (f < 0 && rr > ml) ml = rr;
        if (f > 0 && rr > mh) mh = rr;
      }
      lr += ml;
      hr += mh;
    }
    lr /= elValid.length;
    hr /= elValid.length;
    v['LR_rGV'] = lr;
    v['HR_rGV'] = hr;
    v['ADRR_rGV'] = lr + hr;
  }

  // aree
  v['AUC_mgh/dl'] = _auc(gi);
  v['AUC100_mgh/dl'] = _auc(gi, thr: 100.0);
  final hours = [for (final t in gr.time) ((t - (t / 1440.0).floor() * 1440.0) / 60.0).floor()];
  for (final fascia in const [('sonno', 72), ('veglia', 216)]) {
    final vals = <double>[];
    for (final r in _runs(calKeys)) {
      final gd = <double>[
        for (var i = r.$2; i < r.$3; i++)
          if ((fascia.$1 == 'sonno') == (hours[i] < 6)) gi[i]
      ];
      if (_finite(gd).length >= kCgmMinDayCov * fascia.$2) vals.add(_auc(gd));
    }
    if (vals.length >= kCgmMinDaysDaily) v['AUC_${fascia.$1}_mgh/dl'] = _mean(vals);
    v['AUC_${fascia.$1}_giorni'] = vals.length.toDouble();
  }

  // spike glicemici
  final (spikes, nIdonei) = _spikes(gr.time, gi);
  v['Spike_giorni_idonei'] = nIdonei.toDouble();
  v['Spike_n'] = spikes.length.toDouble();
  final spikeOk = nIdonei >= 5;
  if (spikeOk && nIdonei > 0) v['Spike_freq_die'] = spikes.length / nIdonei;
  if (spikeOk && spikes.isNotEmpty) v['Spike_altezza_media'] = _mean([for (final e in spikes) e.height]);
  final wl = [for (final e in spikes) if (e.width.isFinite) e.width];
  v['Spike_n_risolti'] = wl.length.toDouble();
  if (spikeOk && wl.length >= 5) {
    v['Spike_larghezza_media'] = _mean(wl);
    v['Spike_larghezza_mediana'] = cgmPercentile([...wl]..sort(), 50);
  }

  // indici di rischio (versione rGV)
  var sl = 0.0, sh = 0.0;
  var nl = 0, nh = 0;
  for (final e in x) {
    final f = _fRisk(e);
    if (f < 0) {
      sl += 10 * f * f;
      nl++;
    } else if (f > 0) {
      sh += 10 * f * f;
      nh++;
    }
  }
  v['LBGI_rGV'] = nl > 0 ? sl / nl : 0.0;
  v['HBGI_rGV'] = nh > 0 ? sh / nh : 0.0;

  // GRADE (rGV: mediana) e M-value (rGV: senza termine di ampiezza)
  {
    final hh = <double>[], mm = <double>[];
    for (final e in x) {
      final q = e / kCgmG18;
      final b = _log10(_log10(q)) + 0.15554147;
      hh.add(math.min(425.0 * b * b, 50.0));
      mm.add(e);
    }
    final tot = hh.reduce((p, q) => p + q);
    var lowS = 0.0, highS = 0.0;
    for (var i = 0; i < hh.length; i++) {
      final q = mm[i] / kCgmG18;
      if (q < 3.9) lowS += hh[i];
      if (q > 7.8) highS += hh[i];
    }
    v['GRADE_rGV'] = cgmPercentile([...hh]..sort(), 50);
    v['GRADE_rGV_basso_%'] = lowS / tot * 100;
    v['GRADE_rGV_alto_%'] = highS / tot * 100;
    v['GRADE_rGV_target_%'] = 100 - v['GRADE_rGV_basso_%']! - v['GRADE_rGV_alto_%']!;
    var ms = 0.0;
    for (final e in x) {
      final y = 10 * _log10(e / 120.0);
      ms += (y * y * y).abs();
    }
    v['M-value_rGV'] = ms / x.length;
  }

  // GRI e COGI
  final ipo = v['TBR_<54_%']! + 0.8 * v['TBR_54-70_%']!;
  final iper = v['TAR_>=250_%']! + 0.5 * v['TAR_180-250_%']!;
  v['GRI_ipo'] = ipo;
  v['GRI_iper'] = iper;
  v['GRI'] = 3.0 * ipo + 1.6 * iper;
  {
    final tbr = v['TBR_<70_%']!;
    final sTir = v['TIR_70-180_%']!;
    final sTbr = (tbr >= 0 && tbr < 15) ? 100 * (1 - tbr / 15) : 0.0;
    final sGv = sd < 18 ? 100.0 : (sd < 108 ? 100 * (1 - (sd - 18) / 90) : 0.0);
    v['COGI_TIR'] = sTir;
    v['COGI_TBR'] = sTbr;
    v['COGI_GV'] = sGv;
    v['COGI'] = 0.50 * sTir + 0.35 * sTbr + 0.15 * sGv;
  }

  v['TIR_70-140_%'] = 100.0 * cnt((e) => e >= 70 && e < 140) / n;

  // Ellisse di Poincaré a lag 60 min (Crenier 2014) e area a lag 15 min (Montaser 2025)
  List<double> ellipse(int lagMin) {
    final (pe, ce) = _pairs(gi, lagMin ~/ kCgmStep);
    if (pe.length < 3) return const [];
    final d = cgmSd([for (var i = 0; i < pe.length; i++) ce[i] - pe[i]]);
    final sd1 = math.sqrt(0.5) * d;
    final var2 = 2 * sd * sd - sd1 * sd1;
    if (var2 <= 0 || sd1 == 0) return [sd1, double.nan, double.nan, double.nan];
    final sd2 = math.sqrt(var2);
    return [sd1, sd2, math.pi * sd1 * sd2, sd2 / sd1];
  }
  final e60 = ellipse(60);
  if (e60.isNotEmpty) {
    v['Ell60_SD1'] = e60[0];
    v['Ell60_SD2'] = e60[1];
    v['Ell60_AFE'] = e60[2];
    v['Ell60_SFE'] = e60[3];
  }
  final e15 = ellipse(15);
  if (e15.isNotEmpty) v['Ell15_AFE'] = e15[2];

  // Asimmetria del grafico di Poincaré a lag 5 min (Porta, Guzik: metodi dell'HRV, non validati sul glucosio)
  {
    final (pa, ca) = _pairs(gi, 1);
    var nz = 0, down = 0;
    var sqUp = 0.0, sqAll = 0.0;
    for (var i = 0; i < pa.length; i++) {
      final d = ca[i] - pa[i];
      if (d != 0) nz++;
      if (d < 0) down++;
      if (d > 0) sqUp += d * d;
      sqAll += d * d;
    }
    if (nz >= 3) {
      v['Asim_Porta_%'] = 100.0 * down / nz;
      v['Asim_Guzik_%'] = 100.0 * sqUp / sqAll;
    }
  }

  // Variazioni rapide a 15 minuti oltre ±27 mg/dL (Christensen 2024), su finestre sovrapposte della griglia
  {
    final (pt, ct) = _pairs(gi, 15 ~/ kCgmStep);
    if (pt.length >= 3) {
      var up = 0, dn = 0;
      for (var i = 0; i < pt.length; i++) {
        final d = ct[i] - pt[i];
        if (d > 27) up++;
        if (d < -27) dn++;
      }
      v['TRC_su_%'] = 100.0 * up / pt.length;
      v['TRC_giu_%'] = 100.0 * dn / pt.length;
      v['TRC_%'] = v['TRC_su_%']! + v['TRC_giu_%']!;
    }
  }

  // Poincaré e catena di Markov
  var poin = const <double>[];
  if (p1.length > 2) {
    final mx = _mean(p1), my = _mean(c1);
    var sxx = 0.0, syy = 0.0, sxy = 0.0;
    for (var i = 0; i < p1.length; i++) {
      final dx = p1[i] - mx, dy = c1[i] - my;
      sxx += dx * dx;
      syy += dy * dy;
      sxy += dx * dy;
    }
    final dn = p1.length - 1;
    sxx /= dn;
    syy /= dn;
    sxy /= dn;
    final tr = (sxx + syy) / 2;
    final dt = math.sqrt((sxx - syy) * (sxx - syy) / 4 + sxy * sxy);
    final aa = 2 * math.sqrt(tr + dt);
    final bb = 2 * math.sqrt(math.max(tr - dt, 0.0));
    v['Poincare_a'] = aa;
    v['Poincare_b'] = bb;
    v['Poincare_ecc'] = math.sqrt(1 - bb * bb / (aa * aa));
    poin = [mx, my, aa, bb, 0.5 * math.atan2(2 * sxy, sxx - syy)];
  }
  final cnt5 = List.generate(5, (_) => List<double>.filled(5, 0.0));
  for (var i = 0; i < p1.length; i++) {
    cnt5[_state(p1[i])][_state(c1[i])] += 1;
  }
  final prob5 = [
    for (final row in cnt5)
      () {
        final sm = row.reduce((p, q) => p + q);
        return [for (final e in row) sm > 0 ? e / sm : 0.0];
      }()
  ];
  final ent = _markovEntropy(prob5);
  if (ent != null) v['Entropia_Markov'] = ent;

  // AGP: percentili per fascia di 30 minuti del giorno
  final bins = List.generate(48, (_) => <double>[]);
  for (var i = 0; i < gi.length; i++) {
    if (!gi[i].isFinite) continue;
    final mod = gr.time[i] - (gr.time[i] / 1440.0).floor() * 1440.0;
    bins[math.min(47, (mod / 30.0).floor())].add(gi[i]);
  }
  final agp = <List<double>>[];
  for (final bn in bins) {
    if (bn.length < 10) {
      agp.add(const []);
      continue;
    }
    bn.sort();
    agp.add([for (final p in const [5.0, 25.0, 50.0, 75.0, 95.0]) cgmPercentile(bn, p)]);
  }

  return CgmAnalysis(
    start: t0, end: t1, v: v, valid: valid, gridTime: gr.time, grid: gi, agp: agp,
    gapsOver15: gaps, maxGapMin: maxGap, notes: notes,
    flags: valid ? cgmFlags(v) : const [],
    calDays: calDays, markov: prob5, markovCounts: cnt5, poincare: poin, spikes: spikes,
  );
}

const double kCgmG18 = 18.018;

double _log10(double x) => math.log(x) / math.ln10;

/// Gruppi contigui di chiave uguale: (chiave, da, a) con `a` escluso.
List<(int, int, int)> _runs(List<int> keys) {
  final out = <(int, int, int)>[];
  var s = 0;
  for (var i = 1; i <= keys.length; i++) {
    if (i == keys.length || keys[i] != keys[s]) {
      if (keys.isNotEmpty) out.add((keys[s], s, i));
      s = i;
    }
  }
  return out;
}

double _auc(List<double> g, {double? thr}) {
  final (p, c) = _pairs(g, 1);
  var sum = 0.0;
  for (var i = 0; i < p.length; i++) {
    if (thr == null) {
      sum += (p[i] + c[i]) / 2;
    } else if (p[i] >= thr && c[i] >= thr) {
      sum += ((p[i] - thr) + (c[i] - thr)) / 2;
    }
  }
  return sum * kCgmStep / 60.0;
}

/// 0: fino a 54, 1: 54-70, 2: 70-180, 3: 180-250, 4: oltre 250 (soglie del Markov di GVC-Calc).
int _state(double g) {
  var s = 0;
  for (final t in const [54.0000001, 70.0000001, 180.0000001, 250.0000001]) {
    if (g >= t) s++;
  }
  return s;
}

/// Entropia media pesata con la distribuzione stazionaria (minimi quadrati), logaritmo naturale.
double? _markovEntropy(List<List<double>> p) {
  const n = 5;
  // sistema (P^T - I) pi = 0 con somma pi = 1, risolto ai minimi quadrati con le equazioni normali
  final rows = <List<double>>[
    for (var j = 0; j < n; j++) [for (var i = 0; i < n; i++) p[i][j] - (i == j ? 1.0 : 0.0)],
    List<double>.filled(n, 1.0),
  ];
  final rhs = [...List<double>.filled(n, 0.0), 1.0];
  final a = List.generate(n, (i) => List<double>.filled(n + 1, 0.0));
  for (var i = 0; i < n; i++) {
    for (var j = 0; j < n; j++) {
      var s = 0.0;
      for (var k = 0; k < rows.length; k++) {
        s += rows[k][i] * rows[k][j];
      }
      a[i][j] = s;
    }
    var s = 0.0;
    for (var k = 0; k < rows.length; k++) {
      s += rows[k][i] * rhs[k];
    }
    a[i][n] = s;
  }
  for (var c = 0; c < n; c++) {
    var piv = c;
    for (var r = c + 1; r < n; r++) {
      if (a[r][c].abs() > a[piv][c].abs()) piv = r;
    }
    if (a[piv][c].abs() < 1e-14) return null;
    final tmp = a[c];
    a[c] = a[piv];
    a[piv] = tmp;
    for (var r = 0; r < n; r++) {
      if (r == c) continue;
      final f = a[r][c] / a[c][c];
      for (var k = c; k <= n; k++) {
        a[r][k] -= f * a[c][k];
      }
    }
  }
  final pi = [for (var i = 0; i < n; i++) a[i][n] / a[i][i]];
  var h = 0.0;
  for (var i = 0; i < n; i++) {
    var e = 0.0;
    for (var j = 0; j < n; j++) {
      if (p[i][j] > 0) e -= p[i][j] * math.log(p[i][j]);
    }
    h += pi[i] * e;
  }
  return h;
}

/// Spike: massimo locale di almeno 30 mg/dL sopra il minimo dei 90 minuti precedenti, picchi entro
/// 30 minuti fusi (resta il più alto). Larghezza = minuti sopra metà della salita, solo per gli spike
/// che tornano a metà altezza entro 6 ore, prima di un picco successivo, di un dato mancante o della mezzanotte.
(List<CgmSpike>, int) _spikes(List<double> grid, List<double> gi) {
  const back = 18, merge = 6, maxAfter = 72;
  final n = gi.length;
  final cs = List<int>.filled(n + 1, 0);
  for (var i = 0; i < n; i++) {
    cs[i + 1] = cs[i] + (gi[i].isFinite ? 1 : 0);
  }
  final ok = List<bool>.filled(n, false);
  for (var i = back; i < n - 1; i++) {
    ok[i] = (cs[i + 2] - cs[i - back]) == back + 2;
  }
  final day = [for (final t in grid) (t / 1440.0).floor()];
  final perDay = <int, int>{};
  for (var i = 0; i < n; i++) {
    if (ok[i]) perDay[day[i]] = (perDay[day[i]] ?? 0) + 1;
  }
  final idonei = {
    for (final e in perDay.entries)
      if (e.value >= 192) e.key
  };
  final pk = <int>[];
  for (var i = back; i < n - 1; i++) {
    if (!ok[i] || !(gi[i] >= gi[i - 1] && gi[i] > gi[i + 1])) continue;
    var mn = double.infinity;
    for (var k = i - back; k < i; k++) {
      if (gi[k] < mn) mn = gi[k];
    }
    if (gi[i] - mn >= 30.0) {
      if (pk.isNotEmpty && i - pk.last <= merge) {
        if (gi[i] > gi[pk.last]) pk[pk.length - 1] = i;
      } else {
        pk.add(i);
      }
    }
  }
  final ev = <CgmSpike>[];
  for (var j = 0; j < pk.length; j++) {
    final p = pk[j];
    if (!idonei.contains(day[p])) continue;
    var base = double.infinity;
    for (var k = p - back; k < p; k++) {
      if (gi[k] < base) base = gi[k];
    }
    final h = gi[p] - base;
    final half = base + h / 2;
    var w = double.nan;
    var a = p;
    while (a > 0 && gi[a - 1].isFinite && gi[a] >= half) {
      a--;
    }
    if (gi[a] < half && a < p) {
      final tUp = grid[a] + (half - gi[a]) / (gi[a + 1] - gi[a]) * kCgmStep;
      final nxt = j + 1 < pk.length ? pk[j + 1] : n;
      var k = p + 1;
      while (k < n && k - p <= maxAfter && k < nxt && gi[k].isFinite && day[k] == day[p]) {
        if (gi[k] < half) {
          final tDn = grid[k - 1] + (gi[k - 1] - half) / (gi[k - 1] - gi[k]) * kCgmStep;
          w = tDn - tUp;
          break;
        }
        k++;
      }
    }
    final i0 = math.max(0, p - back), i1 = math.min(n, p + 37);
    final tr = List<double>.filled(back + 37, double.nan);
    for (var k = i0; k < i1; k++) {
      tr[back - (p - i0) + (k - i0)] = gi[k] - base;
    }
    ev.add(CgmSpike(base, h, w, tr));
  }
  return (ev, idonei.length);
}

String cgmGriZone(double gri) {
  if (gri < 20) return 'A';
  if (gri < 40) return 'B';
  if (gri < 60) return 'C';
  if (gri < 80) return 'D';
  return 'E';
}

String cgmFmt(double x, [int d = 1]) => x.toStringAsFixed(d).replaceAll('.', ',');

/// Segnalazioni: misure fuori dalle soglie del consenso internazionale
/// (Battelino et al., 2019). Quelle soglie sono definite per le persone
/// con diabete: qui servono solo come limite oltre il quale si rimanda al medico.
List<CgmFlag> cgmFlags(Map<String, double> v) {
  final out = <CgmFlag>[];
  void add(String key, bool bad, String title, String limite) {
    if (!v.containsKey(key) || !bad) return;
    out.add(CgmFlag(title, '${cgmFmt(v[key]!)}% del tempo: $limite. Da far vedere al medico.'));
  }

  final tir = v['TIR_70-180_%'];
  if (tir != null && tir < 70) {
    out.add(CgmFlag('Tempo tra 70 e 180 mg/dL',
        '${cgmFmt(tir)}% del tempo: l\'indicazione del consenso è oltre il 70%. Da far vedere al medico.'));
  }
  add('TBR_<70_%', (v['TBR_<70_%'] ?? 0) >= 4, 'Tempo sotto 70 mg/dL', 'l\'indicazione del consenso è meno del 4%');
  add('TBR_<54_%', (v['TBR_<54_%'] ?? 0) >= 1, 'Tempo sotto 54 mg/dL', 'l\'indicazione del consenso è meno dell\'1%');
  add('TAR_>180_%', (v['TAR_>180_%'] ?? 0) >= 25, 'Tempo sopra 180 mg/dL', 'l\'indicazione del consenso è meno del 25%');
  add('TAR_>=250_%', (v['TAR_>=250_%'] ?? 0) >= 5, 'Tempo sopra 250 mg/dL', 'l\'indicazione del consenso è meno del 5%');
  final cv = v['CV_%'];
  if (cv != null && cv > 36) {
    out.add(CgmFlag('Variabilità (CV)',
        '${cgmFmt(cv)}%: l\'indicazione del consenso è al massimo 36%. Da far vedere al medico.'));
  }
  return out;
}

/// Lettura descrittiva del periodo: frasi derivate dalle misure, senza diagnosi né indicazioni.
/// Confronti: obiettivi del consenso (Battelino 2019, definiti per il diabete), coorte non diabetica
/// di Shah 2019 (media ± SD, descrizione di coorte) e coorte Levels (preprint) per gli spike.
List<String> cgmComments(CgmAnalysis a) {
  final v = a.v;
  final out = <String>[];
  if (!a.hasMetrics) return out;
  final cov = v['copertura_%'];
  final periodo = '${cgmFmt(a.days, 1)} giorni';
  if (a.valid) {
    out.add('Periodo di $periodo con copertura del ${cgmFmt(cov ?? 0)}%: soddisfa il requisito del consenso (almeno 14 giorni e 70% di dati).');
  } else {
    out.add('Periodo di $periodo con copertura del ${cgmFmt(cov ?? 0)}%: sotto il requisito del consenso (14 giorni, 70% di dati). '
        'Le misure descrivono solo questo tratto e non l\'esposizione abituale; il confronto con gli obiettivi di tempo in range non è appropriato.');
  }
  final m = v['Media'], gmi = v['GMI_%'];
  if (m != null && gmi != null) {
    final dz = (m - 99).abs();
    final pos = dz <= 7 ? 'entro una SD' : (dz <= 14 ? 'tra una e due SD' : 'oltre due SD');
    final lato = m >= 99 ? 'sopra' : 'sotto';
    out.add('Glicemia media ${cgmFmt(m)} mg/dL, indicatore di gestione del glucosio (GMI) ${cgmFmt(gmi, 2)}%. Nella coorte non diabetica di Shah la media è 99 ± 7 mg/dL: '
        '${dz <= 7 ? 'il valore è $pos dalla media della coorte' : 'il valore è $pos $lato la media della coorte'}. È un confronto con una coorte, non con un intervallo di riferimento.');
  }
  final tir = v['TIR_70-180_%'], b70 = v['TBR_<70_%'], b54 = v['TBR_<54_%'], a180 = v['TAR_>180_%'], a250 = v['TAR_>=250_%'];
  if (tir != null && b70 != null && b54 != null && a180 != null && a250 != null) {
    final fuori = <String>[];
    if (tir <= 70) fuori.add('tempo 70-180');
    if (b70 >= 4) fuori.add('tempo sotto 70');
    if (b54 >= 1) fuori.add('tempo sotto 54');
    if (a180 >= 25) fuori.add('tempo sopra 180');
    if (a250 >= 5) fuori.add('tempo sopra 250');
    final base = 'Tempo tra 70 e 180 mg/dL ${cgmFmt(tir)}%, sotto 70 ${cgmFmt(b70)}% (sotto 54 ${cgmFmt(b54)}%), sopra 180 ${cgmFmt(a180)}% (sopra 250 ${cgmFmt(a250)}%). ';
    out.add(base +
        (!a.valid
            ? 'Il confronto con gli obiettivi del consenso non è fatto: il periodo è troppo breve.'
            : fuori.isEmpty
            ? 'Tutti e cinque gli obiettivi del consenso sono rispettati (oltre 70% in range, sotto 4% e sotto 1% in basso, sotto 25% e sotto 5% in alto); '
                'quegli obiettivi sono definiti per persone con diabete.'
            : 'Fuori dagli obiettivi del consenso (definiti per persone con diabete): ${fuori.join(', ')}.'));
  }
  final cv = v['CV_%'];
  if (cv != null) {
    out.add('Coefficiente di variazione ${cgmFmt(cv)}%: ${cv <= 36 ? 'sotto' : 'sopra'} la soglia di stabilità del 36% indicata dal consenso. '
        'Nella coorte di Shah è 17 ± 3%.');
  }
  final nsp = v['Spike_n'], f = v['Spike_freq_die'], h = v['Spike_altezza_media'];
  if (nsp != null && f != null && h != null) {
    out.add('${cgmFmt(nsp, 0)} spike (aumenti di almeno 30 mg/dL in 90 minuti), ${cgmFmt(f)} al giorno, altezza media ${cgmFmt(h, 0)} mg/dL. '
        'Nella coorte Levels (preprint, include prediabete) le mediane sono 4,0 al giorno e 43 mg/dL; non è un intervallo di riferimento.');
  }
  out.add('Sono descrizioni dei dati del sensore, non una diagnosi né un\'indicazione terapeutica o alimentare.');
  return out;
}
