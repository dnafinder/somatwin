import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/ecg.dart';
import '../core/ecg_rec.dart';
import '../core/ecg_ref.dart';
import '../core/hrv.dart';
import '../core/hrv_history.dart';
import '../core/hrv_frag.dart';
import '../core/hrv_import.dart';
import '../core/models.dart';
import '../core/pacer.dart';
import '../core/resonance.dart';
import '../ecg_source.dart';
import '../storage.dart';
import '../core/biofeedback.dart';
import 'confirm.dart';
import 'frag_tab.dart';
import 'pacer_view.dart';
import 'taco.dart';
import 'viridis.dart';

enum _Fase { riposo, cerca, collega, registra, fine }

enum _Modo { tonico, fasico, risonanza, frammentazione }

/// Registra l'ECG dalla fascia Polar H10 (tonico a respiro libero, fasico con pacer, ricerca della risonanza) e ne mostra l'analisi.
class EcgTab extends StatefulWidget {
  final Subject subject;

  /// Chiamato quando una registrazione viene aggiunta all'HRV, perche' la scheda HRV si aggiorni.
  final VoidCallback? onHrvAggiunto;

  /// Chiamato dopo il salvataggio o l'eliminazione di una registrazione (la scheda Biofeedback rilegge la risonanza).
  final VoidCallback? onSalvato;
  const EcgTab({super.key, required this.subject, this.onHrvAggiunto, this.onSalvato});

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
  final _storage = Storage();
  /// Dettaglio per gradino della risonanza, calcolato una volta per registrazione (l'analisi non e' leggera).
  final Expando<List<RisoDettaglio>> _detCache = Expando<List<RisoDettaglio>>();
  final Expando<RisoSpettrogramma> _spgCache = Expando<RisoSpettrogramma>();
  final Expando<List<_RisoCicli>> _cicliCache = Expando<List<_RisoCicli>>();
  List<EcgSalvato> _salvate = [];
  EcgSalvato? _vista;
  bool _appenaSalvata = false;
  EcgSalvato? _ultima;
  _Modo _modo = _Modo.tonico;

  /// Serie RR importata da file per la frammentazione (non salvata nello storico).
  List<double>? _impRr;
  String _impNome = '';
  int _durFas = 120;
  _Modo _modoRec = _Modo.tonico;
  int _durRec = kEcgSecondi;

