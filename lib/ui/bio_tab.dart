import 'dart:async';

import 'package:flutter/material.dart';

import '../core/biofeedback.dart';
import '../core/ecg.dart';
import '../core/ecg_rec.dart';
import '../core/hrv.dart';
import '../core/models.dart';
import '../ecg_source.dart';
import '../storage.dart';
import '../vibra.dart';
import 'confirm.dart';
import 'pacer_view.dart';
import 'taco.dart';

enum _Fase { riposo, cerca, collega, registra, corsa, fine }

/// Biofeedback respiratorio: pacer con schemi a quattro tappe (inspira, trattieni, espira, trattieni),
/// con registrazione ECG facoltativa dalla fascia Polar.
class BioTab extends StatefulWidget {
  final Subject subject;

  /// Cambia quando si salva un ECG altrove (per rileggere la frequenza di risonanza).
  final ValueNotifier<int>? refresh;
  const BioTab({super.key, required this.subject, this.refresh});

  @override
  State<BioTab> createState() => _BioTabState();
}

class _BioTabState extends State<BioTab> with AutomaticKeepAliveClientMixin {
  _Fase _f = _Fase.riposo;
  final _storage = Storage();
  List<BioSchema> _custom = [];
  List<EcgSalvato> _salvate = [];
  String? _sel; // nome dello schema scelto
  int _durMin = 20;
  static const int _durMinMax = 30;
  bool _conEcg = false;
  BioSchema? _sch; // schema in uso
  double _durS = 300; // durata effettiva: atti completi, almeno quella scelta

  // ECG
  final List<EcgDev> _devs = [];
  StreamSubscription<EcgDev>? _scan;
  StreamSubscription<EcgChunk>? _sub;
  EcgRec? _rec;
  EcgAnalisi? _ris;
  String? _id;
  String? _err;
  ({String id, String name})? _fascia;

  // senza ECG
  Timer? _timer;
  DateTime? _t0;
  int _trascorsi = 0;

