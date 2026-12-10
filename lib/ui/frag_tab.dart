import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/hrv.dart';
import '../core/hrv_frag.dart';
import 'theme.dart';

const Color _cCorti = Color(0xFFE8863A);
const Color _cLunghi = Color(0xFF5AB0FF);
const Color _cLinea = Color(0xFFD65DB1);
const Color _cGrid = Color(0x339FB3C8);

String _d1(double v) => v.toStringAsFixed(1);

/// Esito della frammentazione per una registrazione ECG lunga (circa 20 minuti, respiro libero).
class FragView extends StatefulWidget {
  /// Intervalli RR in millisecondi, come ricavati dall'ECG.
  final List<double> rr;
  const FragView({super.key, required this.rr});

  @override
  State<FragView> createState() => _FragViewState();
}

class _FragViewState extends State<FragView> {
  HrvResult? _a;
  HrvFrag? _fr;
  List<(double, double)> _serie = const []; // (minuto, PIP %) su finestre mobili

  static const int _finestra = 300;
  static const int _passo = 60;

  @override
  void initState() {
    super.initState();
    _calcola();
  }

  @override
  void didUpdateWidget(covariant FragView old) {
    super.didUpdateWidget(old);
    if (!identical(old.rr, widget.rr)) _calcola();
  }

  void _calcola() {
    final a = analyzeHrv(widget.rr);
    _a = a;
    _fr = a == null ? null : hrvFragmentation(a.rr, a.bad);
    _serie = (a == null || _fr == null) ? const [] : _finestre(a);
  }

  List<(double, double)> _finestre(HrvResult a) {
    final out = <(double, double)>[];
    final n = a.rr.length;
    if (n < 2 * _finestra) return out;
    for (var i0 = 0; i0 + _finestra <= n; i0 += _passo) {
      final r = hrvFragmentation(a.rr.sublist(i0, i0 + _finestra), a.bad.sublist(i0, i0 + _finestra), ic: false);
      if (r == null) continue;
      final tc = (a.t[i0] + a.t[i0 + _finestra - 1]) / 2 / 60.0;
      out.add((tc, r.pip));
    }
    return out;
  }

  Widget _tile(String title, String value, String sub, TextTheme tt) {
    return Container(
      width: 150 * kLabelScale,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(border: Border.all(color: _cGrid), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: tt.bodySmall),
        const SizedBox(height: 2),
        Text(value, style: tt.titleMedium),
        if (sub.isNotEmpty) Text(sub, style: tt.bodySmall),
      ]),
    );
  }

  Widget _chart(String title, String sub, double height, CustomPainter painter, TextTheme tt) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: tt.titleSmall),
        if (sub.isNotEmpty) Text(sub, style: tt.bodySmall),
        const SizedBox(height: 6),
        SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: painter)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final a = _a, fr = _fr;
    if (a == null || fr == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text('Frammentazione non calcolabile: servono almeno $kFragMinBeats battiti validi.', style: tt.bodyMedium),
      );
    }
    final nBad = a.bad.where((b) => b).length;
    final incrementi = fr.incrementi == 0 ? 1 : fr.incrementi;
    final pct = [
      for (var k = 0; k < 8; k++) 100.0 * fr.istogramma[k] * (k + 1) / incrementi,
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Frammentazione della frequenza cardiaca', style: tt.titleMedium),
          const SizedBox(height: 2),
          Text('${a.rr.length} battiti · $nBad corretti', style: tt.bodySmall),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _tile('PIP', '${_d1(fr.pip)} %', 'IC 95 % ${_d1(fr.pipLo)}-${_d1(fr.pipHi)}\n${fr.inflessioni} su ${fr.punti} punti', tt),
            _tile('PSS', '${_d1(fr.pss)} %', 'incrementi in tratti corti\n${fr.segmenti} tratti', tt),
          ]),
          _chart(
            'Lunghezza dei tratti',
            'Quota degli incrementi per lunghezza del tratto di salita o discesa continua. In arancio i tratti corti (meno di 3).',
            190 * kLabelScale,
            _SegPainter(pct, _cCorti, _cLunghi, cs.onSurface, _cGrid),
            tt,
          ),
          _chart(
            'Autocorrelazione delle inflessioni',
            'Correlazione della serie dei punti di inflessione con sé stessa a 1-$kFragAcfRitardi battiti di distanza. Le linee tratteggiate sono ±1.96/√n, valide solo se i punti fossero indipendenti.',
            170 * kLabelScale,
            _AcfPainter(fr.acf, 1.96 / math.sqrt(fr.punti), _cLunghi, cs.onSurface, _cGrid),
            tt,
          ),
          if (_serie.length >= 2)
            _chart(
              'PIP nel tempo',
              'Finestre mobili di $_finestra battiti. La linea sottile è il valore dell\'intera registrazione.',
              170 * kLabelScale,
              _PipPainter(_serie, fr.pip, _cLinea, cs.onSurface, _cGrid),
              tt,
            ),
        ]),
      ),
    );
  }
}

void _testo(Canvas c, String s, Offset o, Color col, {double size = 11, bool destra = false, bool centro = false}) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: TextStyle(color: col, fontSize: size * kLabelScale)),
    textDirection: TextDirection.ltr,
  )..layout();
  var x = o.dx;
  if (destra) x -= tp.width;
  if (centro) x -= tp.width / 2;
  tp.paint(c, Offset(x, o.dy - tp.height / 2));
}

class _SegPainter extends CustomPainter {
  final List<double> pct;
  final Color corti, lunghi, testo, grid;
  const _SegPainter(this.pct, this.corti, this.lunghi, this.testo, this.grid);