  /// Gradino in corso nella risonanza (0-4).
  int _gRis = 0;
  ({String id, String name})? _fascia;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _carica();
    _storage.loadFascia().then((f) {
      if (mounted) setState(() => _fascia = f);
    });
  }

  Future<void> _carica() async {
    final l = await _storage.loadEcg(widget.subject.id);
    if (mounted) setState(() => _salvate = l);
  }

  Future<void> _elimina(EcgSalvato e) async {
    if (!await confirmDelete(context, _quando(e.quando))) return;
    await _storage.deleteEcg(widget.subject.id, e.quando);
    if (_vista?.quando == e.quando) _vista = null;
    await _carica();
    widget.onSalvato?.call();
  }

  /// Mette la registrazione nell'HRV, come lettura tonica o fasica, con gli intervalli RR dell'ECG.
  Future<void> _comeHrv(EcgSalvato e) async {
    void dillo(String m) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    }

    final rr = e.ris.rrMs;
    if (rr.length < 20) {
      dillo('Questa registrazione non ha gli intervalli RR salvati: rifai la registrazione.');
      return;
    }
    final lettura = HrvReading('ECG Polar ${_quando(e.quando)}', e.quando, rr);
    final sid = widget.subject.id;
    final pairs = await _storage.loadHrvPairs(sid);
    final d = lettura.durataS;
    if (!e.fasico) {
      if (pairs.any((p) => p.ton?.start == e.quando)) {
        dillo('È già nell\'HRV di ${widget.subject.fullName}.');
        return;
      }
      await _storage.saveHrvPairs(sid, hrvMergePairs(pairs, [HrvPair(lettura, null)]));
      final pt = hrvQuickPoint(lettura);
      if (pt != null) {
        final hist = await _storage.loadHrvHistory(sid);
        await _storage.saveHrvHistory(sid, hrvMergePoints(hist, [pt]));
      }
      widget.onHrvAggiunto?.call();
      dillo(d < 300
          ? 'Aggiunta all\'HRV come tonico, ma dura ${d.round()} s: le misure che chiedono 5 minuti non saranno valide.'
          : 'Aggiunta all\'HRV come lettura tonica di ${widget.subject.fullName}.');
      return;
    }
    if (pairs.any((p) => p.fas?.start == e.quando)) {
      dillo('È già nell\'HRV di ${widget.subject.fullName}.');
      return;
    }
    // Si abbina all'ultima sessione se ha il tonico ma non il fasico, ed e' di meno di 6 ore prima.
    final HrvPair? ultima = pairs.isEmpty ? null : pairs.last;
    final DateTime? ts = ultima?.ton?.start;
    HrvReading? tonico;
    if (ultima != null &&
        ultima.fas == null &&
        ts != null &&
        ts.isBefore(e.quando) &&
        e.quando.difference(ts).inHours < 6) {
      tonico = ultima.ton;
    }
    final rest = [...pairs];
    if (tonico != null) rest.removeLast();
    await _storage.saveHrvPairs(sid, hrvMergePairs(rest, [HrvPair(tonico, lettura)]));
    widget.onHrvAggiunto?.call();
    final avv = d < 60 ? ' Dura ${d.round()} s, sotto il minuto del protocollo.' : '';
    dillo(tonico != null && ts != null
        ? 'Aggiunta all\'HRV come fasico, abbinata al tonico delle ${_ora(ts)}.$avv'
        : 'Aggiunta all\'HRV come fasico, senza tonico abbinato.$avv');
  }

  static String _ora(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Widget _bottoneHrv(EcgSalvato e) => (e.riso != null || e.fram)
      ? const SizedBox.shrink()
      : e.bio != null
          ? const SizedBox.shrink()
          : OutlinedButton.icon(
          onPressed: () => _comeHrv(e),
          icon: const Icon(Icons.monitor_heart_outlined),
          label: Text(e.fasico ? 'Usa come HRV fasico' : 'Usa come HRV tonico'),
        );

  static String _tipo(EcgSalvato e) => e.fram ? 'frammentazione' : e.riso != null ? 'risonanza' : (e.bio != null ? 'biofeedback ${e.bio}' : (e.fasico ? 'fasico' : 'tonico'));

  /// Esito della ricerca della risonanza: candidato, grafico a barre e tabella dei gradini.
  List<Widget> _risoRisultati(RisoEsito e, List<double> rrMs, TextTheme tt, ColorScheme cs) {
    String n(double? v, int d) => v == null ? '–' : v.toStringAsFixed(d);
    final durs = [for (var k = 0; k < e.gradini.length; k++) e.inizi[k + 1] - e.inizi[k]];
    final uguali = durs.every((d) => (d - durs.first).abs() < 0.5);
    final durGrad = uguali
        ? '${durs.first.round()} s ciascuno'
        : '${durs.reduce((a, b) => a < b ? a : b).round()}–${durs.reduce((a, b) => a > b ? a : b).round()} s ciascuno';
    final w = <Widget>[
      Text('Frequenza di risonanza', style: tt.titleMedium),
      const SizedBox(height: 4),
      Text(
        'Protocollo a gradini (Lehrer): ${e.gradini.length} ritmi da ${n(e.gradini.first.atti, 1)} a ${n(e.gradini.last.atti, 1)} atti/min, $durGrad, primi ${kRisoScartoS.round()} s scartati. '
        'Una seduta è un\'indicazione, non una misura definitiva.',
        style: tt.bodySmall,
      ),
      const SizedBox(height: 12),
    ];
    final m = e.migliore;
    if (m == null) {
      w.add(Text(
        'Meno di tre gradini su cinque sono validi (respiro non in linea con il pacer, o tratto troppo disturbato): non posso indicare un ritmo.',
        style: tt.bodyMedium?.copyWith(color: cs.error),
      ));
    } else {
      w.add(Text('Ritmo candidato: ${n(m, 1)} atti/min', style: tt.titleLarge));
      w.add(const SizedBox(height: 4));
      w.add(Text(
        e.concordi
            ? 'LF e ampiezza sono massime allo stesso ritmo.'
            : 'LF massima a ${n(e.perLf, 1)} atti/min, ampiezza massima a ${n(e.perRsa, 1)}: i criteri non coincidono.',
        style: tt.bodyMedium,
      ));
      if (e.aEstremo) {
        w.add(const SizedBox(height: 4));
        w.add(Text(
          'Il candidato è a un estremo del campo provato (${n(kRisoRitmi.first, 1)}–${n(kRisoRitmi.last, 1)} atti/min): la risonanza potrebbe stare oltre.',
          style: tt.bodyMedium?.copyWith(color: cs.error),
        ));
      }
    }
    w.addAll([
      const SizedBox(height: 8),
      Text('Tacogramma', style: tt.titleSmall),
      TacoView(
        rrMs: rrMs,
        marcatori: [for (var k = 0; k < e.gradini.length; k++) e.inizi[k]],
        etichette: [for (final g in e.gradini) g.atti.toStringAsFixed(1)],
      ),
      const SizedBox(height: 12),
      SizedBox(
        height: 190,
        width: double.infinity,
        child: CustomPaint(painter: _RisoPainter(e, cs.primary, const Color(0xFFE040D0), cs.onSurface, cs.outlineVariant)),
      ),
      const SizedBox(height: 4),
      Text('Potenza LF (colore del tema) e ampiezza picco-valle (magenta), in % del massimo. Barre vuote: gradino non valido.', style: tt.bodySmall),
      const SizedBox(height: 8),
    ]);
    bool forte(RisoGradino g) => m != null && g.atti == m;
    w.add(_tabella(
      const ['ritmo\natti/min', 'LF\nms²', 'ampiezza\nbpm'],
      [
        for (final g in e.gradini) [n(g.atti, 1), g.valido ? n(g.lf, 0) : '–', g.valido ? n(g.rsa, 1) : '–']
      ],
      [for (final g in e.gradini) forte(g)],
      tt,
      cs,
    ));
    for (final g in e.gradini) {
      if (g.valido) continue;
      w.add(Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          '${n(g.atti, 1)} atti/min: ${g.durataS <= 0 ? 'dati insufficienti' : g.inLinea ? 'tratto troppo breve' : 'respiro misurato ${n(g.respiro, 1)}, fuori dal pacer'}.',
          style: tt.bodySmall,
        ),
      ));
    }
    final det = (_detCache[rrMs] ??= risoDettaglio(rrMs, e));
    if (det.any((d) => d.valido)) {
      w.addAll(_risoDettaglio(det, e.migliore, tt, cs));
      w.addAll(_risoPoincare(det, e.migliore, tt, cs));
      final spg = (_spgCache[rrMs] ??= risoSpettrogramma(rrMs));
      if (spg != null) w.addAll(_risoSpettrogramma(spg, e, tt, cs));
    }
    w.add(const SizedBox(height: 16));
    return w;
  }

  /// Tabella di colonne numeriche: intestazione su due righe, numeri a destra, righe separate da un filetto
  /// e riga evidenziata (e in grassetto) per il ritmo candidato.
  Widget _tabella(List<String> teste, List<List<String>> righe, List<bool> evid, TextTheme tt, ColorScheme cs) {
    Widget c(String t, {bool testa = false, bool forte = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: Text(
            t,
            textAlign: TextAlign.right,
            style: (testa ? tt.labelSmall : tt.bodyMedium)?.copyWith(fontWeight: forte ? FontWeight.w700 : null),
          ),
        );
    return Table(
      defaultColumnWidth: const FlexColumnWidth(1),
      defaultVerticalAlignment: TableCellVerticalAlignment.bottom,
      border: TableBorder(horizontalInside: BorderSide(color: cs.outlineVariant, width: 0.6)),
      children: [
        TableRow(children: [for (final t in teste) c(t, testa: true)]),
        for (var i = 0; i < righe.length; i++)
          TableRow(
            decoration: evid[i] ? BoxDecoration(color: cs.primary.withAlpha(34)) : null,
            children: [for (final t in righe[i]) c(t, forte: evid[i])],
          ),
      ],
    );
  }

  /// Spettro, potenza al pacer, RMSSD e SDNN di ogni gradino.
  List<Widget> _risoDettaglio(List<RisoDettaglio> det, double? migliore, TextTheme tt, ColorScheme cs) {
    String n(double? v, int d) => v == null ? '–' : v.toStringAsFixed(d);
    final fuori = det.any((d) => d.valido && !d.inLinea);
    return [
      Text('Dettaglio per gradino', style: tt.titleSmall),
      const SizedBox(height: 4),
      SizedBox(
        height: 20 + 58.0 * det.length,
        width: double.infinity,
        child: CustomPaint(painter: _RisoSpettriPainter(det, cs.primary, cs.primary.withAlpha(40), cs.onSurface, cs.outlineVariant)),
      ),
      const SizedBox(height: 4),
      Text(
        'Spettro per gradino, frequenza in Hz. Linea: ritmo del pacer. Fascia: ±${kRisoBandaHz.toString()} Hz.',
        style: tt.bodySmall,
      ),
      const SizedBox(height: 12),
      Text('Cicli per gradino', style: tt.titleSmall),
      const SizedBox(height: 4),
      SizedBox(
        height: 24 + 64.0 * det.length,
        width: double.infinity,
        child: CustomPaint(
          painter: _RisoCicliPainter(
            (_cicliCache[det] ??= _risoCicli(det)),
            const Color(0xFFE040D0),
            cs.primary,
            cs.onSurface,
            cs.outlineVariant,
          ),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'Sinistra: cicli dal picco di FC con la media (magenta). Destra: ampiezza picco-valle di ogni ciclo, in bpm. Stesse scale in tutti i gradini.',
        style: tt.bodySmall,
      ),
      const SizedBox(height: 8),
      _tabella(
        const ['ritmo\natti/min', 'RMSSD\nms', 'SDNN\nms', 'al pacer\nms²', 'quota\n%'],
        [
          for (final d in det)
            ['${n(d.atti, 1)}${d.valido && !d.inLinea ? ' *' : ''}', n(d.rmssd, 0), n(d.sdnn, 0), n(d.potPacer, 0), n(d.quotaPacer, 0)]
        ],
        [for (final d in det) migliore != null && d.atti == migliore],
        tt,
        cs,
      ),
      const SizedBox(height: 4),
      Text(
        'Al pacer: potenza nella fascia del pacer. Quota: sua % sul totale. Evidenziato: candidato.'
        '${fuori ? ' * Respiro fuori dal pacer: gradino escluso dalla scelta.' : ''}',
        style: tt.bodySmall,
      ),
      const SizedBox(height: 12),
    ];
  }

  /// Poincare di ogni gradino: RR contro RR successivo, stessi assi in tutte le tessere, ellisse a 1 SD.
  List<Widget> _risoPoincare(List<RisoDettaglio> det, double? migliore, TextTheme tt, ColorScheme cs) {
    final ok = [for (final d in det) if (d.valido && d.rr.length >= 30) d];
    if (ok.isEmpty) return const [];
    var lo = double.infinity, hi = double.negativeInfinity;
    for (final d in ok) {
      for (final v in d.rr) {
        if (v < lo) lo = v;
        if (v > hi) hi = v;
      }
    }
    final pad = (hi - lo) * 0.08;
    lo -= pad;
    hi += pad;
    String n(double? v) => v == null ? '–' : v.toStringAsFixed(0);
    return [
      Text('Poincaré per gradino', style: tt.titleSmall),
      const SizedBox(height: 4),
      LayoutBuilder(builder: (context, c) {
        const gap = 8.0;
        final tile = (c.maxWidth - 2 * gap) / 3;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final d in ok)
              SizedBox(
                width: tile,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: tile,
                    height: tile,
                    child: CustomPaint(painter: _RisoPoincarePainter(d, lo, hi, cs.primary.withAlpha(150), cs.onSurface, cs.outlineVariant)),
                  ),
                  Text(
                    '${d.atti.toStringAsFixed(1)} atti/min',
                    style: tt.labelMedium?.copyWith(fontWeight: migliore != null && d.atti == migliore ? FontWeight.w700 : null),
                  ),
                  Text('SD1 ${n(d.sd1)} · SD2 ${n(d.sd2)}', style: tt.bodySmall),
                ]),
              ),
          ],
        );
      }),
      const SizedBox(height: 4),
      Text(
        'RR contro RR successivo (ms), stessi assi. Ellisse a 1 SD.',
        style: tt.bodySmall,
      ),
      const SizedBox(height: 12),
    ];
  }

  /// Spettrogramma dell'intera seduta con il ritmo del pacer sovrapposto.
  List<Widget> _risoSpettrogramma(RisoSpettrogramma g, RisoEsito e, TextTheme tt, ColorScheme cs) {
    return [
      Text('Spettrogramma della seduta', style: tt.titleSmall),
      const SizedBox(height: 4),
      SizedBox(
        height: 190,
        width: double.infinity,
        child: CustomPaint(painter: _RisoSpecgramPainter(g, e.inizi, [for (final x in e.gradini) x.atti], cs.onSurface)),
      ),
      const SizedBox(height: 4),
      Text(
        'Colore: potenza tra 0.04 e 0.16 Hz. Tratteggio: ritmo del pacer.',
        style: tt.bodySmall,
      ),
      const SizedBox(height: 12),
    ];
  }

  static String _quando(DateTime d) {
    String z(int v) => v.toString().padLeft(2, '0');
    return '${z(d.day)}/${z(d.month)}/${d.year} ${z(d.hour)}:${z(d.minute)}';
  }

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

  List<Widget> _importaBlocco(TextTheme tt) => [
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _importaFram,
          icon: const Icon(Icons.upload_file),
          label: const Text('Importa un file RR'),
        ),
        if (_impRr != null) ...[
          const SizedBox(height: 12),
          Text('File importato: $_impNome', style: tt.bodySmall),
          FragView(rr: _impRr!),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: () => setState(() => _impRr = null), child: const Text('Chiudi')),
          ),
        ],
      ];

  Future<void> _importaFram() async {
    void dillo(String m) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    }

    final f = await FilePicker.pickFile();
    if (f == null) return;
    try {
      final all = hrvReadExport(await f.readAsBytes(), fileName: f.name);
      var best = all.first;
      for (final r in all) {
        if (r.rr.length > best.rr.length) best = r;
      }
      if (best.rr.length < kFragMinBeats) {
        dillo('Servono almeno $kFragMinBeats battiti: questo file ne ha ${best.rr.length}.');
        return;
      }
      if (best.rr.length > 6000) {
        dillo('Troppo lungo (${best.rr.length} battiti): importa un tratto di circa 20 minuti, fino a 6000 battiti.');
        return;
      }
      if (!mounted) return;
      setState(() {
        _impRr = best.rr;
        _impNome = best.name;
      });
    } on HrvImportException catch (e) {
      dillo(e.message);
    } catch (e) {
      dillo('Importazione non riuscita: $e');
    }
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
    _modoRec = _modo;
    _durRec = switch (_modo) {
      _Modo.tonico => kEcgSecondi,
      _Modo.fasico => _durFas,
      _Modo.risonanza => kRisoTotaleS.round(),
      _Modo.frammentazione => kFragSecondi,
    };
    _rec = EcgRec(((_durRec + kEcgMargine) * kEcgFs).round(), stabileS: kEcgStabileS);
    _ris = null;
    _ultima = null;
    _appenaSalvata = false;
    _gRis = 0;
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
        ris = ecgAnalizza(rec.uv, fs: kEcgFs, skipS: 0, guidato: _modoRec == _Modo.fasico || _modoRec == _Modo.risonanza);
      } catch (_) {
        ris = null;
      }
    }
    setState(() {
      _err = errore;
      _ris = ris;
      _f = (rec != null && rec.n > 0) ? _Fase.fine : _Fase.riposo;
    });
    if (ris != null && rec != null) {
      // Ora di inizio della registrazione stabile.
      final inizio = DateTime.now().subtract(Duration(seconds: rec.seconds.round()));
      final riso = _modoRec == _Modo.risonanza ? risoAnalizza(ris.rrMs) : null;
      final salvato = EcgSalvato(inizio, ris, fasico: _modoRec == _Modo.fasico, riso: riso, fram: _modoRec == _Modo.frammentazione);
      _ultima = salvato;
      _storage.addEcg(widget.subject.id, salvato).then((_) async {
        _appenaSalvata = true;
        await _carica();
        widget.onSalvato?.call();
      }).catchError((Object _) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Salvataggio non riuscito: il risultato resta solo su questo schermo.')));
        }
      });
    }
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

  /// Riga con la soglia di riferimento sotto il valore; in rosso se il valore e' oltre la soglia.
  Widget _rigaRif(String k, String v, EcgRif? r, TextTheme tt, ColorScheme cs) {
    if (r == null) return _riga(k, v, tt);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 5, child: Text(k, style: tt.bodyMedium)),
          Expanded(
            flex: 4,
            child: Text(v,
                style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: r.fuori ? cs.error : null)),
          ),
        ]),
        Text('Soglia: ${r.soglia}', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        if (r.avviso != null) Text(r.avviso!, style: tt.bodySmall?.copyWith(color: cs.error)),
      ]),
    );
  }

  List<Widget> _risultati(EcgAnalisi a, TextTheme tt, ColorScheme cs, {bool fasico = false}) {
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
        'Linea spessa: media di ${a.battitiMedia} battiti allineati su R. Linee sottili: singoli battiti. Righe tratteggiate: inizio della P, inizio e fine del QRS, fine della T (metodo della tangente).',
        style: tt.bodySmall,
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 340,
        width: double.infinity,
        child: CustomPaint(painter: _BeatPainter(a, cs.primary, cs.onSurface, cs.outlineVariant)),
      ),
      const SizedBox(height: 16),
      Text('Ritmo e variabilità', style: tt.titleMedium),
      _riga('Frequenza cardiaca', '${a.fc.round()} bpm (${a.fcQ1.round()}–${a.fcQ3.round()})', tt),
      _riga('RMSSD', _v(a.rmssd, 0, 'ms'), tt),
      _riga('SDNN', _v(a.sdnn, 0, 'ms'), tt),
      _riga('pNN50', _v(a.pnn50, 1, '%'), tt),
      _riga('pNN20', _v(a.pnn20, 1, '%'), tt),
      _riga('Respiro (dal ritmo)', _v(a.respRr, 1, 'atti/min'), tt),
      _riga('Respiro (dall\'ampiezza di R)', _v(a.respR, 1, 'atti/min'), tt),
      if (fasico)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(
            a.respRr == null
                ? 'Respiro guidato a 6 atti/min: il ritmo del respiro non emerge dal tracciato.'
                : respiroInLinea(a.respRr)
                    ? 'Respiro in linea con i 6 atti/min guidati.'
                    : 'Respiro lontano dai 6 atti/min guidati: la lettura non è un vero fasico.',
            style: tt.bodySmall?.copyWith(color: respiroInLinea(a.respRr) ? null : cs.error),
          ),
        ),
      _riga('Battiti rilevati', '${a.battiti} su ${a.durataS.round()} s', tt),
      _riga('Battiti atipici esclusi', '${a.atipici}', tt),
      _riga('Esclusi dal battito medio', '${a.formaScartati}', tt),
      const SizedBox(height: 12),
      Text('Intervalli e ampiezze', style: tt.titleMedium),
      _rigaRif('PR', _v(a.pr, 0, 'ms'), ecgRifPr(a.pr), tt, cs),
      _rigaRif('QRS', _v(a.qrs, 0, 'ms'), ecgRifQrs(a.qrs), tt, cs),
      _riga('QT (tangente)', _v(a.qt, 0, 'ms'), tt),
      _rigaRif('QTc Bazett', _v(a.qtcB, 0, 'ms'), ecgRifQtcB(a.qtcB, maschio: widget.subject.sex == Sex.male), tt, cs),
      _riga('QTc Fridericia', _v(a.qtcF, 0, 'ms'), tt),
      _riga('Onda R', _v(a.ampR, 0, 'µV'), tt),
      _riga('Onda P', _v(a.ampP, 0, 'µV'), tt),
      _riga('Onda T', _v(a.ampT, 0, 'µV'), tt),
      _riga('Onde T positive', _v(a.tPositive, 0, '%'), tt),
      _rigaRif('Punto J', _v(a.ampJ, 0, 'µV'), ecgRifJ(a.ampJ), tt, cs),
      _riga('ST a 60 ms da J', _v(a.st60, 0, 'µV'), tt),
    ]);
    return w;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final rec = _rec;
    final vista = _vista;
    if (vista != null) {
      return ListView(padding: EdgeInsets.fromLTRB(16, 16, 16, 32 + MediaQuery.of(context).viewPadding.bottom), children: [
        Text('Registrazione ${vista.fram ? 'per la frammentazione' : vista.riso != null ? 'di risonanza' : (vista.bio != null ? 'di biofeedback (${vista.bio})' : (vista.fasico ? 'fasica' : 'tonica'))} del ${_quando(vista.quando)}', style: tt.titleLarge),
        const SizedBox(height: 12),
        if (vista.riso != null) ..._risoRisultati(vista.riso!, vista.ris.rrMs, tt, cs),
        if (vista.fram) FragView(rr: vista.ris.rrMs),
        ..._risultati(vista.ris, tt, cs, fasico: vista.fasico),
        const SizedBox(height: 16),
        _bottoneHrv(vista),
        const SizedBox(height: 8),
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
    final children = <Widget>[
      Text('ECG da fascia Polar', style: tt.titleLarge),
      const SizedBox(height: 8),
      Text(
        'Registra l\'ECG (130 Hz) e ne ricava battito medio, intervalli, ampiezze, respiro e variabilità. '
        'Tonico: 5 minuti a respiro libero. Fasico: respiro guidato a 6 atti al minuto (5 secondi in, 5 out). '
        'Risonanza: 15 minuti di respiro guidato a cinque ritmi decrescenti, per trovare quello che dà la massima oscillazione del cuore. '
        'Frammentazione: 20 minuti a respiro libero, per misurare quanto il ritmo è frammentato (PIP e PSS). '
        'Il conteggio parte quando il segnale è pulito da $kEcgStabileS secondi. '
        'La registrazione può diventare la lettura tonica o fasica dell\'HRV. '
        'Fascia umida e ben aderente, seduto, fermo, respiro spontaneo. '
        'Chiudi Polar Beat e Polar Flow: la fascia parla con una sola app alla volta. '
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
      children.addAll([
        const SizedBox(height: 20),
        Text('Frammentazione', style: tt.titleMedium),
        const SizedBox(height: 4),
        Text('Qui si può importare un file RR di circa 20 minuti e vederne la frammentazione (PIP e PSS).', style: tt.bodySmall),
        ..._importaBlocco(tt),
      ]);
    } else {
      switch (_f) {
        case _Fase.riposo:
          children.addAll([
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final (m, t) in [
                (_Modo.tonico, 'Tonico 5 min'),
                (_Modo.fasico, 'Fasico'),
                (_Modo.risonanza, 'Risonanza'),
                (_Modo.frammentazione, 'Frammentazione'),
              ])
                ChoiceChip(label: Text(t), selected: _modo == m, onSelected: (_) => setState(() => _modo = m)),
            ]),
            if (_modo == _Modo.frammentazione) ...[
              const SizedBox(height: 12),
              Text(
                'Circa 20 minuti, seduto e fermo, respiro spontaneo: oltre mille battiti. '
                'È un test a parte e non va nell\'HRV. Misura la frammentazione del ritmo (PIP e PSS).',
                style: tt.bodySmall,
              ),
              ..._importaBlocco(tt),
            ],
            if (_modo == _Modo.fasico) ...[
              const SizedBox(height: 12),
              Text('Durata del fasico: minimo 1 minuto, meglio 2, ideale 5.', style: tt.bodySmall),
              const SizedBox(height: 4),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 60, label: Text('1 min')),
                  ButtonSegment(value: 120, label: Text('2 min')),
                  ButtonSegment(value: 300, label: Text('5 min')),
                ],
                selected: {_durFas},
                onSelectionChanged: (v) => setState(() => _durFas = v.first),
              ),
            ],
            if (_modo == _Modo.risonanza) ...[
              const SizedBox(height: 12),
              Text(
                'Circa quindici minuti, seduto e fermo: cinque gradini di circa 3 minuti a ${kRisoRitmi.map((r) => r.toStringAsFixed(1)).join(', ')} atti/min. '
                'Ogni gradino finisce a respiro completo, perciò dura qualche secondo in più o in meno dei 3 minuti. '
                'Segui il cerchio: il ritmo cambia da solo a ogni gradino. Respira col diaframma, senza forzare.',
                style: tt.bodySmall,
              ),
            ],
            const SizedBox(height: 16),
            if (_fascia != null) ...[
              FilledButton.icon(
                onPressed: () => _avvia(EcgDev(_fascia!.id, _fascia!.name, 0)),
                icon: const Icon(Icons.bluetooth_connected),
                label: Text('Collega ${_fascia!.name}'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _cerca,
                icon: const Icon(Icons.bluetooth_searching),
                label: const Text('Cerca un\'altra fascia'),
              ),
            ] else
              FilledButton.icon(
                onPressed: _cerca,
                icon: const Icon(Icons.bluetooth_searching),
                label: const Text('Cerca la fascia'),
              ),
          ]);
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
            final attesa = rec.inAttesa;
            if (_modoRec == _Modo.fasico) {
              children.add(PacerView(
                schema: kBioPredefiniti.first,
                sessioneS: attesa ? null : rec.seconds.toDouble(),
                totaleS: attesa ? null : _durRec,
              ));
            }
            if (_modoRec == _Modo.risonanza && !attesa) {
              // Il gradino passa al successivo solo a respiro completo: lo guida il pacer, che conta i suoi atti.
              final g = _gRis;
              final ultimo = g >= kRisoRitmi.length - 1;
              children.addAll([
                Text('Gradino ${g + 1} di ${kRisoRitmi.length}: ${kRisoRitmi[g].toStringAsFixed(1)} atti/min', style: tt.titleMedium),
                PacerView(
                  key: ValueKey(g),
                  schema: BioSchema.respiro('', kRisoRitmi[g]),
                  cicli: ultimo ? null : risoCicli(kRisoRitmi[g]),
                  onCompletato: ultimo
                      ? null
                      : () {
                          if (mounted) setState(() => _gRis = g + 1);
                        },
                  sessioneS: rec.seconds.toDouble(),
                  totaleS: _durRec,
                ),
              ]);
            }
            children.addAll([
              if (attesa || _modoRec == _Modo.tonico || _modoRec == _Modo.frammentazione)
                Text(
                  attesa
                      ? 'Aspetto il segnale pulito: ${rec.secondiPuliti.floor()} s su $kEcgStabileS s'
                      : '${math.min(rec.seconds.floor(), _durRec)} s su $_durRec s',
                  style: tt.titleMedium,
                ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: attesa
                    ? (rec.secondiPuliti / kEcgStabileS).clamp(0.0, 1.0).toDouble()
                    : (rec.seconds / _durRec).clamp(0.0, 1.0).toDouble(),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 160,
                width: double.infinity,
                child: CustomPaint(painter: _TracePainter(rec.recenti, cs.primary, cs.outlineVariant)),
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
                  ? 'Registrazione completa: $_durRec s.'
                  : 'Registrazione parziale: ${rec.seconds.toStringAsFixed(0)} s su $_durRec.',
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
              if (_appenaSalvata) {
                children.add(Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('Analisi salvata nello storico di ${widget.subject.fullName}.', style: tt.bodySmall),
                ));
              }
              final u = _ultima;
              if (u != null) {
                children.addAll([_bottoneHrv(u), const SizedBox(height: 12)]);
              }
              final ru = _ultima?.riso;
              if (ru != null) children.addAll(_risoRisultati(ru, ris.rrMs, tt, cs));
              if (_ultima?.fram ?? false) children.add(FragView(rr: ris.rrMs));
              children.addAll(_risultati(ris, tt, cs, fasico: _modoRec == _Modo.fasico));
            }
            children.addAll([
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => setState(() => _f = _Fase.riposo),
                icon: const Icon(Icons.refresh),
                label: const Text('Nuova registrazione'),
              ),
            ]);
          }
      }
    }

    if (_salvate.isNotEmpty && (_f == _Fase.riposo || _f == _Fase.fine)) {
      children.addAll([
        const SizedBox(height: 24),
        Text('Registrazioni salvate', style: tt.titleMedium),
        const SizedBox(height: 4),
      ]);
      for (final e in _salvate) {
        final r = e.ris;
        children.add(Card(
          child: ListTile(
            leading: const Icon(Icons.monitor_heart_outlined),
            title: Text('${_quando(e.quando)} · ${_tipo(e)}'),
            subtitle: Text(
                'FC ${r.fc.round()} bpm · QRS ${r.qrs.round()} ms${r.qtcF == null ? '' : ' · QTcF ${r.qtcF!.round()} ms'}'),
            onTap: () => setState(() => _vista = e),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Elimina',
              onPressed: () => _elimina(e),
            ),
          ),
        ));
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

    return ListView(padding: EdgeInsets.fromLTRB(16, 16, 16, 32 + MediaQuery.of(context).viewPadding.bottom), children: children);
  }
}

