import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/hrv.dart';
import '../core/hrv_compare.dart';
import '../core/hrv_history.dart';
import '../core/hrv_import.dart';
import '../core/hrv_score.dart';
import '../core/models.dart';
import '../hr_source.dart';
import '../storage.dart';
import 'hr_live_dialog.dart';
import 'poincare_plot.dart';
import 'theme.dart';
import 'viridis.dart';

const Color _cT = Color(0xFF3E8EDE); // tonico
const Color _cP = Color(0xFFD65DB1); // fasico
const Color _cTd = Color(0x6E3E8EDE);
const Color _cPd = Color(0x6ED65DB1);
const Color _cRed = Color(0xFFD9534F);
const Color _cGrid = Color(0x339FB3C8);
const Color _cLine = Color(0xFF9FB3C8);
// stesse tinte degli istogrammi di potenza per banda, con trasparenza sufficiente a lasciar leggere la curva
const Color _cVlf = Color(0x993E8EDE);
const Color _cLfB = Color(0x993CB043);
const Color _cHfB = Color(0x99F28C28);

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
  _M('DFA α1 (12 scale, 4-16 battiti)', 'DFA_alfa1_(4-16)', '', 2),
  _M('DFA α2 (12 scale, 16-64 battiti)', 'DFA_alfa2_(16-64)', '', 2),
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

/// Scheda HRV tonico-fasico: importa i file RR, calcola le misure e il confronto.
/// I dati restano sul dispositivo e sono legati al soggetto.
class HrvTab extends StatefulWidget {
  final Subject subject;

  /// Cambia quando un'altra scheda aggiunge una lettura all'HRV.
  final Listenable? refresh;
  const HrvTab({super.key, required this.subject, this.refresh});

  @override
  State<HrvTab> createState() => _HrvTabState();
}

class _HrvTabState extends State<HrvTab> with AutomaticKeepAliveClientMixin {
  final _storage = Storage();
  HrvReading? _ton, _fas;
  HrvResult? _aT, _aP;
  ({double jaccard, double comune, double unione})? _ovl;
  final Map<HrvResult, PoincareData?> _pdCache = {};
  final Map<HrvResult, HrvSpectrogram?> _sgCache = {};

  PoincareData? _pd(HrvResult r) => _pdCache.putIfAbsent(r, () {
        final rr = r.rr;
        if (rr.length < 30) return null;
        var a = 1e9, b = -1e9;
        for (final v in rr) {
          a = math.min(a, v);
          b = math.max(b, v);
        }
        return buildPoincareData(rr.sublist(0, rr.length - 1), rr.sublist(1), a - 40, b + 40);
      });

  CustomPainter _poinPainter(HrvResult r, Color c, Color dot, bool withEllipse) {
    var a = 1e9, b = -1e9;
    for (final v in r.rr) {
      a = math.min(a, v);
      b = math.max(b, v);
    }
    PoincareEllipse? el;
    if (withEllipse) {
      final sd1 = r.m['SD1']!, sd2 = r.m['SD2']!;
      el = PoincareEllipse(r.m['RR_medio']!, r.m['RR_medio']!, sd2, sd1, math.pi / 4, 'SD2', 'SD1',
          'SD2 = ${hrvFx(sd2, 1)} ms', 'SD1 = ${hrvFx(sd1, 1)} ms');
    }
    return PoincarePainter(
      x: r.rr.sublist(0, r.rr.length - 1),
      y: r.rr.sublist(1),
      data: _pd(r),
      ellipse: el,
      dot: dot,
      lo: a - 40,
      hi: b + 40,
      axisLabel: 'RR(n) ms',
    );
  }

