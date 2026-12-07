import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/cgm.dart';
import '../core/models.dart';
import '../storage.dart';
import 'theme.dart';

const Color _cLow2 = Color(0xFF1565C0); // sotto 54
const Color _cLow1 = Color(0xFF00B8D4); // 54-69
const Color _cIn = Color(0xFF3CB043); // 70-179
const Color _cHigh1 = Color(0xFFF2C94C); // 180-249
const Color _cHigh2 = Color(0xFFF28C28); // 250 e oltre
const Color _cLine = Color(0xFF9FB3C8);
const Color _cTrace = Color(0xFFE6EEF5);
const Color _cBandFill = Color(0x243CB043);
const Color _cAgpOuter = Color(0x403E8EDE);
const Color _cAgpInner = Color(0x803E8EDE);
const Color _cAgpMedian = Color(0xFFFFFFFF);

String _fmtT(double minutes) {
  final d = DateTime.fromMillisecondsSinceEpoch((minutes * 60000).round(), isUtc: true);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Scheda glicemia: importa il file di un sensore, calcola le misure descrittive e le mostra.
/// I dati restano sul dispositivo e sono legati al soggetto.
class GlicemiaTab extends StatefulWidget {
  final Subject subject;
  const GlicemiaTab({super.key, required this.subject});

  @override
  State<GlicemiaTab> createState() => _GlicemiaTabState();
}

class _GlicemiaTabState extends State<GlicemiaTab> with AutomaticKeepAliveClientMixin {
  final _storage = Storage();
  CgmSeries? _series;
  CgmAnalysis? _a;
  bool _loading = true;
  bool _busy = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await _storage.loadCgm(widget.subject.id);
    if (!mounted) return;
    setState(() {
      _series = s;
      _a = s == null ? null : analyzeCgm(s);
      _loading = false;
    });
  }

  void _say(String m) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _import() async {
    final f = await FilePicker.pickFile();
    if (f == null) return;
    setState(() => _busy = true);
    try {
      final text = utf8.decode(await f.readAsBytes(), allowMalformed: true);
      final s = parseCgm(text);
      final a = analyzeCgm(s);
      await _storage.saveCgm(widget.subject.id, s);
      if (!mounted) return;
      setState(() {
        _series = s;
        _a = a;
      });
    } on FormatException catch (e) {
      if (mounted) _say(e.message);
    } catch (e) {
      if (mounted) _say('Importazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminare i dati glicemici?'),
        content: const Text('Le letture di questo soggetto vengono cancellate dal dispositivo.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Elimina')),
        ],
      ),
    );
    if (ok != true) return;
    await _storage.deleteCgm(widget.subject.id);
    if (!mounted) return;
    setState(() {
      _series = null;
      _a = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    final a = _a;
    final s = _series;
    if (a == null || s == null) return _empty();
    final tt = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      children: [
        _header(a, s, tt),
        if (!a.hasMetrics)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Servono almeno due giorni di letture per calcolare le misure.'),
          )
        else ...[
          _flagsCard(a, tt),
          _rangeCard(a, tt),
          _chartCard('Andamento del periodo', 'Fascia verde: 70-180 mg/dL', 190, _TracePainter(a), tt),
          if (a.agp.any((f) => f.length == 5))
            _chartCard('Profilo giornaliero (AGP)', 'Mediana, 25-75° e 5-95° percentile per fascia di 30 minuti', 210,
                _AgpPainter(a), tt),
          _metricsCard(a, tt),
        ],
        _notesCard(a, tt),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: _busy ? null : _import,
            icon: const Icon(Icons.upload_file),
            label: const Text('Importa un altro file'),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : _remove,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Elimina i dati'),
          ),
        ]),
        const SizedBox(height: 16),
        Text(_kGlucoseDisclaimer, style: tt.bodySmall),
      ],
    );
  }

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
            'Importa il file di un sensore per vedere le misure della glicemia.\n\n'
            'Sono accettati l\'export Dexcom Clarity, l\'export Abbott LibreView (letture ogni 5 minuti, come Libre 3) '
            'e un CSV con colonne datetime e glucose_mg_dL, in mg/dL.\n\n'
            'Il file viene letto sul dispositivo e non esce.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _import,
            icon: const Icon(Icons.upload_file),
            label: const Text('Importa file'),
          ),
          const SizedBox(height: 20),
          Text(_kGlucoseDisclaimer, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
  }

  Widget _card(Widget child) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(padding: const EdgeInsets.all(14), child: child),
      );

  Widget _header(CgmAnalysis a, CgmSeries s, TextTheme tt) {
    final n = a.v['n_letture']?.round() ?? 0;
    final cov = a.v['copertura_%'] ?? 0.0;
    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Monitoraggio continuo della glicemia', style: tt.titleMedium),
      const SizedBox(height: 6),
      if (s.sensor != null) Text('Sensore: ${s.sensor}'),
      Text('Dal ${_fmtT(a.start)} al ${_fmtT(a.end)} (${cgmFmt(a.days)} giorni)'),
      Text('$n letture, copertura ${cgmFmt(cov)}%'),
      const SizedBox(height: 6),
      Text(
        a.valid
            ? 'Periodo conforme al consenso internazionale (almeno 14 giorni e 70% di copertura).'
            : 'Periodo sotto i requisiti del consenso internazionale (almeno 14 giorni e 70% di copertura): '
                'le misure descrivono solo questo periodo e non vengono confrontate con le soglie.',
        style: tt.bodySmall,
      ),
    ]));
  }

  Widget _flagsCard(CgmAnalysis a, TextTheme tt) {
    if (!a.valid) return const SizedBox.shrink();
    if (a.flags.isEmpty) {
      return _card(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.check_circle_outline, color: sevColor(Severity.ok)),
        const SizedBox(width: 10),
        const Expanded(
          child: Text('Nessuna misura supera le soglie di segnalazione. È una descrizione, non una valutazione clinica.'),
        ),
      ]));
    }
    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.flag_outlined, color: sevColor(Severity.alert)),
        const SizedBox(width: 10),
        Expanded(child: Text('Da far vedere al medico', style: tt.titleSmall)),
      ]),
      const SizedBox(height: 8),
      for (final f in a.flags)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '${f.title}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
            TextSpan(text: f.text),
          ])),
        ),
    ]));
  }

  Widget _rangeCard(CgmAnalysis a, TextTheme tt) {
    final segs = <(String, double, Color)>[
      ('Sotto 54', a.v['TBR_<54_%'] ?? 0.0, _cLow2),
      ('54-69', a.v['TBR_54-70_%'] ?? 0.0, _cLow1),
      ('70-179', a.v['TIR_70-180_%'] ?? 0.0, _cIn),
      ('180-249', a.v['TAR_180-250_%'] ?? 0.0, _cHigh1),
      ('250 e oltre', a.v['TAR_>=250_%'] ?? 0.0, _cHigh2),
    ];
    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Tempo nelle fasce (mg/dL)', style: tt.titleSmall),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Row(children: [
          for (final sg in segs)
            if ((sg.$2 * 100).round() > 0)
              Expanded(flex: (sg.$2 * 100).round(), child: Container(height: 22, color: sg.$3)),
        ]),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 14, runSpacing: 4, children: [
        for (final sg in segs)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 10, height: 10, color: sg.$3),
            const SizedBox(width: 5),
            Text('${sg.$1}: ${cgmFmt(sg.$2)}%', style: tt.bodySmall),
          ]),
      ]),
    ]));
  }

  Widget _chartCard(String title, String sub, double height, CustomPainter painter, TextTheme tt) {
    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: tt.titleSmall),
      Text(sub, style: tt.bodySmall),
      const SizedBox(height: 8),
      SizedBox(height: height, child: CustomPaint(painter: painter, size: Size.infinite)),
    ]));
  }

  Widget _metricsCard(CgmAnalysis a, TextTheme tt) {
    Widget section(String title, List<(String, String, String, int)> rows) {
      final out = <Widget>[];
      for (final r in rows) {
        final x = a.v[r.$2];
        if (x == null) continue;
        out.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(r.$1)),
            Text(r.$3.isEmpty ? cgmFmt(x, r.$4) : '${cgmFmt(x, r.$4)} ${r.$3}'),
          ]),
        ));
      }
      if (out.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: tt.titleSmall),
          const SizedBox(height: 4),
          ...out,
        ]),
      );
    }

    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Misure', style: tt.titleMedium),
      section('Livello della glicemia', const [
        ('Media', 'Media', 'mg/dL', 1),
        ('Mediana', 'Mediana', 'mg/dL', 0),
        ('Minimo', 'Min', 'mg/dL', 0),
        ('Massimo', 'Max', 'mg/dL', 0),
        ('5° percentile', 'P5', 'mg/dL', 0),
        ('25° percentile', 'P25', 'mg/dL', 0),
        ('75° percentile', 'P75', 'mg/dL', 0),
        ('95° percentile', 'P95', 'mg/dL', 0),
        ('GMI', 'GMI_%', '%', 2),
      ]),
      section('Variabilità', const [
        ('Deviazione standard (SD)', 'SD', 'mg/dL', 1),
        ('Coefficiente di variazione (CV)', 'CV_%', '%', 1),
        ('MAG', 'MAG', 'mg/dL/h', 1),
        ('GVP', 'GVP_%', '%', 1),
        ('MAGE in salita', 'MAGE+', 'mg/dL', 1),
        ('MAGE in discesa', 'MAGE-', 'mg/dL', 1),
        ('MAGE', 'MAGE', 'mg/dL', 1),
        ('Lability Index (k = 60 min)', 'LI_rGV_k60', '(mg/dL)²/h', 1),
        ('MODD', 'MODD_paper', 'mg/dL', 1),
        ('CONGA 1 h', 'CONGA1_paper', 'mg/dL', 1),
        ('CONGA 2 h', 'CONGA2_paper', 'mg/dL', 1),
        ('CONGA 4 h', 'CONGA4_paper', 'mg/dL', 1),
        ('J-index', 'J-index', '', 1),
      ]),
      section('Indici di rischio', const [
        ('LBGI', 'LBGI_rGV', '', 2),
        ('HBGI', 'HBGI_rGV', '', 2),
      ]),
    ]));
  }

  Widget _notesCard(CgmAnalysis a, TextTheme tt) {
    final lines = <String>[...a.notes];
    if (a.gapsOver15 > 0) {
      lines.add('Lacune oltre 15 minuti: ${a.gapsOver15} (la più lunga ${a.maxGapMin.round()} minuti). '
          'Le lacune fino a 15 minuti sono interpolate, le altre restano vuote.');
    }
    if (a.hasMetrics && !a.v.containsKey('MAGE')) {
      lines.add('MAGE non calcolabile: nessuna escursione oltre la SD giornaliera, oppure meno di 3 giorni validi.');
    }
    lines.add('Un sensore sottocutaneo misura il glucosio interstiziale, con ritardo rispetto al capillare. '
        'Letture notturne molto basse possono essere artefatti da compressione.');
    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Note', style: tt.titleSmall),
      const SizedBox(height: 4),
      for (final l in lines)
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(l, style: tt.bodySmall)),
    ]));
  }
}