/// Barre per gradino: potenza LF e ampiezza picco-valle, ciascuna rapportata al proprio massimo tra i gradini validi.
class _RisoPainter extends CustomPainter {
  final RisoEsito e;
  final Color cLf;
  final Color cRsa;
  final Color ink;
  final Color grid;
  _RisoPainter(this.e, this.cLf, this.cRsa, this.ink, this.grid);

  void _txt(Canvas c, String t, double x, double y, {double fs = 11, bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(color: ink, fontSize: fs, fontWeight: bold ? FontWeight.w600 : FontWeight.w400),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(x - tp.width / 2, y));
  }

  @override
  void paint(Canvas canvas, Size size) {
    const padL = 8.0, padR = 8.0, padT = 8.0, padB = 24.0;
    final w = size.width - padL - padR;
    final h = size.height - padT - padB;
    final n = e.gradini.length;
    if (n == 0 || w <= 0 || h <= 0) return;
    var mLf = 0.0, mRsa = 0.0;
    for (final g in e.gradini) {
      if (!g.valido) continue;
      if (g.lf! > mLf) mLf = g.lf!;
      if (g.rsa! > mRsa) mRsa = g.rsa!;
    }
    canvas.drawLine(Offset(padL, padT + h), Offset(padL + w, padT + h), Paint()
      ..color = grid
      ..strokeWidth = 1);
    final slot = w / n;
    final bw = slot * 0.3;
    for (var i = 0; i < n; i++) {
      final g = e.gradini[i];
      final cx = padL + slot * (i + 0.5);
      final best = e.migliore != null && g.atti == e.migliore;
      if (best) {
        canvas.drawRect(
          Rect.fromLTWH(padL + slot * i + 2, padT, slot - 4, h),
          Paint()..color = ink.withAlpha(24),
        );
      }
      void barra(double? v, double mx, Color col, double x0) {
        final fill = Paint()..color = col;
        final edge = Paint()
          ..color = col
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5;
        if (g.valido && v != null && mx > 0) {
          final bh = (v / mx) * h;
          canvas.drawRect(Rect.fromLTWH(x0, padT + h - bh, bw, bh), fill);
        } else {
          canvas.drawRect(Rect.fromLTWH(x0, padT + h - h * 0.08, bw, h * 0.08), edge);
        }
      }

      barra(g.lf, mLf, cLf, cx - bw - 1);
      barra(g.rsa, mRsa, cRsa, cx + 1);
      _txt(canvas, g.atti.toStringAsFixed(1), cx, padT + h + 5, bold: best);
    }
  }