  HrvSpectrogram? _sg(HrvResult r) => _sgCache.putIfAbsent(r, () {
        if (r.durata < 90) return null;
        final nper = (math.min(60.0, r.durata / 2) * kHrvFs).toInt();
        return hrvSpectrogram(r.x, kHrvFs, nper, (nper * 0.9).toInt());
      });
  HrvProfile? _prof;
  VossResult? _voss;
  final Expando<HrvForma> _formaCache = Expando<HrvForma>();
  String? _vossWhy;
  List<HrvPoint> _hist = const [];
  bool _loading = true, _busy = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.refresh?.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_load);
    super.dispose();
  }

  List<HrvPair> _pairs = const [];
  int _sel = -1;
  // vista aperta: 0 tonico, 1 fasico, 2 confronto, 3 storico; _vistaPrec è quella da cui si è entrati nello storico
  int _vista = 0, _vistaPrec = 0;
  static const int _kRecenti = 5; // sessioni nel menu a tendina; le altre si scelgono dallo storico
  static const int _kAltre = -2; // voce del menu che apre lo storico

  Future<void> _load() async {
    _pairs = await _storage.loadHrvPairs(widget.subject.id);
    _sel = _pairs.isEmpty ? -1 : _pairs.length - 1;
    _applySel();
    _hist = await _storage.loadHrvHistory(widget.subject.id);
    await _compute();
    if (mounted) setState(() => _loading = false);
  }

  void _applySel() {
    if (_sel >= 0 && _sel < _pairs.length) {
      _ton = _pairs[_sel].ton;
      _fas = _pairs[_sel].fas;
    } else {
      _ton = null;
      _fas = null;
    }
  }

  Future<void> _select(int i) async {
    setState(() {
      _sel = i;
      _busy = true;
    });
    _applySel();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await _compute();
    if (mounted) setState(() => _busy = false);
  }

  String _pairLabel(HrvPair p) =>
      '${_dt(p.start)} · tonico ${p.ton == null ? '-' : _dur(p.ton!.durataS)}${p.fas == null ? '' : ' · fasico ${_dur(p.fas!.durataS)}'}';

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

  /// Lettura dal vivo da una fascia con il profilo standard: il tonico è una sessione nuova,
  /// il fasico si unisce al tonico della sessione mostrata se questa non ne ha già uno.
  Future<void> _leggiFascia() async {
    final r = await hrLiveDialog(context);
    if (r == null) return;
    final (fasico, lettura) = r;
    setState(() => _busy = true);
    try {
      final cur = [..._pairs];
      HrvPair nuova;
      if (fasico && _sel >= 0 && _sel < cur.length && _ton != null && _fas == null) {
        cur.removeAt(_sel);
        nuova = HrvPair(_ton, lettura);
      } else {
        nuova = fasico ? HrvPair(null, lettura) : HrvPair(lettura, null);
      }
      _pairs = hrvMergePairs(cur, [nuova]);
      _sel = _pairs.indexWhere((q) => q.key == nuova.key);
      if (_sel < 0) _sel = _pairs.length - 1;
      _applySel();
      await _storage.saveHrvPairs(widget.subject.id, _pairs);
      await _addHistory([lettura]);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await _compute();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) _say('Salvataggio non riuscito: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final f = await FilePicker.pickFile();
    if (f == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await f.readAsBytes();
      final all = hrvReadExport(bytes, fileName: f.name);
      final found = hrvFindPairs(all);
      var chosen = <HrvPair>[];
      var replaceCurrent = false;
      if (all.length >= 2 && found.length == 1 && all.length <= 2) {
        chosen = found;
      } else if (all.length >= 2 && found.isNotEmpty) {
        if (!mounted) return;
        final r = await _choosePairs(found);
        if (r == null) return;
        if (r.isEmpty) {
          final c = await _choose(all);
          if (c == null || (c.$1 == null && c.$2 == null)) return;
          chosen = [HrvPair(c.$1, c.$2)];
        } else {
          chosen = r;
        }
      } else {
        if (!mounted) return;
        final c = await _choose(all);
        if (c == null) return;
        var t = c.$1, p = c.$2;
        // un solo file importato: l'altra lettura della sessione mostrata resta
        if (all.length == 1 && _sel >= 0) {
          if (t == null || p == null) replaceCurrent = true;
          t ??= _ton;
          p ??= _fas;
        }
        if (t == null && p == null) {
          if (mounted) _say('Nessuna lettura scelta.');
          return;
        }
        chosen = [HrvPair(t, p)];
      }
      final cur = [..._pairs];
      if (replaceCurrent && _sel >= 0 && _sel < cur.length) cur.removeAt(_sel);
      _pairs = hrvMergePairs(cur, chosen);
      final newest = chosen.reduce((a, b) {
        final x = a.start, y = b.start;
        return (x != null && y != null && y.isAfter(x)) ? b : a;
      });
      _sel = _pairs.indexWhere((q) => q.key == newest.key);
      if (_sel < 0) _sel = _pairs.length - 1;
      _applySel();
      await _storage.saveHrvPairs(widget.subject.id, _pairs);
      await _addHistory(all);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await _compute();
      if (mounted) {
        setState(() {});
        if (chosen.length > 1) _say('${chosen.length} sessioni importate; è mostrata la più recente.');
      }
    } on HrvImportException catch (e) {
      if (mounted) _say(e.message);
    } catch (e) {
      if (mounted) _say('Importazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Scelta delle sessioni da importare dall'export. Lista vuota: l'utente vuole scegliere le letture a mano. Null: annullato.
  Future<List<HrvPair>?> _choosePairs(List<HrvPair> found) {
    final order = [for (var i = found.length - 1; i >= 0 && i >= found.length - 60; i--) i];
    final sel = <int>{found.length - 1};
    return showDialog<List<HrvPair>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        return AlertDialog(
          title: const Text('Quali sessioni importare?'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              const Text('Ogni voce è un tonico con il fasico che lo segue. Puoi sceglierne più d\'una.'),
              for (final i in order)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: sel.contains(i),
                  title: Text(_pairLabel(found[i])),
                  onChanged: (v) => setD(() {
                    if (v == true) {
                      sel.add(i);
                    } else {
                      sel.remove(i);
                    }
                  }),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Annulla')),
            TextButton(onPressed: () => Navigator.of(ctx).pop(<HrvPair>[]), child: const Text('A mano')),
            TextButton(
              onPressed: sel.isEmpty ? null : () => Navigator.of(ctx).pop([for (final i in sel.toList()..sort()) found[i]]),
              child: Text(sel.length > 1 ? 'Importa (${sel.length})' : 'Importa'),
            ),
          ],
        );
      }),
    );
  }

  /// Aggiunge allo storico le letture da tonico (almeno 270 s, con ora di inizio nota).
  Future<void> _addHistory(List<HrvReading> readings) async {
    final add = <HrvPoint>[];
    for (final r in readings) {
      final pt = hrvQuickPoint(r);
      if (pt != null) add.add(pt);
    }
    if (add.isEmpty) return;
    _hist = await _storage.addHrvPoints(widget.subject.id, add);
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
    if (_pairs.isEmpty) return;
    final order = [for (var i = _pairs.length - 1; i >= 0; i--) i];
    final sel = <int>{if (_sel >= 0) _sel};
    final del = await showDialog<Set<int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        return AlertDialog(
          title: const Text('Quali sessioni eliminare?'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              const Text('Le sessioni scelte vengono cancellate dal dispositivo, con il loro punto nello storico.'),
              for (final i in order)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: sel.contains(i),
                  title: Text(_pairLabel(_pairs[i])),
                  onChanged: (v) => setD(() {
                    if (v == true) {
                      sel.add(i);
                    } else {
                      sel.remove(i);
                    }
                  }),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Annulla')),
            TextButton(
              onPressed: () => setD(() {
                if (sel.length == _pairs.length) {
                  sel.clear();
                } else {
                  sel.addAll(order);
                }
              }),
              child: Text(sel.length == _pairs.length ? 'Nessuna' : 'Tutte'),
            ),
            TextButton(
              onPressed: sel.isEmpty ? null : () => Navigator.of(ctx).pop(Set<int>.of(sel)),
              child: Text('Elimina (${sel.length})'),
            ),
          ],
        );
      }),
    );
    if (del == null || del.isEmpty) return;
    final starts = <DateTime>{for (final i in del) if (_pairs[i].ton?.start != null) _pairs[i].ton!.start!};
    final keep = [for (var i = 0; i < _pairs.length; i++) if (!del.contains(i)) _pairs[i]];
    _pairs = keep;
    if (keep.isEmpty) {
      await _storage.deleteHrv(widget.subject.id);
    } else {
      await _storage.saveHrvPairs(widget.subject.id, keep);
      _hist = [for (final q in _hist) if (!starts.contains(q.start)) q];
      await _storage.saveHrvHistory(widget.subject.id, _hist);
    }
    _sel = keep.isEmpty ? -1 : keep.length - 1;
    _applySel();
    _aT = null;
    _aP = null;
    await _compute();
    if (!mounted) return;
    setState(() {
      if (keep.isEmpty) _hist = const [];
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
    // sessioni nel menu: le ultime _kRecenti, più quella scelta se è più vecchia
    final recenti = hrvRecenti(_pairs.length, _sel, n: _kRecenti);
    final vista = (_vista == 0 && t == null && p != null) ? 1 : _vista;
    Widget vuota(String m) => Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Center(child: Text(m, textAlign: TextAlign.center)));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_pairs.length > 1)
            DropdownButton<int>(
              isExpanded: true,
              value: _sel < 0 ? null : _sel,
              items: [
                for (final i in recenti)
                  DropdownMenuItem<int>(value: i, child: Text(_pairLabel(_pairs[i]), overflow: TextOverflow.ellipsis)),
                if (_pairs.length > _kRecenti)
                  const DropdownMenuItem<int>(value: _kAltre, child: Text('Altre sessioni, dallo storico…')),
              ],
              onChanged: _busy
                  ? null
                  : (v) {
                      if (v == null) return;
                      if (v == _kAltre) {
                        _apriVista(3);
                      } else {
                        _select(v);
                      }
                    },
            ),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('Tonico')),
              ButtonSegment(value: 1, label: Text('Fasico')),
              ButtonSegment(value: 2, label: Text('Confronto')),
              ButtonSegment(value: 3, label: Text('Storico')),
            ],
            selected: {vista},
            onSelectionChanged: (v) => _apriVista(v.first),
          ),
        ]),
      ),
      Expanded(
        child: ListView(
          padding: EdgeInsets.fromLTRB(12, 12, 12, 32 + MediaQuery.of(context).viewPadding.bottom),
          children: [
            if (vista != 3) _header(t, p, tt),
            if (vista == 0) ...(t != null ? _readingSection('Tonico', t, 'tonico', tt) : [vuota('Questa sessione non ha il tonico.')]),
            if (vista == 1) ...(p != null ? _readingSection('Fasico', p, 'fasico', tt) : [vuota('Questa sessione non ha il fasico.')]),
            if (vista == 2) ...(t != null && p != null ? _compareSection(t, p, tt) : [vuota('Il confronto richiede tonico e fasico nella stessa sessione.')]),
            if (vista == 3) ..._storicoSection(tt),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _import,
                icon: const Icon(Icons.upload_file),
                label: const Text('Importa export'),
              ),
              if (hrSupported)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _leggiFascia,
                  icon: const Icon(Icons.bluetooth),
                  label: const Text('Leggi da fascia'),
                ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _remove,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Elimina sessioni'),
              ),
            ]),
            const SizedBox(height: 16),
            Text(_kHrvDisclaimer, style: tt.bodySmall),
          ],
        ),
      ),
    ]);
  }

  void _apriVista(int v) {
    setState(() {
      if (v == 3 && _vista != 3) _vistaPrec = _vista;
      _vista = v;
    });
  }

  /// Storico: tutte le sessioni (toccarne una la imposta come corrente) e le serie nel tempo.
  List<Widget> _storicoSection(TextTheme tt) {
    String rr(HrvReading? r) => r == null || r.rr.isEmpty ? '-' : '${hrvFx(hrvMedian(r.rr), 0)} ms';
    return [
      _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Sessioni', style: tt.titleMedium),
        const SizedBox(height: 4),
        Text('Tocca una sessione per analizzarla.', style: tt.bodySmall),
        for (var i = _pairs.length - 1; i >= 0; i--)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            selected: i == _sel,
            title: Text(_dt(_pairs[i].start)),
            subtitle: Text('tonico ${_pairs[i].ton == null ? '-' : _dur(_pairs[i].ton!.durataS)} · RR mediano ${rr(_pairs[i].ton)}'
                '${_pairs[i].fas == null ? '' : '\nfasico ${_dur(_pairs[i].fas!.durataS)} · RR mediano ${rr(_pairs[i].fas)}'}'),
            trailing: i == _sel ? const Icon(Icons.check) : null,
            onTap: _busy
                ? null
                : () async {
                    await _select(i);
                    if (mounted) setState(() => _vista = _vistaPrec == 3 ? 0 : _vistaPrec);
                  },
          ),
      ])),
      if (_hist.length >= 2) _historyCard(tt),
    ];
  }

  Widget _empty(TextTheme tt) {
    return Center(
      child: SingleChildScrollView(
        child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
            'Importa i file degli intervalli RR (uno zip, oppure un singolo file .txt con un intervallo in millisecondi per riga) per vedere le misure dell\'HRV.\n\n'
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
          if (hrSupported) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _leggiFascia,
              icon: const Icon(Icons.bluetooth),
              label: const Text('Leggi da fascia'),
            ),
          ],
          const SizedBox(height: 20),
          Text(_kHrvDisclaimer, textAlign: TextAlign.center, style: tt.bodySmall),
        ]),
      ),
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

  static const List<Color> _cFasce = [Color(0xFFE5655F), Color(0xFFE8B000), Color(0xFF4CC15C), Color(0xFF5AB0FF)];

  Widget _scoreTile(HrvScore sc, TextTheme tt) {
    final f = hrvScoreFascia(sc.punteggio);
    final c = _cFasce[f];
    final nota = sc.grezzo < 0
        ? 'RMSSD sotto il 2° percentile\n'
        : sc.grezzo > 100
            ? 'RMSSD sopra il 98° percentile\n'
            : '';
    return Container(
      width: 2 * 150 * kLabelScale + 8,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(border: Border.all(color: _cGrid), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Punteggio HRV', style: tt.bodySmall),
        const SizedBox(height: 2),
        Row(children: [
          Text('${sc.punteggio.round()} / 100', style: tt.titleMedium),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: c.withAlpha(60),
              border: Border.all(color: c),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(kHrvScoreFasce[f], style: tt.bodySmall?.copyWith(color: c, fontWeight: FontWeight.w600)),
          ),
        ]),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          final x = (sc.punteggio / 100 * w).clamp(0.0, w).toDouble();
          return SizedBox(
            height: 22,
            width: w,
            child: Stack(children: [
              Positioned(
                left: 0,
                right: 0,
                top: 8,
                height: 8,
                child: Row(children: [
                  for (var i = 0; i < 4; i++)
                    Expanded(
                      child: Container(
                        margin: EdgeInsets.only(right: i < 3 ? 2 : 0),
                        decoration: BoxDecoration(
                          color: _cFasce[i].withAlpha(i == f ? 255 : 130),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                ]),
              ),
              Positioned(
                left: (x - 2).clamp(0.0, w - 4).toDouble(),
                top: 2,
                width: 4,
                height: 20,
                child: Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.onSurface,
                    border: Border.all(color: Theme.of(context).colorScheme.surface),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ]),
          );
        }),
        const SizedBox(height: 4),
        Text(
          '$nota${sc.sesso == 'M' ? 'uomini' : 'donne'} ${sc.fascia} anni\n'
          'mediana ${hrvFx(sc.mediana, 1)} ms · 2°-98° percentile ${hrvFx(sc.p2, 1)}-${hrvFx(sc.p98, 1)} ms',
          style: tt.bodySmall,
        ),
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
  /// `skip`: chiavi già mostrate altrove nella stessa scheda (riquadri o tabella Voss).
  List<(String, String, String)> _rows(HrvResult r, List<_M> list, String role,
      {Map<String, String> rename = const {}, Set<String> skip = const {}}) {
    final out = <(String, String, String)>[];
    for (final m in list) {
      if (skip.contains(m.key)) continue;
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
    if (tonic && ok('RMSSD')) {
      final sc = hrvScore(r.m['RMSSD']!, _sex, _age());
      if (sc != null) tiles.add(_scoreTile(sc, tt));
    }
    if (ok('pNN50_%')) tiles.add(_tile('pNN50', '${hrvFx(r.m['pNN50_%']!, 1)} %', '', tt));
    if (ok('SDNN')) {
      tiles.add(_tile('SDNN', '${hrvFx(r.m['SDNN']!, 1)} ms', '', tt));
    } else if (ok('lnRMSSD')) {
      tiles.add(_tile('ln RMSSD', hrvFx(r.m['lnRMSSD']!, 2), '', tt));
    }
    // RMSSD, pNN50 e SDNN stanno già nei riquadri (ln RMSSD quando manca SDNN)
    final timeRows = _rows(r, _tempo, role,
        skip: {'RMSSD', 'pNN50_%', 'SDNN', if (!ok('SDNN')) 'lnRMSSD'});
    children.add(_card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Dominio del tempo', style: tt.titleSmall),
      const SizedBox(height: 8),
      _tiles(tiles),
      _rowsTable('', timeRows, tt),
      if (voss != null) _vossTable(voss, 'tempo', tt),
      _chart('Distribuzione degli RR', 'Densità, boxplot (mediana arancione, media bianca) e battiti singoli', 210 * kLabelScale,
          _RainPainter(r.rr, null, la: role, ca: tonic ? _cT : _cP, stats: true), tt),
      _bimodalita(r.rr, tonic, tt),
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
      final frows = _rows(r, _freq, role,
          rename: rename,
          skip: {'Potenza_tot_LF+HF', 'LF_ms2', 'HF_ms2', if (tonic) 'HF_picco_Hz' else 'lnHF'});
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
        const SizedBox(height: 8),
        _tiles(ft),
        if (lfOk)
          _chart('Spettro', 'Scala lineare (ms²/Hz); bande VLF, LF e HF${r.durata < 300 ? '; VLF non valida sotto 300 s' : ''}', 170,
              _SpectrumPainter(r, tonic ? _cT : _cP,
                  vlfBad: r.durata < 300, peak: ok('Picco_dominante_Hz') ? r.m['Picco_dominante_Hz'] : null),
              tt),
        if (lfOk)
          _chart('Spettro logaritmico', 'Stessa densità spettrale in scala logaritmica: mostra le componenti più deboli', 170,
              _SpectrumPainter(r, tonic ? _cT : _cP, logY: true, vlfBad: r.durata < 300), tt),
        if (lfOk)
          _chart('Potenza per banda', 'ms² e quota sulla potenza totale; la VLF vale da 300 s', 150,
              _BandsPainter(hrvBandPercent(r), ok('VLF_ms2') ? r.m['VLF_ms2'] : null, r.m['LF_ms2']!, r.m['HF_ms2']!), tt),
        if (tonic && lfOk && ok('LF_nu_%') && ok('HF_nu_%') && ok('LF/HF'))
          _chart('Equilibrio LF e HF', 'LF e HF normalizzate (LF + HF = 100 %); a destra il rapporto LF/HF', 64,
              _BalancePainter(r.m['LF_nu_%']!, r.m['HF_nu_%']!, r.m['LF/HF']!), tt),
        if (_sg(r) != null)
          _chart('Spettrogramma', 'Finestra di ${hrvFx(math.min(60.0, r.durata / 2), 0)} s, sovrapposizione 90%; il colore è la potenza (dal viola al giallo)', 190,
              _SpecgramPainter(_sg(r)!, r.tt.first), tt),
        _rowsTable('Valori', frows, tt),
        if (voss != null) _vossTable(voss, 'frequenza', tt),
      ])));
    }

    // 3 - Poincaré ed entropia
    // SD2, SD1/SD2, eccentricità, entropia sono nei riquadri; SD1 nella tabella Voss (stessa metrica)
    final prows = _rows(r, _poin, role,
        skip: {'SD2', 'SD1/SD2', 'Eccentricita', 'SampEn_(m2,r0.2)', if (voss != null) 'SD1'});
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
      Text('Poincaré, entropia e DFA', style: tt.titleSmall),
      const SizedBox(height: 8),
      _tiles(pt),
      _rowsTable('', prows, tt),
      if (voss != null) ...[_vossTable(voss, 'poincare', tt), _vossTable(voss, 'entropia', tt)],
      _chart(
          'Grafico di Poincaré',
          ok('SD2')
              ? 'RR(n) contro RR(n+1) con densità (blu) e distribuzioni marginali; ellisse gialla a 1 SD sull\'RR medio, assi SD2 (rosso) e SD1 (magenta); area S = π·SD1·SD2'
              : 'RR(n) contro RR(n+1) con densità (blu) e distribuzioni marginali',
          350,
          _poinPainter(r, tonic ? _cT : _cP, tonic ? _cTd : _cPd, ok('SD2')),
          tt),
      if (r.rr.length >= 128)
        _chart(
            'DFA (Voss)',
            'F(n) in scala log-log, tutte le scale intere: retta di α1 sui 4–16 battiti e di α2 sui 16–64, come nelle righe Voss${r.rr.length < 1000 ? '; sotto i 1000 battiti sono indicative' : ''}',
            200,
            _DfaPainter(r.rr, tonic ? _cT : _cP),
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
          _rowsTable('', rrows, tt),
          if (r.peaks.length >= 2) _chart('Cicli respiratori', 'Frequenza cardiaca ricostruita; triangoli ai massimi di ogni ciclo', 170, _RsaPainter(r), tt),
          if (r.peaks.length >= 3)
            _chart('Cicli sovrapposti e ampiezza', 'A sinistra i cicli dal picco di FC con la media; a destra l\'ampiezza picco-valle di ogni ciclo', 170, _RsaCyclesPainter(r), tt),
        ])));
      }
    }
    return children;
  }

  /// Forma della distribuzione degli RR rispetto a quella attesa da un'oscillazione regolare (vedi [hrvForma]).
  Widget _bimodalita(List<double> rr, bool tonic, TextTheme tt) {
    var f = _formaCache[rr];
    if (f == null) {
      f = hrvForma(rr);
      if (f != null) _formaCache[rr] = f;
    }
    if (f == null) return const SizedBox.shrink();
    String riga(String nome, double v, List<double> i, bool fuori, int d, String u) {
      final dir = v > i[1] ? 'più alto' : 'più basso';
      return '$nome: ${hrvFx(v, d)}$u · atteso ${hrvFx(i[0], d)} - ${hrvFx(i[1], d)}$u${fuori ? ' · fuori, $dir' : ''}';
    }

    final righe = [
      riga('Coefficiente di Sarle', f.sarle, f.sarleI, f.sarleFuori, 2, ''),
      riga('Valle tra i due picchi (1 = nessuna)', f.valle, f.valleI, f.valleFuori, 2, ''),
      riga('Distanza tra i picchi', f.dist, f.distI, f.distFuori, 0, ' ms'),
    ];
    final esito = f.compatibile
        ? 'Forma compatibile con l\'oscillazione adattata: se ci sono due picchi, li spiega il respiro.'
        : 'Forma diversa dall\'atteso per l\'oscillazione adattata: qualcosa oltre al respiro regolare.';
    final txt = 'Forma degli RR rispetto all\'attesa. Oscillazione adattata a ${hrvFx(f.freq * 60, 1)} atti/min, '
        'spiega il ${hrvFx(f.r2 * 100, 0)}% della variabilità${tonic ? ' (respiro libero)' : ''}. '
        'Attesa: oscillazione più rumore con la stessa autocorrelazione dei residui, 300 serie finte, intervallo al 95%. '
        'Indicativo: una sola registrazione.';
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(txt, style: tt.bodySmall),
        for (final r in righe) Text(r, style: tt.bodySmall),
        Text(esito, style: tt.bodySmall?.copyWith(fontWeight: f.compatibile ? null : FontWeight.w600)),
      ]),
    );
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
                'Rif. ${hrvFx(r.med, r.dec)} [${hrvFx(r.q1, r.dec)}-${hrvFx(r.q3, r.dec)}] · ${r.posizione}',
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
        _chart('Variazione del fasico sul tonico', 'In % del tonico, solo misure valide in entrambe le letture. Fascia grigia: entro ±5 %.',
            12 + 44.0 * kLabelScale * rows.length + 18 * kLabelScale, _VarPainter(rows), tt),
        if (tiles.isNotEmpty) ...[const SizedBox(height: 8), _tiles(tiles)],
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '${l.$1}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
              TextSpan(text: l.$2),
            ])),
          ),
        _chart('Raincloud degli RR', 'Densità, boxplot (mediana arancione, media bianca) e battiti singoli; tonico sopra, fasico sotto', 270 * kLabelScale, _RainPainter(t.rr, p.rr), tt),
        _chart('Poincaré sovrapposti', 'Blu il tonico, magenta il fasico; ellisse solo se SD2 è valida; in verde l\'area comune', 300,
            _PoincarePainter([
              _PSeries(t.rr, _cT, _cTd, 'tonico', hrvReportable(t, 'SD2', role: 'tonico') ? t : null),
              _PSeries(p.rr, _cP, _cPd, 'fasico', hrvReportable(p, 'SD2', role: 'fasico') ? p : null),
            ]),
            tt),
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
  return v.toStringAsFixed(v.abs() < 1 ? 2 : 1);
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