const String _kGlucoseDisclaimer =
    'Misure descrittive, non una diagnosi né un\'indicazione terapeutica o alimentare. '
    'Le soglie di segnalazione sono quelle del consenso internazionale (Battelino et al., 2019), '
    'definite per le persone con diabete: servono solo a dire quando far vedere i dati al medico.';

// ---------------------------------------------------------------- grafici

void _label(Canvas c, String s, Offset o,
    {double size = 10, Color color = _cLine, bool right = false, bool center = false}) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: TextStyle(color: color, fontSize: size * kLabelScale)),
    textDirection: TextDirection.ltr,
  )..layout();
  var dx = o.dx;
  if (right) dx -= tp.width;
  if (center) dx -= tp.width / 2;
  tp.paint(c, Offset(dx, o.dy - tp.height / 2));
}

class _TracePainter extends CustomPainter {
  final CgmAnalysis a;
  _TracePainter(this.a);

  @override
  void paint(Canvas canvas, Size size) {
    final left = 34.0 * kLabelScale;
    const top = 6.0;
    final bottom = 18.0 * kLabelScale;
    const right = 6.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (w <= 0 || h <= 0) return;
    var ymax = 260.0;
    for (final x in a.grid) {
      if (x.isFinite && x > ymax) ymax = x;
    }
    ymax = (ymax / 20).ceil() * 20.0;
    const ymin = 40.0;
    double px(double t) => left + (t - a.start) / (a.end - a.start) * w;
    double py(double g) => top + (1 - (g - ymin) / (ymax - ymin)) * h;

    canvas.drawRect(Rect.fromLTRB(left, py(180), left + w, py(70)), Paint()..color = _cBandFill);
    final grid = Paint()
      ..color = const Color(0x339FB3C8)
      ..strokeWidth = 0.6;
    for (final y in const [70.0, 180.0, 250.0]) {
      if (y > ymax) continue;
      canvas.drawLine(Offset(left, py(y)), Offset(left + w, py(y)), grid);
      _label(canvas, y.round().toString(), Offset(left - 4, py(y)), right: true);
    }

    final days = (a.end - a.start) / 1440.0;
    final every = math.max(1, (days / 7).ceil());
    var k = 0;
    for (var t = (a.start / 1440).ceil() * 1440.0; t < a.end; t += 1440.0) {
      final x = px(t);
      canvas.drawLine(Offset(x, top), Offset(x, top + h), grid);
      if (k % every == 0) {
        final d = DateTime.fromMillisecondsSinceEpoch((t * 60000).round(), isUtc: true);
        final txt = '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
        _label(canvas, txt, Offset(x, top + h + 9 * kLabelScale), center: true, size: 9);
      }
      k++;
    }

    final path = Path();
    var pen = false;
    for (var i = 0; i < a.grid.length; i++) {
      final g = a.grid[i];
      if (!g.isFinite) {
        pen = false;
        continue;
      }
      final x = px(a.gridTime[i]);
      final y = py(math.min(math.max(g, ymin), ymax));
      if (!pen) {
        path.moveTo(x, y);
        pen = true;
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..color = _cTrace,
    );
  }

  @override
  bool shouldRepaint(covariant _TracePainter old) => old.a != a;
}

class _AgpPainter extends CustomPainter {
  final CgmAnalysis a;
  _AgpPainter(this.a);

