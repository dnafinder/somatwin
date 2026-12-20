import 'dart:math' as math;

/// Analisi HRV da intervalli RR (ms). Porta in Dart lo script hrv_report.py della skill hrv-tonico-fasico:
/// stessi calcoli, stesse soglie di validità. Solo descrittivo: nessuna diagnosi.
const double kHrvFs = 4.0; // Hz, ricampionamento del tacogramma

double _mean(List<double> x) {
  var s = 0.0;
  for (final v in x) {
    s += v;
  }
  return s / x.length;
}

/// Deviazione standard campionaria (ddof = 1).
double hrvStd(List<double> x) {
  if (x.length < 2) return double.nan;
  final m = _mean(x);
  var s = 0.0;
  for (final v in x) {
    s += (v - m) * (v - m);
  }
  return math.sqrt(s / (x.length - 1));
}

double hrvMedian(List<double> x) {
  final s = [...x]..sort();
  final n = s.length;
  if (n == 0) return double.nan;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
}

/// Percentile con interpolazione lineare (come numpy).
double hrvPercentile(List<double> x, double q) {
  final s = [...x]..sort();
  if (s.isEmpty) return double.nan;
  final pos = (s.length - 1) * q / 100.0;
  final lo = pos.floor(), hi = pos.ceil();
  return s[lo] + (s[hi] - s[lo]) * (pos - lo);
}

// ------------------------------------------------------------------ artefatti

List<double> _medfilt5(List<double> x) {
  final n = x.length;
  final out = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    final w = <double>[];
    for (var k = -2; k <= 2; k++) {
      final j = i + k;
      w.add(j < 0 || j >= n ? 0.0 : x[j]);
    }
    w.sort();
    out[i] = w[2];
  }
  return out;
}

/// Battiti che differiscono di oltre il 20 % dalla mediana mobile su 5 battiti.
List<bool> hrvDetectArtifacts(List<double> rr, {double thr = 0.20}) {
  final n = rr.length;
  final bad = List<bool>.filled(n, false);
  if (n < 5) return bad;
  final med = _medfilt5(rr);
  for (var i = 0; i < n; i++) {
    bad[i] = (rr[i] - med[i]).abs() / med[i] > thr;
  }
  final m5 = hrvMedian(rr.sublist(0, 5));
  for (var i = 0; i < 2; i++) {
    bad[i] = bad[i] || (rr[i] - m5).abs() / m5 > thr;
  }
  return bad;
}