  @override
  bool shouldRepaint(covariant _RisoPainter old) => old.e != e;
}

/// Spettri dei gradini della risonanza, uno sopra l'altro, con la stessa scala verticale e la fascia del pacer.
/// Cicli respiratori di un gradino: segmenti di FC lunghi un periodo del pacer, a partire da ogni picco, e ampiezza picco-valle di ogni ciclo.
class _RisoCicli {
  final double atti;
  final bool valido;
  final List<List<double>> segs;
  final List<double> amps;
  const _RisoCicli(this.atti, this.valido, this.segs, this.amps);
}

List<_RisoCicli> _risoCicli(List<RisoDettaglio> det) {
  final out = <_RisoCicli>[];
  for (final d in det) {
    final h = d.valido ? analyzeHrv(d.rr) : null;
    if (h == null) {
      out.add(_RisoCicli(d.atti, false, const [], const []));
      continue;
    }
    final cyc = (60 / d.atti * kHrvFs).round();
    final hrx = h.hrx, pks = h.peaks;
    final segs = <List<double>>[];
    for (var i = 0; i < pks.length; i++) {
      if (pks[i] + cyc <= hrx.length) segs.add(hrx.sublist(pks[i], pks[i] + cyc));
    }
    final amps = <double>[];
    for (var i = 0; i + 1 < pks.length; i++) {
      int? tr;
      for (final q in h.troughs) {
        if (q > pks[i] && q < pks[i + 1]) {
          tr = q;
          break;
        }
      }
      if (tr != null) amps.add((hrx[pks[i]] + hrx[pks[i + 1]]) / 2 - hrx[tr]);
    }
    out.add(_RisoCicli(d.atti, true, segs, amps));
  }
  return out;
}

