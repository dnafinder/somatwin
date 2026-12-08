import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/hrv.dart';
import '../core/hrv_compare.dart';
import '../core/hrv_history.dart';
import '../core/hrv_import.dart';
import '../core/models.dart';
import '../storage.dart';
import 'theme.dart';

const Color _cT = Color(0xFF3E8EDE); // tonico
const Color _cP = Color(0xFFD65DB1); // fasico
const Color _cTd = Color(0x6E3E8EDE);
const Color _cPd = Color(0x6ED65DB1);
const Color _cRed = Color(0xFFD9534F);
const Color _cGrid = Color(0x339FB3C8);
const Color _cLine = Color(0xFF9FB3C8);
const Color _cVlf = Color(0x333E8EDE);
const Color _cLfB = Color(0x333CB043);
const Color _cHfB = Color(0x33F28C28);

const String _kHrvDisclaimer =
    'Misure descrittive della variabilità del battito. Non sono una diagnosi e non valutano malattie cardiache: '
    'l\'HRV assoluto non si legge isolatamente, conta il confronto con le proprie misure nel tempo.';

String _two(int n) => n.toString().padLeft(2, '0');
String _dt(DateTime? d) => d == null ? 'ora non nota' : '${_two(d.day)}/${_two(d.month)}/${d.year} ${_two(d.hour)}:${_two(d.minute)}';
String _hm(DateTime? d) => d == null ? '' : '${_two(d.hour)}:${_two(d.minute)}';
String _dur(double s) => '${s.floor() ~/ 60} min ${_two(s.round() % 60)} s';

int _ageAt(DateTime birth, DateTime at) {
  var a = at.year - birth.year;
  if (at.month < birth.month || (at.month == birth.month && at.day < birth.day)) a--;
  return a;
}

/// Una riga di tabella: etichetta, chiave della metrica, unità, decimali.
class _M {
  final String label, key, unit;
  final int dec;
  const _M(this.label, this.key, this.unit, this.dec);
}

const List<_M> _tempo = [
  _M('IBI medio', 'RR_medio', 'ms', 0),
  _M('IBI mediano', 'RR_mediano', 'ms', 0),
  _M('IBI minimo', 'RR_min', 'ms', 0),
  _M('IBI massimo', 'RR_max', 'ms', 0),
  _M('SDNN', 'SDNN', 'ms', 1),
  _M('RMSSD', 'RMSSD', 'ms', 1),
  _M('ln RMSSD', 'lnRMSSD', '', 2),
  _M('CVRR', 'CVRR_%', '%', 1),
  _M('NN50', 'NN50', '', 0),
  _M('pNN50', 'pNN50_%', '%', 1),
  _M('pNN20', 'pNN20_%', '%', 1),
  _M('Indice di stress di Baevsky', 'Baevsky_SI', '', 0),
];

const List<_M> _freq = [
  _M('Potenza totale (LF+HF)', 'Potenza_tot_LF+HF', 'ms²', 0),
  _M('Potenza totale con VLF', 'Potenza_tot_VLF+LF+HF', 'ms²', 0),
  _M('VLF', 'VLF_ms2', 'ms²', 0),
  _M('LF', 'LF_ms2', 'ms²', 0),
  _M('HF', 'HF_ms2', 'ms²', 0),
  _M('LF normalizzata', 'LF_nu_%', '%', 1),
  _M('HF normalizzata', 'HF_nu_%', '%', 1),
  _M('LF/HF', 'LF/HF', '', 2),
  _M('ln LF', 'lnLF', '', 2),
  _M('ln HF', 'lnHF', '', 2),
  _M('Picco VLF', 'VLF_picco_Hz', 'Hz', 3),
  _M('Picco LF', 'LF_picco_Hz', 'Hz', 3),
  _M('Picco HF', 'HF_picco_Hz', 'Hz', 3),
];

const List<_M> _poin = [
  _M('SD1', 'SD1', 'ms', 1),
  _M('SD2', 'SD2', 'ms', 1),
  _M('SD1/SD2', 'SD1/SD2', '', 2),
  _M('Eccentricità', 'Eccentricita', '', 3),
  _M('Area dell\'ellisse', 'Area_ellisse', 'ms²', 0),
  _M('Entropia campionaria', 'SampEn_(m2,r0.2)', '', 2),
  _M('DFA α1 (4-16 battiti)', 'DFA_alfa1_(4-16)', '', 2),
  _M('DFA α2 (16-64 battiti)', 'DFA_alfa2_(16-64)', '', 2),
];

const List<_M> _resp = [
  _M('Respiro misurato (da tacogramma)', 'Cicli_respiro_min_(da_tacogramma)', 'atti/min', 1),
  _M('Durata media del ciclo', 'Durata_ciclo_s', 's', 1),
  _M('Cicli riconosciuti', 'RSA_cicli_n', '', 0),
  _M('Ampiezza RSA', 'RSA_ampiezza_bpm', 'bpm', 1),
  _M('E/I', 'E/I_ratio', '', 2),
  _M('Coerenza (picco su resto)', 'Coerenza_rapporto', '', 2),
  _M('Coerenza a finestre mobili (mediana)', 'Coerenza_finestre_mediana', '', 2),
];

const List<_M> _meta = [
  _M('RMSSD, prima metà', 'RMSSD_1a_meta', 'ms', 1),
  _M('RMSSD, seconda metà', 'RMSSD_2a_meta', 'ms', 1),
  _M('FC media, prima metà', 'FC_1a_meta', 'bpm', 0),
  _M('FC media, seconda metà', 'FC_2a_meta', 'bpm', 0),
];

/// Scheda HRV tonico-fasico: importa l'export di Elite HRV, calcola le misure e il confronto.
/// I dati restano sul dispositivo e sono legati al soggetto.
class HrvTab extends StatefulWidget {
  final Subject subject;
  const HrvTab({super.key, required this.subject});

  @override
  State<HrvTab> createState() => _HrvTabState();
}

class _HrvTabState extends State<HrvTab> with AutomaticKeepAliveClientMixin {
  final _storage = Storage();
  HrvReading? _ton, _fas;
  HrvResult? _aT, _aP;
  ({double jaccard, double comune, double unione})? _ovl;
  final Map<HrvResult, _PoinData?> _pdCache = {};
  final Map<HrvResult, HrvSpectrogram?> _sgCache = {};

  _PoinData? _pd(HrvResult r) => _pdCache.putIfAbsent(r, () => _buildPoinData(r.rr));

