import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/hrv.dart' show hrvKde1, hrvKde2, hrvStd;
import 'theme.dart';

/// Grafico di Poincaré condiviso da scheda HRV e scheda Glicemia: densità, punti, ellisse con i due assi e
/// distribuzioni marginali (istogramma e densità) sopra e a destra.

const Color _pcGrid = Color(0x339FB3C8);
const Color _pcLine = Color(0xFF9FB3C8);
const Color _pcEllipse = Color(0xFFFFD83D);
const Color _pcAxisA = Color(0xFFFF6B5E);
const Color _pcAxisB = Color(0xFFE056C0);
const Color _pcBlue = Color(0xFF3E8EDE);

class PoincareData {
  final double lo, hi, zmax;
  final List<List<double>> z;
  final List<double> kx, ky, hx, hy;
  final double xmin, xmax, ymin, ymax;
  const PoincareData(this.lo, this.hi, this.zmax, this.z, this.kx, this.ky, this.hx, this.hy, this.xmin, this.xmax, this.ymin, this.ymax);
}

/// Semiassi a e b dell'ellisse (come disegnati), centro e angolo dell'asse maggiore (rad).
class PoincareEllipse {
  final double mx, my, a, b, theta;
  final String labelA, labelB, legendA, legendB;
  const PoincareEllipse(this.mx, this.my, this.a, this.b, this.theta, this.labelA, this.labelB, this.legendA, this.legendB);
}

PoincareData? buildPoincareData(List<double> x, List<double> y, double lo, double hi) {
  final n = math.min(x.length, y.length);
  if (n < 30 || !(hi > lo)) return null;
  final stride = math.max(1, (n / 1500).ceil());
  final xs = <double>[], ys = <double>[];
  for (var i = 0; i < n; i += stride) {
    xs.add(x[i]);
    ys.add(y[i]);
  }
  if (!(hrvStd(xs) > 0) || !(hrvStd(ys) > 0)) return null;
  final z = hrvKde2(xs, ys, lo, hi, 40);
  var zmax = 0.0;
  for (final row in z) {
    for (final v in row) {
      zmax = math.max(zmax, v);
    }
  }
  final g = [for (var i = 0; i < 100; i++) lo + (hi - lo) * i / 99];
  var xmn = 1e300, xmx = -1e300, ymn = 1e300, ymx = -1e300;
  for (var i = 0; i < n; i++) {
    xmn = math.min(xmn, x[i]);
    xmx = math.max(xmx, x[i]);
    ymn = math.min(ymn, y[i]);
    ymx = math.max(ymx, y[i]);
  }
  List<double> hist(List<double> d, int cnt, double mn, double mx) {
    final c = List<double>.filled(18, 0);
    final w = (mx - mn) / 18;
    for (var i = 0; i < cnt; i++) {
      var k = ((d[i] - mn) / w).floor();
      if (k >= 18) k = 17;
      if (k < 0) k = 0;
      c[k]++;
    }
    return [for (final v in c) v / (cnt * w)];
  }

  return PoincareData(lo, hi, zmax, z, hrvKde1(xs, g), hrvKde1(ys, g), hist(x, n, xmn, xmx), hist(y, n, ymn, ymx), xmn, xmx, ymn, ymx);
}

List<double> _niceTicks(double lo, double hi, int n) {
  final span = hi - lo;
  if (!(span > 0)) return [lo];
  final raw = span / n;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final f = raw / mag;
  final step = (f <= 1 ? 1 : (f <= 2 ? 2 : (f <= 5 ? 5 : 10))) * mag;
  final out = <double>[];
  for (var v = (lo / step).ceil() * step; v <= hi + step * 1e-6; v += step) {
    out.add(v);
  }
  return out;
}

String _fmt(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1).replaceAll('.', ',');

