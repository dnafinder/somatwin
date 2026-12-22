import 'dart:async';

import 'package:flutter/material.dart';

import '../core/ecg_rec.dart';
import '../core/hr_profile.dart';
import '../core/hrv_import.dart';
import '../hr_source.dart';

/// Lettura dal vivo da una fascia con il profilo standard (qualunque marca): sceglie tonico o fasico,
/// cerca la fascia, registra gli RR. Restituisce (fasico, lettura) oppure null.
Future<(bool, HrvReading)?> hrLiveDialog(BuildContext context) =>
    showDialog<(bool, HrvReading)>(context: context, barrierDismissible: false, builder: (_) => const _HrLive());

const double kFasciaTonicoS = 300, kFasciaFasicoS = 120, kFasciaMinimoS = 60;

class _HrLive extends StatefulWidget {
  const _HrLive();
  @override
  State<_HrLive> createState() => _HrLiveState();
}

class _HrLiveState extends State<_HrLive> {
  bool _fasico = false;
  final Map<String, EcgDev> _trovate = {};
  StreamSubscription<EcgDev>? _scan;
  StreamSubscription<HrSample>? _live;
  HrRec? _rec;
  DateTime? _inizio;
  String? _errore;
  bool _cerca = false;

  @override
  void initState() {
    super.initState();
    _cercaFasce();
  }

  @override
  void dispose() {
    _scan?.cancel();
    _live?.cancel();
    super.dispose();
  }

  void _cercaFasce() {
    _scan?.cancel();
    _trovate.clear();
    setState(() {
      _errore = null;
      _cerca = true;
    });
    _scan = hrScan().listen((d) {
      if (mounted) setState(() => _trovate[d.id] = d);
    }, onError: (Object e) {
      if (mounted) setState(() {
            _errore = 'Ricerca non riuscita: $e';
            _cerca = false;
          });
    });
  }

  void _avvia(EcgDev d) {
    _scan?.cancel();
    final rec = HrRec(_fasico ? kFasciaFasicoS : kFasciaTonicoS);
    setState(() {
      _rec = rec;
      _inizio = null;
      _errore = null;
      _cerca = false;
    });
    _live = hrStream(d.id).listen((s) {
      if (!mounted) return;
      if (s.rr.isEmpty) {
        setState(() => rec.hr = s.hr); // la fascia non manda gli RR: lo si dice sotto
        return;
      }
      _inizio ??= DateTime.now();
      setState(() => rec.add(s));
      if (rec.done) _fine();
    }, onError: (Object e) {
      if (mounted) setState(() => _errore = '$e');
    });
  }

  void _fine() {
    final rec = _rec;
    final t0 = _inizio;
    if (rec == null || t0 == null || rec.seconds < kFasciaMinimoS) return;
    String two(int v) => v.toString().padLeft(2, '0');
    final nome = 'fascia ${t0.year}-${two(t0.month)}-${two(t0.day)} ${two(t0.hour)}-${two(t0.minute)}-${two(t0.second)}.txt';
    Navigator.pop(context, (_fasico, HrvReading(nome, t0, List<double>.of(rec.rr))));
  }

  @override
  Widget build(BuildContext context) {
    final rec = _rec;
    return AlertDialog(
      title: const Text('Leggi da fascia'),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (rec == null) ...[
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Tonico 5 min')),
                ButtonSegment(value: true, label: Text('Fasico 2 min')),
              ],
              selected: {_fasico},
              onSelectionChanged: (v) => setState(() => _fasico = v.first),
            ),
            const SizedBox(height: 12),
            const Text('Fasce con il profilo standard della frequenza cardiaca. Indossa la fascia e toccala nell\'elenco.'),
            const SizedBox(height: 8),
            if (_cerca && _trovate.isEmpty) const LinearProgressIndicator(),
            for (final d in _trovate.values)
              ListTile(dense: true, title: Text(d.name), subtitle: Text('segnale ${d.rssi}'), onTap: () => _avvia(d)),
          ] else ...[
            LinearProgressIndicator(value: (rec.seconds / rec.targetS).clamp(0.0, 1.0)),
            const SizedBox(height: 12),
            Text('${rec.seconds.round()} s di ${rec.targetS.round()} · ${rec.rr.length} battiti · ${rec.hr} bpm'),
            if (rec.rr.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('In attesa degli intervalli RR. Se non arrivano, questa fascia non li manda.'),
              ),
            if (rec.seconds >= kFasciaMinimoS && !rec.done)
              const Padding(padding: EdgeInsets.only(top: 8), child: Text('Puoi fermarti qui: la lettura è già utilizzabile.')),
          ],
          if (_errore != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_errore!)),
        ]),
      ),
      actions: [
        if (rec == null && !_cerca) TextButton(onPressed: _cercaFasce, child: const Text('Cerca di nuovo')),
        if (rec != null && rec.seconds >= kFasciaMinimoS) TextButton(onPressed: _fine, child: const Text('Termina e salva')),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(rec == null ? 'Chiudi' : 'Annulla')),
      ],
    );
  }
}