  HrvSpectrogram? _sg(HrvResult r) => _sgCache.putIfAbsent(r, () {
        if (r.durata < 90) return null;
        final nper = (math.min(60.0, r.durata / 2) * kHrvFs).toInt();
        return hrvSpectrogram(r.x, kHrvFs, nper, (nper * 0.9).toInt());
      });
  HrvProfile? _prof;
  VossResult? _voss;
  String? _vossWhy;
  List<HrvReading> _all = const [];
  List<HrvPoint> _hist = const [];
  bool _loading = true, _busy = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final (t, p) = await _storage.loadHrv(widget.subject.id);
    _ton = t;
    _fas = p;
    _hist = await _storage.loadHrvHistory(widget.subject.id);
    await _compute();
    if (mounted) setState(() => _loading = false);
  }

  void _say(String m) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  String get _sex => widget.subject.sex == Sex.male ? 'M' : 'F';
  int _age() => _ageAt(widget.subject.birth, _ton?.start ?? _fas?.start ?? DateTime.now());

  Future<void> _compute() async {
    _aT = _ton == null ? null : analyzeHrv(_ton!.rr);
    _aP = _fas == null ? null : analyzeHrv(_fas!.rr);
    _ovl = null;
    _prof = null;
    _voss = null;
    _vossWhy = null;
    final t = _aT, p = _aP;
    if (t != null && p != null) {
      _ovl = hrvOverlap(t, p, grid: 600);
      _prof = hrvProfile(t, p, overlap: _ovl);
    }
    if (t != null) {
      final (v, why) = hrvVossReference(t, _sex, _age());
      _voss = v;
      _vossWhy = why;
    }
  }

  Future<void> _import() async {
    final f = await FilePicker.pickFile();
    if (f == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await f.readAsBytes();
      final all = hrvReadExport(bytes, fileName: f.name);
      _all = all;
      final pair = hrvProposePair(all);
      HrvReading? t, p;
      if (pair != null && all.length >= 2) {
        t = pair.$1;
        p = pair.$2;
      } else {
        if (!mounted) return;
        final choice = await _choose(all);
        if (choice == null) return;
        t = choice.$1;
        p = choice.$2;
      }
      // un solo file importato: l'altra lettura già salvata resta
      if (all.length == 1) {
        t ??= _ton;
        p ??= _fas;
      }
      if (t == null && p == null) {
        if (mounted) _say('Nessuna lettura scelta.');
        return;
      }
      _ton = t;
      _fas = p;
      await _storage.saveHrv(widget.subject.id, t, p);
      await _addHistory(all);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await _compute();
      if (mounted) setState(() {});
    } on HrvImportException catch (e) {
      if (mounted) _say(e.message);
    } catch (e) {
      if (mounted) _say('Importazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change() async {
    if (_all.isEmpty) return;
    final choice = await _choose(_all);
    if (choice == null) return;
    setState(() => _busy = true);
    _ton = choice.$1;
    _fas = choice.$2;
    await _storage.saveHrv(widget.subject.id, _ton, _fas);
    await _addHistory([if (_ton != null) _ton!]);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await _compute();
    if (mounted) setState(() => _busy = false);
  }

  /// Aggiunge allo storico le letture da tonico (almeno 270 s, con ora di inizio nota).
  Future<void> _addHistory(List<HrvReading> readings) async {
    final add = <HrvPoint>[];
    for (final r in readings) {
      final pt = hrvQuickPoint(r);
      if (pt != null) add.add(pt);
    }
    if (add.isEmpty) return;
    _hist = hrvMergePoints(_hist, add);
    await _storage.saveHrvHistory(widget.subject.id, _hist);
  }

  String _optLabel(HrvReading r) => '${_dt(r.start)} · ${r.beats} battiti · ${_dur(r.durataS)}';

  /// Scelta di tonico e fasico quando l'abbinamento non è univoco (o c'è un solo file).
  Future<(HrvReading?, HrvReading?)?> _choose(List<HrvReading> all) {
    var it = -1, ip = -1;
    for (var i = 0; i < all.length; i++) {
      if (all[i].durataS >= 270 && all[i].durataS <= 330) it = i; // ultimo tonico plausibile
    }
    if (it >= 0 && it + 1 < all.length && all[it + 1].durataS >= 60) ip = it + 1;
    if (all.length == 1) {
      it = all[0].durataS >= 270 ? 0 : -1;
      ip = it == 0 ? -1 : 0;
    }
    return showDialog<(HrvReading?, HrvReading?)>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Widget pick(String title, int val, void Function(int) on) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(ctx).textTheme.titleSmall),
              DropdownButton<int>(
                isExpanded: true,
                value: val,
                items: [
                  const DropdownMenuItem<int>(value: -1, child: Text('Nessuna')),
                  for (var i = all.length - 1; i >= 0 && i >= all.length - 40; i--)
                    DropdownMenuItem<int>(value: i, child: Text(_optLabel(all[i]), overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setD(() => on(v ?? -1)),
              ),
            ]);
        return AlertDialog(
          title: const Text('Quali letture usare?'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Tonico: circa 5 minuti, respiro libero. Fasico: almeno 1 minuto, respiro guidato 5 s dentro e 5 s fuori, dopo il tonico.'),
              const SizedBox(height: 10),
              pick('Tonico', it, (v) => it = v),
              const SizedBox(height: 6),
              pick('Fasico', ip, (v) => ip = v),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Annulla')),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop((it < 0 ? null : all[it], ip < 0 ? null : all[ip])),
              child: const Text('Usa'),
            ),
          ],
        );
      }),
    );
  }

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminare i dati HRV?'),
        content: const Text('Le letture scelte per questo soggetto vengono cancellate dal dispositivo.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Elimina')),
        ],
      ),
    );
    if (ok != true) return;
    await _storage.deleteHrv(widget.subject.id);
    if (!mounted) return;
    setState(() {
      _ton = null;
      _fas = null;
      _aT = null;
      _aP = null;
      _ovl = null;
      _prof = null;
      _voss = null;
      _all = const [];
      _hist = const [];
    });
  }

  // ------------------------------------------------------------------ interfaccia

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    final tt = Theme.of(context).textTheme;
    if (_aT == null && _aP == null) return _empty(tt);
    final t = _aT, p = _aP;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      children: [
        _header(t, p, tt),
        if (t != null) ..._readingSection('Tonico', t, 'tonico', tt),
        if (p != null) ..._readingSection('Fasico', p, 'fasico', tt),
        if (t != null && p != null) ..._compareSection(t, p, tt),
        if (_hist.length >= 2) _historyCard(tt),
        _notes(tt),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: _busy ? null : _import,
            icon: const Icon(Icons.upload_file),
            label: const Text('Importa export'),
          ),
          if (_all.length > 1)
            OutlinedButton.icon(
              onPressed: _busy ? null : _change,
              icon: const Icon(Icons.swap_horiz),
              label: const Text('Cambia letture'),
            ),
          OutlinedButton.icon(
            onPressed: _busy ? null : _remove,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Elimina i dati'),
          ),
        ]),
        const SizedBox(height: 16),
        Text(_kHrvDisclaimer, style: tt.bodySmall),
      ],
    );
  }

  Widget _empty(TextTheme tt) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
            'Importa l\'export di Elite HRV (lo zip, oppure un singolo file .txt) per vedere le misure dell\'HRV.\n\n'
            'Protocollo: tonico di circa 5 minuti a respiro libero, poi fasico di almeno 1 minuto (meglio 2) '
            'con respiro guidato a 6 atti al minuto, 5 secondi dentro e 5 fuori.\n\n'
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
          Text(_kHrvDisclaimer, textAlign: TextAlign.center, style: tt.bodySmall),
        ]),
      ),
    );
  }

  Widget _card(Widget child) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(padding: const EdgeInsets.all(14), child: child),
      );

  Widget _tile(String title, String value, String sub, TextTheme tt) {
    return Container(
      width: 150 * kLabelScale,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: _cGrid),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: tt.bodySmall),
        const SizedBox(height: 2),
        Text(value, style: tt.titleMedium),
        if (sub.isNotEmpty) Text(sub, style: tt.bodySmall),
      ]),
    );
  }

  Widget _tiles(List<Widget> tiles) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(spacing: 8, runSpacing: 8, children: tiles),
      );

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

  Widget _rowsTable(String title, List<(String, String, String)> rows, TextTheme tt) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title.isNotEmpty) Text(title, style: tt.titleSmall),
        const SizedBox(height: 2),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Expanded(child: Text(r.$1)),
              Text(r.$3.isEmpty ? r.$2 : '${r.$2} ${r.$3}'),
            ]),
          ),
      ]),
    );
  }

  /// Righe valide e sensate per il tipo di lettura; mai un segnaposto.
  List<(String, String, String)> _rows(HrvResult r, List<_M> list, String role, {Map<String, String> rename = const {}}) {
    final out = <(String, String, String)>[];
    for (final m in list) {
      if (!hrvReportable(r, m.key, role: role)) continue;
      if (m.key == 'Picco_dominante_Hz') continue;
      out.add((rename[m.key] ?? m.label, hrvFx(r.m[m.key]!, m.dec), m.unit));
    }
    return out;
  }

  Widget _header(HrvResult? t, HrvResult? p, TextTheme tt) {
    final lines = <Widget>[];
    void line(String s) => lines.add(Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(s)));
    final sexLabel = widget.subject.sex.label;
    line('$sexLabel, ${_age()} anni');
    if (_ton != null && t != null) {
      line('Tonico: ${_dt(_ton!.start)}${_ton!.end != null ? ' - ${_hm(_ton!.end)}' : ''} · ${_ton!.beats} RR · ${_dur(t.durata)}');
      line(t.durata >= kTonicoS * 0.95
          ? 'Durata conforme al protocollo (circa 300 s).'
          : 'Tonico sotto protocollo (${_dur(t.durata)} contro 5 minuti): le misure non valide per durata non sono riportate.');
    }
    if (_fas != null && p != null) {
      line('Fasico: ${_dt(_fas!.start)}${_fas!.end != null ? ' - ${_hm(_fas!.end)}' : ''} · ${_fas!.beats} RR · ${_dur(p.durata)}');
      if (p.durata < kFasicoS) {
        line('Fasico sotto il minimo del protocollo (60 s).');
      } else if (p.durata < kFasicoBuonoS) {
        line('Fasico conforme al minimo (60 s). LF, SDNN, coerenza e picco dominante servono 120 s, la VLF 300 s.');
      } else if (p.durata < kFasicoIdealeS) {
        line('Fasico di durata buona (almeno 120 s). La VLF serve 300 s.');
      } else {
        line('Fasico di durata ideale (300 s).');
      }
      final rm = hrvRespiroMisurato(p);
      if (rm != null) {
        final ok = hrvRespiroOk(p) == true;
        line(ok
            ? 'Respiro misurato ${hrvFx(rm, 1)} atti/min, vicino al ritmo guidato di ${hrvFx(kRpmTarget, 0)}.'
            : 'Respiro misurato ${hrvFx(rm, 1)} atti/min, lontano dal ritmo guidato di ${hrvFx(kRpmTarget, 0)} (tolleranza ±${hrvFx(kRpmTol, 0)}): '
                'il confronto non va letto come risposta al respiro guidato.');
      }
    }
    if (_ton?.end != null && _fas?.start != null) {
      final gap = _fas!.start!.difference(_ton!.end!).inMinutes;
      if (gap >= 0) line('Pausa tra le due letture: $gap min.');
    }
    for (final e in [('tonico', t), ('fasico', p)]) {
      final r = e.$2;
      if (r == null) continue;
      final nb = r.m['artefatti_n']!.round();
      final oor = hrvOutOfRange(r.rrRaw);
      line('${e.$1[0].toUpperCase()}${e.$1.substring(1)}: battiti corretti $nb (${hrvFx(r.m['artefatti_%']!, 1)}%), RR fuori da 400-1500 ms: $oor.');
    }
    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('HRV tonico-fasico', style: tt.titleMedium),
      const SizedBox(height: 6),
      ...lines,
    ]));
  }

  List<Widget> _readingSection(String title, HrvResult r, String role, TextTheme tt) {
    final tonic = role == 'tonico';
    final voss = tonic ? _voss : null;
    bool ok(String k) => hrvReportable(r, k, role: role);
    final children = <Widget>[Text(title, style: tt.titleMedium), const SizedBox(height: 8)];

    // 1 - dominio del tempo
    final tiles = <Widget>[];
    if (ok('FC_mediana')) {
      var sub = ok('FC_Q1') && ok('FC_Q3')
          ? 'IQR ${hrvFx(r.m['FC_Q1']!, 0)}-${hrvFx(r.m['FC_Q3']!, 0)} bpm'
          : '';
      if (tonic) {
        final c = hrvClasseFcRiposo(r.m['FC_mediana']!, _sex, _age());
        if (c != null) {
          sub += '${sub.isEmpty ? '' : '\n'}${c.classe}, ${c.fascia} anni\n(tabelle in clinostatismo: indicativa da seduto)';
        }
      }
      tiles.add(_tile('FC mediana', '${hrvFx(r.m['FC_mediana']!, 0)} bpm', sub, tt));
    }
    if (ok('RMSSD')) tiles.add(_tile('RMSSD', '${hrvFx(r.m['RMSSD']!, 1)} ms', '', tt));
    if (ok('pNN50_%')) tiles.add(_tile('pNN50', '${hrvFx(r.m['pNN50_%']!, 1)} %', '', tt));
    if (ok('SDNN')) {
      tiles.add(_tile('SDNN', '${hrvFx(r.m['SDNN']!, 1)} ms', '', tt));
    } else if (ok('lnRMSSD')) {
      tiles.add(_tile('ln RMSSD', hrvFx(r.m['lnRMSSD']!, 2), '', tt));
    }
    final timeRows = _rows(r, _tempo, role);
    children.add(_card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Dominio del tempo', style: tt.titleSmall),
      const SizedBox(height: 8),
      _tiles(tiles),
      _rowsTable('', timeRows, tt),
      if (voss != null) _vossTable(voss, 'tempo', tt),
      _chart('Distribuzione degli RR', 'Istogramma con la media tratteggiata; sotto il boxplot (mediana in arancione)', 150, _DistPainter(r.rr), tt),
      _chart('Tacogramma', 'Intervalli RR nel tempo; in rosso i battiti corretti (valore originale)', 160, _TachoPainter(r), tt),
      if (r.durata >= 40) _chart('Andamento nel tempo', 'RMSSD (magenta, asse a sinistra) e FC (blu, asse a destra) su finestra mobile', 160, _TrendPainter(r), tt),
      _rowsTable('Prima e seconda metà', _rows(r, _meta, role), tt),
    ])));

    // 2 - dominio della frequenza
    final lfOk = ok('LF_ms2');
    final hfOk = ok('HF_ms2');
    if (hfOk) {
      final rename = voss != null
          ? const {'LF/HF': 'LF/HF (Welch)', 'LF_nu_%': 'LF normalizzata (Welch)', 'HF_nu_%': 'HF normalizzata (Welch)'}
          : const <String, String>{};
      final ft = <Widget>[];
      if (ok('Potenza_tot_LF+HF')) ft.add(_tile('Potenza totale (LF+HF)', '${hrvFx(r.m['Potenza_tot_LF+HF']!, 0)} ms²', '', tt));
      if (lfOk) ft.add(_tile('LF', '${hrvFx(r.m['LF_ms2']!, 0)} ms²', '', tt));
      ft.add(_tile('HF', '${hrvFx(r.m['HF_ms2']!, 0)} ms²', '', tt));
      if (tonic && ok('HF_picco_Hz')) {
        ft.add(_tile('Picco HF', '${hrvFx(r.m['HF_picco_Hz']!, 3)} Hz', '${hrvFx(60 * r.m['HF_picco_Hz']!, 0)} atti/min', tt));
      } else if (!tonic && ok('lnHF')) {
        ft.add(_tile('ln HF', hrvFx(r.m['lnHF']!, 2), '', tt));
      }
      final frows = _rows(r, _freq, role, rename: rename);
      if (ok('Picco_dominante_Hz')) {
        final pd = r.m['Picco_dominante_Hz']!;
        final lento = tonic && pd < 0.15;
        frows.add((lento ? 'Oscillazione dominante' : 'Picco dominante', hrvFx(pd, 3), 'Hz'));
      }
      if (lfOk) {
        final bp = hrvBandPercent(r);
        if (bp.vlf != null) frows.add(('VLF (% della potenza)', hrvFx(bp.vlf!, 1), '%'));
        frows.add(('LF (% della potenza)', hrvFx(bp.lf, 1), '%'));
        frows.add(('HF (% della potenza)', hrvFx(bp.hf, 1), '%'));
      }
      children.add(_card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Dominio della frequenza', style: tt.titleSmall),
        const Text('Spettro con il metodo di Welch su tacogramma ricampionato a 4 Hz (spline cubica).'),
        const SizedBox(height: 8),
        _tiles(ft),
        _rowsTable('', frows, tt),
        if (voss != null) _vossTable(voss, 'frequenza', tt),
        if (lfOk)
          _chart('Spettro', 'Scala lineare (ms²/Hz); bande VLF, LF e HF${r.durata < 300 ? '; VLF non valida sotto 300 s' : ''}', 170,
              _SpectrumPainter(r, tonic ? _cT : _cP,
                  vlfBad: r.durata < 300, peak: ok('Picco_dominante_Hz') ? r.m['Picco_dominante_Hz'] : null),
              tt),
        if (lfOk)
          _chart('Spettro logaritmico', 'Stessa densità spettrale in scala logaritmica: mostra le componenti più deboli', 170,
              _SpectrumPainter(r, tonic ? _cT : _cP, logY: true, vlfBad: r.durata < 300), tt),
        if (lfOk) _chart('Bande in percentuale', 'Quota di potenza per banda', 150, _BandsPainter(hrvBandPercent(r)), tt),
        if (_sg(r) != null)
          _chart('Spettrogramma', 'Finestra di ${hrvFx(math.min(60.0, r.durata / 2), 0)} s, sovrapposizione 90%; il colore è la potenza (dal viola al giallo)', 190,
              _SpecgramPainter(_sg(r)!, r.tt.first), tt),
      ])));
    }

    // 3 - Poincaré ed entropia
    final prows = _rows(r, _poin, role);
    final pt = <Widget>[];
    if (ok('SD2')) pt.add(_tile('SD2', '${hrvFx(r.m['SD2']!, 1)} ms', '', tt));
    if (ok('SD1/SD2')) pt.add(_tile('SD1/SD2', hrvFx(r.m['SD1/SD2']!, 2), '', tt));
    if (ok('Eccentricita')) pt.add(_tile('Eccentricità', hrvFx(r.m['Eccentricita']!, 3), '0 = cerchio, 1 = segmento', tt));
    if (ok('SampEn_(m2,r0.2)')) pt.add(_tile('Entropia campionaria', hrvFx(r.m['SampEn_(m2,r0.2)']!, 2), '', tt));
    if (voss == null && r.rr.length >= 100) {
      final as = hrvAsymmetries(r.rr);
      pt.add(_tile('Asimmetria AS1', '${hrvFx(as.$1, 1)} %', 'Porta', tt));
      pt.add(_tile('Asimmetria AS2', '${hrvFx(as.$2, 1)} %', 'Guzik', tt));
    }
    children.add(_card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Poincaré ed entropia', style: tt.titleSmall),
      const SizedBox(height: 8),
      _tiles(pt),
      _rowsTable('', prows, tt),
      if (voss != null) ...[_vossTable(voss, 'poincare', tt), _vossTable(voss, 'entropia', tt)],
      _chart(
          'Grafico di Poincaré',
          ok('SD2')
              ? 'RR(n) contro RR(n+1) con densità (blu) e distribuzioni marginali; ellisse a 1 SD sull\'RR medio, assi SD2 (arancione) e SD1 (magenta); area S = π·SD1·SD2'
              : 'RR(n) contro RR(n+1) con densità (blu) e distribuzioni marginali',
          350,
          _PoincareFullPainter(r.rr, _pd(r), tonic ? _cT : _cP, tonic ? _cTd : _cPd, ok('SD2') ? r : null),
          tt),
    ])));

    // 4 - dinamica non lineare (Voss, solo tonico)
    if (tonic) children.add(_vossCard(tt));

    // 5 - respirazione (solo fasico)
    if (!tonic) {
      final rrows = _rows(r, _resp, role);
      if (rrows.isNotEmpty) {
        children.add(_card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Respirazione e aritmia sinusale', style: tt.titleSmall),
          const Text('Con respiro guidato a ritmo noto.'),
          _rowsTable('', rrows, tt),
          if (r.peaks.length >= 2) _chart('Cicli respiratori', 'Frequenza cardiaca ricostruita; triangoli ai massimi di ogni ciclo', 170, _RsaPainter(r), tt),
          if (r.peaks.length >= 3)
            _chart('Cicli sovrapposti e ampiezza', 'A sinistra i cicli dal picco di FC con la media; a destra l\'ampiezza picco-valle di ogni ciclo', 170, _RsaCyclesPainter(r), tt),
          if (lfOk)
            _chart('Spettro (respiro guidato)', 'Il picco atteso cade a 0,1 Hz (6 atti/min)', 150, _SpectrumPainter(r, _cP), tt),
        ])));
      }
    }
    return children;
  }

  Widget _vossTable(VossResult v, String group, TextTheme tt) {
    final keys = kVossGruppi[group] ?? const <String>[];
    final rows = [for (final r in v.righe) if (keys.contains(r.key)) r];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Riferimento Voss 2015 · ${v.sesso == 'M' ? 'uomini' : 'donne'} ${v.decade} anni (N = ${v.n})', style: tt.bodySmall),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(r.label)),
                Text(r.unit.isEmpty ? hrvFx(r.valore, r.dec) : '${hrvFx(r.valore, r.dec)} ${r.unit}'),
              ]),
              Text(
                '${hrvFx(r.med, r.dec)} [${hrvFx(r.q1, r.dec)}-${hrvFx(r.q3, r.dec)}] · ${r.posizione}',
                style: tt.bodySmall,
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _vossCard(TextTheme tt) {
    final v = _voss;
    if (v == null) {
      return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Riferimento Voss et al. 2015', style: tt.titleSmall),
        Text('Non applicabile: ${_vossWhy ?? 'dati mancanti'}.'),
      ]));
    }
    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Dinamica non lineare e riferimento Voss 2015', style: tt.titleSmall),
      _vossTable(v, 'nonlineare', tt),
      const SizedBox(height: 8),
      Text(
        'Mediana [Q1-Q3] della coorte KORA S4 di persone sane (Voss et al., PLoS ONE 2015), registrazioni di 5 minuti da supini. '
        '"Sotto Q1", "tra Q1 e Q3", "sopra Q3" indicano solo la posizione: per costruzione un quarto dei sani sta sotto Q1 e un quarto sopra Q3, '
        'non è un intervallo di normalità. Il tonico è da seduto: il confronto è indicativo. '
        'Le righe "(Voss)" usano la pipeline spettrale dell\'articolo e non sono fuse con quelle di Welch. '
        'La DFA segue il calcolo dell\'articolo, con tutte le scale intere, anche con meno di 1000 battiti dove la tabella principale la esclude.',
        style: tt.bodySmall,
      ),
    ]));
  }

  List<Widget> _compareSection(HrvResult t, HrvResult p, TextTheme tt) {
    final rows = hrvConfronto(t, p);
    if (rows.isEmpty) return const [];
    final prof = _prof, ovl = _ovl;
    final tiles = <Widget>[];
    if (prof != null) {
      tiles.add(_tile('Sovrapposizione (BC)', hrvFx(prof.bc, 2),
          '1 = identiche\nspostamento ${hrvFx(prof.dbSpostamento, 3)} · forma ${hrvFx(prof.dbForma, 3)}', tt));
      if (ovl != null) {
        tiles.add(_tile('Sovrapposizione ellissi', hrvFx(ovl.jaccard, 2), 'area comune ${hrvFx(ovl.comune, 0)} ms²\n1 = coincidenti · 0 = disgiunte', tt));
      }
      if (prof.q != null) tiles.add(_tile('Tonico incluso nel fasico', '${hrvFx(100 * prof.q!, 0)} %', 'area comune / area tonica', tt));
      tiles.add(_tile('Area fasico / tonico', '×${hrvFx(prof.r, 1)}', 'rapporto tra le aree', tt));
    }
    final lines = hrvReadingLines(prof, ovl);
    return [
      _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Variazione tonico → fasico', style: tt.titleMedium),
        const Text('Solo le misure valide in entrambe le letture. Variazione percentuale = (fasico − tonico) / tonico.'),
        const SizedBox(height: 8),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.label, style: tt.titleSmall),
              Text(
                '${hrvFx(r.tonico, r.dec)} → ${hrvFx(r.fasico, r.dec)}${r.unit.isEmpty ? '' : ' ${r.unit}'} · '
                '${r.assoluta >= 0 ? '+' : ''}${hrvFx(r.assoluta, r.dec)} · '
                '${r.percento == null ? 'n/d' : '${r.percento! >= 0 ? '+' : ''}${hrvFx(r.percento!, 1)}%'} · ${r.lettura}',
                style: tt.bodySmall,
              ),
            ]),
          ),
        if (tiles.isNotEmpty) ...[const SizedBox(height: 8), _tiles(tiles)],
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '${l.$1}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
              TextSpan(text: l.$2),
            ])),
          ),
        _chart('Raincloud degli RR', 'Densità, boxplot (mediana in arancione) e battiti singoli; tonico sopra, fasico sotto', 230, _RainPainter(t.rr, p.rr), tt),
        _chart('Poincaré sovrapposti', 'Blu il tonico, magenta il fasico; ellisse solo se SD2 è valida; in verde l\'area comune', 300,
            _PoincarePainter([
              _PSeries(t.rr, _cT, _cTd, 'tonico', hrvReportable(t, 'SD2', role: 'tonico') ? t : null),
              _PSeries(p.rr, _cP, _cPd, 'fasico', hrvReportable(p, 'SD2', role: 'fasico') ? p : null),
            ]),
            tt),
        const Text(
          'Letture fatte a ore o in condizioni diverse non sono confrontabili del tutto: RMSSD e FC variano con ora, postura, pasto e movimento.',
        ),
      ])),
    ];
  }

  Widget _historyCard(TextTheme tt) {
    final pts = _hist;
    final roll = hrvRolling(pts, (q) => q.lnRmssd);
    final rollFc = hrvRolling(pts, (q) => q.fc);
    final lines = <String>[];
    lines.add('${pts.length} letture di almeno ${kHrvStoricoMinS.round()} s, dal ${_dt(pts.first.start)} al ${_dt(pts.last.start)}.');
    if (roll.isEmpty) {
      lines.add('Per la media a $kHrvFinestraGiorni giorni servono almeno $kHrvFinestraMinN letture nella finestra.');
    } else {
      final last = roll.last;
      lines.add('Media a $kHrvFinestraGiorni giorni di ln RMSSD: ${hrvFx(last.mean, 2)} (${last.n} letture, al ${_dt(last.t)}).');
      final cut = last.t.subtract(const Duration(days: kHrvFinestraGiorni));
      final prev = [for (final q in roll) if (!q.t.isAfter(cut)) q];
      if (prev.isNotEmpty) {
        final d = last.mean - prev.last.mean;
        lines.add('Settimana precedente (al ${_dt(prev.last.t)}): ${hrvFx(prev.last.mean, 2)}, differenza ${d >= 0 ? '+' : ''}${hrvFx(d, 2)}.');
      }
    }
    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Storico', style: tt.titleMedium),
      const SizedBox(height: 4),
      for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(l)),
      _chart('ln RMSSD', 'Punti: singole letture. Linea: media dei $kHrvFinestraGiorni giorni precedenti, con almeno $kHrvFinestraMinN letture', 170,
          _HistoryPainter(pts, roll, (q) => q.lnRmssd, _cP), tt),
      _chart('FC mediana (bpm)', 'Punti: singole letture. Linea: media dei $kHrvFinestraGiorni giorni precedenti', 150,
          _HistoryPainter(pts, rollFc, (q) => q.fc, _cT), tt),
      Text(
        'Letture fatte a ore, posture o condizioni diverse non sono confrontabili del tutto. '
        'La media settimanale di ln RMSSD con almeno 3 letture è l\'indicazione di Plews et al., Int J Sports Physiol Perform 2014. '
        'Nessuna soglia: conta la propria linea di base.',
        style: tt.bodySmall,
      ),
    ]));
  }

  Widget _notes(TextTheme tt) {
    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Metodo', style: tt.titleSmall),
      const SizedBox(height: 4),
      Text(
        'Intervalli RR in millisecondi dall\'export di Elite HRV. Battiti che si scostano di oltre il 20% dalla mediana mobile su 5 battiti '
        'sono sostituiti per interpolazione lineare. Una misura compare solo se la durata della lettura la rende valida: '
        'FC e IBI da 30 s; RMSSD, pNN50, HF e SD1 da 60 s; LF, SDNN, SD2, picco dominante, indice di Baevsky e coerenza da 120 s; '
        'VLF e potenza totale con VLF da 300 s; entropia campionaria da 200 battiti; DFA da circa 1000 battiti. '
        'RSA, E/I e coerenza si calcolano solo nel fasico, a respiro guidato. '
        'La classe della FC a riposo usa le tabelle di Pino Di Ionna (clinostatismo) e solo per il tonico. '
        'Il riferimento per sesso ed età è quello di Voss et al., PLoS ONE 2015;10(3):e0118308, doi 10.1371/journal.pone.0118308. '
        'Non sono presenti altre fasce di riferimento, né giudizi clinici.',
        style: tt.bodySmall,
      ),
    ]));
  }
}