/// Sostituzione per interpolazione lineare dei battiti anomali.
List<double> hrvCorrect(List<double> rr, List<bool> bad) {
  final out = [...rr];
  final good = <int>[];
  for (var i = 0; i < rr.length; i++) {
    if (!bad[i]) good.add(i);
  }
  if (good.isEmpty || good.length == rr.length) return out;
  for (var i = 0; i < rr.length; i++) {
    if (!bad[i]) continue;
    if (i <= good.first) {
      out[i] = rr[good.first];
    } else if (i >= good.last) {
      out[i] = rr[good.last];
    } else {
      var lo = 0, hi = good.length - 1;
      while (hi - lo > 1) {
        final mid = (lo + hi) ~/ 2;
        if (good[mid] <= i) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      final a = good[lo], b = good[hi];
      out[i] = rr[a] + (rr[b] - rr[a]) * (i - a) / (b - a);
    }
  }
  return out;
}

// ------------------------------------------------------------------ spline cubica (not-a-knot, come scipy interp1d kind='cubic')

List<double> _cubicResample(List<double> t, List<double> y, List<double> tq) {
  final n = t.length;
  if (n < 6) {
    return [for (final q in tq) _lin(t, y, q)];
  }
  final h = [for (var i = 0; i < n - 1; i++) t[i + 1] - t[i]];
  final d = [for (var i = 0; i < n - 1; i++) (y[i + 1] - y[i]) / h[i]];
  final r = [for (var i = 1; i <= n - 2; i++) 6 * (d[i] - d[i - 1])];
  final m = n - 2; // incognite M1..M(n-2)
  final a = List<double>.filled(m, 0), b = List<double>.filled(m, 0), c = List<double>.filled(m, 0);
  for (var i = 1; i <= n - 2; i++) {
    final k = i - 1;
    a[k] = h[i - 1];
    b[k] = 2 * (h[i - 1] + h[i]);
    c[k] = h[i];
  }
  // eliminazione di M0 e di M(n-1) con le condizioni not-a-knot
  b[0] = h[0] * (h[0] + h[1]) / h[1] + 2 * (h[0] + h[1]);
  c[0] = h[1] - h[0] * h[0] / h[1];
  a[m - 1] = h[n - 3] - h[n - 2] * h[n - 2] / h[n - 3];
  b[m - 1] = 2 * (h[n - 3] + h[n - 2]) + h[n - 2] * (1 + h[n - 2] / h[n - 3]);
  // Thomas
  final cp = List<double>.filled(m, 0), dp = List<double>.filled(m, 0);
  cp[0] = c[0] / b[0];
  dp[0] = r[0] / b[0];
  for (var i = 1; i < m; i++) {
    final den = b[i] - a[i] * cp[i - 1];
    cp[i] = c[i] / den;
    dp[i] = (r[i] - a[i] * dp[i - 1]) / den;
  }
  final sol = List<double>.filled(m, 0);
  sol[m - 1] = dp[m - 1];
  for (var i = m - 2; i >= 0; i--) {
    sol[i] = dp[i] - cp[i] * sol[i + 1];
  }
  final mm = List<double>.filled(n, 0);
  for (var i = 1; i <= n - 2; i++) {
    mm[i] = sol[i - 1];
  }
  mm[0] = ((h[0] + h[1]) * mm[1] - h[0] * mm[2]) / h[1];
  mm[n - 1] = mm[n - 2] * (1 + h[n - 2] / h[n - 3]) - mm[n - 3] * h[n - 2] / h[n - 3];
  final out = List<double>.filled(tq.length, 0);
  var seg = 0;
  for (var j = 0; j < tq.length; j++) {
    final q = tq[j];
    while (seg < n - 2 && q > t[seg + 1]) {
      seg++;
    }
    final hh = h[seg];
    final u = t[seg + 1] - q, v = q - t[seg];
    out[j] = mm[seg] * u * u * u / (6 * hh) +
        mm[seg + 1] * v * v * v / (6 * hh) +
        (y[seg] / hh - mm[seg] * hh / 6) * u +
        (y[seg + 1] / hh - mm[seg + 1] * hh / 6) * v;
  }
  return out;
}

double _lin(List<double> t, List<double> y, double q) {
  if (q <= t.first) return y.first;
  if (q >= t.last) return y.last;
  var i = 0;
  while (i < t.length - 2 && q > t[i + 1]) {
    i++;
  }
  return y[i] + (y[i + 1] - y[i]) * (q - t[i]) / (t[i + 1] - t[i]);
}

// ------------------------------------------------------------------ Welch con DFT diretta

class HrvPsd {
  final List<double> f;
  final List<double> p;
  const HrvPsd(this.f, this.p);
}

/// Welch: finestra di Hann periodica, detrending lineare, densità spettrale monolaterale, come scipy.signal.welch.
HrvPsd hrvWelch(List<double> x, double fs, int nperseg, int noverlap, {int? nfft}) {
  final nf = nfft ?? nperseg;
  final step = nperseg - noverlap;
  final nseg = (x.length - noverlap) ~/ step;
  final nb = nf ~/ 2 + 1;
  final w = [for (var i = 0; i < nperseg; i++) 0.5 - 0.5 * math.cos(2 * math.pi * i / nperseg)];
  var sw = 0.0;
  for (final v in w) {
    sw += v * v;
  }
  final scale = 1.0 / (fs * sw);
  final cs = [for (var i = 0; i < nf; i++) math.cos(2 * math.pi * i / nf)];
  final sn = [for (var i = 0; i < nf; i++) math.sin(2 * math.pi * i / nf)];
  final acc = List<double>.filled(nb, 0);
  for (var s = 0; s < nseg; s++) {
    final seg = x.sublist(s * step, s * step + nperseg);
    // detrend lineare
    final tm = (nperseg - 1) / 2.0;
    final ym = _mean(seg);
    var sxy = 0.0, sxx = 0.0;
    for (var i = 0; i < nperseg; i++) {
      sxy += (i - tm) * (seg[i] - ym);
      sxx += (i - tm) * (i - tm);
    }
    final slope = sxy / sxx;
    final z = [for (var i = 0; i < nperseg; i++) (seg[i] - (ym + slope * (i - tm))) * w[i]];
    for (var k = 0; k < nb; k++) {
      var re = 0.0, im = 0.0;
      for (var i = 0; i < nperseg; i++) {
        final idx = (k * i) % nf;
        re += z[i] * cs[idx];
        im -= z[i] * sn[idx];
      }
      acc[k] += (re * re + im * im) * scale;
    }
  }
  final p = [for (final v in acc) v / nseg];
  if (nf.isEven) {
    for (var k = 1; k < nb - 1; k++) {
      p[k] *= 2;
    }
  } else {
    for (var k = 1; k < nb; k++) {
      p[k] *= 2;
    }
  }
  final f = [for (var k = 0; k < nb; k++) k / (nf * (1.0 / fs))];
  return HrvPsd(f, p);
}

// ------------------------------------------------------------------ find_peaks (come scipy, con distance e prominence)

List<int> hrvFindPeaks(List<double> x, {int? distance, double? prominence}) {
  final n = x.length;
  var peaks = <int>[];
  var i = 1;
  while (i < n - 1) {
    if (x[i - 1] < x[i]) {
      var ahead = i + 1;
      while (ahead < n - 1 && x[ahead] == x[i]) {
        ahead++;
      }
      if (x[ahead] < x[i]) {
        peaks.add((i + ahead - 1) ~/ 2);
        i = ahead;
      }
    }
    i++;
  }
  if (distance != null && peaks.isNotEmpty) {
    final size = peaks.length;
    final keep = List<bool>.filled(size, true);
    final order = List<int>.generate(size, (k) => k)
      ..sort((a, b) {
        final c = x[peaks[a]].compareTo(x[peaks[b]]);
        return c != 0 ? c : a.compareTo(b);
      });
    for (var o = size - 1; o >= 0; o--) {
      final j = order[o];
      if (!keep[j]) continue;
      var k = j - 1;
      while (k >= 0 && peaks[j] - peaks[k] < distance) {
        keep[k] = false;
        k--;
      }
      k = j + 1;
      while (k < size && peaks[k] - peaks[j] < distance) {
        keep[k] = false;
        k++;
      }
    }
    peaks = [for (var k = 0; k < size; k++) if (keep[k]) peaks[k]];
  }
  if (prominence != null) {
    final kept = <int>[];
    for (final p in peaks) {
      var leftMin = x[p], rightMin = x[p];
      var j = p;
      while (j >= 0 && x[j] <= x[p]) {
        if (x[j] < leftMin) leftMin = x[j];
        j--;
      }
      j = p;
      while (j < n && x[j] <= x[p]) {
        if (x[j] < rightMin) rightMin = x[j];
        j++;
      }
      if (x[p] - math.max(leftMin, rightMin) >= prominence) kept.add(p);
    }
    peaks = kept;
  }
  return peaks;
}

// ------------------------------------------------------------------ misure

const Map<String, (double, double)> kHrvBands = {'VLF': (0.003, 0.04), 'LF': (0.04, 0.15), 'HF': (0.15, 0.40)};

double hrvSampEn(List<double> x, {int m = 2, double rFrac = 0.2}) {
  final n = x.length;
  final r = rFrac * hrvStd(x);
  int count(int mm) {
    var c = 0;
    final nt = n - m;
    for (var i = 0; i < nt - 1; i++) {
      for (var j = i + 1; j < nt; j++) {
        var dmax = 0.0;
        for (var k = 0; k < mm; k++) {
          final dd = (x[j + k] - x[i + k]).abs();
          if (dd > dmax) dmax = dd;
        }
        if (dmax <= r) c++;
      }
    }
    return c;
  }

  final b = count(m), a = count(m + 1);
  return a > 0 && b > 0 ? -math.log(a / b) : double.nan;
}

/// Funzione di fluttuazione F(n) della DFA: le scale con F positiva e finita e i valori.
class HrvDfaF {
  final List<int> n;
  final List<double> f;
  const HrvDfaF(this.n, this.f);
}

/// F(n) della DFA alle scale [ns], finestre non sovrapposte, tendenza lineare in ogni finestra.
HrvDfaF hrvDfaF(List<double> rr, List<int> ns) {
  final mu = _mean(rr);
  final y = List<double>.filled(rr.length, 0);
  var acc = 0.0;
  for (var i = 0; i < rr.length; i++) {
    acc += rr[i] - mu;
    y[i] = acc;
  }
  final no = <int>[], fo = <double>[];
  for (final n in ns) {
    final k = y.length ~/ n;
    if (k < 1) continue;
    var tot = 0.0;
    final tm = (n - 1) / 2.0;
    var sxx = 0.0;
    for (var i = 0; i < n; i++) {
      sxx += (i - tm) * (i - tm);
    }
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
    final f = math.sqrt(tot / k);
    if (f > 0 && f.isFinite) {
      no.add(n);
      fo.add(f);
    }
  }
  return HrvDfaF(no, fo);
}

/// Retta ln F = pendenza * ln n + intercetta sui punti di [c]: [pendenza, intercetta]; vuota con meno di tre scale.
List<double> hrvDfaRetta(HrvDfaF c) {
  if (c.n.length < 3) return const [];
  final lx = [for (final n in c.n) math.log(n.toDouble())];
  final ly = [for (final f in c.f) math.log(f)];
  final mx = _mean(lx), my = _mean(ly);
  var sxy = 0.0, sxx = 0.0;
  for (var i = 0; i < lx.length; i++) {
    sxy += (lx[i] - mx) * (ly[i] - my);
    sxx += (lx[i] - mx) * (lx[i] - mx);
  }
  final sl = sxy / sxx;
  return [sl, my - sl * mx];
}

/// Pendenza log-log della funzione di fluttuazione (DFA), con le scale date.
double _dfaSlope(List<double> rr, List<int> ns) {
  final r = hrvDfaRetta(hrvDfaF(rr, ns));
  return r.isEmpty ? double.nan : r[0];
}

/// Le 12 scale della DFA del referto, distribuite in scala logaritmica tra [lo] e [hi].
List<int> hrvDfaScale(int lo, int hi) {
  final set = <int>{};
  for (var i = 0; i < 12; i++) {
    final e = math.log(lo.toDouble()) / math.ln10 + (math.log(hi.toDouble()) / math.ln10 - math.log(lo.toDouble()) / math.ln10) * i / 11;
    set.add(_roundHalfEven(math.pow(10, e).toDouble()));
  }
  return set.toList()..sort();
}

/// DFA della pipeline del referto: 12 scale distribuite in scala logaritmica, finestre non sovrapposte.
double hrvDfa(List<double> rr, int lo, int hi) => _dfaSlope(rr, hrvDfaScale(lo, hi));

int _roundHalfEven(double v) {
  final f = v.floor();
  final d = v - f;
  if (d < 0.5) return f;
  if (d > 0.5) return f + 1;
  return f.isEven ? f : f + 1;
}

(double, double) _bandPower(List<double> fr, List<double> p, double a, double b) {
  var s = 0.0, best = -1.0, bf = double.nan;
  var any = false;
  for (var i = 0; i < fr.length; i++) {
    if (fr[i] >= a && fr[i] < b) {
      any = true;
      s += p[i];
      if (p[i] > best) {
        best = p[i];
        bf = fr[i];
      }
    }
  }
  if (!any) return (double.nan, double.nan);
  return (s * (fr[1] - fr[0]), bf);
}

/// Coerenza a finestre mobili di 64 s (passo 5 s): mediana del rapporto picco/resto.
(double, int) hrvCoherenceWindows(List<double> x, {double fs = kHrvFs}) {
  final nw = (64.0 * fs).toInt(), st = (5.0 * fs).toInt();
  final vals = <double>[];
  for (var i = 0; i + nw <= x.length; i += st) {
    final psd = hrvWelch(x.sublist(i, i + nw), fs, nw, 0, nfft: 2048);
    var fp = double.nan, best = -1.0;
    for (var k = 0; k < psd.f.length; k++) {
      if (psd.f[k] >= 0.04 && psd.f[k] <= 0.26 && psd.p[k] > best) {
        best = psd.p[k];
        fp = psd.f[k];
      }
    }
    var pk = 0.0, tot = 0.0;
    for (var k = 0; k < psd.f.length; k++) {
      if (psd.f[k] >= fp - 0.015 && psd.f[k] <= fp + 0.015) pk += psd.p[k];
      if (psd.f[k] >= 0.0033 && psd.f[k] <= 0.4) tot += psd.p[k];
    }
    if (tot > pk) vals.add(pk / (tot - pk));
  }
  if (vals.isEmpty) return (double.nan, 0);
  return (hrvMedian(vals), vals.length);
}

class HrvResult {
  final Map<String, double> m;
  final Map<String, String> v;
  final List<double> rr, rrRaw, t, tt, x, hrx, fr, p;
  final List<bool> bad;
  final List<int> peaks, troughs;
  const HrvResult({
    required this.m,
    required this.v,
    required this.rr,
    required this.rrRaw,
    required this.t,
    required this.tt,
    required this.x,
    required this.hrx,
    required this.fr,
    required this.p,
    required this.bad,
    required this.peaks,
    required this.troughs,
  });
  double get durata => m['durata_s']!;
  bool isValid(String k) => (v[k] ?? 'valida').startsWith('valida');
}

HrvResult? analyzeHrv(List<double> rrRaw) {
  if (rrRaw.length < 20) return null;
  final bad = hrvDetectArtifacts(rrRaw);
  final rr = hrvCorrect(rrRaw, bad);
  final n = rr.length;
  final t = List<double>.filled(n, 0);
  var cs = 0.0;
  for (var i = 0; i < n; i++) {
    cs += rr[i];
    t[i] = cs / 1000.0;
  }
  final dur = t.last;
  final d = [for (var i = 1; i < n; i++) rr[i] - rr[i - 1]];
  final M = <String, double>{};
  M['n'] = n.toDouble();
  M['durata_s'] = dur;
  final nBad = bad.where((b) => b).length;
  M['artefatti_n'] = nBad.toDouble();
  M['artefatti_%'] = 100.0 * nBad / n;
  final mean = _mean(rr);
  final sorted = [...rr]..sort();
  M['RR_medio'] = mean;
  M['RR_mediano'] = hrvMedian(rr);
  M['RR_min'] = sorted.first;
  M['RR_max'] = sorted.last;
  M['RR_range'] = sorted.last - sorted.first;
  final hr = [for (final r in rr) 60000 / r];
  M['FC_media'] = 60000 / mean;
  M['FC_min'] = hr.reduce(math.min);
  M['FC_max'] = hr.reduce(math.max);
  M['FC_mediana'] = hrvMedian(hr);
  M['FC_Q1'] = hrvPercentile(hr, 25);
  M['FC_Q3'] = hrvPercentile(hr, 75);
  final sdnn = hrvStd(rr);
  var ss = 0.0;
  for (final x in d) {
    ss += x * x;
  }
  final rmssd = math.sqrt(ss / d.length);
  final sdsd = hrvStd(d);
  M['SDNN'] = sdnn;
  M['RMSSD'] = rmssd;
  M['SDSD'] = sdsd;
  M['lnRMSSD'] = math.log(rmssd);
  M['lnSDNN'] = math.log(sdnn);
  M['CVRR_%'] = 100 * sdnn / mean;
  M['RMSSD/SDNN'] = rmssd / sdnn;
  M['NN50'] = d.where((x) => x.abs() > 50).length.toDouble();
  M['pNN50_%'] = 100.0 * d.where((x) => x.abs() > 50).length / d.length;
  M['NN20'] = d.where((x) => x.abs() > 20).length.toDouble();
  M['pNN20_%'] = 100.0 * d.where((x) => x.abs() > 20).length / d.length;
  // Baevsky: classi da 50 ms
  {
    final start = (sorted.first / 50).floor() * 50.0;
    final stop = sorted.last + 100;
    final edges = <double>[];
    for (var k = 0; start + k * 50 < stop; k++) {
      edges.add(start + k * 50);
    }
    final h = List<int>.filled(edges.length - 1, 0);
    for (final r in rr) {
      var b = ((r - start) / 50).floor();
      if (b >= h.length) b = h.length - 1;
      h[b]++;
    }
    var am = 0;
    for (var i = 1; i < h.length; i++) {
      if (h[i] > h[am]) am = i;
    }
    final mo = (edges[am] + 25) / 1000.0;
    final amo = 100.0 * h[am] / n;
    final mx = (sorted.last - sorted.first) / 1000.0;
    final si = mx > 0 ? amo / (2 * mo * mx) : double.nan;
    M['Baevsky_SI'] = si;
    M['Stress_index_(sqrt_SI)'] = math.sqrt(si);
    M['Moda_s'] = mo;
    M['AMo_%'] = amo;
  }
  // Poincaré
  final sd1 = math.sqrt(0.5) * sdsd;
  final sd2 = math.sqrt(math.max(2 * sdnn * sdnn - 0.5 * sdsd * sdsd, 0));
  M['SD1'] = sd1;
  M['SD2'] = sd2;
  M['SD1/SD2'] = sd1 / sd2;
  M['Area_ellisse'] = math.pi * sd1 * sd2;
  final lo = math.min(sd1, sd2), hi = math.max(sd1, sd2);
  M['Eccentricita'] = lo > 0 && hi.isFinite ? math.sqrt(1 - (lo / hi) * (lo / hi)) : double.nan;
  // frequenza
  final nq = ((t.last - t.first) / (1 / kHrvFs)).ceil();
  final tt = [for (var i = 0; i < nq; i++) t.first + i * (1 / kHrvFs)];
  final x = _cubicResample(t, rr, tt);
  final nper = math.min(x.length, 480);
  final psd = hrvWelch(x, kHrvFs, nper, nper ~/ 2);
  final fr = psd.f, p = psd.p;
  final vlf = _bandPower(fr, p, 0.003, 0.04), lf = _bandPower(fr, p, 0.04, 0.15), hf = _bandPower(fr, p, 0.15, 0.40);
  M['VLF_ms2'] = vlf.$1;
  M['VLF_picco_Hz'] = vlf.$2;
  M['LF_ms2'] = lf.$1;
  M['LF_picco_Hz'] = lf.$2;
  M['HF_ms2'] = hf.$1;
  M['HF_picco_Hz'] = hf.$2;
  M['Potenza_tot_LF+HF'] = lf.$1 + hf.$1;
  M['Potenza_tot_VLF+LF+HF'] = vlf.$1 + lf.$1 + hf.$1;
  M['LF_nu_%'] = 100 * lf.$1 / (lf.$1 + hf.$1);
  M['HF_nu_%'] = 100 * hf.$1 / (lf.$1 + hf.$1);
  M['LF/HF'] = lf.$1 / hf.$1;
  M['lnHF'] = math.log(hf.$1);
  M['lnLF'] = math.log(lf.$1);
  var pd = double.nan, best = -1.0;
  for (var i = 0; i < fr.length; i++) {
    if (fr[i] >= 0.04 && fr[i] <= 0.40 && p[i] > best) {
      best = p[i];
      pd = fr[i];
    }
  }
  M['Picco_dominante_Hz'] = pd;
  M['Respiro_stimato_atti/min'] = 60 * pd;
  var fp = double.nan;
  best = -1.0;
  for (var i = 0; i < fr.length; i++) {
    if (fr[i] >= 0.04 && fr[i] <= 0.26 && p[i] > best) {
      best = p[i];
      fp = fr[i];
    }
  }
  var pk = 0.0, tot = 0.0;
  for (var i = 0; i < fr.length; i++) {
    if (fr[i] >= fp - 0.015 && fr[i] <= fp + 0.015) pk += p[i];
    if (fr[i] >= 0.0033 && fr[i] <= 0.4) tot += p[i];
  }
  M['Coerenza_picco_Hz'] = fp;
  M['Coerenza_rapporto'] = pk / (tot - pk);
  final cf = hrvCoherenceWindows(x);
  M['Coerenza_finestre_mediana'] = cf.$1;
  M['Coerenza_finestre_n'] = cf.$2.toDouble();
  // RSA e E/I
  final hrx = [for (final q in x) 60000 / q];
  final cyc = 1 / pd;
  final dist = math.max(2, (0.6 * cyc * kHrvFs).toInt());
  final pks = hrvFindPeaks(hrx, distance: dist, prominence: 1.0);
  final trs = hrvFindPeaks([for (final q in hrx) -q], distance: dist, prominence: 1.0);
  final amps = <double>[];
  for (var i = 0; i + 1 < pks.length; i++) {
    final a = pks[i], b = pks[i + 1];
    int? tr;
    for (final q in trs) {
      if (q > a && q < b) {
        tr = q;
        break;
      }
    }
    if (tr != null) amps.add((hrx[a] + hrx[b]) / 2 - hrx[tr]);
  }
  M['RSA_cicli_n'] = amps.length.toDouble();
  M['RSA_ampiezza_bpm'] = amps.isEmpty ? double.nan : _mean(amps);
  M['RSA_ampiezza_sd'] = amps.length > 1 ? hrvStd(amps) : double.nan;
  if (pks.length > 1) {
    final dd = [for (var i = 1; i < pks.length; i++) tt[pks[i]] - tt[pks[i - 1]]];
    M['Durata_ciclo_s'] = _mean(dd);
    M['Cicli_respiro_min_(da_tacogramma)'] = 60 / M['Durata_ciclo_s']!;
  } else {
    M['Durata_ciclo_s'] = double.nan;
    M['Cicli_respiro_min_(da_tacogramma)'] = double.nan;
  }
  final pk2 = hrvFindPeaks(x, distance: dist, prominence: 10);
  final tr2 = hrvFindPeaks([for (final q in x) -q], distance: dist, prominence: 10);
  final ei = <double>[];
  for (final a in pk2) {
    int? nx;
    for (final q in tr2) {
      if (q > a) {
        nx = q;
        break;
      }
    }
    if (nx != null) ei.add(x[a] / x[nx]);
  }
  M['E/I_ratio'] = ei.isEmpty ? double.nan : _mean(ei);
  // non lineari
  M['SampEn_(m2,r0.2)'] = hrvSampEn(rr.length < 800 ? rr : rr.sublist(0, 800));
  M['DFA_alfa1_(4-16)'] = hrvDfa(rr, 4, 16);
  M['DFA_alfa2_(16-64)'] = hrvDfa(rr, 16, 64);
  // metà
  final h1 = rr.sublist(0, n ~/ 2), h2 = rr.sublist(n ~/ 2);
  double rm(List<double> h) {
    var s = 0.0;
    for (var i = 1; i < h.length; i++) {
      s += (h[i] - h[i - 1]) * (h[i] - h[i - 1]);
    }
    return math.sqrt(s / (h.length - 1));
  }

  M['RMSSD_1a_meta'] = rm(h1);
  M['RMSSD_2a_meta'] = rm(h2);
  M['FC_1a_meta'] = 60000 / _mean(h1);
  M['FC_2a_meta'] = 60000 / _mean(h2);
  return HrvResult(
    m: M,
    v: hrvValidity(M),
    rr: rr,
    rrRaw: rrRaw,
    t: t,
    tt: tt,
    x: x,
    hrx: hrx,
    fr: fr,
    p: p,
    bad: bad,
    peaks: pks,
    troughs: trs,
  );
}

/// Validità per durata (Task Force 1996 e scelte del progetto).
Map<String, String> hrvValidity(Map<String, double> M) {
  final dur = M['durata_s']!, n = M['n']!;
  final V = <String, String>{};
  void need(List<String> keys, double minSec) {
    for (final k in keys) {
      V[k] = dur >= minSec ? 'valida' : 'non valida (servono >= ${minSec.round()} s)';
    }
  }

  need(['RR_medio', 'RR_mediano', 'FC_media', 'FC_mediana', 'FC_Q1', 'FC_Q3', 'FC_min', 'FC_max', 'RR_min', 'RR_max', 'RR_range'], 30);
  need(['RMSSD', 'lnRMSSD', 'SDSD', 'SD1', 'pNN50_%', 'pNN20_%', 'NN50', 'NN20', 'HF_ms2', 'HF_picco_Hz', 'HF_nu_%', 'lnHF'], 60);
  need([
    'LF_ms2', 'LF_picco_Hz', 'LF_nu_%', 'LF/HF', 'lnLF', 'Potenza_tot_LF+HF', 'Picco_dominante_Hz', 'Respiro_stimato_atti/min',
    'Baevsky_SI', 'Stress_index_(sqrt_SI)', 'Coerenza_rapporto', 'Coerenza_picco_Hz'
  ], 120);
  need(['Coerenza_finestre_mediana', 'Coerenza_finestre_n'], 100);
  need(['SDNN', 'lnSDNN', 'CVRR_%', 'SD2', 'SD1/SD2', 'Eccentricita', 'Area_ellisse', 'RMSSD/SDNN'], 120);
  need(['VLF_ms2', 'VLF_picco_Hz', 'Potenza_tot_VLF+LF+HF'], 300);
  V['SampEn_(m2,r0.2)'] = n >= 200 ? 'valida' : 'indicativa (servono >= 200 battiti)';
  for (final k in ['DFA_alfa1_(4-16)', 'DFA_alfa2_(16-64)']) {
    V[k] = n >= 1000 ? 'valida' : 'indicativa (letteratura: ~1000 battiti)';
  }
  for (final k in ['RSA_ampiezza_bpm', 'RSA_ampiezza_sd', 'E/I_ratio']) {
    V[k] = 'valida solo con respiro guidato';
  }
  return V;
}

// ------------------------------------------------------------------ spettrogramma

class HrvSpectrogram {
  final List<double> f; // Hz, fino a 0,5
  final List<double> t; // secondi (centro della finestra, dall'inizio del tacogramma ricampionato)
  final List<List<double>> s; // s[i][j]: frequenza i, finestra j (densità spettrale, ms²/Hz)
  const HrvSpectrogram(this.f, this.t, this.s);
}

/// Come scipy.signal.spectrogram(x - media, fs, window='hann', nperseg, noverlap, scaling='density', detrend='constant'), limitato a 0-0,5 Hz.
HrvSpectrogram hrvSpectrogram(List<double> x, double fs, int nperseg, int noverlap) {
  final step = nperseg - noverlap;
  final nseg = (x.length - noverlap) ~/ step;
  final mu = _mean(x);
  final w = [for (var i = 0; i < nperseg; i++) 0.5 - 0.5 * math.cos(2 * math.pi * i / nperseg)];
  var sw = 0.0;
  for (final v in w) {
    sw += v * v;
  }
  final scale = 1.0 / (fs * sw);
  final kmax = (0.5 * nperseg / fs).floor();
  final cs = [for (var i = 0; i < nperseg; i++) math.cos(2 * math.pi * i / nperseg)];
  final sn = [for (var i = 0; i < nperseg; i++) math.sin(2 * math.pi * i / nperseg)];
  final nyq = nperseg.isEven ? nperseg ~/ 2 : -1;
  final f = [for (var k = 0; k <= kmax; k++) k * fs / nperseg];
  final s = List.generate(kmax + 1, (_) => List<double>.filled(nseg, 0));
  final t = [for (var j = 0; j < nseg; j++) (nperseg / 2 + j * step) / fs];
  for (var j = 0; j < nseg; j++) {
    final seg = [for (var i = 0; i < nperseg; i++) x[j * step + i] - mu];
    final sm = _mean(seg);
    final z = [for (var i = 0; i < nperseg; i++) (seg[i] - sm) * w[i]];
    for (var k = 0; k <= kmax; k++) {
      var re = 0.0, im = 0.0;
      for (var i = 0; i < nperseg; i++) {
        final idx = (k * i) % nperseg;
        re += z[i] * cs[idx];
        im -= z[i] * sn[idx];
      }
      var v = (re * re + im * im) * scale;
      if (k != 0 && k != nyq) v *= 2;
      s[k][j] = v;
    }
  }
  return HrvSpectrogram(f, t, s);
}

// ------------------------------------------------------------------ densità (KDE gaussiana, banda di Scott come scipy.stats.gaussian_kde)

/// Densità di probabilità stimata nei punti [xs].
List<double> hrvKde1(List<double> data, List<double> xs) {
  final n = data.length;
  final bw = hrvStd(data) * math.pow(n, -0.2);
  final k = 1.0 / (n * bw * math.sqrt(2 * math.pi));
  return [
    for (final x in xs)
      () {
        var s = 0.0;
        for (final d in data) {
          final z = (x - d) / bw;
          s += math.exp(-0.5 * z * z);
        }
        return s * k;
      }()
  ];
}

/// Densità 2D di (x, y) su una griglia ng×ng tra lo e hi su entrambi gli assi: z[iy][ix].
List<List<double>> hrvKde2(List<double> x, List<double> y, double lo, double hi, int ng) {
  final n = x.length;
  final mx = _mean(x), my = _mean(y);
  var sxx = 0.0, syy = 0.0, sxy = 0.0;
  for (var i = 0; i < n; i++) {
    sxx += (x[i] - mx) * (x[i] - mx);
    syy += (y[i] - my) * (y[i] - my);
    sxy += (x[i] - mx) * (y[i] - my);
  }
  final f2 = math.pow(n, -2 / 6).toDouble(); // (n^(-1/6))^2
  final a = sxx / (n - 1) * f2, b = sxy / (n - 1) * f2, d = syy / (n - 1) * f2;
  final det = a * d - b * b;
  final norm = 1.0 / (n * 2 * math.pi * math.sqrt(det));
  final ia = d / det, ib = -b / det, id = a / det;
  final g = [for (var i = 0; i < ng; i++) lo + (hi - lo) * i / (ng - 1)];
  return [
    for (final gy in g)
      [
        for (final gx in g)
          () {
            var s = 0.0;
            for (var i = 0; i < n; i++) {
              final u = gx - x[i], v = gy - y[i];
              s += math.exp(-0.5 * (ia * u * u + 2 * ib * u * v + id * v * v));
            }
            return s * norm;
          }()
      ]
  ];
}