  @override
  void paint(Canvas canvas, Size size) {
    final left = 36.0 * kLabelScale, right = 6.0, top = 8.0, bottom = 22.0 * kLabelScale;
    final w = size.width - left - right, h = size.height - top - bottom;
    var mx = 10.0;
    for (final v in pct) {
      if (v > mx) mx = v;
    }
    final ymax = (mx / 10).ceil() * 10.0;
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final v = ymax * i / 2;
      final y = top + h * (1 - v / ymax);
      canvas.drawLine(Offset(left, y), Offset(left + w, y), line);
      _testo(canvas, '${v.round()} %', Offset(left - 4, y), testo, destra: true);
    }
    final n = pct.length;
    final bw = w / n;
    for (var k = 0; k < n; k++) {
      final bh = h * pct[k] / ymax;
      final r = Rect.fromLTWH(left + k * bw + bw * 0.15, top + h - bh, bw * 0.7, bh);
      canvas.drawRect(r, Paint()..color = k < 2 ? corti : lunghi);
      _testo(canvas, k == n - 1 ? '${k + 1}+' : '${k + 1}', Offset(left + k * bw + bw / 2, top + h + 11 * kLabelScale), testo, centro: true);
    }
  }

  @override
  bool shouldRepaint(covariant _SegPainter o) => o.pct != pct;
}

class _PipPainter extends CustomPainter {
  final List<(double, double)> serie;
  final double media;
  final Color linea, testo, grid;
  const _PipPainter(this.serie, this.media, this.linea, this.testo, this.grid);

  @override
  void paint(Canvas canvas, Size size) {
    final left = 40.0 * kLabelScale, right = 8.0, top = 8.0, bottom = 22.0 * kLabelScale;
    final w = size.width - left - right, h = size.height - top - bottom;
    var lo = media, hi = media;
    for (final (_, v) in serie) {
      lo = math.min(lo, v);
      hi = math.max(hi, v);
    }
    lo = (((lo - 3) / 5).floor() * 5.0).clamp(0.0, 100.0).toDouble();
    hi = (((hi + 3) / 5).ceil() * 5.0).clamp(0.0, 100.0).toDouble();
    if (hi - lo < 10) hi = lo + 10;
    final t0 = serie.first.$1, t1 = serie.last.$1;
    final span = t1 > t0 ? t1 - t0 : 1.0;
    double px(double t) => left + w * (t - t0) / span;
    double py(double v) => top + h * (1 - (v - lo) / (hi - lo));
    final gl = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final v = lo + (hi - lo) * i / 2;
      canvas.drawLine(Offset(left, py(v)), Offset(left + w, py(v)), gl);
      _testo(canvas, '${v.round()} %', Offset(left - 4, py(v)), testo, destra: true);
    }
    final ref = Paint()
      ..color = testo.withAlpha(110)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(left, py(media)), Offset(left + w, py(media)), ref);
    final path = Path();
    for (var i = 0; i < serie.length; i++) {
      final o = Offset(px(serie[i].$1), py(serie[i].$2));
      if (i == 0) {
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = linea
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final step = span > 12 ? 5.0 : (span > 5 ? 2.0 : 1.0);
    var m = (t0 / step).ceil() * step;
    while (m <= t1) {
      _testo(canvas, '${m.round()}', Offset(px(m), top + h + 11 * kLabelScale), testo, centro: true);
      m += step;
    }
    _testo(canvas, 'min', Offset(left + w, top + h + 11 * kLabelScale), testo, destra: true, size: 10);
  }

  @override
  bool shouldRepaint(covariant _PipPainter o) => o.serie != serie || o.media != media;
}

class _AcfPainter extends CustomPainter {
  final List<double> rho;
  final double banda;
  final Color barra, testo, grid;
  const _AcfPainter(this.rho, this.banda, this.barra, this.testo, this.grid);

  @override
  void paint(Canvas canvas, Size size) {
    final left = 40.0 * kLabelScale, right = 6.0, top = 8.0, bottom = 22.0 * kLabelScale;
    final w = size.width - left - right, h = size.height - top - bottom;
    var mx = banda;
    for (final v in rho) {
      if (v.abs() > mx) mx = v.abs();
    }
    final lim = (mx * 1.15 * 20).ceil() / 20.0; // multiplo di 0.05
    double py(double v) => top + h * (1 - (v + lim) / (2 * lim));
    final gl = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final v in [-lim, 0.0, lim]) {
      canvas.drawLine(Offset(left, py(v)), Offset(left + w, py(v)), gl);
      _testo(canvas, v.toStringAsFixed(2), Offset(left - 4, py(v)), testo, destra: true);
    }
    final dash = Paint()
      ..color = testo.withAlpha(140)
      ..strokeWidth = 1.2;
    for (final sg in [-1.0, 1.0]) {
      final y = py(sg * banda);
      for (var x = left; x < left + w; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, left + w), y), dash);
      }
    }
    final n = rho.length;
    final bw = w / n;
    for (var k = 0; k < n; k++) {
      final x = left + k * bw + bw * 0.2;
      final y0 = py(0), y1 = py(rho[k]);
      canvas.drawRect(Rect.fromLTRB(x, math.min(y0, y1), x + bw * 0.6, math.max(y0, y1)), Paint()..color = barra);
      if ((k + 1) % 5 == 0 || k == 0) {
        _testo(canvas, '${k + 1}', Offset(left + k * bw + bw / 2, top + h + 11 * kLabelScale), testo, centro: true);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AcfPainter o) => o.rho != rho || o.banda != banda;
}
