import 'dart:async';

import 'package:flutter/material.dart';

import '../core/ecg.dart';
import '../core/ecg_rec.dart';
import '../ecg_source.dart';

enum _Fase { riposo, cerca, collega, registra, fine }

/// Registra 3 minuti di ECG dalla fascia Polar H10 e ne mostra l'analisi.
class EcgTab extends StatefulWidget {
  const EcgTab({super.key});

  @override
  State<EcgTab> createState() => _EcgTabState();
}

class _EcgTabState extends State<EcgTab> with AutomaticKeepAliveClientMixin {
  _Fase _f = _Fase.riposo;
  final List<EcgDev> _devs = [];
  StreamSubscription<EcgDev>? _scan;
  StreamSubscription<EcgChunk>? _sub;
  EcgRec? _rec;
  EcgAnalisi? _ris;
  String? _id;
  String? _err;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _scan?.cancel();
    _sub?.cancel();
    final id = _id;
    if (id != null && _f == _Fase.registra) {
      ecgStop(id).catchError((Object _) {});
    }
    super.dispose();
  }

  void _cerca() {
    _scan?.cancel();
    setState(() {
      _devs.clear();
      _err = null;
      _f = _Fase.cerca;
    });
    _scan = ecgScan().listen((d) {
      if (!mounted) return;
      final nuovo = _devs.indexWhere((x) => x.id == d.id) < 0;
      if (nuovo && d.name.toLowerCase().contains('polar')) {
        setState(() => _devs.add(d));
      }
    }, onError: (Object e) {
      if (!mounted) return;
      setState(() {
        _err = 'Ricerca non riuscita: $e';
        _f = _Fase.riposo;
      });
    });
  }

  void _annulla() {
    _scan?.cancel();
    setState(() => _f = _Fase.riposo);
  }

  void _avvia(EcgDev d) {
    _scan?.cancel();
    _id = d.id;
    _rec = EcgRec((kEcgSecondi * kEcgFs).round());
    _ris = null;
    setState(() {
      _err = null;
      _f = _Fase.collega;
    });
    _sub = ecgStream(d.id).listen((c) {
      if (!mounted) return;
      final rec = _rec!;
      rec.add(c);
      if (rec.done) {
        _chiudi(null);
      } else {
        setState(() => _f = _Fase.registra);
      }
    }, onError: (Object e) {
      _chiudi('Collegamento non riuscito: $e');
    }, onDone: () {
      final rec = _rec;
      if (rec != null && !rec.done && _f != _Fase.fine) {
        _chiudi('Collegamento interrotto dopo ${rec.seconds.round()} s.');
      }
    });
  }

  /// Ferma il flusso. Se ci sono campioni li tiene: una registrazione
  /// interrotta si puo' comunque salvare.
  void _chiudi(String? errore) {
    final id = _id;
    _sub?.cancel();
    _sub = null;
    if (id != null) {
      ecgStop(id).catchError((Object _) {});
    }
    if (!mounted) return;
    final rec = _rec;
    EcgAnalisi? ris;
    if (rec != null && rec.n > 0) {
      try {
        ris = ecgAnalizza(rec.uv, fs: kEcgFs);
      } catch (_) {
        ris = null;
      }
    }
    setState(() {
      _err = errore;
      _ris = ris;
      _f = (rec != null && rec.n > 0) ? _Fase.fine : _Fase.riposo;
    });
  }

  String _v(double? v, int d, String u) =>
      (v == null || v.isNaN) ? 'non misurato' : '${v.toStringAsFixed(d)} $u';

  Widget _riga(String k, String v, TextTheme tt) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 5, child: Text(k, style: tt.bodyMedium)),
          Expanded(flex: 4, child: Text(v, style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
        ]),
      );

  List<Widget> _risultati(EcgAnalisi a, TextTheme tt, ColorScheme cs) {
    final w = <Widget>[];
    for (final m in a.avvisi) {
      w.add(Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(m, style: tt.bodyMedium?.copyWith(color: cs.error)),
      ));
    }
    w.addAll([
      Text('Battito medio', style: tt.titleMedium),
      const SizedBox(height: 4),
      Text(
        'Media di ${a.battitiMedia} battiti allineati su R. Blu: onda P. Verde: inizio e fine del QRS. Rosso: onda T.',
        style: tt.bodySmall,
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 230,
        width: double.infinity,
        child: CustomPaint(painter: _BeatPainter(a, cs.onSurface, cs.outlineVariant)),
      ),
      const SizedBox(height: 16),
      Text('Ritmo e variabilità', style: tt.titleMedium),
      _riga('Frequenza cardiaca', '${a.fc.round()} bpm (${a.fcQ1.round()}–${a.fcQ3.round()})', tt),
      _riga('RMSSD', _v(a.rmssd, 0, 'ms'), tt),
      _riga('SDNN', _v(a.sdnn, 0, 'ms'), tt),
      _riga('pNN50', _v(a.pnn50, 1, '%'), tt),
      _riga('Respiro (dal ritmo)', _v(a.respRr, 1, 'atti/min'), tt),
      _riga('Respiro (dall\'ampiezza di R)', _v(a.respR, 1, 'atti/min'), tt),
      _riga('Battiti analizzati', '${a.battiti} su ${a.durataS.round()} s', tt),
      const SizedBox(height: 12),
      Text('Intervalli e ampiezze', style: tt.titleMedium),
      _riga('PR', _v(a.pr, 0, 'ms'), tt),
      _riga('QRS', _v(a.qrs, 0, 'ms'), tt),
      _riga('QT (indicativo)', _v(a.qt, 0, 'ms'), tt),
      _riga('QTc Bazett', _v(a.qtcB, 0, 'ms'), tt),
      _riga('QTc Fridericia', _v(a.qtcF, 0, 'ms'), tt),
      _riga('Onda R', _v(a.ampR, 0, 'µV'), tt),
      _riga('Onda P', _v(a.ampP, 0, 'µV'), tt),
      _riga('Onda T', _v(a.ampT, 0, 'µV'), tt),
      const SizedBox(height: 8),
      Text(
        'Una sola derivazione a 130 Hz: gli intervalli hanno un\'incertezza di qualche millisecondo. '
        'La fine dell\'onda T è il punto meno stabile, quindi QT e QTc vanno letti come indicativi. '
        'Il respiro dal ritmo e quello dall\'ampiezza di R non sempre coincidono.',
        style: tt.bodySmall,
      ),
    ]);
    return w;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final rec = _rec;
    final children = <Widget>[
      Text('ECG da fascia Polar', style: tt.titleLarge),
      const SizedBox(height: 8),
      Text(
        'Registra 3 minuti di ECG (130 Hz) e ne ricava battito medio, intervalli, ampiezze, respiro e variabilità. '
        'Fascia umida e ben aderente, seduto, fermo, respiro spontaneo. '
        'Chiudi Elite HRV e Polar Beat: la fascia parla con una sola app alla volta. '
        'Tieni lo schermo acceso e l\'app aperta per tutta la registrazione.',
        style: tt.bodyMedium,
      ),
      const SizedBox(height: 16),
    ];

    if (!ecgSupported) {
      children.add(Text(
        'La registrazione funziona solo nell\'app Android, non nella versione web.',
        style: tt.bodyLarge,
      ));
    } else {
      switch (_f) {
        case _Fase.riposo:
          children.add(FilledButton.icon(
            onPressed: _cerca,
            icon: const Icon(Icons.bluetooth_searching),
            label: const Text('Cerca la fascia'),
          ));
        case _Fase.cerca:
          children.add(Row(children: [
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 12),
            Expanded(child: Text(_devs.isEmpty ? 'Cerco fasce Polar vicine…' : 'Scegli la fascia:')),
            TextButton(onPressed: _annulla, child: const Text('Annulla')),
          ]));
          for (final d in _devs) {
            children.add(Card(
              child: ListTile(
                leading: const Icon(Icons.monitor_heart_outlined),
                title: Text(d.name),
                subtitle: Text('segnale ${d.rssi} dBm'),
                onTap: () => _avvia(d),
              ),
            ));
          }
        case _Fase.collega:
          children.add(Row(children: [
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 12),
            const Expanded(child: Text('Mi collego alla fascia…')),
            TextButton(onPressed: () => _chiudi(null), child: const Text('Annulla')),
          ]));
        case _Fase.registra:
          if (rec != null) {
            final sat = rec.saturatedShare((kEcgFs * 2).round());
            children.addAll([
              Text('${rec.seconds.floor()} s su $kEcgSecondi s', style: tt.titleMedium),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: (rec.n / rec.target).clamp(0.0, 1.0).toDouble()),
              const SizedBox(height: 12),
              SizedBox(
                height: 160,
                width: double.infinity,
                child: CustomPaint(painter: _TracePainter(rec.uv, cs.primary, cs.outlineVariant)),
              ),
              if (sat > 0.5)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Segnale saturo: controlla che la fascia sia bagnata e a contatto con la pelle.',
                    style: tt.bodyMedium?.copyWith(color: cs.error),
                  ),
                ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _chiudi(null),
                icon: const Icon(Icons.stop),
                label: const Text('Ferma'),
              ),
            ]);
          }
        case _Fase.fine:
          if (rec != null) {
            final ris = _ris;
            children.add(Text(
              rec.done
                  ? 'Registrazione completa: ${rec.seconds.toStringAsFixed(0)} s.'
                  : 'Registrazione parziale: ${rec.seconds.toStringAsFixed(0)} s su $kEcgSecondi.',
              style: tt.titleMedium,
            ));
            children.add(const SizedBox(height: 12));
            if (ris == null) {
              children.add(Text(
                'Non riesco a ricavare un battito medio affidabile: registrazione troppo breve o troppo rumorosa. '
                'Controlla il contatto della fascia e riprova da fermo.',
                style: tt.bodyMedium?.copyWith(color: cs.error),
              ));
            } else {
              children.addAll(_risultati(ris, tt, cs));
            }
            children.addAll([
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _cerca,
                icon: const Icon(Icons.refresh),
                label: const Text('Nuova registrazione'),
              ),
            ]);
          }
      }
    }

    if (_err != null) {
      children.addAll([
        const SizedBox(height: 12),
        Text(_err!, style: tt.bodyMedium?.copyWith(color: cs.error)),
      ]);
    }
    children.addAll([
      const SizedBox(height: 24),
      Text(
        'Registrazione descrittiva, non è un esame diagnostico.',
        style: tt.bodySmall,
      ),
    ]);

    return ListView(padding: const EdgeInsets.all(16), children: children);
  }
}