class _RisoCicliPainter extends CustomPainter {
  final List<_RisoCicli> c;
  final Color media;
  final Color barra;
  final Color ink;
  final Color grid;
  _RisoCicliPainter(this.c, this.media, this.barra, this.ink, this.grid);

  void _txt(Canvas cv, String t, double x, double y, {double fs = 10, bool destra = false, bool centro = false}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: ink, fontSize: fs)),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = centro ? x - tp.width / 2 : (destra ? x - tp.width : x);
    tp.paint(cv, Offset(dx, y));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (c.isEmpty) return;
    const padL = 30.0, padB = 22.0, gap = 22.0;
    final wTot = size.width - padL - 8;
    final wL = wTot * 0.6, wR = wTot - wL - gap;
    final h = size.height - padB;
    if (wL <= 20 || wR <= 20 || h <= 0) return;
    var lo = 1e9, hi = -1e9, tmax = 0.0, amax = 0.0, nmax = 1;
    for (final g in c) {
      if (!g.valido) continue;
      tmax = math.max(tmax, 60 / g.atti);
      for (final sg in g.segs) {
        for (final v in sg) {
          lo = math.min(lo, v);
          hi = math.max(hi, v);
        }
      }
      for (final a in g.amps) {
        amax = math.max(amax, a);
      }
      nmax = math.max(nmax, g.amps.length);
    }
    if (hi <= lo || tmax <= 0 || amax <= 0) return;
    final pad = math.max(1.0, (hi - lo) * 0.06);
    lo -= pad;
    hi += pad;
    amax *= 1.15;
    final rowH = h / c.length;
    final gridP = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final seg = Paint()
      ..color = ink.withAlpha(70)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    final mp = Paint()
      ..color = media
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    double px(double t) => padL + t / tmax * wL;
    double py(double v, double top, double hh) => top + (1 - (v - lo) / (hi - lo)) * hh;
    for (var r = 0; r < c.length; r++) {
      final g = c[r];
      final top = r * rowH + 3, bot = (r + 1) * rowH - 3, hh = bot - top;
      canvas.drawLine(Offset(padL, bot), Offset(size.width - 8, bot), gridP);
      _txt(canvas, '${g.atti.toStringAsFixed(1)} atti/min', padL + 4, top);
      if (!g.valido || g.segs.isEmpty) {
        _txt(canvas, 'dati insufficienti', padL + 4, top + hh / 2 - 6);
        continue;
      }
      final n = g.segs.first.length;
      Path curva(List<double> v) {
        final p = Path();
        for (var i = 0; i < v.length; i++) {
          final x = px(i / kHrvFs), y = py(v[i], top, hh);
          if (i == 0) {
            p.moveTo(x, y);
          } else {
            p.lineTo(x, y);
          }
        }
        return p;
      }

      for (final sg in g.segs) {
        canvas.drawPath(curva(sg), seg);
      }
      canvas.drawPath(
        curva([for (var i = 0; i < n; i++) g.segs.map((sg) => sg[i]).reduce((a, b) => a + b) / g.segs.length]),
        mp,
      );
      // ampiezza per ciclo
      final x0 = padL + wL + gap;
      final bw = wR / nmax;
      for (var i = 0; i < g.amps.length; i++) {
        final y = bot - g.amps[i] / amax * hh;
        canvas.drawRect(Rect.fromLTRB(x0 + i * bw + 0.6, y, x0 + (i + 1) * bw - 0.6, bot), Paint()..color = barra);
      }
      if (g.amps.isNotEmpty) {
        var m = 0.0;
        for (final a in g.amps) {
          m += a;
        }
        m /= g.amps.length;
        final ym = bot - m / amax * hh;
        canvas.drawLine(
          Offset(x0, ym),
          Offset(x0 + wR, ym),
          Paint()
            ..color = media
            ..strokeWidth = 1.6,
        );
        _txt(canvas, '${m.toStringAsFixed(1)} bpm', x0 + wR, top, destra: true);
      }
    }
    for (var k = 0; k <= tmax.floor(); k += 2) {
      _txt(canvas, '$k', px(k.toDouble()), h + 3, centro: true);
    }
    _txt(canvas, 's dal picco di FC', padL + wL / 2, h + 12, centro: true, fs: 9);
    _txt(canvas, 'ciclo', padL + wL + gap + wR / 2, h + 12, centro: true, fs: 9);
  }

  @override
  bool shouldRepaint(covariant _RisoCicliPainter old) => old.c != c;
}

