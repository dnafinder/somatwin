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

/// Legge un export Dexcom Clarity, un export Abbott LibreView o un CSV semplice
/// con colonne `datetime` e `glucose_mg_dL`. Lancia FormatException con un testo leggibile.
CgmSeries parseCgm(String text) {
  final lines = _lines(text);
  if (lines.isEmpty) throw const FormatException('File vuoto.');
  final first = lines.first.toLowerCase();
  if (first.startsWith('rapporto paziente') || first.startsWith('patient report')) {
    return _parseLibre(lines);
  }
  if (first.contains(';') &&
      (first.contains('indice') || first.contains('index')) &&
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
  final head = _splitLine(lines.first, ';');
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
    final r = _splitLine(l, ';');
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
  });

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
  return analyzeCgmWindow(s, t0, t1, notes);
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
  final dayArrays = <List<double>>[];
  {
    var cur = <double>[];
    int? curDay;
    for (var i = 0; i < gi.length; i++) {
      final d = (gr.time[i] / 1440.0).floor();
      if (curDay != null && d != curDay) {
        dayArrays.add(cur);
        cur = <double>[];
      }
      curDay = d;
      cur.add(gi[i]);
    }
    if (cur.isNotEmpty) dayArrays.add(cur);
  }
  final valids = [
    for (final d in dayArrays)
      if (_finite(d).length >= kCgmMinDayCov * kCgmPerDay) d
  ];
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

  // AGP: percentili per fascia di 30 minuti del giorno
  final bins = List.generate(48, (_) => <double>[]);
  for (var i = 0; i < gi.length; i++) {
    if (!gi[i].isFinite) continue;
    final mod = gr.time[i] - (gr.time[i] / 1440.0).floor() * 1440.0;
    bins[math.min(47, (mod / 30.0).floor())].add(gi[i]);
  }
  final agp = <List<double>>[];
  for (final bn in bins) {
    if (bn.length < 5) {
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
  );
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