// ------------------------------------------------------------------ grafici

class _HP {
  final double left, top, w, h, x0, x1, y0, y1;
  _HP(Size size, this.x0, this.x1, this.y0, this.y1, {double l = 38, double b = 20, double t = 6, double r = 8})
      : left = l * kLabelScale,
        top = t,
        w = size.width - l * kLabelScale - r,
        h = size.height - t - b * kLabelScale;
  bool get ok => w > 20 && h > 20 && x1 > x0 && y1 > y0;
  double px(double x) => left + (x - x0) / (x1 - x0) * w;
  double py(double y) => top + (1 - (y - y0) / (y1 - y0)) * h;
  double get bottom => top + h;
  double get right => left + w;
}

void _hl(Canvas c, String s, Offset o, {double size = 9, Color color = _cLine, bool right = false, bool center = false}) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: TextStyle(color: color, fontSize: size * kLabelScale)),
    textDirection: TextDirection.ltr,
  )..layout();
  var dx = o.dx;
  if (right) dx -= tp.width;
  if (center) dx -= tp.width / 2;
  tp.paint(c, Offset(dx, o.dy - tp.height / 2));
}

List<double> _ticks(double lo, double hi, int n) {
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

String _tk(double v) {
  if (v == v.roundToDouble()) return v.round().toString();
  return v.toStringAsFixed(v.abs() < 1 ? 2 : 1).replaceAll('.', ',');
}

void _grid(Canvas c, _HP p, List<double> xs, List<double> ys, {String Function(double)? xf}) {
  final g = Paint()
    ..color = _cGrid
    ..strokeWidth = 0.6;
  for (final y in ys) {
    if (y < p.y0 || y > p.y1) continue;
    c.drawLine(Offset(p.left, p.py(y)), Offset(p.right, p.py(y)), g);
    _hl(c, _tk(y), Offset(p.left - 4, p.py(y)), right: true);
  }
  for (final x in xs) {
    if (x < p.x0 || x > p.x1) continue;
    c.drawLine(Offset(p.px(x), p.top), Offset(p.px(x), p.bottom), g);
    _hl(c, (xf ?? _tk)(x), Offset(p.px(x), p.bottom + 10 * kLabelScale), center: true);
  }
}

void _polyline(Canvas c, _HP p, List<double> xs, List<double> ys, Color color, {double width = 1.3}) {
  final path = Path();
  for (var i = 0; i < xs.length; i++) {
    final o = Offset(p.px(xs[i]), p.py(ys[i]));
    if (i == 0) {
      path.moveTo(o.dx, o.dy);
    } else {
      path.lineTo(o.dx, o.dy);
    }
  }
  c.save();
  c.clipRect(Rect.fromLTRB(p.left, p.top, p.right, p.bottom));
  c.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color,
  );
  c.restore();
}

