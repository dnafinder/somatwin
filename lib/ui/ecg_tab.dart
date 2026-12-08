import 'dart:async';

import 'package:flutter/material.dart';

import '../core/ecg_rec.dart';
import '../ecg_source.dart';
import '../share_file.dart';

enum _Fase { riposo, cerca, collega, registra, fine }

/// Registra 3 minuti di ECG dalla fascia Polar H10 e li salva in CSV.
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
  String? _id;
  String? _err;
  DateTime? _t0;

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
    setState(() {
      _err = null;
      _f = _Fase.collega;
    });
    _sub = ecgStream(d.id).listen((c) {
      if (!mounted) return;
      final rec = _rec!;
      rec.add(c);
      _t0 ??= DateTime.now();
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
    setState(() {
      _err = errore;
      _f = (rec != null && rec.n > 0) ? _Fase.fine : _Fase.riposo;
    });
  }

  Future<void> _salva() async {
    final rec = _rec;
    if (rec == null) return;
    await shareTextFile(ecgFileName(_t0 ?? DateTime.now()), 'text/csv', rec.toCsv());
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
        'Registra 3 minuti di ECG grezzo (130 Hz) e lo salva in CSV. '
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
            final tot = rec.seconds;
            final intera = rec.done;
            children.addAll([
              Text(
                intera
                    ? 'Registrazione completa: ${rec.n} campioni, ${tot.toStringAsFixed(1)} s.'
                    : 'Registrazione parziale: ${rec.n} campioni, ${tot.toStringAsFixed(1)} s su $kEcgSecondi.',
                style: tt.titleMedium,
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 160,
                width: double.infinity,
                child: CustomPaint(painter: _TracePainter(rec.uv, cs.primary, cs.outlineVariant)),
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 12, runSpacing: 8, children: [
                FilledButton.icon(
                  onPressed: _salva,
                  icon: const Icon(Icons.ios_share),
                  label: const Text('Salva il CSV'),
                ),
                OutlinedButton.icon(
                  onPressed: _cerca,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Nuova registrazione'),
                ),
              ]),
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