/// Ultimi 5 secondi di traccia, con scala automatica.
class _TracePainter extends CustomPainter {
  final List<int> uv;
  final Color line;
  final Color grid;
  _TracePainter(this.uv, this.line, this.grid);

  @override
  void paint(Canvas canvas, Size size) {
    final gp = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), gp);
    if (uv.length < 2) return;
    final win = (5 * kEcgFs).round();
    final from = uv.length > win ? uv.length - win : 0;
    var lo = uv[from].toDouble();
    var hi = lo;
    for (var i = from; i < uv.length; i++) {
      final v = uv[i].toDouble();
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
    final span = (hi - lo) < 200 ? 200.0 : (hi - lo);
    final mid = (hi + lo) / 2;
    final path = Path();
    for (var i = from; i < uv.length; i++) {
      final x = (i - from) / (win - 1) * size.width;
      final y = size.height / 2 - (uv[i] - mid) / span * size.height * 0.9;
      if (i == from) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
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
  bool shouldRepaint(covariant _TracePainter old) => true;
}

/// Battito medio con i punti caratteristici.
class _BeatPainter extends CustomPainter {
  final EcgAnalisi a;
  final Color ink;
  final Color grid;
  _BeatPainter(this.a, this.ink, this.grid);

  static const Color _cP = Color(0xFF3E8EDE);
  static const Color _cQ = Color(0xFF3CB043);
  static const Color _cT = Color(0xFFD9534F);

  void _label(Canvas c, String t, Color col, double x, double y) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: col, fontSize: 11)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(x - tp.width / 2, y));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = a.media;
    if (m.length < 10) return;
    const padL = 36.0, padB = 18.0, padT = 14.0;
    final w = size.width - padL - 4;
    final h = size.height - padB - padT;
    var lo = m[0], hi = m[0];
    for (final v in m) {
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
    final span = (hi - lo) < 100 ? 100.0 : (hi - lo);
    double xp(int i) => padL + i / (m.length - 1) * w;
    double yp(double v) => padT + (hi - v) / span * h;
    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(padL, yp(0)), Offset(padL + w, yp(0)), g);
    // asse del tempo: ogni 100 ms da R
    for (var ms = -300; ms <= 500; ms += 100) {
      final i = a.iR + (ms / 1000 * a.mediaFs).round();
      if (i < 0 || i >= m.length) continue;
      canvas.drawLine(Offset(xp(i), padT), Offset(xp(i), padT + h), Paint()..color = grid..strokeWidth = 0.5);
      if (ms % 200 == 0 || ms == 500) _label(canvas, '$ms', ink, xp(i), padT + h + 2);
    }
    _label(canvas, '${hi.round()} µV', ink, 20, padT - 12);
    _label(canvas, '${lo.round()}', ink, 14, padT + h - 12);
    void vline(int? i, Color col, String t) {
      if (i == null || i < 0 || i >= m.length) return;
      canvas.drawLine(Offset(xp(i), padT), Offset(xp(i), padT + h), Paint()..color = col..strokeWidth = 1.2);
      _label(canvas, t, col, xp(i), padT - 12);
    }

    vline(a.iPon, _cP, 'P');
    vline(a.iPpk, _cP, '');
    vline(a.iQon, _cQ, 'Q');
    vline(a.iJ, _cQ, 'J');
    vline(a.iTpk, _cT, 'T');
    vline(a.iTend, _cT, 'fine T');
    final path = Path();
    for (var i = 0; i < m.length; i++) {
      final x = xp(i), y = yp(m[i]);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _BeatPainter old) => old.a != a;
}