class _TachoPainter extends CustomPainter {
  final HrvResult r;
  _TachoPainter(this.r);

  @override
  void paint(Canvas canvas, Size size) {
    var lo = 1e9, hi = -1e9;
    for (final v in r.rr) {
      lo = math.min(lo, v);
      hi = math.max(hi, v);
    }
    for (var i = 0; i < r.rrRaw.length; i++) {
      if (r.bad[i]) {
        lo = math.min(lo, r.rrRaw[i]);
        hi = math.max(hi, r.rrRaw[i]);
      }
    }
    final pad = math.max(10.0, (hi - lo) * 0.06);
    final p = _HP(size, 0, r.t.last, lo - pad, hi + pad);
    if (!p.ok) return;
    _grid(canvas, p, _ticks(0, r.t.last, 6), _ticks(p.y0, p.y1, 4));
    _polyline(canvas, p, r.t, r.rr, _cT);
    final red = Paint()..color = _cRed;
    for (var i = 0; i < r.rrRaw.length; i++) {
      if (r.bad[i]) canvas.drawCircle(Offset(p.px(r.t[i]), p.py(r.rrRaw[i])), 3, red);
    }
    _hl(canvas, 'tempo (s)', Offset(p.left + p.w / 2, size.height - 3 * kLabelScale), center: true);
  }