  EcgSalvato? _vista;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _carica();
    widget.refresh?.addListener(_carica);
    _storage.loadFascia().then((f) {
      if (mounted) setState(() => _fascia = f);
    });
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_carica);
    _scan?.cancel();
    _sub?.cancel();
    _timer?.cancel();
    final id = _id;
    if (id != null && _f == _Fase.registra) {
      ecgStop(id).catchError((Object _) {});
    }
    super.dispose();
  }

  Future<void> _carica() async {
    final c = await _storage.loadBioSchemi();
    final e = await _storage.loadEcg(widget.subject.id);
    if (mounted) {
      setState(() {
        _custom = c;
        _salvate = e;
      });
    }
  }

  /// Frequenza di risonanza dell'ultima registrazione di risonanza con un candidato.
  double? get _risonanza {
    for (final e in _salvate) {
      final m = e.riso?.migliore;
      if (m != null) return m;
    }
    return null;
  }

  List<BioSchema> get _schemi {
    final r = _risonanza;
    return [
      ...kBioPredefiniti,
      if (r != null) BioSchema.respiro('Risonanza ${r.toStringAsFixed(1).replaceAll('.', ',')} atti/min', r),
      ..._custom,
    ];
  }

  BioSchema? get _scelto {
    final l = _schemi;
    if (l.isEmpty) return null;
    for (final s in l) {
      if (s.nome == _sel) return s;
    }
    return l.first;
  }

  BioSchema? _perNome(String? n) {
    if (n == null) return null;
    for (final s in _schemi) {
      if (s.nome == n) return s;
    }
    return null;
  }

  static String _quando(DateTime d) {
    String z(int v) => v.toString().padLeft(2, '0');
    return '${z(d.day)}/${z(d.month)}/${d.year} ${z(d.hour)}:${z(d.minute)}';
  }

  // ------------------------------------------------------------ schemi

  Future<void> _aggiungi() async {
    final nome = TextEditingController();
    final campi = [
      TextEditingController(text: '4'),
      TextEditingController(text: '0'),
      TextEditingController(text: '6'),
      TextEditingController(text: '0'),
    ];
    const etichette = ['Inspira (s)', 'Trattieni a pieno (s)', 'Espira (s)', 'Trattieni a vuoto (s)'];
    String? errore;
    final nuovo = await showDialog<BioSchema>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Nuovo schema'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: nome, decoration: const InputDecoration(labelText: 'Nome')),
              for (var i = 0; i < 4; i++)
                TextField(
                  controller: campi[i],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: etichette[i]),
                ),
              if (errore != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(errore!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
            FilledButton(
              onPressed: () {
                double? v(int i) => double.tryParse(campi[i].text.trim().replaceAll(',', '.'));
                final a = v(0), b = v(1), c = v(2), d = v(3);
                if (a == null || b == null || c == null || d == null) {
                  setD(() => errore = 'Inserisci quattro numeri.');
                  return;
                }
                final s = BioSchema(nome.text.trim(), a, b, c, d);
                if (!s.valido) {
                  setD(() => errore =
                      'Serve un nome, inspirazione ed espirazione maggiori di zero, nessun numero negativo, ciclo tra 2 e 60 secondi.');
                  return;
                }
                if (_schemi.any((x) => x.nome == s.nome)) {
                  setD(() => errore = 'Esiste già uno schema con questo nome.');
                  return;
                }
                Navigator.pop(ctx, s);
              },
              child: const Text('Aggiungi'),
            ),
          ],
        ),
      ),
    );
    if (nuovo == null) return;
    final l = [..._custom, nuovo];
    await _storage.saveBioSchemi(l);
    if (mounted) {
      setState(() {
        _custom = l;
        _sel = nuovo.nome;
      });
    }
  }

  Future<void> _eliminaSchema(BioSchema s) async {
    if (!await confirmDelete(context, s.nome)) return;
    final l = [..._custom]..removeWhere((x) => x.nome == s.nome);
    await _storage.saveBioSchemi(l);
    if (mounted) {
      setState(() {
        _custom = l;
        if (_sel == s.nome) _sel = null;
      });
    }
  }

  // ------------------------------------------------------------ sessione

  void _inizia() {
    final s = _scelto;
    if (s == null) return;
    _sch = s;
    _durS = s.cicliPer(_durMin * 60) * s.cicloS;
    _err = null;
    _ris = null;
    if (_conEcg) {
      _cerca();
      return;
    }
    _trascorsi = 0;
    _t0 = DateTime.now();
    setState(() => _f = _Fase.corsa);
    _timer?.cancel();
    // Il timer serve solo a mostrare i secondi: la sessione finisce quando il pacer ha fatto tutti i suoi atti.
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      final n = DateTime.now().difference(_t0!).inSeconds;
      final tetto = _durS.floor();
      setState(() => _trascorsi = n > tetto ? tetto : n);
    });
  }

  /// Il pacer ha concluso l'ultimo atto: fine della sessione senza ECG.
  void _fineCorsa() {
    if (_f != _Fase.corsa) return;
    _timer?.cancel();
    setState(() {
      _trascorsi = _durS.round();
      _f = _Fase.fine;
    });
  }

  Future<void> _provaVibrazione() async {
    final partita = await vibra(500);
    final info = await vibraInfo();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Prova della vibrazione'),
        content: Text(
          '${partita ? 'Richiesta inviata al motorino: dovresti averlo sentito per mezzo secondo.' : 'Richiesta non partita: il motorino non risponde.'}\n\n$info',
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Chiudi'))],
      ),
    );
  }

  static String _mmss(double sec) {
    final n = sec.round();
    return '${n ~/ 60}:${(n % 60).toString().padLeft(2, '0')}';
  }

  void _ferma() {
    _timer?.cancel();
    setState(() => _f = _Fase.fine);
  }

  void _cerca() {
    _scan?.cancel();
    final f = _fascia;
    if (f != null) {
      _avvia(EcgDev(f.id, f.name, 0));
      return;
    }
    _cercaNuova();
  }

  void _cercaNuova() {
    _scan?.cancel();
    setState(() {
      _devs.clear();
      _f = _Fase.cerca;
    });
    _scan = ecgScan().listen((d) {
      if (!mounted) return;
      final nuovo = _devs.indexWhere((x) => x.id == d.id) < 0;
      if (nuovo && d.name.toLowerCase().contains('polar')) setState(() => _devs.add(d));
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
    _storage.saveFascia(d.id, d.name);
    _fascia = (id: d.id, name: d.name);
    // Margine in piu': la sessione la chiude il pacer a respiro completo, non il numero di campioni.
    _rec = EcgRec(((_durS + kEcgMargine) * kEcgFs).round(), stabileS: kEcgStabileS);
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

  void _chiudi(String? errore) {
    final id = _id;
    _sub?.cancel();
    _sub = null;
    if (id != null) ecgStop(id).catchError((Object _) {});
    if (!mounted) return;
    final rec = _rec;
    EcgAnalisi? ris;
    if (rec != null && rec.n > 0) {
      try {
        ris = ecgAnalizza(rec.uv, fs: kEcgFs, skipS: 0, guidato: true);
      } catch (_) {
        ris = null;
      }
    }
    setState(() {
      _err = errore;
      _ris = ris;
      _f = (rec != null && rec.n > 0) ? _Fase.fine : _Fase.riposo;
    });
    if (ris != null && rec != null && _sch != null) {
      final inizio = DateTime.now().subtract(Duration(seconds: rec.seconds.round()));
      final salvato = EcgSalvato(inizio, ris, bio: _sch!.nome);
      _storage.addEcg(widget.subject.id, salvato).then((_) => _carica()).catchError((Object _) {});
    }
  }

  Future<void> _elimina(EcgSalvato e) async {
    if (!await confirmDelete(context, _quando(e.quando))) return;
    await _storage.deleteEcg(widget.subject.id, e.quando);
    if (_vista?.quando == e.quando) _vista = null;
    await _carica();
  }

  // ------------------------------------------------------------ risultati

  Widget _riga(String k, String v, TextTheme tt) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 5, child: Text(k, style: tt.bodyMedium)),
          Expanded(flex: 4, child: Text(v, style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
        ]),
      );

  List<Widget> _risultati(EcgAnalisi a, BioSchema? s, TextTheme tt, ColorScheme cs) {
    final w = <Widget>[];
    for (final m in a.avvisi) {
      w.add(Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(m, style: tt.bodyMedium?.copyWith(color: cs.error)),
      ));
    }
    final rr = a.rrMs;
    final marc = <double>[];
    if (s != null && s.cicloS > 0 && a.durataS / s.cicloS <= 60) {
      for (var t = 0.0; t < a.durataS; t += s.cicloS) {
        marc.add(t);
      }
    }
    w.addAll([
      Text('Tacogramma', style: tt.titleMedium),
      const SizedBox(height: 4),
      TacoView(rrMs: rr, marcatori: marc),
      Text(
        marc.isEmpty
            ? 'Il tempo si ricostruisce sommando gli intervalli RR.'
            : 'Le linee verticali segnano l\'inizio di ogni ciclo di respiro (inspirazione). Il tempo si ricostruisce sommando gli intervalli RR, quindi è approssimato.',
        style: tt.bodySmall,
      ),
      const SizedBox(height: 12),
    ]);
    final h = rr.length >= 20 ? analyzeHrv(rr) : null;
    String n(String k, int d, String u) {
      final v = h?.m[k];
      if (h == null || v == null || v.isNaN || !h.isValid(k)) return 'non valido per la durata';
      return '${v.toStringAsFixed(d)} $u';
    }

    w.add(Text('Misure della sessione', style: tt.titleMedium));
    w.addAll([
      _riga('Frequenza cardiaca (mediana)', n('FC_mediana', 0, 'bpm'), tt),
      _riga('RMSSD', n('RMSSD', 0, 'ms'), tt),
      _riga('SDNN', n('SDNN', 0, 'ms'), tt),
      _riga('Potenza LF', n('LF_ms2', 0, 'ms²'), tt),
      _riga('Ampiezza picco-valle della FC', n('RSA_ampiezza_bpm', 1, 'bpm'), tt),
      _riga('Respiro misurato (dal ritmo)', a.respRr == null ? 'non emerge' : '${a.respRr!.toStringAsFixed(1)} atti/min', tt),
    ]);
    if (s != null) {
      final r = a.respRr;
      final ok = r != null && (r - s.atti).abs() <= 1.0;
      w.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text(
          r == null
              ? 'Schema a ${s.atti.toStringAsFixed(1)} atti/min: il respiro non emerge dal tracciato.'
              : ok
                  ? 'Respiro in linea con lo schema (${s.atti.toStringAsFixed(1)} atti/min).'
                  : 'Respiro lontano dallo schema (${s.atti.toStringAsFixed(1)} atti/min): la sessione non è stata seguita bene.',
          style: tt.bodySmall?.copyWith(color: (r != null && ok) ? null : cs.error),
        ),
      ));
    }
    w.addAll([
      const SizedBox(height: 8),
      Text(
        'Sono le stesse misure del test fasico, sull\'intera sessione. Con respiro guidato LF e ampiezza dipendono dal ritmo scelto, quindi vanno confrontate tra sessioni con lo stesso schema, non tra schemi diversi. '
        'L\'ECG completo (battito medio, intervalli) è nella scheda ECG.',
        style: tt.bodySmall,
      ),
    ]);
    return w;
  }

  // ------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final pad = EdgeInsets.fromLTRB(16, 16, 16, 32 + MediaQuery.of(context).viewPadding.bottom);
    final vista = _vista;
    if (vista != null) {
      return ListView(padding: pad, children: [
        Text('Sessione ${vista.bio ?? ''} del ${_quando(vista.quando)}', style: tt.titleLarge),
        const SizedBox(height: 12),
        ..._risultati(vista.ris, _perNome(vista.bio), tt, cs),
        const SizedBox(height: 16),
        Row(children: [
          OutlinedButton.icon(
            onPressed: () => setState(() => _vista = null),
            icon: const Icon(Icons.arrow_back),
            label: const Text('Indietro'),
          ),
          const SizedBox(width: 12),
          TextButton.icon(
            onPressed: () => _elimina(vista),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Elimina'),
          ),
        ]),
      ]);
    }

    final c = <Widget>[
      Text('Biofeedback respiratorio', style: tt.titleLarge),
      const SizedBox(height: 8),
    ];
    final s = _sch;
    switch (_f) {
      case _Fase.riposo:
        final sc = _scelto;
        c.add(Text(
          'Scegli uno schema e segui il cerchio: celeste inspira, giallo trattieni, magenta espira. '
          'Il telefono vibra a ogni cambio di fase. Facoltativo: registrare l\'ECG con la fascia Polar.',
          style: tt.bodyMedium,
        ));
        c.add(const SizedBox(height: 12));
        for (final x in _schemi) {
          final scelto = sc != null && x.nome == sc.nome;
          final custom = _custom.any((y) => y.nome == x.nome);
          c.add(Card(
            child: ListTile(
              leading: Icon(scelto ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: scelto ? cs.primary : null),
              title: Text(x.nome),
              subtitle: Text('${x.descrizione} · ${x.forma}'),
              onTap: () => setState(() => _sel = x.nome),
              trailing: custom
                  ? IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Elimina schema', onPressed: () => _eliminaSchema(x))
                  : null,
            ),
          ));
        }
        c.add(Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: _aggiungi, icon: const Icon(Icons.add), label: const Text('Aggiungi schema')),
        ));
        if (_risonanza == null) {
          c.add(Text(
            'Lo schema di risonanza compare qui dopo una registrazione di risonanza nella scheda ECG, se il test indica un ritmo.',
            style: tt.bodySmall,
          ));
        }
        c.add(const SizedBox(height: 12));
        c.add(Text('Durata', style: tt.titleSmall));
        c.add(const SizedBox(height: 4));
        c.add(Row(children: [
          IconButton.filledTonal(
            onPressed: _durMin > 1 ? () => setState(() => _durMin--) : null,
            icon: const Icon(Icons.remove),
            tooltip: 'Un minuto in meno',
          ),
          SizedBox(
            width: 96,
            child: Text('$_durMin min', textAlign: TextAlign.center, style: tt.titleLarge),
          ),
          IconButton.filledTonal(
            onPressed: _durMin < _durMinMax ? () => setState(() => _durMin++) : null,
            icon: const Icon(Icons.add),
            tooltip: 'Un minuto in più',
          ),
          const SizedBox(width: 8),
          Expanded(child: Text('da 1 a $_durMinMax minuti', style: tt.bodySmall)),
        ]));
        c.add(Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            sc == null
                ? 'La sessione finisce sempre a respiro completo, quindi può durare qualche secondo in più.'
                : 'Con questo schema: ${sc.cicliPer(_durMin * 60)} respiri completi, ${_mmss(sc.cicliPer(_durMin * 60) * sc.cicloS)}.',
            style: tt.bodySmall,
          ),
        ));
        c.add(SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Registra l\'ECG con la fascia Polar'),
          subtitle: const Text('Chiudi Polar Beat e Polar Flow. Il conteggio parte con il segnale pulito.'),
          value: _conEcg,
          onChanged: (v) => setState(() => _conEcg = v),
        ));
        c.add(Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _provaVibrazione,
            icon: const Icon(Icons.vibration),
            label: const Text('Prova la vibrazione'),
          ),
        ));
        c.add(const SizedBox(height: 8));
        c.add(FilledButton.icon(
          onPressed: sc == null ? null : _inizia,
          icon: const Icon(Icons.play_arrow),
          label: Text(_conEcg && _fascia != null ? 'Avvia e collega ${_fascia!.name}' : 'Avvia'),
        ));
        if (_conEcg && _fascia != null) {
          c.add(Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () {
                final sc2 = _scelto;
                if (sc2 == null) return;
                _sch = sc2;
                _durS = sc2.cicliPer(_durMin * 60) * sc2.cicloS;
                _ris = null;
                            _cercaNuova();
              },
              child: const Text('Cerca un\'altra fascia'),
            ),
          ));
        }
      case _Fase.cerca:
        c.add(Row(children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          Expanded(child: Text(_devs.isEmpty ? 'Cerco fasce Polar vicine…' : 'Scegli la fascia:')),
          TextButton(onPressed: _annulla, child: const Text('Annulla')),
        ]));
        for (final d in _devs) {
          c.add(Card(
            child: ListTile(
              leading: const Icon(Icons.monitor_heart_outlined),
              title: Text(d.name),
              subtitle: Text('segnale ${d.rssi} dBm'),
              onTap: () => _avvia(d),
            ),
          ));
        }
      case _Fase.collega:
        c.add(Row(children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          const Expanded(child: Text('Mi collego alla fascia…')),
          TextButton(onPressed: () => _chiudi(null), child: const Text('Annulla')),
        ]));
      case _Fase.registra:
        final rec = _rec;
        if (rec != null && s != null) {
          final attesa = rec.inAttesa;
          if (!attesa) {
            c.add(PacerView(
              schema: s,
              cicli: s.cicliPer(_durMin * 60),
              onCompletato: () => _chiudi(null),
              sessioneS: rec.seconds.toDouble(),
              totaleS: _durS.round(),
            ));
          }
          c.addAll([
            Text(s.nome, style: tt.titleMedium),
            if (attesa)
              Text('Aspetto il segnale pulito: ${rec.secondiPuliti.floor()} s su $kEcgStabileS s', style: tt.bodyMedium),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: attesa
                  ? (rec.secondiPuliti / kEcgStabileS).clamp(0.0, 1.0).toDouble()
                  : (rec.seconds / _durS).clamp(0.0, 1.0).toDouble(),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: () => _chiudi(null), icon: const Icon(Icons.stop), label: const Text('Ferma')),
          ]);
        }
      case _Fase.corsa:
        if (s != null) {
          c.addAll([
            PacerView(
              schema: s,
              cicli: s.cicliPer(_durMin * 60),
              onCompletato: _fineCorsa,
              sessioneS: _trascorsi.toDouble(),
              totaleS: _durS.round(),
            ),
            Text(s.nome, style: tt.titleMedium),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: (_trascorsi / _durS).clamp(0.0, 1.0).toDouble()),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: _ferma, icon: const Icon(Icons.stop), label: const Text('Ferma')),
          ]);
        }
      case _Fase.fine:
        final ris = _ris;
        if (!_conEcg || _rec == null) {
          c.add(Text('Sessione terminata: ${_trascorsi ~/ 60} min ${_trascorsi % 60} s.', style: tt.titleMedium));
        } else if (ris == null) {
          c.add(Text(
            'Non riesco a ricavare un\'analisi affidabile: registrazione troppo breve o troppo rumorosa. Controlla il contatto della fascia.',
            style: tt.bodyMedium?.copyWith(color: cs.error),
          ));
        } else {
          c.add(Text('Sessione registrata e salvata: ${s?.nome ?? ''}.', style: tt.titleMedium));
          c.add(const SizedBox(height: 8));
          c.addAll(_risultati(ris, s, tt, cs));
        }
        c.addAll([
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => setState(() {
              _f = _Fase.riposo;
              _rec = null;
              _ris = null;
            }),
            icon: const Icon(Icons.refresh),
            label: const Text('Nuova sessione'),
          ),
        ]);
    }

    final sessioni = _salvate.where((e) => e.bio != null).toList();
    if (sessioni.isNotEmpty && (_f == _Fase.riposo || _f == _Fase.fine)) {
      c.addAll([
        const SizedBox(height: 24),
        Text('Sessioni con ECG', style: tt.titleMedium),
        const SizedBox(height: 4),
      ]);
      for (final e in sessioni) {
        c.add(Card(
          child: ListTile(
            leading: const Icon(Icons.self_improvement),
            title: Text('${_quando(e.quando)} · ${e.bio}'),
            subtitle: Text('FC ${e.ris.fc.round()} bpm · ${e.ris.durataS.round()} s'),
            onTap: () => setState(() => _vista = e),
            trailing: IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Elimina', onPressed: () => _elimina(e)),
          ),
        ));
      }
    }
    if (_err != null) {
      c.addAll([const SizedBox(height: 12), Text(_err!, style: tt.bodyMedium?.copyWith(color: cs.error))]);
    }
    c.addAll([
      const SizedBox(height: 24),
      Text('Esercizio di respirazione e registrazione descrittiva: non è un trattamento né un esame diagnostico.', style: tt.bodySmall),
    ]);
    return ListView(padding: pad, children: c);
  }
}