class _RisoSpettriPainter extends CustomPainter {
  final List<RisoDettaglio> d;
  final Color curva;
  final Color banda;
  final Color ink;
  final Color grid;
  _RisoSpettriPainter(this.d, this.curva, this.banda, this.ink, this.grid);

  static const double _fa = 0.04, _fb = 0.16;

  void _txt(Canvas c, String t, double x, double y, {double fs = 10, bool destra = false, bool centro = false}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: ink, fontSize: fs)),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = centro ? x - tp.width / 2 : (destra ? x - tp.width : x);
    tp.paint(c, Offset(dx, y));
  }

  @override
  void paint(Canvas canvas, Size size) {
    const padL = 14.0, padR = 14.0, padB = 20.0;
    final w = size.width - padL - padR;
    final h = size.height - padB;
    if (d.isEmpty || w <= 0 || h <= 0) return;
    var ymax = 0.0;
    for (final x in d) {
      if (!x.valido) continue;
      for (var i = 0; i < x.f.length; i++) {
        if (x.f[i] >= _fa && x.f[i] <= _fb && x.p[i] > ymax) ymax = x.p[i];
      }
    }
    if (ymax <= 0) return;
    double px(double f) => padL + (f - _fa) / (_fb - _fa) * w;
    final rowH = h / d.length;
    final gridP = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final linea = Paint()
      ..color = curva
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final pacer = Paint()
      ..color = ink.withAlpha(120)
      ..strokeWidth = 1;
    for (var r = 0; r < d.length; r++) {
      final x = d[r];
      final top = r * rowH + 3;
      final bot = (r + 1) * rowH - 3;
      final hh = bot - top;
      final f0 = x.atti / 60;
      canvas.drawRect(
        Rect.fromLTRB(px(f0 - kRisoBandaHz), top, px(f0 + kRisoBandaHz), bot),
        Paint()..color = banda,
      );
      canvas.drawLine(Offset(padL, bot), Offset(padL + w, bot), gridP);
      canvas.drawLine(Offset(px(f0), top), Offset(px(f0), bot), pacer);
      _txt(canvas, '${x.atti.toStringAsFixed(1)} atti/min', padL + w - 2, top, destra: true);
      if (!x.valido) {
        _txt(canvas, 'dati insufficienti', padL + 2, top + hh / 2 - 6);
        continue;
      }
      final path = Path();
      var primo = true;
      for (var i = 0; i < x.f.length; i++) {
        if (x.f[i] < _fa || x.f[i] > _fb) continue;
        final xx = px(x.f[i]);
        final yy = bot - x.p[i] / ymax * hh * 0.95;
        if (primo) {
          path.moveTo(xx, yy);
          primo = false;
        } else {
          path.lineTo(xx, yy);
        }
      }
      canvas.drawPath(path, linea);
    }
    for (var k = 0; k <= 6; k++) {
      final f = _fa + k * 0.02;
      _txt(canvas, f.toStringAsFixed(2), px(f), h + 3, centro: true);
    }
  }

  @override
  bool shouldRepaint(covariant _RisoSpettriPainter old) => old.d != d || old.curva != curva;
}