  @override
  bool shouldRepaint(covariant _TachoPainter old) => old.r != r;
}

/// RMSSD e FC su finestra mobile (60 s se la lettura dura almeno 90 s, altrimenti 30 s; passo 5 s).
class _TrendPainter extends CustomPainter {
  final HrvResult r;
  _TrendPainter(this.r);

  @override
  void paint(Canvas canvas, Size size) {
    final wlen = r.durata >= 90 ? 60.0 : 30.0;
    final tc = <double>[], rm = <double>[], hm = <double>[];
    var s0 = 0.0;
    while (s0 + wlen <= r.t.last) {
      final idx = <int>[];
      for (var i = 0; i < r.t.length; i++) {
        if (r.t[i] >= s0 && r.t[i] < s0 + wlen) idx.add(i);
      }
      if (idx.length > 10) {
        var ss = 0.0, mean = 0.0;
        for (var k = 1; k < idx.length; k++) {
          final d = r.rr[idx[k]] - r.rr[idx[k - 1]];
          ss += d * d;
        }
        for (final i in idx) {
          mean += r.rr[i];
        }
        mean /= idx.length;
        rm.add(math.sqrt(ss / (idx.length - 1)));
        hm.add(60000 / mean);
        tc.add(s0 + wlen / 2);
      }
      s0 += 5.0;
    }
    if (tc.length < 2) return;
    double lo(List<double> v) => v.reduce(math.min);
    double hi(List<double> v) => v.reduce(math.max);
    final padR = math.max(1.0, (hi(rm) - lo(rm)) * 0.1), padH = math.max(1.0, (hi(hm) - lo(hm)) * 0.1);
    final p = _HP(size, 0, r.t.last, lo(rm) - padR, hi(rm) + padR, r: 38 * kLabelScale);
    if (!p.ok) return;
    _grid(canvas, p, _ticks(0, r.t.last, 6), _ticks(p.y0, p.y1, 4));
    _polyline(canvas, p, tc, rm, _cP, width: 2);
    final q = _HP(size, 0, r.t.last, lo(hm) - padH, hi(hm) + padH, r: 38 * kLabelScale);
    _polyline(canvas, q, tc, hm, _cT, width: 1.6);
    for (final y in _ticks(q.y0, q.y1, 4)) {
      _hl(canvas, _tk(y), Offset(q.right + 4, q.py(y)), color: _cT);
    }
    _hl(canvas, 'tempo (s) · finestra di ${wlen.round()} s', Offset(p.left + p.w / 2, size.height - 3 * kLabelScale), center: true);
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) => old.r != r;
}

class _SpectrumPainter extends CustomPainter {
  final HrvResult r;
  final Color color;
  final bool logY, vlfBad;
  final double? peak;
  _SpectrumPainter(this.r, this.color, {this.logY = false, this.vlfBad = false, this.peak});

  @override
  void paint(Canvas canvas, Size size) {
    var ymax = 0.0, ymin = 1e18;
    for (var i = 0; i < r.fr.length; i++) {
      if (r.fr[i] <= 0.5) {
        if (r.p[i] > ymax) ymax = r.p[i];
        if (r.fr[i] > 0.04 && r.p[i] > 0 && r.p[i] < ymin) ymin = r.p[i];
      }
    }
    if (ymax <= 0) return;
    final lo = logY ? math.log(math.max(ymin * 0.5, 0.1)) / math.ln10 : 0.0;
    final hi = logY ? math.log(ymax * 2) / math.ln10 : ymax * 1.08;
    final p = _HP(size, 0, 0.5, lo, hi);
    if (!p.ok) return;
    for (final b in [(0.003, 0.04, vlfBad ? const Color(0xFFE2E8F0) : _cVlf), (0.04, 0.15, _cLfB), (0.15, 0.40, _cHfB)]) {
      canvas.drawRect(Rect.fromLTRB(p.px(b.$1), p.top, p.px(b.$2), p.bottom), Paint()..color = b.$3);
    }
    const xt = [0.0, 0.1, 0.2, 0.3, 0.4, 0.5];
    String xf(double x) => x.toStringAsFixed(1).replaceAll('.', ',');
    if (logY) {
      _grid(canvas, p, xt, const [], xf: xf);
      final g = Paint()
        ..color = _cGrid
        ..strokeWidth = 0.6;
      for (var k = lo.ceil(); k <= hi.floor(); k++) {
        canvas.drawLine(Offset(p.left, p.py(k.toDouble())), Offset(p.right, p.py(k.toDouble())), g);
        _hl(canvas, k >= 0 ? math.pow(10, k).round().toString() : '0,1', Offset(p.left - 4, p.py(k.toDouble())), right: true);
      }
    } else {
      _grid(canvas, p, xt, _ticks(0, p.y1, 3), xf: xf);
    }
    final xs = <double>[], ys = <double>[];
    for (var i = 0; i < r.fr.length; i++) {
      if (r.fr[i] <= 0.5) {
        xs.add(r.fr[i]);
        ys.add(logY ? math.log(math.max(r.p[i], 1e-9)) / math.ln10 : r.p[i]);
      }
    }
    _polyline(canvas, p, xs, ys, color, width: 1.6);
    _hl(canvas, vlfBad ? 'n.v.' : 'VLF', Offset(p.px(0.02), p.top + 8), center: true);
    _hl(canvas, 'LF', Offset(p.px(0.095), p.top + 8), center: true);
    _hl(canvas, 'HF', Offset(p.px(0.275), p.top + 8), center: true);
    final pk = peak;
    if (!logY && pk != null && pk > 0 && pk <= 0.5) {
      final dash = Paint()
        ..color = _cLine
        ..strokeWidth = 1;
      for (var y = p.top; y < p.bottom; y += 8) {
        canvas.drawLine(Offset(p.px(pk), y), Offset(p.px(pk), math.min(y + 4, p.bottom)), dash);
      }
      final right = pk > 0.3;
      _hl(canvas, '${hrvFx(pk, 3)} Hz', Offset(p.px(pk) + (right ? -4 : 4), p.top + 22 * kLabelScale), right: right);
      _hl(canvas, '${hrvFx(60 * pk, 1)} cicli/min', Offset(p.px(pk) + (right ? -4 : 4), p.top + 34 * kLabelScale), right: right);
    }
    _hl(canvas, 'Hz', Offset(p.left + p.w / 2, size.height - 3 * kLabelScale), center: true);
  }

  @override
  bool shouldRepaint(covariant _SpectrumPainter old) => old.r != r || old.logY != logY || old.vlfBad != vlfBad || old.peak != peak;
}

Color _viridis(double t) {
  const st = [
    [68, 1, 84],
    [59, 82, 139],
    [33, 145, 140],
    [94, 201, 98],
    [253, 231, 37],
  ];
  final x = t.clamp(0.0, 1.0) * 4;
  final i = math.min(3, x.floor());
  final f = x - i;
  int ch(int k) => (st[i][k] + (st[i + 1][k] - st[i][k]) * f).round();
  return Color.fromARGB(255, ch(0), ch(1), ch(2));
}

class _SpecgramPainter extends CustomPainter {
  final HrvSpectrogram sg;
  final double t0;
  _SpecgramPainter(this.sg, this.t0);

  @override
  void paint(Canvas canvas, Size size) {
    final nt = sg.t.length, nf = sg.f.length;
    if (nt < 2 || nf < 2) return;
    var vmin = 1e300, vmax = -1e300;
    for (final row in sg.s) {
      for (final v in row) {
        if (v < vmin) vmin = v;
        if (v > vmax) vmax = v;
      }
    }
    if (!(vmax > vmin)) return;
    final dt = sg.t[1] - sg.t[0], df = sg.f[1] - sg.f[0];
    final p = _HP(size, t0 + sg.t.first - dt / 2, t0 + sg.t.last + dt / 2, 0, 0.5, l: 44, b: 24);
    if (!p.ok) return;
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(p.left, p.top, p.right, p.bottom));
    for (var i = 0; i < nf; i++) {
      final yt = p.py(math.min(0.5, sg.f[i] + df / 2)), yb = p.py(math.max(0.0, sg.f[i] - df / 2));
      for (var j = 0; j < nt; j++) {
        final x = t0 + sg.t[j];
        canvas.drawRect(
          Rect.fromLTRB(p.px(x - dt / 2), yt, p.px(x + dt / 2) + 0.6, yb + 0.6),
          Paint()..color = _viridis((sg.s[i][j] - vmin) / (vmax - vmin)),
        );
      }
    }
    canvas.restore();
    final tx = <double>[];
    for (final v in _ticks(p.x0, p.x1, 6)) {
      tx.add(v);
    }
    for (final x in tx) {
      _hl(canvas, _tk(x), Offset(p.px(x), p.bottom + 10 * kLabelScale), center: true);
    }
    for (final y in const [0.0, 0.1, 0.2, 0.3, 0.4, 0.5]) {
      _hl(canvas, _tk(y), Offset(p.left - 4, p.py(y)), right: true);
    }
    _hl(canvas, 'tempo (s)', Offset(p.left + p.w / 2, p.bottom + 22 * kLabelScale), center: true);
    _hl(canvas, 'Hz', Offset(p.left - 20 * kLabelScale, p.top - 2), center: true);
  }

  @override
  bool shouldRepaint(covariant _SpecgramPainter old) => old.sg != sg;
}