/// Funzione di fluttuazione della DFA in scala log-log con le rette di α1 e α2 (scale della pipeline del referto).
class _DfaPainter extends CustomPainter {
  final List<double> rr;
  final Color color;
  _DfaPainter(this.rr, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s1 = [for (var n = 4; n <= 16; n++) n], s2 = [for (var n = 16; n <= 64; n++) n];
    final all = hrvDfaF(rr, {...s1, ...s2}.toList()..sort());
    if (all.n.length < 3) return;
    double l10(num v) => math.log(v.toDouble()) / math.ln10;
    final xs = [for (final n in all.n) l10(n)], ys = [for (final f in all.f) l10(f)];
    final x0 = xs.first - 0.05, x1 = xs.last + 0.05;
    final lo = ys.reduce(math.min), hi = ys.reduce(math.max);
    final pad = math.max(0.05, (hi - lo) * 0.1);
    final p = _HP(size, x0, x1, lo - pad, hi + pad);
    if (!p.ok) return;
    _grid(canvas, p, _ticks(x0, x1, 5), _ticks(p.y0, p.y1, 4));
    final dot = Paint()..color = color;
    for (var i = 0; i < xs.length; i++) {
      canvas.drawCircle(Offset(p.px(xs[i]), p.py(ys[i])), 3, dot);
    }
    var riga = 0;
    void retta(List<int> scale, Color col, String nome) {
      final c = hrvDfaF(rr, scale);
      final fit = hrvDfaRetta(c);
      if (fit.isEmpty) return;
      final a = l10(c.n.first), b = l10(c.n.last);
      double y(double lx) => (fit[0] * lx * math.ln10 + fit[1]) / math.ln10;
      _polyline(canvas, p, [a, b], [y(a), y(b)], col, width: 2);
      _hl(canvas, '$nome = ${fit[0].toStringAsFixed(2)}', Offset(p.left + 8, p.top + 10 + 14 * kLabelScale * riga), color: col);
      riga++;
    }

    retta(s1, _cRed, 'α1');
    retta(s2, const Color(0xFFF28C28), 'α2');
    _hl(canvas, 'log10 n (battiti) · asse verticale log10 F(n)', Offset(p.left + p.w / 2, size.height - 3 * kLabelScale), center: true);
  }