/// Poincare di un gradino: punti (RR, RR successivo) ed ellisse a 1 SD centrata sulla media, con SD1 perpendicolare e SD2 lungo la diagonale.
class _RisoPoincarePainter extends CustomPainter {
  final RisoDettaglio d;
  final double lo;
  final double hi;
  final Color punti;
  final Color ink;
  final Color grid;
  _RisoPoincarePainter(this.d, this.lo, this.hi, this.punti, this.ink, this.grid);

  void _txt(Canvas c, String t, double x, double y, {bool destra = false}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: ink.withAlpha(170), fontSize: 8.5)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(destra ? x - tp.width : x, y));
  }

  @override
  void paint(Canvas canvas, Size size) {
    const padL = 24.0, padB = 11.0, padT = 3.0, padR = 3.0;
    final w = size.width - padL - padR;
    final h = size.height - padT - padB;
    if (w <= 10 || h <= 10 || !(hi > lo) || d.rr.length < 3) return;
    double px(double v) => padL + (v - lo) / (hi - lo) * w;
    double py(double v) => padT + (1 - (v - lo) / (hi - lo)) * h;
    final cornice = Paint()
      ..color = grid
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(Rect.fromLTWH(padL, padT, w, h), cornice);
    canvas.drawLine(Offset(px(lo), py(lo)), Offset(px(hi), py(hi)), cornice);
    final dot = Paint()..color = punti;
    for (var i = 0; i + 1 < d.rr.length; i++) {
      canvas.drawCircle(Offset(px(d.rr[i]), py(d.rr[i + 1])), 1.4, dot);
    }
    final s1 = d.sd1, s2 = d.sd2;
    if (s1 != null && s2 != null) {
      var m = 0.0;
      for (final v in d.rr) {
        m += v;
      }
      m /= d.rr.length;
      final r = math.sqrt(0.5);
      final path = Path();
      const passi = 60;
      for (var i = 0; i <= passi; i++) {
        final th = 2 * math.pi * i / passi;
        final u = s2 * math.cos(th); // lungo la diagonale
        final v = s1 * math.sin(th); // perpendicolare
        final x = m + (u - v) * r;
        final y = m + (u + v) * r;
        if (i == 0) {
          path.moveTo(px(x), py(y));
        } else {
          path.lineTo(px(x), py(y));
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }
    _txt(canvas, hi.round().toString(), padL - 3, padT - 1, destra: true);
    _txt(canvas, lo.round().toString(), padL - 3, padT + h - 9, destra: true);
    _txt(canvas, lo.round().toString(), padL, padT + h + 1);
    _txt(canvas, hi.round().toString(), padL + w, padT + h + 1, destra: true);
  }

  @override
  bool shouldRepaint(covariant _RisoPoincarePainter old) => old.d != d || old.lo != lo || old.hi != hi;
}

/// Spettrogramma della seduta (0,04-0,16 Hz) con il ritmo del pacer di ogni gradino in tratteggio.
class _RisoSpecgramPainter extends CustomPainter {
  final RisoSpettrogramma g;
  final List<double> inizi;
  final List<double> ritmi;
  final Color ink;
  _RisoSpecgramPainter(this.g, this.inizi, this.ritmi, this.ink);

  static const double _fa = 0.04, _fb = 0.16;

  void _txt(Canvas c, String t, double x, double y, {bool destra = false, bool centro = false}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: ink, fontSize: 10)),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = centro ? x - tp.width / 2 : (destra ? x - tp.width : x);
    tp.paint(c, Offset(dx, y));
  }

  @override
  void paint(Canvas canvas, Size size) {
    const padL = 38.0, padR = 8.0, padT = 6.0, padB = 20.0;
    final w = size.width - padL - padR;
    final h = size.height - padT - padB;
    final sg = g.sg;
    final nt = sg.t.length, nf = sg.f.length;
    if (w <= 10 || h <= 10 || nt < 2 || nf < 2 || inizi.length < 2) return;
    final tmax = inizi.last;
    double px(double t) => padL + t / tmax * w;
    double py(double f) => padT + (1 - (f - _fa) / (_fb - _fa)) * h;
    final dt = sg.t[1] - sg.t[0], df = sg.f[1] - sg.f[0];
    var vmin = double.infinity, vmax = double.negativeInfinity;
    for (var i = 0; i < nf; i++) {
      if (sg.f[i] + df / 2 < _fa || sg.f[i] - df / 2 > _fb) continue;
      for (var j = 0; j < nt; j++) {
        final v = sg.s[i][j];
        if (v < vmin) vmin = v;
        if (v > vmax) vmax = v;
      }
    }
    if (!(vmax > vmin)) return;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(padL, padT, w, h));
    for (var i = 0; i < nf; i++) {
      if (sg.f[i] + df / 2 < _fa || sg.f[i] - df / 2 > _fb) continue;
      final yt = py(math.min(_fb, sg.f[i] + df / 2)), yb = py(math.max(_fa, sg.f[i] - df / 2));
      for (var j = 0; j < nt; j++) {
        final t = g.t0 + sg.t[j];
        final x0 = px(math.max(0.0, t - dt / 2)), x1 = px(math.min(tmax, t + dt / 2));
        if (x1 <= x0) continue;
        canvas.drawRect(
          Rect.fromLTRB(x0, yt, x1 + 0.6, yb + 0.6),
          Paint()..color = viridis((sg.s[i][j] - vmin) / (vmax - vmin)),
        );
      }
    }
    final tratto = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..strokeWidth = 1.6;
    final conf = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 1;
    for (var k = 0; k < ritmi.length && k + 1 < inizi.length; k++) {
      final y = py(ritmi[k] / 60);
      final xa = px(inizi[k]), xb = px(inizi[k + 1]);
      for (var x = xa; x < xb; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, xb), y), tratto);
      }
      if (k > 0) canvas.drawLine(Offset(xa, padT), Offset(xa, padT + h), conf);
    }
    canvas.restore();
    for (final f in const [0.04, 0.08, 0.12, 0.16]) {
      _txt(canvas, f.toStringAsFixed(2), padL - 4, py(f) - 6, destra: true);
    }
    for (var k = 0; k < ritmi.length && k + 1 < inizi.length; k++) {
      _txt(canvas, ritmi[k].toStringAsFixed(1), px((inizi[k] + inizi[k + 1]) / 2), padT + h + 4, centro: true);
    }
  }

  @override
  bool shouldRepaint(covariant _RisoSpecgramPainter old) => old.g != g;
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