class _RsaPainter extends CustomPainter {
  final HrvResult r;
  _RsaPainter(this.r);

  @override
  void paint(Canvas canvas, Size size) {
    if (r.hrx.length < 4) return;
    var lo = 1e9, hi = -1e9;
    for (final v in r.hrx) {
      lo = math.min(lo, v);
      hi = math.max(hi, v);
    }
    final pad = math.max(1.0, (hi - lo) * 0.08);
    final p = _HP(size, r.tt.first, r.tt.last, lo - pad, hi + pad);
    if (!p.ok) return;
    _grid(canvas, p, _ticks(p.x0, p.x1, 6), _ticks(p.y0, p.y1, 4));
    _polyline(canvas, p, r.tt, r.hrx, _cP, width: 1.6);
    final tri = Paint()..color = _cRed;
    for (final i in r.peaks) {
      if (i < 0 || i >= r.tt.length) continue;
      final o = Offset(p.px(r.tt[i]), p.py(r.hrx[i]) - 6);
      canvas.drawPath(
        Path()
          ..moveTo(o.dx, o.dy + 5)
          ..lineTo(o.dx - 4, o.dy - 3)
          ..lineTo(o.dx + 4, o.dy - 3)
          ..close(),
        tri,
      );
    }
    _hl(canvas, 'tempo (s) · FC (bpm)', Offset(p.left + p.w / 2, size.height - 3 * kLabelScale), center: true);
  }

  @override
  bool shouldRepaint(covariant _RsaPainter old) => old.r != r;
}

class _PSeries {
  final List<double> rr;
  final Color color, dot;
  final String label;
  final HrvResult? ellipse; // null: nessuna ellisse
  const _PSeries(this.rr, this.color, this.dot, this.label, this.ellipse);
}

class _PoincarePainter extends CustomPainter {
  final List<_PSeries> series;
  _PoincarePainter(this.series);

  @override
  void paint(Canvas canvas, Size size) {
    var lo = 1e9, hi = -1e9;
    for (final s in series) {
      for (final v in s.rr) {
        lo = math.min(lo, v);
        hi = math.max(hi, v);
      }
    }
    if (hi <= lo) return;
    final pad = 0.06 * (hi - lo);
    lo -= pad;
    hi += pad;
    final side = math.min(size.width - 44 * kLabelScale - 6, size.height - 30 * kLabelScale);
    if (side < 40) return;
    final p = _HP(Size(44 * kLabelScale + side + 6, side + 6 + 24 * kLabelScale), lo, hi, lo, hi, l: 44, b: 24);
    final ticks = _ticks(lo, hi, 5);
    _grid(canvas, p, ticks, ticks);
    canvas.drawLine(
      Offset(p.px(lo), p.py(lo)),
      Offset(p.px(hi), p.py(hi)),
      Paint()
        ..color = _cLine
        ..strokeWidth = 0.8,
    );
    if (series.length == 2 && series[0].ellipse != null && series[1].ellipse != null) {
      final ea = series[0].ellipse!, eb = series[1].ellipse!;
      final k = math.sqrt(0.5);
      bool inside(HrvResult e, double x, double y) {
        final c = e.m['RR_medio']!, sd1 = e.m['SD1']!, sd2 = e.m['SD2']!;
        final u = ((x - c) + (y - c)) * k, v = ((y - c) - (x - c)) * k;
        return u * u / (sd2 * sd2) + v * v / (sd1 * sd1) <= 1;
      }

      const n = 140;
      final cell = (hi - lo) / n;
      final green = Paint()..color = const Color(0x802E9E5B);
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(p.left, p.top, p.right, p.bottom));
      for (var iy = 0; iy < n; iy++) {
        final y = lo + (iy + 0.5) * cell;
        for (var ix = 0; ix < n; ix++) {
          final x = lo + (ix + 0.5) * cell;
          if (inside(ea, x, y) && inside(eb, x, y)) {
            canvas.drawRect(Rect.fromLTRB(p.px(lo + ix * cell), p.py(lo + (iy + 1) * cell), p.px(lo + (ix + 1) * cell) + 0.6, p.py(lo + iy * cell) + 0.6), green);
          }
        }
      }
      canvas.restore();
    }
    for (final s in series) {
      final dot = Paint()..color = s.dot;
      for (var i = 1; i < s.rr.length; i++) {
        canvas.drawCircle(Offset(p.px(s.rr[i - 1]), p.py(s.rr[i])), 2.2, dot);
      }
      final e = s.ellipse;
      if (e != null) {
        final c = e.m['RR_medio']!, sd1 = e.m['SD1']!, sd2 = e.m['SD2']!;
        final k = math.sqrt(0.5);
        final path = Path();
        for (var i = 0; i <= 90; i++) {
          final t = i / 90 * 2 * math.pi;
          final u = sd2 * math.cos(t), v = sd1 * math.sin(t);
          final o = Offset(p.px(c + (u - v) * k), p.py(c + (u + v) * k));
          if (i == 0) {
            path.moveTo(o.dx, o.dy);
          } else {
            path.lineTo(o.dx, o.dy);
          }
        }
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(p.left, p.top, p.right, p.bottom));
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = s.color,
        );
        final pl = Paint()
          ..color = s.color
          ..strokeWidth = 2;
        canvas.drawLine(Offset(p.px(c) - 5, p.py(c)), Offset(p.px(c) + 5, p.py(c)), pl);
        canvas.drawLine(Offset(p.px(c), p.py(c) - 5), Offset(p.px(c), p.py(c) + 5), pl);
        canvas.restore();
      }
    }
    _hl(canvas, 'RR(n) ms', Offset(p.left + p.w / 2, p.bottom + 22 * kLabelScale), center: true);
    var lx = p.left + 6;
    if (series.length > 1) {
      for (final s in series) {
        canvas.drawCircle(Offset(lx, p.top + 10), 4, Paint()..color = s.color);
        _hl(canvas, s.label, Offset(lx + 8, p.top + 10), color: s.color);
        lx += 62 * kLabelScale;
      }
      if (series.length == 2 && series[0].ellipse != null && series[1].ellipse != null) {
        canvas.drawCircle(Offset(lx, p.top + 10), 4, Paint()..color = const Color(0xFF2E9E5B));
        _hl(canvas, 'area comune', Offset(lx + 8, p.top + 10), color: const Color(0xFF2E9E5B));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PoincarePainter old) => old.series != series;
}

class _PoinData {
  final double lo, hi, zmax;
  final List<List<double>> z;
  final List<double> kx, ky, hx, hy;
  final double xmin, xmax, ymin, ymax;
  const _PoinData(this.lo, this.hi, this.zmax, this.z, this.kx, this.ky, this.hx, this.hy, this.xmin, this.xmax, this.ymin, this.ymax);
}

_PoinData? _buildPoinData(List<double> rr) {
  if (rr.length < 30) return null;
  var a = 1e9, b = -1e9;
  for (final v in rr) {
    a = math.min(a, v);
    b = math.max(b, v);
  }
  final lo = a - 40, hi = b + 40;
  final x = rr.sublist(0, rr.length - 1), y = rr.sublist(1);
  final stride = math.max(1, (x.length / 1500).ceil());
  final xs = <double>[], ys = <double>[];
  for (var i = 0; i < x.length; i += stride) {
    xs.add(x[i]);
    ys.add(y[i]);
  }
  final z = hrvKde2(xs, ys, lo, hi, 40);
  var zmax = 0.0;
  for (final row in z) {
    for (final v in row) {
      zmax = math.max(zmax, v);
    }
  }
  final g = [for (var i = 0; i < 100; i++) lo + (hi - lo) * i / 99];
  List<double> hist(List<double> d, double mn, double mx) {
    final c = List<double>.filled(18, 0);
    final w = (mx - mn) / 18;
    for (final v in d) {
      var i = ((v - mn) / w).floor();
      if (i >= 18) i = 17;
      if (i < 0) i = 0;
      c[i]++;
    }
    return [for (final v in c) v / (d.length * w)];
  }

  var xmn = 1e9, xmx = -1e9, ymn = 1e9, ymx = -1e9;
  for (final v in x) {
    xmn = math.min(xmn, v);
    xmx = math.max(xmx, v);
  }
  for (final v in y) {
    ymn = math.min(ymn, v);
    ymx = math.max(ymx, v);
  }
  return _PoinData(lo, hi, zmax, z, hrvKde1(xs, g), hrvKde1(ys, g), hist(x, xmn, xmx), hist(y, ymn, ymx), xmn, xmx, ymn, ymx);
}

class _PoincareFullPainter extends CustomPainter {
  final List<double> rr;
  final _PoinData? d;
  final Color color, dot;
  final HrvResult? ellipse;
  _PoincareFullPainter(this.rr, this.d, this.color, this.dot, this.ellipse);

