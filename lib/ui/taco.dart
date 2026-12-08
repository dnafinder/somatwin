import 'package:flutter/material.dart';

/// Tacogramma: intervallo RR (ms) contro il tempo, ricavato sommando gli RR.
/// Gli intervalli fuori da 400-1500 ms non si disegnano e interrompono la linea.
/// [marcatori] sono secondi dall'inizio (linee verticali sottili), con [etichette] opzionali in alto.
class TacoView extends StatelessWidget {
  final List<double> rrMs;
  final List<double> marcatori;
  final List<String> etichette;
  final double height;
  const TacoView({
    super.key,
    required this.rrMs,
    this.marcatori = const [],
    this.etichette = const [],
    this.height = 200,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _TacoPainter(rrMs, marcatori, etichette, cs.primary, cs.onSurface, cs.outlineVariant)),
    );
  }
}

class _TacoPainter extends CustomPainter {
  final List<double> rr;
  final List<double> marcatori;
  final List<String> etichette;
  final Color line;
  final Color ink;
  final Color grid;
  _TacoPainter(this.rr, this.marcatori, this.etichette, this.line, this.ink, this.grid);

  void _txt(Canvas c, String t, double x, double y, {double fs = 10, bool center = true}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: ink, fontSize: fs)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(center ? x - tp.width / 2 : x, y));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (rr.length < 3) return;
    const padL = 38.0, padR = 8.0, padT = 16.0, padB = 22.0;
    final w = size.width - padL - padR;
    final h = size.height - padT - padB;
    if (w <= 0 || h <= 0) return;
    final tt = <double>[];
    var c = 0.0;
    for (final v in rr) {
      c += v / 1000;
      tt.add(c);
    }
    final tot = c;
    var lo = double.infinity, hi = -double.infinity;
    for (final v in rr) {
      if (v > 400 && v < 1500) {
        if (v < lo) lo = v;
        if (v > hi) hi = v;
      }
    }
    if (!lo.isFinite || hi - lo < 1) return;
    final pad = (hi - lo) * 0.08;
    lo -= pad;
    hi += pad;
    double xp(double t) => padL + t / tot * w;
    double yp(double v) => padT + (1 - (v - lo) / (hi - lo)) * h;

    final gp = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(padL, padT + h), Offset(padL + w, padT + h), gp);
    canvas.drawLine(Offset(padL, padT), Offset(padL, padT + h), gp);
    _txt(canvas, hi.round().toString(), padL - 4, padT - 6, center: false);
    _txt(canvas, lo.round().toString(), padL - 4, padT + h - 6, center: false);
    _txt(canvas, 'ms', 2, padT + h / 2 - 6, center: false);
    final passo = tot > 600 ? 120.0 : (tot > 240 ? 60.0 : 30.0);
    for (var t = 0.0; t <= tot; t += passo) {
      canvas.drawLine(Offset(xp(t), padT + h), Offset(xp(t), padT + h + 3), gp);
      _txt(canvas, '${(t / 60).toStringAsFixed(t % 60 == 0 ? 0 : 1)} min', xp(t), padT + h + 5);
    }
    final mp = Paint()
      ..color = grid
      ..strokeWidth = 0.8;
    for (var i = 0; i < marcatori.length; i++) {
      final t = marcatori[i];
      if (t < 0 || t > tot) continue;
      canvas.drawLine(Offset(xp(t), padT), Offset(xp(t), padT + h), mp);
      if (i < etichette.length && etichette[i].isNotEmpty) _txt(canvas, etichette[i], xp(t) + 2, 0, center: false);
    }
    final path = Path();
    var aperto = false;
    for (var i = 0; i < rr.length; i++) {
      final v = rr[i];
      if (!(v > 400 && v < 1500)) {
        aperto = false;
        continue;
      }
      final p = Offset(xp(tt[i]), yp(v));
      if (!aperto) {
        path.moveTo(p.dx, p.dy);
        aperto = true;
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _TacoPainter old) => old.rr != rr || old.marcatori != marcatori;
}