/// Battito medio come nel referto: linea spessa sopra i battiti singoli, righe
/// tratteggiate sui punti caratteristici, parentesi con PR, QRS e QT.
class _BeatPainter extends CustomPainter {
  final EcgAnalisi a;
  final Color line;
  final Color ink;
  final Color grid;
  _BeatPainter(this.a, this.line, this.ink, this.grid);

  void _txt(Canvas c, String t, double x, double y, {double fs = 11, bool bold = false, bool center = true}) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(color: ink, fontSize: fs, fontWeight: bold ? FontWeight.w600 : FontWeight.w400),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(center ? x - tp.width / 2 : x, y));
  }

  void _dashV(Canvas c, double x, double y0, double y1, Paint p) {
    var y = y0;
    while (y < y1) {
      c.drawLine(Offset(x, y), Offset(x, y + 4 < y1 ? y + 4 : y1), p);
      y += 7;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = a.media;
    if (m.length < 10) return;
    const padL = 40.0, padR = 8.0, padT = 22.0, padB = 104.0;
    final w = size.width - padL - padR;
    final h = size.height - padT - padB;
    final bottom = padT + h;
    var lo = m[0], hi = m[0];
    for (final v in m) {
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
    final marg = (hi - lo) * 0.08;
    lo -= marg;
    hi += marg;
    final span = hi - lo < 100 ? 100.0 : hi - lo;
    double xp(int i) => padL + i / (m.length - 1) * w;
    double yp(double v) => padT + (hi - v) / span * h;
    int idx(double ms) => a.iR + (ms / 1000 * a.mediaFs).round();

    final gp = Paint()
      ..color = grid
      ..strokeWidth = 0.8;
    // griglia: ogni 100/200 uV e ogni 200 ms da R
    final step = span > 700 ? 200.0 : 100.0;
    for (var v = (lo / step).ceil() * step; v <= hi; v += step) {
      canvas.drawLine(Offset(padL, yp(v)), Offset(padL + w, yp(v)), gp);
      _txt(canvas, v.round().toString(), padL - 4, yp(v) - 7, fs: 11, center: false);
    }
    _txt(canvas, 'µV', 4, 2, fs: 11, center: false);
    final tickY = bottom + 74;
    for (var ms = -200; ms <= 600; ms += 200) {
      final i = idx(ms.toDouble());
      if (i < 0 || i >= m.length) continue;
      canvas.drawLine(Offset(xp(i), padT), Offset(xp(i), bottom), gp);
      _txt(canvas, '$ms', xp(i), tickY, fs: 11);
    }
    _txt(canvas, 'ms dal picco R', padL + w / 2, tickY + 16, fs: 12);

    // battiti singoli, sottili
    final op = Paint()
      ..color = ink.withAlpha(34)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    for (final b in a.sovrapposti) {
      final path = Path();
      for (var i = 0; i < b.length; i++) {
        final x = xp(i), y = yp(b[i]);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, op);
    }

    // righe tratteggiate sui punti caratteristici, fino alle parentesi
    final dp = Paint()
      ..color = ink
      ..strokeWidth = 1;
    final rowA = bottom + 22;
    final rowB = bottom + 52;
    for (final i in [a.iPon, a.iQon, a.iJ, a.iTend]) {
      if (i != null && i >= 0 && i < m.length) {
        _dashV(canvas, xp(i), padT, i == a.iJ ? rowA + 6 : rowB + 6, dp);
      }
    }

    // media, spessa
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
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeJoin = StrokeJoin.round,
    );

    // punto J e ST a 60 ms da J, con il loro valore rispetto alla riga isoelettrica
    final ij = a.iJ;
    if (ij != null && ij >= 0 && ij < m.length) {
      canvas.drawLine(Offset(padL, yp(0)), Offset(padL + w, yp(0)),
          Paint()..color = ink.withAlpha(90)..strokeWidth = 0.8);
      final quota = Paint()
        ..color = line
        ..strokeWidth = 2;
      void dist(int i) {
        final x = xp(i), y0 = yp(0), y1 = yp(m[i]);
        canvas.drawLine(Offset(x, y0), Offset(x, y1), quota);
        canvas.drawLine(Offset(x - 4, y0), Offset(x + 4, y0), quota);
        canvas.drawLine(Offset(x - 4, y1), Offset(x + 4, y1), quota);
      }

      dist(ij);
      canvas.drawCircle(Offset(xp(ij), yp(m[ij])), 4, Paint()..color = line);
      if (a.ampJ != null) {
        _txt(canvas, 'J ${a.ampJ!.round()} µV', xp(ij) + 6, yp(m[ij]) + 6, fs: 12, bold: true, center: false);
      }
      final is60 = ij + (0.06 * a.mediaFs).round();
      if (is60 < m.length) {
        dist(is60);
        canvas.drawCircle(Offset(xp(is60), yp(m[is60])), 3, Paint()..color = line);
        if (a.st60 != null) {
          _txt(canvas, 'ST ${a.st60!.round()} µV', xp(is60) + 4, yp(m[is60]) - 19, fs: 12, bold: true, center: false);
        }
      }
    }

    // valori di R e T sul picco
    if (a.ampR != null) {
      _txt(canvas, 'R ${a.ampR!.round()} µV', xp(a.iR) + 6, yp(m[a.iR]) - 2, fs: 12, bold: true, center: false);
    }
    final tp = a.iTpk;
    if (tp != null && a.ampT != null) {
      _txt(canvas, 'T ${a.ampT!.round()} µV', xp(tp) + 4, yp(m[tp]) - 17, fs: 12, bold: true, center: false);
    }

    // parentesi
    void bracket(int? i0, int? i1, double y, String t) {
      if (i0 == null || i1 == null) return;
      final x0 = xp(i0), x1 = xp(i1);
      canvas.drawLine(Offset(x0, y), Offset(x1, y), dp);
      canvas.drawLine(Offset(x0, y - 4), Offset(x0, y + 4), dp);
      canvas.drawLine(Offset(x1, y - 4), Offset(x1, y + 4), dp);
      _txt(canvas, t, (x0 + x1) / 2, y - 17, fs: 12);
    }

    if (a.pr != null) bracket(a.iPon, a.iQon, rowB, 'PR ${a.pr!.round()} ms');
    bracket(a.iQon, a.iJ, rowA, 'QRS ${a.qrs.round()} ms');
    if (a.qt != null) bracket(a.iQon, a.iTend, rowB, 'QT ${a.qt!.round()} ms');
  }

  @override
  bool shouldRepaint(covariant _BeatPainter old) => old.a != a;
}