  @override
  void paint(Canvas canvas, Size size) {
    final dd = d;
    if (rr.length < 3) return;
    var lo = 1e9, hi = -1e9;
    for (final v in rr) {
      lo = math.min(lo, v);
      hi = math.max(hi, v);
    }
    lo = dd?.lo ?? lo - 40;
    hi = dd?.hi ?? hi + 40;
    const mg = 34.0;
    final ml = 44 * kLabelScale;
    final side = math.min(size.width - ml - 8 - mg, size.height - 6 - mg - 24 * kLabelScale);
    if (side < 60) return;
    final p = _HP(Size(ml + side + 8 + mg, 6 + mg + side + 24 * kLabelScale), lo, hi, lo, hi, l: 44, b: 24, t: 6 + mg, r: 8 + mg);
    final ticks = _ticks(lo, hi, 5);
    _grid(canvas, p, ticks, ticks);
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(p.left, p.top, p.right, p.bottom));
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
            Rect.fromLTRB(p.px(gx - cs / 2), p.py(gy + cs / 2), p.px(gx + cs / 2) + 0.6, p.py(gy - cs / 2) + 0.6),
            Paint()..color = Color.fromARGB(25 + lv * 20, 33, 113, 181),
          );
        }
      }
    }
    final idl = Paint()
      ..color = _cLine
      ..strokeWidth = 0.8;
    final diag = math.sqrt(2) * (p.right - p.left);
    for (var t = 0.0; t < diag; t += 10) {
      final a = t / math.sqrt(2), b = math.min(t + 5, diag) / math.sqrt(2);
      canvas.drawLine(Offset(p.left + a, p.bottom - a), Offset(p.left + b, p.bottom - b), idl);
    }
    final dp = Paint()..color = dot;
    for (var i = 1; i < rr.length; i++) {
      canvas.drawCircle(Offset(p.px(rr[i - 1]), p.py(rr[i])), 2.0, dp);
    }
    final e = ellipse;
    if (e != null) {
      final c = e.m['RR_medio']!, sd1 = e.m['SD1']!, sd2 = e.m['SD2']!;
      final k = math.sqrt(0.5);
      final path = Path();
      for (var i = 0; i <= 90; i++) {
        final t = i / 90 * 2 * math.pi;
        final u = sd2 * math.cos(t), v = sd1 * math.sin(t);
        final o = Offset(p.px(c + (u - v) * k), p.py(c + (u + v) * k));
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
          ..strokeWidth = 1.6
          ..color = const Color(0xFF1F3A5F),
      );
      Paint ax(Color c) => Paint()
        ..color = c
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(p.px(c - sd2 * k), p.py(c - sd2 * k)), Offset(p.px(c + sd2 * k), p.py(c + sd2 * k)), ax(const Color(0xFFE67E22)));
      canvas.drawLine(Offset(p.px(c + sd1 * k), p.py(c - sd1 * k)), Offset(p.px(c - sd1 * k), p.py(c + sd1 * k)), ax(const Color(0xFFC2185B)));
    }
    canvas.restore();
    if (e != null) {
      final sd1 = e.m['SD1']!, sd2 = e.m['SD2']!;
      canvas.drawRect(Rect.fromLTWH(p.left + 6, p.top + 6, 8, 8), Paint()..color = const Color(0xFFE67E22));
      _hl(canvas, 'SD2 = ${hrvFx(sd2, 1)} ms', Offset(p.left + 18, p.top + 10));
      canvas.drawRect(Rect.fromLTWH(p.left + 6, p.top + 6 + 14 * kLabelScale, 8, 8), Paint()..color = const Color(0xFFC2185B));
      _hl(canvas, 'SD1 = ${hrvFx(sd1, 1)} ms', Offset(p.left + 18, p.top + 10 + 14 * kLabelScale));
    }
    // marginali: istogramma (densità) e KDE
    if (dd != null) {
      const blue = Color(0xFF2B7BBA);
      final bar = Paint()..color = const Color(0x592B7BBA);
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = blue;
      var sx = 0.0, sy = 0.0;
      for (final v in dd.hx) {
        sx = math.max(sx, v);
      }
      for (final v in dd.kx) {
        sx = math.max(sx, v);
      }
      for (final v in dd.hy) {
        sy = math.max(sy, v);
      }
      for (final v in dd.ky) {
        sy = math.max(sy, v);
      }
      final mh = mg - 4;
      if (sx > 0) {
        final w = (dd.xmax - dd.xmin) / 18;
        for (var i = 0; i < 18; i++) {
          final h = dd.hx[i] / sx * mh;
          canvas.drawRect(Rect.fromLTRB(p.px(dd.xmin + i * w) + 0.5, p.top - 2 - h, p.px(dd.xmin + (i + 1) * w) - 0.5, p.top - 2), bar);
        }
        final path = Path();
        for (var i = 0; i < dd.kx.length; i++) {
          final o = Offset(p.px(lo + (hi - lo) * i / (dd.kx.length - 1)), p.top - 2 - dd.kx[i] / sx * mh);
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
          canvas.drawRect(Rect.fromLTRB(p.right + 2, p.py(dd.ymin + (i + 1) * w) + 0.5, p.right + 2 + h, p.py(dd.ymin + i * w) - 0.5), bar);
        }
        final path = Path();
        for (var i = 0; i < dd.ky.length; i++) {
          final o = Offset(p.right + 2 + dd.ky[i] / sy * mh, p.py(lo + (hi - lo) * i / (dd.ky.length - 1)));
          if (i == 0) {
            path.moveTo(o.dx, o.dy);
          } else {
            path.lineTo(o.dx, o.dy);
          }
        }
        canvas.drawPath(path, line);
      }
    }
    _hl(canvas, 'RR(n) ms', Offset(p.left + p.w / 2, p.bottom + 22 * kLabelScale), center: true);
    canvas.save();
    canvas.translate(8 * kLabelScale, p.top + p.h / 2);
    canvas.rotate(-math.pi / 2);
    _hl(canvas, 'RR(n+1) ms', Offset.zero, center: true);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PoincareFullPainter old) => old.rr != rr || old.d != d || old.ellipse != ellipse;
}

class _RainPainter extends CustomPainter {
  final List<double> a, b; // tonico, fasico
  _RainPainter(this.a, this.b);

  List<double> _sub(List<double> v, int max) {
    if (v.length <= max) return v;
    final st = (v.length / max).ceil();
    return [for (var i = 0; i < v.length; i += st) v[i]];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (a.length < 10 || b.length < 10) return;
    var lo = 1e9, hi = -1e9;
    for (final v in [...a, ...b]) {
      lo = math.min(lo, v);
      hi = math.max(hi, v);
    }
    final pad = 0.06 * (hi - lo);
    lo -= pad;
    hi += pad;
    final p = _HP(size, lo, hi, 0, 1, l: 8, b: 24);
    if (!p.ok) return;
    _grid(canvas, p, _ticks(lo, hi, 6), const []);
    _hl(canvas, 'RR (ms)', Offset(p.left + p.w / 2, p.bottom + 22 * kLabelScale), center: true);
    final xs = [for (var i = 0; i < 120; i++) lo + (hi - lo) * i / 119];
    final rows = [(a, _cT, 'tonico'), (b, _cP, 'fasico')];
    final rowH = p.h / 2;
    for (var r = 0; r < 2; r++) {
      final data = rows[r].$1;
      final col = rows[r].$2;
      final top = p.top + r * rowH;
      final base = top + rowH * 0.46;
      final kd = hrvKde1(_sub(data, 800), xs);
      var km = 0.0;
      for (final v in kd) {
        km = math.max(km, v);
      }
      final path = Path()..moveTo(p.px(lo), base);
      for (var i = 0; i < xs.length; i++) {
        path.lineTo(p.px(xs[i]), base - kd[i] / km * rowH * 0.40);
      }
      path.lineTo(p.px(hi), base);
      path.close();
      canvas.drawPath(path, Paint()..color = col.withAlpha(90));
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = col,
      );
      // boxplot
      final sorted = [...data]..sort();
      final q1 = hrvPercentile(data, 25), q2 = hrvPercentile(data, 50), q3 = hrvPercentile(data, 75);
      final iqr = q3 - q1;
      final wl = sorted.firstWhere((v) => v >= q1 - 1.5 * iqr), wh = sorted.lastWhere((v) => v <= q3 + 1.5 * iqr);
      final yb = top + rowH * 0.56, hb = rowH * 0.10;
      final ln = Paint()
        ..color = _cLine
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;
      canvas.drawLine(Offset(p.px(wl), yb), Offset(p.px(q1), yb), ln);
      canvas.drawLine(Offset(p.px(q3), yb), Offset(p.px(wh), yb), ln);
      canvas.drawRect(Rect.fromLTRB(p.px(q1), yb - hb / 2, p.px(q3), yb + hb / 2), ln);
      canvas.drawLine(
        Offset(p.px(q2), yb - hb / 2),
        Offset(p.px(q2), yb + hb / 2),
        Paint()
          ..color = const Color(0xFFF28C28)
          ..strokeWidth = 2.4,
      );
      // battiti singoli con jitter deterministico
      final pts = _sub(data, 400);
      final dp = Paint()..color = col.withAlpha(120);
      for (var i = 0; i < pts.length; i++) {
        final j = (i * 0.6180339887) % 1.0;
        canvas.drawCircle(Offset(p.px(pts[i]), top + rowH * (0.66 + 0.28 * j)), 1.8, dp);
      }
      _hl(canvas, '${rows[r].$3} · ${data.length} battiti', Offset(p.left + 4, top + 9 * kLabelScale), color: col);
    }
  }

  @override
  bool shouldRepaint(covariant _RainPainter old) => old.a != a || old.b != b;
}

class _DistPainter extends CustomPainter {
  final List<double> rr;
  _DistPainter(this.rr);

