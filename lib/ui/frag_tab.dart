import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/hrv.dart';
import '../core/hrv_frag.dart';
import '../core/hrv_import.dart';
import 'theme.dart';

const Color _cCorti = Color(0xFFE8863A);
const Color _cLunghi = Color(0xFF5AB0FF);
const Color _cLinea = Color(0xFFD65DB1);
const Color _cGrid = Color(0x339FB3C8);

String _due(int n) => n.toString().padLeft(2, '0');
String _data(DateTime? d) => d == null ? 'ora non nota' : '${_due(d.day)}/${_due(d.month)}/${d.year} ${_due(d.hour)}:${_due(d.minute)}';
String _durata(double s) => '${s.floor() ~/ 60} min ${_due(s.round() % 60)} s';

/// Frammentazione della frequenza cardiaca: lettura a parte, di circa 20 minuti, da file RR.
class FragTab extends StatefulWidget {
  const FragTab({super.key});

  @override
  State<FragTab> createState() => _FragTabState();
}

class _FragTabState extends State<FragTab> with AutomaticKeepAliveClientMixin {
  HrvReading? _rd;
  HrvResult? _a;
  HrvFrag? _fr;
  List<(double, double)> _serie = const []; // (minuto, PIP %) su finestre mobili
  bool _busy = false;

  static const int _finestra = 300;
  static const int _passo = 60;

  @override
  bool get wantKeepAlive => true;

  void _say(String m) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<HrvReading?> _scegli(List<HrvReading> all) {
    var sel = 0;
    for (var i = 0; i < all.length; i++) {
      if (all[i].durataS > all[sel].durataS) sel = i;
    }
    return showDialog<HrvReading>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        return AlertDialog(
          title: const Text('Quale lettura usare?'),
          content: DropdownButton<int>(
            isExpanded: true,
            value: sel,
            items: [
              for (var i = all.length - 1; i >= 0 && i >= all.length - 40; i--)
                DropdownMenuItem<int>(
                  value: i,
                  child: Text('${_data(all[i].start)} · ${all[i].beats} battiti · ${_durata(all[i].durataS)}', overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setD(() => sel = v ?? sel),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Annulla')),
            TextButton(onPressed: () => Navigator.of(ctx).pop(all[sel]), child: const Text('Usa')),
          ],
        );
      }),
    );
  }

  Future<void> _import() async {
    final f = await FilePicker.pickFile();
    if (f == null) return;
    setState(() => _busy = true);
    try {
      final all = hrvReadExport(await f.readAsBytes(), fileName: f.name);
      HrvReading? rd;
      if (all.length == 1) {
        rd = all.first;
      } else {
        if (!mounted) return;
        rd = await _scegli(all);
      }
      if (rd == null) return;
      final a = analyzeHrv(rd.rr);
      if (a == null) {
        if (mounted) _say('Lettura troppo breve.');
        return;
      }
      final fr = hrvFragmentation(a.rr, a.bad);
      if (fr == null) {
        if (mounted) _say('Servono almeno $kFragMinBeats battiti validi.');
        return;
      }
      if (!mounted) return;
      setState(() {
        _rd = rd;
        _a = a;
        _fr = fr;
        _serie = _finestre(a);
      });
    } on HrvImportException catch (e) {
      if (mounted) _say(e.message);
    } catch (e) {
      if (mounted) _say('Importazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<(double, double)> _finestre(HrvResult a) {
    final out = <(double, double)>[];
    final n = a.rr.length;
    if (n < 2 * _finestra) return out;
    for (var i0 = 0; i0 + _finestra <= n; i0 += _passo) {
      final r = hrvFragmentation(a.rr.sublist(i0, i0 + _finestra), a.bad.sublist(i0, i0 + _finestra));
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

  Widget _vuoto(TextTheme tt) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
            'Importa una lettura di intervalli RR (uno zip, oppure un singolo file .txt con un intervallo in millisecondi per riga). '
            'È un test a parte: una registrazione di circa 20 minuti da seduto, che dà più di mille battiti.\n\n'
            'Il file viene letto sul dispositivo e non esce.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _import,
            icon: const Icon(Icons.upload_file),
            label: const Text('Importa file'),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tt = Theme.of(context).textTheme;
    final rd = _rd, a = _a, fr = _fr;
    if (rd == null || a == null || fr == null) return _vuoto(tt);
    final nBad = a.bad.where((b) => b).length;
    final incrementi = fr.incrementi == 0 ? 1 : fr.incrementi;
    final pct = [
      for (var k = 0; k < 8; k++) 100.0 * fr.istogramma[k] * (k + 1) / incrementi,
    ];
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: EdgeInsets.fromLTRB(12, 12, 12, 32 + MediaQuery.of(context).viewPadding.bottom),
      children: [
        Text('Frammentazione della frequenza cardiaca', style: tt.titleMedium),
        const SizedBox(height: 4),
        Text('${_data(rd.start)} · ${_durata(rd.durataS)} · ${rd.beats} battiti · $nBad corretti', style: tt.bodySmall),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                _tile('PIP', '${fr.pip.toStringAsFixed(1)} %', 'IC 95 % ${fr.pipLo.toStringAsFixed(1)}-${fr.pipHi.toStringAsFixed(1)}\n${fr.inflessioni} su ${fr.punti} punti', tt),
                _tile('PSS', '${fr.pss.toStringAsFixed(1)} %', 'incrementi in tratti corti\n${fr.segmenti} tratti', tt),
              ]),
              _chart(
                'Lunghezza dei tratti',
                'Quota degli incrementi per lunghezza del tratto di salita o discesa continua. In arancio i tratti corti (meno di 3).',
                190 * kLabelScale,
                _SegPainter(pct, _cCorti, _cLunghi, cs.onSurface, _cGrid),
                tt,
              ),
              if (_serie.length >= 2)
                _chart(
                  'PIP nel tempo',
                  'Finestre mobili di $_finestra battiti. In grigio il valore dell\'intera lettura.',
                  170 * kLabelScale,
                  _PipPainter(_serie, fr.pip, _cLinea, cs.onSurface, _cGrid),
                  tt,
                ),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Misure descrittive della variabilità del battito. Non sono una diagnosi e non valutano malattie cardiache.',
          style: tt.bodySmall,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _busy ? null : _import,
          icon: const Icon(Icons.upload_file),
          label: const Text('Importa un\'altra lettura'),
        ),
      ],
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