void _text(Canvas c, String s, Offset o, {double size = 9, Color color = _pcLine, bool right = false, bool center = false}) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: TextStyle(color: color, fontSize: size * kLabelScale)),
    textDirection: TextDirection.ltr,
  )..layout();
  var dx = o.dx;
  if (right) dx -= tp.width;
  if (center) dx -= tp.width / 2;
  tp.paint(c, Offset(dx, o.dy - tp.height / 2));
}

class PoincarePainter extends CustomPainter {
  final List<double> x, y; // coppie (RR(n), RR(n+1)) o (g(t), g(t+5))
  final PoincareData? data;
  final PoincareEllipse? ellipse;
  final Color dot;
  final double lo, hi;
  final double dotRadius;
  final String axisLabel;
  PoincarePainter({
    required this.x,
    required this.y,
    required this.data,
    required this.ellipse,
    required this.dot,
    required this.lo,
    required this.hi,
    required this.axisLabel,
    this.dotRadius = 1.8,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (x.isEmpty || !(hi > lo)) return;
    const mg = 34.0; // spessore dei grafici marginali
    final ml = 40 * kLabelScale;
    final side = math.min(size.width - ml - 8 - mg, size.height - 6 - mg - 24 * kLabelScale);
    if (side < 60) return;
    final left = ml, top = 6 + mg;
    final right = left + side, bottom = top + side;
    double px(double v) => left + (v - lo) / (hi - lo) * side;
    double py(double v) => top + (1 - (v - lo) / (hi - lo)) * side;

    final grid = Paint()
      ..color = _pcGrid
      ..strokeWidth = 0.6;
    for (final t in _niceTicks(lo, hi, 5)) {
      if (t < lo || t > hi) continue;
      canvas.drawLine(Offset(px(t), top), Offset(px(t), bottom), grid);
      canvas.drawLine(Offset(left, py(t)), Offset(right, py(t)), grid);
      _text(canvas, _fmt(t), Offset(px(t), bottom + 10 * kLabelScale), center: true);
      _text(canvas, _fmt(t), Offset(left - 4, py(t)), right: true);
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(left, top, right, bottom));
    final dd = data;
    if (dd != null && dd.zmax > 0) {
      final ng = dd.z.length;
      final cs = (hi - lo) / (ng - 1);
      for (var iy = 0; iy < ng; iy++) {
        final gy = lo + cs * iy;
        for (var ix = 0; ix < ng; ix++) {
          final lv = (dd.z[iy][ix] / dd.zmax * 8).floor().clamp(0, 8).toInt();
          if (lv == 0) continue;
          final gx = lo + cs * ix;
          canvas.drawRect(
            Rect.fromLTRB(px(gx - cs / 2), py(gy + cs / 2), px(gx + cs / 2) + 0.6, py(gy - cs / 2) + 0.6),
            Paint()..color = Color.fromARGB(25 + lv * 20, 33, 113, 181),
          );
        }
      }
    }
    // identità tratteggiata
    final idl = Paint()
      ..color = _pcLine
      ..strokeWidth = 0.9;
    final diag = math.sqrt(2) * side;
    for (var t = 0.0; t < diag; t += 10) {
      final a = t / math.sqrt(2), b = math.min(t + 5, diag) / math.sqrt(2);
      canvas.drawLine(Offset(left + a, bottom - a), Offset(left + b, bottom - b), idl);
    }
    final dp = Paint()..color = dot;
    for (var i = 0; i < x.length; i++) {
      canvas.drawCircle(Offset(px(x[i]), py(y[i])), dotRadius, dp);
    }
    final e = ellipse;
    if (e != null) {
      final ca = math.cos(e.theta), sa = math.sin(e.theta);
      final path = Path();
      for (var i = 0; i <= 90; i++) {
        final t = i / 90 * 2 * math.pi;
        final ex = e.a * math.cos(t), ey = e.b * math.sin(t);
        final o = Offset(px(e.mx + ex * ca - ey * sa), py(e.my + ex * sa + ey * ca));
        if (i == 0) {
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = _pcEllipse,
      );
      Paint axp(Color c) => Paint()
        ..color = c
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(px(e.mx - e.a * ca), py(e.my - e.a * sa)), Offset(px(e.mx + e.a * ca), py(e.my + e.a * sa)), axp(_pcAxisA));
      canvas.drawLine(Offset(px(e.mx + e.b * sa), py(e.my - e.b * ca)), Offset(px(e.mx - e.b * sa), py(e.my + e.b * ca)), axp(_pcAxisB));
    }
    canvas.restore();
    if (e != null) {
      final ca = math.cos(e.theta), sa = math.sin(e.theta);
      _text(canvas, e.labelA, Offset(px(e.mx + e.a * ca) + 8, py(e.my + e.a * sa) - 8), center: true, size: 10, color: _pcAxisA);
      _text(canvas, e.labelB, Offset(px(e.mx - e.b * sa) + 10, py(e.my + e.b * ca)), center: true, size: 10, color: _pcAxisB);
      canvas.drawRect(Rect.fromLTWH(left + 6, top + 6, 8, 8), Paint()..color = _pcAxisA);
      _text(canvas, e.legendA, Offset(left + 18, top + 10), size: 9);
      canvas.drawRect(Rect.fromLTWH(left + 6, top + 6 + 14 * kLabelScale, 8, 8), Paint()..color = _pcAxisB);
      _text(canvas, e.legendB, Offset(left + 18, top + 10 + 14 * kLabelScale), size: 9);
    }
    // distribuzioni marginali
    if (dd != null) {
      final bar = Paint()..color = const Color(0x593E8EDE);
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = _pcBlue;
      var sx = 0.0, sy = 0.0;
      for (final v in [...dd.hx, ...dd.kx]) {
        sx = math.max(sx, v);
      }
      for (final v in [...dd.hy, ...dd.ky]) {
        sy = math.max(sy, v);
      }
      const mh = mg - 4;
      if (sx > 0) {
        final w = (dd.xmax - dd.xmin) / 18;
        for (var i = 0; i < 18; i++) {
          final h = dd.hx[i] / sx * mh;
          canvas.drawRect(Rect.fromLTRB(px(dd.xmin + i * w) + 0.5, top - 2 - h, px(dd.xmin + (i + 1) * w) - 0.5, top - 2), bar);
        }
        final path = Path();
        for (var i = 0; i < dd.kx.length; i++) {
          final o = Offset(px(lo + (hi - lo) * i / (dd.kx.length - 1)), top - 2 - dd.kx[i] / sx * mh);
          if (i == 0) {
            path.moveTo(o.dx, o.dy);
          } else {
            path.lineTo(o.dx, o.dy);
          }
        }
        canvas.drawPath(path, line);
      }
      if (sy > 0) {
        final w = (dd.ymax - dd.ymin) / 18;
        for (var i = 0; i < 18; i++) {
          final h = dd.hy[i] / sy * mh;
          canvas.drawRect(Rect.fromLTRB(right + 2, py(dd.ymin + (i + 1) * w) + 0.5, right + 2 + h, py(dd.ymin + i * w) - 0.5), bar);
        }
        final path = Path();
        for (var i = 0; i < dd.ky.length; i++) {
          final o = Offset(right + 2 + dd.ky[i] / sy * mh, py(lo + (hi - lo) * i / (dd.ky.length - 1)));
          if (i == 0) {
            path.moveTo(o.dx, o.dy);
          } else {
            path.lineTo(o.dx, o.dy);
          }
        }
        canvas.drawPath(path, line);
      }
    }
    _text(canvas, axisLabel, Offset(left + side / 2, bottom + 22 * kLabelScale), center: true);
  }

  @override
  bool shouldRepaint(covariant PoincarePainter old) => old.x != x || old.y != y || old.data != data || old.ellipse != ellipse;
}
