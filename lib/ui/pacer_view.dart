import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../core/biofeedback.dart';
import '../vibra.dart';

/// Celeste in inspirazione, magenta in espirazione, giallo nelle trattenute.
const Color kColInspira = Color(0xFF4FC3F7);
const Color kColEspira = Color(0xFFE040D0);
const Color kColTrattieni = Color(0xFFFFD54F);

Color colorePerFase(BioFase f) => switch (f) {
      BioFase.inspira => kColInspira,
      BioFase.espira => kColEspira,
      BioFase.trattieniPieno || BioFase.trattieniVuoto => kColTrattieni,
    };

String testoPerFase(BioFase f) => switch (f) {
      BioFase.inspira => 'Inspira',
      BioFase.espira => 'Espira',
      BioFase.trattieniPieno || BioFase.trattieniVuoto => 'Trattieni',
    };

/// Cerchio del respiro: si allarga in inspirazione, resta fermo nelle trattenute, si restringe in espirazione.
/// Vibrazione a ogni cambio di fase. Per cambiare schema in corso, dare una chiave diversa.
class PacerView extends StatefulWidget {
  final BioSchema schema;

  /// Tempo di sessione trascorso e totale, in secondi: se dati, compaiono sotto il cerchio come "m:ss / m:ss".
  final double? sessioneS;
  final int? totaleS;

  /// Se dato, il pacer fa questo numero di atti completi e poi chiama [onCompletato]
  /// (a espirazione finita); senza, gira all'infinito.
  final int? cicli;
  final VoidCallback? onCompletato;
  const PacerView({super.key, required this.schema, this.sessioneS, this.totaleS, this.cicli, this.onCompletato});

  @override
  State<PacerView> createState() => _PacerViewState();
}

class _PacerViewState extends State<PacerView> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late BioFase _fase;
  int _fatti = 0;

  @override
  void initState() {
    super.initState();
    final s = widget.schema;
    _fase = s.fase(0);
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: (s.cicloS * 1000).round()));
    _c.addListener(_tick);
    if (widget.cicli == null) {
      _c.repeat();
    } else {
      _c.addStatusListener(_stato);
      _c.forward();
    }
    HapticFeedback.mediumImpact();
    vibra();
  }

  void _stato(AnimationStatus st) {
    if (st != AnimationStatus.completed) return;
    _fatti++;
    if (_fatti < widget.cicli!) {
      _c.forward(from: 0);
    } else if (mounted) {
      widget.onCompletato?.call();
    }
  }

  void _tick() {
    final f = widget.schema.fase(_c.value * widget.schema.cicloS);
    if (f != _fase) {
      _fase = f;
      HapticFeedback.mediumImpact();
      vibra();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static String _mmss(num sec) {
    final n = sec.floor() < 0 ? 0 : sec.floor();
    return '${n ~/ 60}:${(n % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.schema;
    final tot = widget.totaleS;
    final ses = widget.sessioneS;
    final cerchio = SizedBox(
      height: 220,
      width: double.infinity,
      child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value * s.cicloS;
            final f = s.fase(t);
            final col = colorePerFase(f);
            final th = Theme.of(context).textTheme;
            return Stack(alignment: Alignment.center, children: [
              CustomPaint(size: Size.infinite, painter: _PacerPainter(s.livello(t), col)),
              Column(mainAxisSize: MainAxisSize.min, children: [
                Text(testoPerFase(f), style: th.titleLarge?.copyWith(color: col)),
                Text(s.contatore(t),
                    style: th.headlineMedium?.copyWith(
                        color: col, fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()])),
              ]),
            ]);
          },
      ),
    );
    if (tot == null || ses == null) return cerchio;
    final done = ses > tot ? tot.toDouble() : ses;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      cerchio,
      Text('${_mmss(done)} / ${_mmss(tot)}',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()])),
      const SizedBox(height: 4),
    ]);
  }
}

class _PacerPainter extends CustomPainter {
  final double livello; // 0 vuoto, 1 pieno
  final Color colore;
  _PacerPainter(this.livello, this.colore);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final rMax = (size.shortestSide / 2) - 6;
    final rMin = rMax * 0.35;
    final r = rMin + (rMax - rMin) * livello;
    canvas.drawCircle(c, rMax, Paint()
      ..color = colore.withAlpha(50)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5);
    canvas.drawCircle(c, r, Paint()..color = colore.withAlpha(70));
    canvas.drawCircle(c, r, Paint()
      ..color = colore
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_PacerPainter old) => old.livello != livello || old.colore != colore;
}