  @override
  bool shouldRepaint(covariant _DfaPainter old) => old.rr != rr || old.color != color;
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
    String xf(double x) => x.toStringAsFixed(1);
    if (logY) {
      _grid(canvas, p, xt, const [], xf: xf);
      final g = Paint()
        ..color = _cGrid
        ..strokeWidth = 0.6;
      for (var k = lo.ceil(); k <= hi.floor(); k++) {
        canvas.drawLine(Offset(p.left, p.py(k.toDouble())), Offset(p.right, p.py(k.toDouble())), g);
        _hl(canvas, k >= 0 ? math.pow(10, k).round().toString() : '0.1', Offset(p.left - 4, p.py(k.toDouble())), right: true);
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
    _polyline(canvas, p, xs, ys, const Color(0xCCFFFFFF), width: 3.6); // alone chiaro: la curva resta leggibile sulle fasce
    _polyline(canvas, p, xs, ys, color, width: 1.8);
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
          Paint()..color = viridis((sg.s[i][j] - vmin) / (vmax - vmin)),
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

class _RainPainter extends CustomPainter {
  final List<double> a;
  final List<double>? b; // fasico; assente: una sola riga
  final String la;
  final Color ca;
  final bool stats; // seconda riga con minimo, media, mediana e massimo
  _RainPainter(this.a, this.b, {this.la = 'tonico', this.ca = _cT, this.stats = false});

  List<double> _sub(List<double> v, int max) {
    if (v.length <= max) return v;
    final st = (v.length / max).ceil();
    return [for (var i = 0; i < v.length; i += st) v[i]];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final b = this.b;
    if (a.length < 10 || (b != null && b.length < 10)) return;
    var lo = 1e9, hi = -1e9;
    for (final v in [...a, ...?b]) {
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
    final rows = [(a, ca, la), if (b != null) (b, _cP, 'fasico')];
    final rowH = p.h / rows.length;
    for (var r = 0; r < rows.length; r++) {
      final data = rows[r].$1;
      final col = rows[r].$2;
      final top = p.top + r * rowH;
      final base = top + rowH * 0.60;
      final kd = hrvKde1(_sub(data, 800), xs);
      var km = 0.0;
      for (final v in kd) {
        km = math.max(km, v);
      }
      final path = Path()..moveTo(p.px(lo), base);
      for (var i = 0; i < xs.length; i++) {
        path.lineTo(p.px(xs[i]), base - kd[i] / km * rowH * 0.34);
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
      final yb = top + rowH * 0.68, hb = rowH * 0.08;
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
      var mean = 0.0;
      for (final v in data) {
        mean += v;
      }
      mean /= data.length;
      canvas.drawCircle(Offset(p.px(mean), yb), 3.4, Paint()..color = const Color(0xFFFFFFFF));
      canvas.drawCircle(
        Offset(p.px(mean), yb),
        3.4,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = _cLine,
      );
      // battiti singoli con jitter deterministico
      final pts = _sub(data, 400);
      final dp = Paint()..color = col.withAlpha(120);
      for (var i = 0; i < pts.length; i++) {
        final j = (i * 0.6180339887) % 1.0;
        canvas.drawCircle(Offset(p.px(pts[i]), top + rowH * (0.76 + 0.20 * j)), 1.8, dp);
      }
      _hl(canvas, '${rows[r].$3} · ${data.length} battiti', Offset(p.left + 4, top + 9 * kLabelScale), color: col);
      if (stats) {
        _hl(
          canvas,
          'min ${hrvFx(sorted.first, 0)} · media ${hrvFx(mean, 0)} · mediana ${hrvFx(q2, 0)} · max ${hrvFx(sorted.last, 0)} ms',
          Offset(p.left + 4, top + 22 * kLabelScale),
          color: col,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RainPainter old) => old.a != a || old.b != b || old.la != la || old.ca != ca || old.stats != stats;
}

class _BandsPainter extends CustomPainter {
  final ({double? vlf, double lf, double hf, bool vlfOk}) bp;
  final double? vlfMs;
  final double lfMs, hfMs;
  _BandsPainter(this.bp, this.vlfMs, this.lfMs, this.hfMs);

  @override
  void paint(Canvas canvas, Size size) {
    final vals = <double?>[vlfMs, lfMs, hfMs];
    final pct = <double?>[bp.vlf, bp.lf, bp.hf];
    var ymax = 1.0;
    for (final v in vals) {
      if (v != null && v > ymax) ymax = v;
    }
    final p = _HP(size, 0, 3, 0, ymax * 1.18, l: 44, b: 28);
    if (!p.ok) return;
    const names = ['VLF', 'LF', 'HF'];
    const cols = [Color(0xFF3E8EDE), Color(0xFF3CB043), Color(0xFFF28C28)];
    for (final y in _ticks(0, ymax * 1.18, 4)) {
      canvas.drawLine(
        Offset(p.left, p.py(y)),
        Offset(p.right, p.py(y)),
        Paint()
          ..color = _cGrid
          ..strokeWidth = 0.6,
      );
      _hl(canvas, _tk(y), Offset(p.left - 4, p.py(y)), right: true);
    }
    _hl(canvas, 'ms²', Offset(p.left - 4, p.top - 2), right: true);
    for (var i = 0; i < 3; i++) {
      final v = vals[i];
      _hl(canvas, names[i], Offset(p.px(i + 0.5), p.bottom + 9 * kLabelScale), center: true, size: 10);
      if (v == null) {
        _hl(canvas, 'non valida', Offset(p.px(i + 0.5), p.py(ymax * 0.5)), center: true);
        continue;
      }
      canvas.drawRect(Rect.fromLTRB(p.px(i + 0.2), p.py(v), p.px(i + 0.8), p.bottom), Paint()..color = cols[i]);
      _hl(canvas, '${hrvFx(v, 0)}', Offset(p.px(i + 0.5), p.py(v) - 8 * kLabelScale), center: true, size: 10);
      final q = pct[i];
      if (q != null) _hl(canvas, '${hrvFx(q, 0)} %', Offset(p.px(i + 0.5), p.bottom + 20 * kLabelScale), center: true);
    }
  }

  @override
  bool shouldRepaint(covariant _BandsPainter old) => old.bp != bp || old.vlfMs != vlfMs || old.lfMs != lfMs || old.hfMs != hfMs;
}

class _BalancePainter extends CustomPainter {
  final double lf, hf, ratio;
  _BalancePainter(this.lf, this.hf, this.ratio);

  @override
  void paint(Canvas canvas, Size size) {
    final tot = lf + hf;
    if (tot <= 0) return;
    final l = 6.0, r = 64.0 * kLabelScale;
    final w = size.width - l - r;
    if (w <= 0) return;
    final y0 = 8.0, h = size.height * 0.46;
    final wl = w * lf / tot;
    canvas.drawRect(Rect.fromLTWH(l, y0, wl, h), Paint()..color = const Color(0xFF3CB043));
    canvas.drawRect(Rect.fromLTWH(l + wl, y0, w - wl, h), Paint()..color = const Color(0xFFF28C28));
    _hl(canvas, 'LF ${hrvFx(lf, 0)} %', Offset(l + wl / 2, y0 + h + 10 * kLabelScale), center: true);
    _hl(canvas, 'HF ${hrvFx(hf, 0)} %', Offset(l + wl + (w - wl) / 2, y0 + h + 10 * kLabelScale), center: true);
    _hl(canvas, 'LF/HF ${hrvFx(ratio, 2)}', Offset(size.width - 4, y0 + h / 2), right: true, size: 10);
  }

  @override
  bool shouldRepaint(covariant _BalancePainter old) => old.lf != lf || old.hf != hf || old.ratio != ratio;
}

class _VarPainter extends CustomPainter {
  final List<HrvRow> rows;
  _VarPainter(this.rows);

  @override
  void paint(Canvas canvas, Size size) {
    if (rows.isEmpty) return;
    var mx = 50.0;
    for (final r in rows) {
      final v = r.percento;
      if (v != null && v.abs() > mx) mx = v.abs();
    }
    mx = math.min(200.0, (mx / 50).ceil() * 50.0);
    final foot = 18 * kLabelScale;
    final rowH = (size.height - foot) / rows.length;
    final cx = size.width / 2;
    final half = size.width / 2 - 46 * kLabelScale;
    if (half < 30) return;
    double px(double v) => cx + v.clamp(-mx, mx).toDouble() / mx * half;
    canvas.drawRect(
      Rect.fromLTRB(px(-5), 0, px(5), size.height - foot),
      Paint()..color = const Color(0x249FB3C8),
    );
    final g = Paint()
      ..color = _cGrid
      ..strokeWidth = 0.6;
    for (final v in [-mx, -mx / 2, 0.0, mx / 2, mx]) {
      canvas.drawLine(Offset(px(v), 0), Offset(px(v), size.height - foot), g);
      _hl(canvas, '${v > 0 ? '+' : ''}${v.round()}', Offset(px(v), size.height - foot + 9 * kLabelScale), center: true);
    }
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final top = i * rowH;
      _hl(canvas, r.label, Offset(4, top + 9 * kLabelScale), size: 10);
      _hl(
        canvas,
        '${hrvFx(r.tonico, r.dec)} → ${hrvFx(r.fasico, r.dec)}${r.unit.isEmpty ? '' : ' ${r.unit}'}',
        Offset(size.width - 4, top + 9 * kLabelScale),
        right: true,
      );
      final v = r.percento;
      final yb = top + 24 * kLabelScale, hb = 12.0;
      if (v == null) continue;
      final x1 = px(v);
      final col = v.abs() < 5 ? _cLine : (v > 0 ? _cP : _cT);
      canvas.drawRect(Rect.fromLTRB(math.min(cx, x1), yb - hb / 2, math.max(cx, x1), yb + hb / 2), Paint()..color = col);
      final clip = v.abs() > mx;
      final txt = '${clip && v < 0 ? '‹ ' : ''}${v >= 0 ? '+' : ''}${hrvFx(v, 0)} %${clip && v > 0 ? ' ›' : ''}';
      _hl(canvas, txt, Offset(v >= 0 ? x1 + 4 : x1 - 4, yb), right: v < 0, size: 10);
    }
  }

  @override
  bool shouldRepaint(covariant _VarPainter old) => old.rows != rows;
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