  @override
  void paint(Canvas canvas, Size size) {
    if (rr.length < 10) return;
    final sorted = [...rr]..sort();
    final bw = rr.length < 400 ? 25.0 : 20.0;
    final lo0 = (sorted.first / bw).floor() * bw, hi0 = sorted.last + bw;
    final nb = ((hi0 - lo0) / bw).ceil();
    final counts = List<int>.filled(nb, 0);
    for (final v in rr) {
      var i = ((v - lo0) / bw).floor();
      if (i >= nb) i = nb - 1;
      counts[i]++;
    }
    final cmax = counts.reduce(math.max);
    final hHist = size.height * 0.74;
    final p = _HP(Size(size.width, hHist), lo0, lo0 + nb * bw, 0, cmax * 1.1, b: 6);
    if (!p.ok) return;
    final g = Paint()
      ..color = _cGrid
      ..strokeWidth = 0.6;
    for (final y in _ticks(0, cmax * 1.1, 3)) {
      canvas.drawLine(Offset(p.left, p.py(y)), Offset(p.right, p.py(y)), g);
      _hl(canvas, _tk(y), Offset(p.left - 4, p.py(y)), right: true);
    }
    final bar = Paint()..color = _cT;
    for (var i = 0; i < nb; i++) {
      if (counts[i] == 0) continue;
      canvas.drawRect(Rect.fromLTRB(p.px(lo0 + i * bw) + 0.6, p.py(counts[i].toDouble()), p.px(lo0 + (i + 1) * bw) - 0.6, p.bottom), bar);
    }
    var mean = 0.0;
    for (final v in rr) {
      mean += v;
    }
    mean /= rr.length;
    final dash = Paint()
      ..color = _cLine
      ..strokeWidth = 1.2;
    for (var y = p.top; y < p.bottom; y += 8) {
      canvas.drawLine(Offset(p.px(mean), y), Offset(p.px(mean), math.min(y + 4, p.bottom)), dash);
    }
    _hl(canvas, 'media ${hrvFx(mean, 0)} ms', Offset(p.px(mean) + 4, p.top + 8), size: 9, color: _cLine);
    // boxplot
    final q1 = hrvPercentile(rr, 25), q2 = hrvPercentile(rr, 50), q3 = hrvPercentile(rr, 75);
    final iqr = q3 - q1;
    final wl = sorted.firstWhere((v) => v >= q1 - 1.5 * iqr), wh = sorted.lastWhere((v) => v <= q3 + 1.5 * iqr);
    final yb = hHist + (size.height - hHist) * 0.45, hb = (size.height - hHist) * 0.45;
    final line = Paint()
      ..color = _cLine
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(p.px(wl), yb), Offset(p.px(q1), yb), line);
    canvas.drawLine(Offset(p.px(q3), yb), Offset(p.px(wh), yb), line);
    canvas.drawRect(Rect.fromLTRB(p.px(q1), yb - hb / 2, p.px(q3), yb + hb / 2), line);
    canvas.drawLine(
      Offset(p.px(q2), yb - hb / 2),
      Offset(p.px(q2), yb + hb / 2),
      Paint()
        ..color = const Color(0xFFF28C28)
        ..strokeWidth = 2.4,
    );
    for (final v in sorted) {
      if (v < wl || v > wh) canvas.drawCircle(Offset(p.px(v), yb), 2, line);
    }
    for (final x in _ticks(lo0, lo0 + nb * bw, 6)) {
      _hl(canvas, _tk(x), Offset(p.px(x), size.height - 6 * kLabelScale), center: true);
    }
  }

  @override
  bool shouldRepaint(covariant _DistPainter old) => old.rr != rr;
}

class _BandsPainter extends CustomPainter {
  final ({double? vlf, double lf, double hf, bool vlfOk}) bp;
  _BandsPainter(this.bp);

  @override
  void paint(Canvas canvas, Size size) {
    final p = _HP(size, 0, 3, 0, 105, l: 34);
    if (!p.ok) return;
    final vals = <double?>[bp.vlf, bp.lf, bp.hf];
    const names = ['VLF', 'LF', 'HF'];
    const cols = [Color(0xFF3E8EDE), Color(0xFF3CB043), Color(0xFFF28C28)];
    for (final y in _ticks(0, 100, 4)) {
      canvas.drawLine(
        Offset(p.left, p.py(y)),
        Offset(p.right, p.py(y)),
        Paint()
          ..color = _cGrid
          ..strokeWidth = 0.6,
      );
      _hl(canvas, _tk(y), Offset(p.left - 4, p.py(y)), right: true);
    }
    for (var i = 0; i < 3; i++) {
      final v = vals[i];
      _hl(canvas, names[i], Offset(p.px(i + 0.5), p.bottom + 10 * kLabelScale), center: true, size: 10);
      if (v == null) {
        _hl(canvas, 'non valida (< 300 s)', Offset(p.px(i + 0.5), p.py(50)), center: true);
        continue;
      }
      canvas.drawRect(Rect.fromLTRB(p.px(i + 0.2), p.py(v), p.px(i + 0.8), p.bottom), Paint()..color = cols[i]);
      _hl(canvas, '${hrvFx(v, 0)} %', Offset(p.px(i + 0.5), p.py(v) - 8), center: true, size: 10);
    }
  }

  @override
  bool shouldRepaint(covariant _BandsPainter old) => old.bp != bp;
}

class _RsaCyclesPainter extends CustomPainter {
  final HrvResult r;
  _RsaCyclesPainter(this.r);

  @override
  void paint(Canvas canvas, Size size) {
    final hrx = r.hrx, pks = r.peaks;
    final dc = r.m['Durata_ciclo_s'];
    if (dc == null || dc.isNaN || pks.length < 3) return;
    final cyc = (dc * kHrvFs).round();
    final segs = <List<double>>[];
    for (var i = 0; i + 1 < pks.length; i++) {
      if (pks[i] + cyc <= hrx.length) segs.add(hrx.sublist(pks[i], pks[i] + cyc));
    }
    if (segs.isEmpty) return;
    final wl = size.width * 0.6;
    var lo = 1e9, hi = -1e9;
    for (final sg in segs) {
      for (final v in sg) {
        lo = math.min(lo, v);
        hi = math.max(hi, v);
      }
    }
    final pad = math.max(1.0, (hi - lo) * 0.08);
    final p = _HP(Size(wl - 6, size.height), 0, (cyc - 1) / kHrvFs, lo - pad, hi + pad);
    if (p.ok) {
      _grid(canvas, p, _ticks(0, p.x1, 4), _ticks(p.y0, p.y1, 4));
      final xs = [for (var i = 0; i < cyc; i++) i / kHrvFs];
      for (final sg in segs) {
        _polyline(canvas, p, xs, sg, const Color(0x8094A3B8), width: 0.9);
      }
      final mean = [
        for (var i = 0; i < cyc; i++) segs.map((sg) => sg[i]).reduce((a, b) => a + b) / segs.length
      ];
      _polyline(canvas, p, xs, mean, _cP, width: 2.6);
      _hl(canvas, 's dal picco di FC', Offset(p.left + p.w / 2, size.height - 3 * kLabelScale), center: true);
    }
    // ampiezza picco-valle per ciclo
    final amps = <double>[];
    for (var i = 0; i + 1 < pks.length; i++) {
      int? tr;
      for (final q in r.troughs) {
        if (q > pks[i] && q < pks[i + 1]) {
          tr = q;
          break;
        }
      }
      if (tr != null) amps.add((hrx[pks[i]] + hrx[pks[i + 1]]) / 2 - hrx[tr]);
    }
    if (amps.isEmpty) return;
    final top = amps.reduce(math.max) * 1.15;
    final q = _HP(Size(size.width - wl, size.height), 0, amps.length.toDouble(), 0, top, l: 30, r: 4);
    if (!q.ok) return;
    canvas.save();
    canvas.translate(wl, 0);
    for (final y in _ticks(0, top, 3)) {
      canvas.drawLine(
        Offset(q.left, q.py(y)),
        Offset(q.right, q.py(y)),
        Paint()
          ..color = _cGrid
          ..strokeWidth = 0.6,
      );
      _hl(canvas, _tk(y), Offset(q.left - 4, q.py(y)), right: true);
    }
    for (var i = 0; i < amps.length; i++) {
      canvas.drawRect(Rect.fromLTRB(q.px(i + 0.15), q.py(amps[i]), q.px(i + 0.85), q.bottom), Paint()..color = _cT);
    }
    final m = amps.reduce((a, b) => a + b) / amps.length;
    canvas.drawLine(
      Offset(q.left, q.py(m)),
      Offset(q.right, q.py(m)),
      Paint()
        ..color = _cP
        ..strokeWidth = 1.6,
    );
    _hl(canvas, 'ciclo · bpm', Offset(q.left + q.w / 2, size.height - 3 * kLabelScale), center: true);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RsaCyclesPainter old) => old.r != r;
}

class _HistoryPainter extends CustomPainter {
  final List<HrvPoint> pts;
  final List<({DateTime t, double mean, int n})> roll;
  final double Function(HrvPoint) value;
  final Color color;
  _HistoryPainter(this.pts, this.roll, this.value, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (pts.length < 2) return;
    final t0 = pts.first.start.millisecondsSinceEpoch / 86400000.0, t1 = pts.last.start.millisecondsSinceEpoch / 86400000.0;
    if (t1 <= t0) return;
    var lo = 1e9, hi = -1e9;
    for (final q in pts) {
      lo = math.min(lo, value(q));
      hi = math.max(hi, value(q));
    }
    for (final q in roll) {
      lo = math.min(lo, q.mean);
      hi = math.max(hi, q.mean);
    }
    final pad = math.max(0.05, (hi - lo) * 0.1);
    final span = t1 - t0;
    final p = _HP(size, t0 - span * 0.02, t1 + span * 0.02, lo - pad, hi + pad);
    if (!p.ok) return;
    String dm(double d) {
      final x = DateTime.fromMillisecondsSinceEpoch((d * 86400000).round());
      return '${_two(x.day)}/${_two(x.month)}';
    }

    _grid(canvas, p, _ticks(p.x0, p.x1, 5), _ticks(p.y0, p.y1, 4), xf: dm);
    final dot = Paint()..color = color.withAlpha(150);
    for (final q in pts) {
      canvas.drawCircle(Offset(p.px(q.start.millisecondsSinceEpoch / 86400000.0), p.py(value(q))), 3, dot);
    }
    if (roll.length >= 2) {
      _polyline(canvas, p, [for (final q in roll) q.t.millisecondsSinceEpoch / 86400000.0], [for (final q in roll) q.mean], color, width: 2.2);
    } else if (roll.length == 1) {
      canvas.drawCircle(Offset(p.px(roll.first.t.millisecondsSinceEpoch / 86400000.0), p.py(roll.first.mean)), 4.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _HistoryPainter old) => old.pts != pts || old.roll != roll;
}