  @override
  void paint(Canvas canvas, Size size) {
    final left = 34.0 * kLabelScale;
    const top = 6.0;
    final bottom = 18.0 * kLabelScale;
    const right = 6.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (w <= 0 || h <= 0) return;
    var ymax = 260.0;
    for (final f in a.agp) {
      if (f.length == 5 && f[4] > ymax) ymax = f[4];
    }
    ymax = (ymax / 20).ceil() * 20.0;
    const ymin = 40.0;
    double xc(int i) => left + (i + 0.5) * 30.0 / 1440.0 * w;
    double py(double g) => top + (1 - (math.min(math.max(g, ymin), ymax) - ymin) / (ymax - ymin)) * h;

    canvas.drawRect(Rect.fromLTRB(left, py(180), left + w, py(70)), Paint()..color = _cBandFill);
    final grid = Paint()
      ..color = const Color(0x339FB3C8)
      ..strokeWidth = 0.6;
    for (final y in const [70.0, 180.0, 250.0]) {
      if (y > ymax) continue;
      canvas.drawLine(Offset(left, py(y)), Offset(left + w, py(y)), grid);
      _label(canvas, y.round().toString(), Offset(left - 4, py(y)), right: true);
    }
    for (final hr in const [0, 6, 12, 18, 24]) {
      final x = left + hr / 24.0 * w;
      canvas.drawLine(Offset(x, top), Offset(x, top + h), grid);
      _label(canvas, hr.toString().padLeft(2, '0'), Offset(x, top + h + 9 * kLabelScale), center: true, size: 9);
    }

    // tratti continui di fasce con dati
    final runs = <List<int>>[];
    var start = -1;
    for (var i = 0; i < 48; i++) {
      final ok = a.agp[i].length == 5;
      if (ok && start < 0) start = i;
      if ((!ok || i == 47) && start >= 0) {
        runs.add([start, ok ? i : i - 1]);
        start = -1;
      }
    }

    void band(int lo, int hi, Color c) {
      for (final r in runs) {
        final p = Path();
        for (var i = r[0]; i <= r[1]; i++) {
          final x = xc(i), y = py(a.agp[i][hi]);
          if (i == r[0]) {
            p.moveTo(x, y);
          } else {
            p.lineTo(x, y);
          }
        }
        for (var i = r[1]; i >= r[0]; i--) {
          p.lineTo(xc(i), py(a.agp[i][lo]));
        }
        p.close();
        canvas.drawPath(p, Paint()..color = c);
      }
    }

    band(0, 4, _cAgpOuter);
    band(1, 3, _cAgpInner);
    final med = Path();
    for (final r in runs) {
      for (var i = r[0]; i <= r[1]; i++) {
        final x = xc(i), y = py(a.agp[i][2]);
        if (i == r[0]) {
          med.moveTo(x, y);
        } else {
          med.lineTo(x, y);
        }
      }
    }
    canvas.drawPath(
      med,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeJoin = StrokeJoin.round
        ..color = _cAgpMedian,
    );
  }

  @override
  bool shouldRepaint(covariant _AgpPainter old) => old.a != a;
}
