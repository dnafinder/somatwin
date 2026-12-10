import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/cgm.dart';
import '../core/models.dart';
import '../storage.dart';
import 'poincare_plot.dart';
import 'theme.dart';

const Color _cLow2 = Color(0xFF1565C0); // sotto 54
const Color _cLow1 = Color(0xFF00B8D4); // 54-69
const Color _cIn = Color(0xFF3CB043); // 70-179
const Color _cHigh1 = Color(0xFFF2C94C); // 180-249
const Color _cHigh2 = Color(0xFFF28C28); // 250 e oltre
const Color _cLine = Color(0xFF9FB3C8);
const Color _cTrace = Color(0xFFE6EEF5);
const Color _cBandFill = Color(0x243CB043);
const Color _cGrid = Color(0x339FB3C8);
const Color _cAgpOuter = Color(0x403E8EDE);
const Color _cAgpInner = Color(0x803E8EDE);
const Color _cAgpMedian = Color(0xFFFFFFFF);
const Color _cNight = Color(0x2294A3B8);
const Color _cBlue = Color(0xFF3E8EDE);
const Color _cRed = Color(0xFFD9534F);

String _fmtT(double minutes) {
  final d = DateTime.fromMillisecondsSinceEpoch((minutes * 60000).round(), isUtc: true);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

String _dm(int epochDay) {
  final d = DateTime.fromMillisecondsSinceEpoch(epochDay * 86400000, isUtc: true);
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

String _my(double minutes) {
  final d = DateTime.fromMillisecondsSinceEpoch((minutes * 60000).round(), isUtc: true);
  return '${d.month.toString().padLeft(2, '0')}/${(d.year % 100).toString().padLeft(2, '0')}';
}

/// Una riga della tabella delle misure.
class _R {
  final String label;
  final String key;
  final String unit;
  final int dec;
  final String? ref;
  const _R(this.label, this.key, this.unit, this.dec, {this.ref});
}

const String _hill = 'rif. non diabetici (Hill 2011, 72 h): ';
const String _shah = 'coorte non diabetica (Shah 2019, Dexcom G6, fino a 10 giorni): ';
const String _levels = 'coorte Levels, preprint, mediana (IQR): ';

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
      final incoming = parseCgm(text);
      final before = _series;
      final s = before == null ? incoming : mergeCgm(before, incoming);
      final a = analyzeCgm(s);
      await _storage.saveCgm(widget.subject.id, s);
      if (!mounted) return;
      setState(() {
        _series = s;
        _a = a;
      });
      if (before != null) {
        final added = s.length - before.length;
        _say(added > 0 ? 'Aggiunte $added letture allo storico.' : 'Nessuna lettura nuova: erano già presenti.');
      }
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
        content: const Text('Tutto lo storico glicemico di questo soggetto viene cancellato dal dispositivo.'),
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
    final mage = a.hasMetrics ? cgmMageSteps(a) : const <CgmMageStep>[];
    return ListView(
      padding: EdgeInsets.fromLTRB(12, 12, 12, 32 + MediaQuery.of(context).viewPadding.bottom),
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
          _chartCard(
              'Andamento del periodo',
              mage.isEmpty ? 'Fascia verde: 70-180 mg/dL' : 'Fascia verde: 70-180 mg/dL. In colore le escursioni del MAGE: arancio in salita, blu in discesa.',
              190,
              _TracePainter(a, mage),
              tt),
          if (a.spikes.length >= 5)
            _chartCard(
                'Spike glicemici',
                '${a.spikes.length} spike sovrapposti e allineati sul picco; in bianco la mediana, in rosso metà dell\'altezza mediana',
                190,
                _SpikePainter(a),
                tt),
          if (a.agp.any((f) => f.length == 5))
            _chartCard(
                'Profilo giornaliero (AGP)',
                'Mediana, 25-75° e 5-95° percentile per fascia di 30 minuti; in grigio la notte (00-06)',
                210,
                _AgpPainter(a),
                tt),
          _chartCard('Livelli di glicemia',
              'Nuvola: densità delle letture. Riquadro: 25°-75° percentile con baffi 5°-95°; bianco la mediana, arancio la media. Pioggia: letture singole.',
              140 * kLabelScale, _RainPainter(a), tt),
          if (a.calDays.isNotEmpty) ...[
            _chartCard('Media e SD per giorno', 'Solo giorni con almeno 70% di copertura; fascia verde 70-180', 170,
                _DayMeanPainter(a), tt),
            _chartCard('Quota di tempo per giorno', 'Verde tra 70 e 180 mg/dL, arancio sotto 70', 150, _DayTirPainter(a), tt),
            _chartCard('Tracce giornaliere', 'In calendario, da lunedì a domenica: in giallo sopra 180 mg/dL, in rosso sotto 70',
                _calHeight(a), _CalendarPainter(a), tt),
          ],
          if (a.v.containsKey('GRI'))
            _chartCard(
                'GRI (indice di rischio glicemico)',
                'GRI ${cgmFmt(a.v['GRI']!)}, zona ${cgmGriZone(a.v['GRI']!)}. Zone A-E (Klonoff 2023), ricavate su popolazioni con diabete',
                240,
                _GriPainter(a),
                tt),
          if (a.poincare.isNotEmpty)
            _chartCard('Grafico di Poincaré', 'Coppie g(t) e g(t+5 min) con densità e distribuzioni marginali; ellisse gialla, asse maggiore a in rosso, asse minore b in magenta', 350,
                _poincarePainter(a), tt),
          if (a.markov.isNotEmpty)
            _chartCard('Transizioni tra fasce (Markov)',
                'Probabilità di passare dalla fascia di una lettura a quella della successiva', 230, _MarkovPainter(a), tt),
          if (a.trend.length >= 2)
            _chartCard(
                'Andamento sui periodi di 14 giorni',
                '${a.trend.length} periodi consecutivi con copertura di almeno 70%; l\'ultimo è quello analizzato',
                320,
                _TrendPainter(a),
                tt),
          ..._rifCards(a, tt),
          _metricsCard(a, tt),
        ],
        _notesCard(a, tt),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: _busy ? null : _import,
            icon: const Icon(Icons.upload_file),
            label: const Text('Aggiungi un file'),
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
      child: SingleChildScrollView(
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
        const Expanded(child: Text('Nessuna misura supera le soglie di segnalazione.')),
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
      SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: painter)),
    ]));
  }

  /// Gli indici sulla loro scala: con la fascia di riferimento dove c'e', altrimenti su una scala propria.
  List<Widget> _rifCards(CgmAnalysis a, TextTheme tt) {
    Widget? card(String title, String sub, List<_RB> rows) {
      final r = [for (final x in rows) if (a.v.containsKey(x.key)) x];
      if (r.isEmpty) return null;
      return _chartCard(title, sub, 8 + r.length * 46 * kLabelScale, _RifPainter(a, r), tt);
    }

    final v = a.v;
    final lun = <(String, double)>[];
    void len(String label, double? x) {
      if (x != null) lun.add((label, x.abs()));
    }

    len('Deviazione standard (SD)', v['SD']);
    len('Intervallo interquartile (IQR)', v['IQR']);
    len('Escursioni in salita (MAGE+)', v['MAGE+']);
    len('Escursioni in discesa (MAGE−)', v['MAGE-']);
    len('Escursioni glicemiche, media (MAGE)', v['MAGE']);
    len('Differenze giornaliere (MODD)', v['MODD_paper']);
    len('Azione glicemica netta, 1 h (CONGA1)', v['CONGA1_paper']);
    len('Azione glicemica netta, 2 h (CONGA2)', v['CONGA2_paper']);
    len('Azione glicemica netta, 4 h (CONGA4)', v['CONGA4_paper']);
    len('Asse maggiore di Poincaré (a)', v['Poincare_a']);
    len('Asse minore di Poincaré (b)', v['Poincare_b']);
    len('Dev. standard trasversale (SD1), 60 min', v['Ell60_SD1']);
    len('Dev. standard longitudinale (SD2), 60 min', v['Ell60_SD2']);
    if (v['Max'] != null && v['Min'] != null) len('Range (massimo meno minimo)', v['Max']! - v['Min']!);
    final livelli = <Widget>[
      if (lun.length >= 2)
        _chartCard('Ampiezze in mg/dL', 'Tutte le misure espresse in mg/dL sulla stessa scala.', 24 + lun.length * 30 * kLabelScale + 20 * kLabelScale,
            _LenPainter(lun), tt),
    ];
    final su = a.v['TRC_su_%'], giu = a.v['TRC_giu_%'];
    final mTrc = math.max(math.max(su ?? 0, giu ?? 0), 5.0) * 1.3;
    return [
      ...livelli,
      card('Indici rispetto ai non diabetici (Hill 2011)', 'Fascia verde: intervallo di riferimento, indicativo e non una soglia.', _kRifHill),
      card('Misure rispetto a una coorte non diabetica (Shah 2019)',
          'Fascia verde: media ± SD della coorte per glicemia media, SD e CV; interquartile per i tempi.', _kRifShah),
      card('Asimmetria, variazioni rapide, entropia', 'Nessun riferimento. Linea a 50%: simmetria.', [
        const _RB('Indice di Porta, % di discese', 'Asim_Porta_%', 1, centro: 50, x1: 100),
        const _RB('Indice di Guzik, % di energia nelle salite', 'Asim_Guzik_%', 1, centro: 50, x1: 100),
        _RB('Variazione rapida in salita, % del tempo', 'TRC_su_%', 1, riempi: true, x1: mTrc),
        _RB('Variazione rapida in discesa, % del tempo', 'TRC_giu_%', 1, riempi: true, x1: mTrc),
        const _RB('Entropia di Markov (massimo 1.609)', 'Entropia_Markov', 3, riempi: true, x1: 1.6094379124341003),
        const _RB('Eccentricità dell\'ellisse di Poincaré', 'Poincare_ecc', 3, riempi: true, x1: 1),
      ]),
    ].whereType<Widget>().toList();
  }

  Widget _metricsCard(CgmAnalysis a, TextTheme tt) {
    Widget section(String title, List<_R> rows) {
      final out = <Widget>[];
      for (final r in rows) {
        final x = a.v[r.key];
        if (x == null) continue;
        out.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(r.label)),
              Text(r.unit.isEmpty ? cgmFmt(x, r.dec) : '${cgmFmt(x, r.dec)} ${r.unit}'),
            ]),
            if (r.ref != null) Text(r.ref!, style: tt.bodySmall),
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

    final gri = a.v['GRI'];
    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Misure', style: tt.titleMedium),
      section('Livello della glicemia', const [
        _R('Media', 'Media', 'mg/dL', 1, ref: '${_shah}99 ± 7 (media ± SD)'),
        _R('Mediana', 'Mediana', 'mg/dL', 0),
        _R('Minimo', 'Min', 'mg/dL', 0),
        _R('Massimo', 'Max', 'mg/dL', 0),
        _R('5° percentile', 'P5', 'mg/dL', 0),
        _R('25° percentile', 'P25', 'mg/dL', 0),
        _R('75° percentile', 'P75', 'mg/dL', 0),
        _R('95° percentile', 'P95', 'mg/dL', 0),
        _R('Intervallo interquartile (IQR)', 'IQR', 'mg/dL', 0),
        _R('Indicatore di gestione del glucosio (GMI)', 'GMI_%', '%', 2),
      ]),
      section('Tempo e aree', const [
        _R('Tra 70 e 139 mg/dL (solo per il confronto)', 'TIR_70-140_%', '% del tempo', 1, ref: '${_shah}96 (93-98), mediana (IQR)'),
        _R('Tempo sotto 70 mg/dL (TBR, totale)', 'TBR_<70_%', '% del tempo', 1, ref: '${_shah}1.1 (0.3-2.9), mediana (IQR)'),
        _R('Tempo sopra 180 mg/dL (TAR, totale)', 'TAR_>180_%', '% del tempo', 1),
        _R('Area sotto la curva (AUC)', 'AUC_mgh/dl', 'mg·h/dL', 0),
        _R('Area sotto la curva sopra 100 mg/dL (AUC100)', 'AUC100_mgh/dl', 'mg·h/dL', 1),
        _R('Area sotto la curva giornaliera media, veglia (06-24)', 'AUC_veglia_mgh/dl', 'mg·h/dL', 0),
        _R('Area sotto la curva giornaliera media, sonno (00-06)', 'AUC_sonno_mgh/dl', 'mg·h/dL', 0),
      ]),
      section('Variabilità', const [
        _R('Deviazione standard (SD)', 'SD', 'mg/dL', 1, ref: '${_shah}17 ± 3 (media ± SD)'),
        _R('Coefficiente di variazione (CV)', 'CV_%', '%', 1, ref: '${_shah}17 ± 3 (media ± SD)'),
        _R('Media delle variazioni assolute di glicemia (MAG)', 'MAG', 'mg/dL/h', 1),
        _R('Percentuale di variabilità glicemica (GVP)', 'GVP_%', '%', 1),
        _R('Ampiezza media delle escursioni in salita (MAGE+)', 'MAGE+', 'mg/dL', 1),
        _R('Ampiezza media delle escursioni in discesa (MAGE−)', 'MAGE-', 'mg/dL', 1),
        _R('Ampiezza media delle escursioni glicemiche (MAGE)', 'MAGE', 'mg/dL', 1, ref: '${_hill}0-50.4'),
        _R('Indice di labilità (LI, k = 60 min)', 'LI_rGV_k60', '(mg/dL)²/h', 1, ref: '${_hill}0-1523'),
        _R('Media delle differenze giornaliere (MODD)', 'MODD_paper', 'mg/dL', 1),
        _R('Azione glicemica netta complessiva continua a 1 h (CONGA1)', 'CONGA1_paper', 'mg/dL', 1),
        _R('Azione glicemica netta complessiva continua a 2 h (CONGA2)', 'CONGA2_paper', 'mg/dL', 1),
        _R('Azione glicemica netta complessiva continua a 4 h (CONGA4)', 'CONGA4_paper', 'mg/dL', 1),
        _R('Indice J (J-index)', 'J-index', '', 1, ref: '${_hill}4.7-23.6'),
      ]),
      section('Indici di rischio', [
        const _R('Indice di glicemia bassa (LBGI)', 'LBGI_rGV', '', 2, ref: '${_hill}0-6.9'),
        const _R('Indice di glicemia alta (HBGI)', 'HBGI_rGV', '', 2, ref: '${_hill}0-7.7'),
        const _R('Intervallo di rischio giornaliero medio (ADRR)', 'ADRR_rGV', '', 1, ref: '${_hill}0-8.7'),
        const _R('   di cui rischio basso (LR)', 'LR_rGV', '', 1),
        const _R('   di cui rischio alto (HR)', 'HR_rGV', '', 1),
        const _R('Equazione di valutazione del rischio glicemico nel diabete (GRADE, mediana)', 'GRADE_rGV', '', 2, ref: '${_hill}0-4.7'),
        const _R('   quota da glicemie basse (< 3.9 mmol/L)', 'GRADE_rGV_basso_%', '%', 0),
        const _R('   quota da glicemie in target (3.9-7.8 mmol/L)', 'GRADE_rGV_target_%', '%', 0),
        const _R('   quota da glicemie alte (> 7.8 mmol/L)', 'GRADE_rGV_alto_%', '%', 0),
        const _R('Valore M (M-value, indice 120 mg/dL)', 'M-value_rGV', '', 1, ref: '${_hill}0-12.5'),
        _R(gri == null ? 'Indice di rischio glicemico (GRI)' : 'Indice di rischio glicemico (GRI, zona ${cgmGriZone(gri)})', 'GRI', '', 1),
        const _R('   componente ipoglicemica', 'GRI_ipo', '', 1),
        const _R('   componente iperglicemica', 'GRI_iper', '', 1),
        const _R('Indice composito di monitoraggio continuo del glucosio (COGI)', 'COGI', '', 1),
        const _R('   punteggio del tempo in target (TIR)', 'COGI_TIR', '', 1),
        const _R('   punteggio del tempo sotto il target (TBR)', 'COGI_TBR', '', 1),
        const _R('   punteggio della variabilità glicemica', 'COGI_GV', '', 1),
      ]),
      section('Poincaré ed entropia', const [
        _R('Asse maggiore (a)', 'Poincare_a', 'mg/dL', 1),
        _R('Asse minore (b)', 'Poincare_b', 'mg/dL', 1),
        _R('Eccentricità', 'Poincare_ecc', '', 3),
        _R('Entropia di Markov (massimo ln 5 = 1.609)', 'Entropia_Markov', '', 3),
      ]),
      section('Ellisse di Poincaré', const [
        _R('Deviazione standard trasversale (SD1) a 60 min', 'Ell60_SD1', 'mg/dL', 1, ref: 'Crenier 2014, 7 sani: 9.9 ± 2.4'),
        _R('Deviazione standard longitudinale (SD2) a 60 min', 'Ell60_SD2', 'mg/dL', 1, ref: 'Crenier 2014, 7 sani: 18.1 ± 6.6'),
        _R('Area dell\'ellisse (AFE) a 60 min', 'Ell60_AFE', 'mg²/dL²', 0, ref: 'Crenier 2014, 7 sani: 597 ± 362'),
        _R('Rapporto di forma dell\'ellisse (SFE) a 60 min', 'Ell60_SFE', '', 2, ref: 'Crenier 2014, 7 sani: 1.83 ± 0.43'),
        _R('Area dell\'ellisse (S) a 15 min', 'Ell15_AFE', 'mg²/dL²', 0, ref: 'Montaser 2025, media: 616 (sani Ab negativi), 776 (sani), 4313 (T2D), 6582 (T1D)'),
      ]),
      section('Asimmetria e variazioni rapide', const [
        _R('Indice di Porta (quota di discese, lag 5 min)', 'Asim_Porta_%', '%', 1, ref: '50% = simmetria; metodo dell\'HRV, nessun riferimento per il glucosio'),
        _R('Indice di Guzik (energia nelle salite, lag 5 min)', 'Asim_Guzik_%', '%', 1, ref: '50% = simmetria; metodo dell\'HRV, nessun riferimento per il glucosio'),
        _R('Variazione rapida in salita (oltre +27 mg/dL in 15 min)', 'TRC_su_%', '% del tempo', 1, ref: 'Christensen 2024, T1D, mediana: 3.9'),
        _R('Variazione rapida in discesa (oltre −27 mg/dL in 15 min)', 'TRC_giu_%', '% del tempo', 1, ref: 'Christensen 2024, T1D, mediana: 2.8'),
      ]),
      section('Spike glicemici', const [
        _R('Glicemia media', 'Media', 'mg/dL', 1, ref: '${_levels}106 (100-112)'),
        _R('Spike al giorno', 'Spike_freq_die', '', 1, ref: '${_levels}4.0 (2.9-5.2)'),
        _R('Altezza media', 'Spike_altezza_media', 'mg/dL', 0, ref: '${_levels}43.3 (41.0-46.0)'),
        _R('Larghezza media', 'Spike_larghezza_media', 'min', 0, ref: '${_levels}66 (60-73)'),
        _R('Larghezza mediana', 'Spike_larghezza_mediana', 'min', 0),
        _R('Spike rilevati', 'Spike_n', '', 0),
        _R('Spike con larghezza misurabile', 'Spike_n_risolti', '', 0),
        _R('Giorni idonei', 'Spike_giorni_idonei', '', 0),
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
    if (a.hasMetrics && !a.v.containsKey('Spike_freq_die')) {
      lines.add('Spike: servono almeno 5 giorni idonei (16 ore con i 90 minuti precedenti completi).');
    }
    if (lines.isEmpty) return const SizedBox.shrink();
    return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final l in lines) Padding(padding: const EdgeInsets.only(top: 4), child: Text(l, style: tt.bodySmall)),
    ]));
  }
}

const String _kGlucoseDisclaimer =
    'Misure descrittive, non una diagnosi né un\'indicazione terapeutica o alimentare. '
    'Le soglie di segnalazione sono quelle del consenso internazionale (Battelino et al., 2019), '
    'definite per le persone con diabete: servono solo a dire quando far vedere i dati al medico.';

// ---------------------------------------------------------------- grafici

const double _kCalCell = 56;

double _calHeight(CgmAnalysis a) => 18 * kLabelScale + _calRows(a) * _kCalCell;

int _weekday(int epochDay) => (epochDay + 3) % 7; // lunedì = 0 (il giorno 0 è giovedì)

int _calRows(CgmAnalysis a) {
  if (a.calDays.isEmpty) return 0;
  final first = a.calDays.first.day;
  final start = first - _weekday(first);
  return (a.calDays.last.day - start) ~/ 7 + 1;
}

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

/// Area del grafico con le trasformazioni dai dati ai pixel.
class _Plot {
  final double left;
  final double top;
  final double w;
  final double h;
  final double x0;
  final double x1;
  final double y0;
  final double y1;

  _Plot(Size size, this.x0, this.x1, this.y0, this.y1, {double l = 34, double b = 18, double t = 6, double r = 6})
      : left = l * kLabelScale,
        top = t,
        w = size.width - l * kLabelScale - r,
        h = size.height - t - b * kLabelScale;

  bool get ok => w > 20 && h > 20;
  double px(double x) => left + (x - x0) / (x1 - x0) * w;
  double py(double y) => top + (1 - (y - y0) / (y1 - y0)) * h;
  double get bottom => top + h;
  double get right => left + w;

  void band(Canvas c) {
    c.drawRect(Rect.fromLTRB(left, py(180), right, py(70)), Paint()..color = _cBandFill);
  }

  void hLines(Canvas c, List<double> ys) {
    final p = Paint()
      ..color = _cGrid
      ..strokeWidth = 0.6;
    for (final y in ys) {
      if (y < y0 || y > y1) continue;
      c.drawLine(Offset(left, py(y)), Offset(right, py(y)), p);
      _label(c, y.round().toString(), Offset(left - 4, py(y)), right: true);
    }
  }
}

double _maxFinite(List<double> g, double floor) {
  var m = floor;
  for (final x in g) {
    if (x.isFinite && x > m) m = x;
  }
  return m;
}

/// Una riga dei grafici a barre degli indici: valore, fascia di riferimento (lo-hi) o riempimento da zero.
class _RB {
  final String label;
  final String key;
  final int dec;
  final double? lo;
  final double? hi;
  final double? centro;
  final double? x1;
  final bool riempi;
  const _RB(this.label, this.key, this.dec, {this.lo, this.hi, this.centro, this.x1, this.riempi = false});
}

// Riferimenti non diabetici di Hill et al. 2011 (media ± 2 SD, 72 h); "0-x" vale "sotto x".
const List<_RB> _kRifHill = [
  _RB('Escursioni glicemiche (MAGE), mg/dL', 'MAGE', 1, hi: 50.4),
  _RB('Indice di labilità (LI), (mg/dL)²/h', 'LI_rGV_k60', 1, hi: 1523),
  _RB('Indice J (J-index)', 'J-index', 1, lo: 4.7, hi: 23.6),
  _RB('Indice di glicemia bassa (LBGI)', 'LBGI_rGV', 2, hi: 6.9),
  _RB('Indice di glicemia alta (HBGI)', 'HBGI_rGV', 2, hi: 7.7),
  _RB('Intervallo di rischio giornaliero (ADRR)', 'ADRR_rGV', 1, hi: 8.7),
  _RB('Rischio glicemico nel diabete (GRADE, mediana)', 'GRADE_rGV', 2, hi: 4.7),
  _RB('Valore M (M-value)', 'M-value_rGV', 1, hi: 12.5),
];

// Coorte non diabetica di Shah et al. 2019: media ± SD (media, SD, CV) e mediana (IQR) per i tempi.
const List<_RB> _kRifShah = [
  _RB('Glicemia media, mg/dL', 'Media', 1, lo: 92, hi: 106),
  _RB('Deviazione standard (SD), mg/dL', 'SD', 1, lo: 14, hi: 20),
  _RB('Coefficiente di variazione (CV), %', 'CV_%', 1, lo: 14, hi: 20),
  _RB('Tempo tra 70 e 139 mg/dL (TIR), %', 'TIR_70-140_%', 1, lo: 93, hi: 98),
  _RB('Tempo sotto 70 mg/dL (TBR), %', 'TBR_<70_%', 1, lo: 0.3, hi: 2.9),
];

/// Raincloud delle letture: nuvola (densita'), riquadro con percentili e pioggia delle letture singole, sull'asse mg/dL.
class _RainPainter extends CustomPainter {
  final CgmAnalysis a;
  final List<double> xs; // letture, sottocampionate
  final double lo;
  final double hi;
  final List<double> dens; // densita' normalizzata a 1 sulle 160 ascisse tra lo e hi
  _RainPainter._(this.a, this.xs, this.lo, this.hi, this.dens);

  factory _RainPainter(CgmAnalysis a) {
    final all = [for (final x in a.grid) if (x.isFinite) x];
    if (all.length < 30) return _RainPainter._(a, const [], 0, 1, const []);
    final stride = math.max(1, all.length ~/ 1500);
    final xs = [for (var i = 0; i < all.length; i += stride) all[i]];
    var mn = all.first, mx = all.first;
    for (final x in all) {
      if (x < mn) mn = x;
      if (x > mx) mx = x;
    }
    final lo = math.max(0.0, (math.min(mn, 70.0) / 20).floor() * 20.0);
    final hi = (math.max(mx, 180.0) / 20).ceil() * 20.0;
    final sd = a.v['SD'] ?? 20.0;
    final h = math.max(2.0, 1.06 * sd * math.pow(xs.length.toDouble(), -0.2).toDouble());
    const n = 160;
    final d = List<double>.filled(n, 0);
    var m = 0.0;
    for (var j = 0; j < n; j++) {
      final x = lo + (hi - lo) * j / (n - 1);
      var t = 0.0;
      for (final xi in xs) {
        final z = (x - xi) / h;
        if (z > -4 && z < 4) t += math.exp(-0.5 * z * z);
      }
      d[j] = t;
      if (t > m) m = t;
    }
    if (m > 0) {
      for (var j = 0; j < n; j++) {
        d[j] /= m;
      }
    }
    return _RainPainter._(a, xs, lo, hi, d);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final v = a.v;
    final p5 = v['P5'], p25 = v['P25'], p75 = v['P75'], p95 = v['P95'], md = v['Mediana'], me = v['Media'];
    if (xs.isEmpty || p5 == null || p25 == null || p75 == null || p95 == null || md == null || me == null) return;
    final k = kLabelScale;
    const left = 14.0;
    final right = size.width - 14;
    if (right - left < 60) return;
    double px(double x) => left + (x - lo) / (hi - lo) * (right - left);
    final top = 6.0;
    final base = 62 * k; // base della nuvola
    final boxY = 78 * k;
    final rainTop = 94 * k;
    final rainBot = 122 * k;
    canvas.drawRect(Rect.fromLTRB(px(70), top, px(180), rainBot), Paint()..color = _cBandFill);
    final step = (hi - lo) > 200 ? 50.0 : 20.0;
    final grid = Paint()
      ..color = _cGrid
      ..strokeWidth = 0.6;
    for (var t = (lo / step).ceil() * step; t <= hi; t += step) {
      canvas.drawLine(Offset(px(t), top), Offset(px(t), rainBot), grid);
      _label(canvas, t.round().toString(), Offset(px(t), rainBot + 10 * k), center: true, size: 9);
    }
    // nuvola
    final cloud = Path()..moveTo(px(lo), base);
    final n = dens.length;
    for (var j = 0; j < n; j++) {
      cloud.lineTo(px(lo + (hi - lo) * j / (n - 1)), base - dens[j] * (base - top - 4));
    }
    cloud.lineTo(px(hi), base);
    cloud.close();
    canvas.drawPath(cloud, Paint()..color = const Color(0x803E8EDE));
    canvas.drawPath(
        cloud,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = _cBlue);
    // pioggia
    final dot = Paint()..color = const Color(0x803E8EDE);
    final pts = xs.length > 400 ? [for (var i = 0; i < xs.length; i += xs.length ~/ 400) xs[i]] : xs;
    for (var i = 0; i < pts.length; i++) {
      final jy = ((i * 7919) % 1000) / 1000.0;
      canvas.drawCircle(Offset(px(pts[i]), rainTop + jy * (rainBot - rainTop)), 1.3, dot);
    }
    // riquadro: baffi 5-95, scatola 25-75, mediana, media
    final thin = Paint()
      ..color = _cLine
      ..strokeWidth = 1.5;
    canvas.drawLine(Offset(px(p5), boxY), Offset(px(p95), boxY), thin);
    canvas.drawRect(Rect.fromLTRB(px(p25), boxY - 8 * k, px(p75), boxY + 8 * k), Paint()..color = _cBlue);
    canvas.drawLine(
        Offset(px(md), boxY - 10 * k),
        Offset(px(md), boxY + 10 * k),
        Paint()
          ..color = _cTrace
          ..strokeWidth = 2.5);
    canvas.drawCircle(Offset(px(me), boxY), 5, Paint()..color = const Color(0xFF0B1220));
    canvas.drawCircle(Offset(px(me), boxY), 3.8, Paint()..color = _cHigh2);
  }

  @override
  bool shouldRepaint(covariant _RainPainter old) => old.a != a;
}

/// Misure in mg/dL come lunghezze, tutte sulla stessa scala.
class _LenPainter extends CustomPainter {
  final List<(String, double)> rows;
  _LenPainter(this.rows);

  @override
  void paint(Canvas canvas, Size size) {
    if (rows.isEmpty) return;
    final k = kLabelScale;
    const left = 6.0;
    final right = size.width - 6;
    if (right - left < 60) return;
    var m = 0.0;
    for (final r in rows) {
      if (r.$2 > m) m = r.$2;
    }
    final step = m <= 60 ? 10.0 : (m <= 150 ? 20.0 : 50.0);
    final x1 = math.max(step, (m / step).ceil() * step);
    double px(double x) => left + x / x1 * (right - left);
    final rowH = 30 * k;
    final grid = Paint()
      ..color = _cGrid
      ..strokeWidth = 0.6;
    final bottom = 4 + rows.length * rowH;
    for (var t = 0.0; t <= x1; t += step) {
      canvas.drawLine(Offset(px(t), 4), Offset(px(t), bottom), grid);
      _label(canvas, t.round().toString(), Offset(px(t), bottom + 9 * k), center: true, size: 9);
    }
    for (var i = 0; i < rows.length; i++) {
      final y0 = 4 + i * rowH;
      _label(canvas, rows[i].$1, Offset(left, y0 + 7 * k));
      _label(canvas, cgmFmt(rows[i].$2, 1), Offset(right, y0 + 7 * k), right: true, size: 11, color: _cTrace);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTRB(left, y0 + 17 * k, math.max(px(rows[i].$2), left + 2), y0 + 25 * k), const Radius.circular(3)),
        Paint()..color = _cBlue,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LenPainter old) => old.rows != rows;
}

class _RifPainter extends CustomPainter {
  final CgmAnalysis a;
  final List<_RB> rows;
  _RifPainter(this.a, this.rows);

  @override
  void paint(Canvas canvas, Size size) {
    final k = kLabelScale;
    final rowH = 46 * k;
    const left = 6.0;
    final right = size.width - 6;
    if (right - left < 60) return;
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final v = a.v[r.key];
      if (v == null) continue;
      final y0 = 4 + i * rowH;
      final lo = r.lo, hi = r.hi;
      final fuori = (lo != null && v < lo) || (hi != null && v > hi);
      // scala della riga
      double x0, x1;
      if (r.riempi || r.centro != null) {
        x0 = 0;
        x1 = r.x1 ?? math.max(v * 1.3, 1.0);
      } else if (lo != null && hi != null) {
        final span = hi - lo;
        x0 = math.min(math.max(0.0, lo - span * 2), v - span * 0.3);
        if (v >= 0 && x0 < 0) x0 = 0;
        x1 = math.max(hi + span * 2, v + span * 0.3);
      } else {
        x0 = 0;
        x1 = math.max((hi ?? v) * 1.6, v + (hi ?? v) * 0.15);
      }
      if (x1 <= x0) x1 = x0 + 1;
      double px(double x) => left + (x - x0) / (x1 - x0) * (right - left);
      _label(canvas, r.label, Offset(left, y0 + 8 * k));
      _label(canvas, cgmFmt(v, r.dec), Offset(right, y0 + 8 * k), right: true, size: 11, color: fuori ? _cHigh2 : _cTrace);
      final by = y0 + 24 * k;
      const bh = 8.0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(left, by - bh / 2, right, by + bh / 2), const Radius.circular(4)),
        Paint()..color = _cGrid,
      );
      if (lo != null || hi != null) {
        final bl = px(lo ?? x0).clamp(left, right).toDouble();
        final br = px(hi ?? x1).clamp(left, right).toDouble();
        canvas.drawRect(Rect.fromLTRB(bl, by - bh / 2, br, by + bh / 2), Paint()..color = const Color(0x803CB043));
        if (lo != null && lo > 0) _label(canvas, cgmFmt(lo, r.dec), Offset(bl, by + 14 * k), center: true, size: 8);
        if (hi != null) _label(canvas, cgmFmt(hi, r.dec), Offset(br, by + 14 * k), center: true, size: 8);
      }
      if (r.riempi) {
        final e = px(v).clamp(left, right).toDouble();
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTRB(left, by - bh / 2, math.max(e, left + 2), by + bh / 2), const Radius.circular(4)),
          Paint()..color = _cBlue,
        );
      }
      final c = r.centro;
      if (c != null) {
        final cx = px(c);
        canvas.drawLine(
          Offset(cx, by - 8),
          Offset(cx, by + 8),
          Paint()
            ..color = _cTrace
            ..strokeWidth = 1.4,
        );
      }
      if (!r.riempi) {
        final mx = px(v).clamp(left, right).toDouble();
        canvas.drawCircle(Offset(mx, by), 6, Paint()..color = const Color(0xFF0B1220));
        canvas.drawCircle(Offset(mx, by), 4.5, Paint()..color = fuori ? _cHigh2 : _cTrace);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RifPainter old) => old.a != a || old.rows != rows;
}

class _TracePainter extends CustomPainter {
  final CgmAnalysis a;
  final List<CgmMageStep> mage;
  _TracePainter(this.a, this.mage);

  @override
  void paint(Canvas canvas, Size size) {
    final ymax = (_maxFinite(a.grid, 260) / 20).ceil() * 20.0;
    final p = _Plot(size, a.start, a.end, 40, ymax);
    if (!p.ok) return;
    p.band(canvas);
    p.hLines(canvas, const [70.0, 180.0, 250.0]);

    final grid = Paint()
      ..color = _cGrid
      ..strokeWidth = 0.6;
    final days = (a.end - a.start) / 1440.0;
    final every = math.max(1, (days / 7).ceil());
    var k = 0;
    for (var t = (a.start / 1440).ceil() * 1440.0; t < a.end; t += 1440.0) {
      final x = p.px(t);
      canvas.drawLine(Offset(x, p.top), Offset(x, p.bottom), grid);
      if (k % every == 0) {
        _label(canvas, _dm((t / 1440).round()), Offset(x, p.bottom + 9 * kLabelScale), center: true, size: 9);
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
      final x = p.px(a.gridTime[i]);
      final y = p.py(math.min(math.max(g, 40.0), ymax));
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
    for (final m in mage) {
      canvas.drawLine(
        Offset(p.px(m.t0), p.py(math.min(math.max(m.g0, 40.0), ymax))),
        Offset(p.px(m.t1), p.py(math.min(math.max(m.g1, 40.0), ymax))),
        Paint()
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..color = m.up ? _cHigh2 : _cBlue,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TracePainter old) => old.a != a || old.mage != mage;
}

class _AgpPainter extends CustomPainter {
  final CgmAnalysis a;
  _AgpPainter(this.a);

  @override
  void paint(Canvas canvas, Size size) {
    var ymax = 260.0;
    for (final f in a.agp) {
      if (f.length == 5 && f[4] > ymax) ymax = f[4];
    }
    ymax = (ymax / 20).ceil() * 20.0;
    final p = _Plot(size, 0, 24, 40, ymax);
    if (!p.ok) return;
    canvas.drawRect(Rect.fromLTRB(p.left, p.top, p.px(6), p.bottom), Paint()..color = _cNight);
    p.band(canvas);
    p.hLines(canvas, const [54.0, 70.0, 180.0, 250.0]);
    final grid = Paint()
      ..color = _cGrid
      ..strokeWidth = 0.6;
    for (final hr in const [0, 3, 6, 9, 12, 15, 18, 21, 24]) {
      final x = p.px(hr.toDouble());
      canvas.drawLine(Offset(x, p.top), Offset(x, p.bottom), grid);
      _label(canvas, hr.toString().padLeft(2, '0'), Offset(x, p.bottom + 9 * kLabelScale), center: true, size: 9);
    }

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
    double xc(int i) => p.px((i + 0.5) * 0.5);

    void band(int lo, int hi, Color c) {
      for (final r in runs) {
        final path = Path();
        for (var i = r[0]; i <= r[1]; i++) {
          final x = xc(i), y = p.py(a.agp[i][hi]);
          if (i == r[0]) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        for (var i = r[1]; i >= r[0]; i--) {
          path.lineTo(xc(i), p.py(a.agp[i][lo]));
        }
        path.close();
        canvas.drawPath(path, Paint()..color = c);
      }
    }

    band(0, 4, _cAgpOuter);
    band(1, 3, _cAgpInner);
    final med = Path();
    for (final r in runs) {
      for (var i = r[0]; i <= r[1]; i++) {
        final x = xc(i), y = p.py(a.agp[i][2]);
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

class _DayMeanPainter extends CustomPainter {
  final CgmAnalysis a;
  _DayMeanPainter(this.a);

  @override
  void paint(Canvas canvas, Size size) {
    final days = a.calDays;
    if (days.isEmpty) return;
    var ymax = 260.0;
    for (final d in days) {
      if (d.mean + d.sd > ymax) ymax = d.mean + d.sd;
    }
    ymax = (ymax / 20).ceil() * 20.0;
    final p = _Plot(size, -0.5, days.length - 0.5, 40, ymax);
    if (!p.ok) return;
    p.band(canvas);
    p.hLines(canvas, const [70.0, 180.0]);
    final line = Paint()
      ..color = _cTrace
      ..strokeWidth = 1.2;
    final every = math.max(1, (days.length / 8).ceil());
    for (var i = 0; i < days.length; i++) {
      final d = days[i];
      final x = p.px(i.toDouble());
      canvas.drawLine(
          Offset(x, p.py(math.max(40.0, d.mean - d.sd))), Offset(x, p.py(math.min(ymax, d.mean + d.sd))), line);
      canvas.drawCircle(Offset(x, p.py(d.mean)), 3, Paint()..color = _cTrace);
      if (i % every == 0) _label(canvas, _dm(d.day), Offset(x, p.bottom + 9 * kLabelScale), center: true, size: 9);
    }
  }

  @override
  bool shouldRepaint(covariant _DayMeanPainter old) => old.a != a;
}

class _DayTirPainter extends CustomPainter {
  final CgmAnalysis a;
  _DayTirPainter(this.a);

  @override
  void paint(Canvas canvas, Size size) {
    final days = a.calDays;
    if (days.isEmpty) return;
    final p = _Plot(size, -0.5, days.length - 0.5, 0, 100);
    if (!p.ok) return;
    final grid = Paint()
      ..color = _cGrid
      ..strokeWidth = 0.6;
    for (final y in const [0.0, 50.0, 100.0]) {
      canvas.drawLine(Offset(p.left, p.py(y)), Offset(p.right, p.py(y)), grid);
      _label(canvas, '${y.round()}%', Offset(p.left - 4, p.py(y)), right: true);
    }
    final every = math.max(1, (days.length / 8).ceil());
    final bw = p.w / days.length * 0.7;
    for (var i = 0; i < days.length; i++) {
      final d = days[i];
      final x = p.px(i.toDouble());
      canvas.drawRect(Rect.fromLTRB(x - bw / 2, p.py(d.tir), x + bw / 2, p.py(0)), Paint()..color = _cIn);
      canvas.drawRect(Rect.fromLTRB(x - bw / 2, p.py(d.tir + d.tbr), x + bw / 2, p.py(d.tir)), Paint()..color = _cHigh2);
      if (i % every == 0) _label(canvas, _dm(d.day), Offset(x, p.bottom + 9 * kLabelScale), center: true, size: 9);
    }
  }

  @override
  bool shouldRepaint(covariant _DayTirPainter old) => old.a != a;
}

void _fillRun(Canvas c, List<Offset> pts, double baseY, Paint p) {
  if (pts.length < 2) return;
  final path = Path()..moveTo(pts.first.dx, baseY);
  for (final o in pts) {
    path.lineTo(o.dx, o.dy);
  }
  path.lineTo(pts.last.dx, baseY);
  path.close();
  c.drawPath(path, p);
}

class _CalendarPainter extends CustomPainter {
  final CgmAnalysis a;
  _CalendarPainter(this.a);

  @override
  void paint(Canvas canvas, Size size) {
    if (a.calDays.isEmpty) return;
    final rows = _calRows(a);
    final head = 18 * kLabelScale;
    final cw = size.width / 7;
    final first = a.calDays.first.day;
    final start = first - _weekday(first);
    var ymax = 200.0;
    for (final d in a.calDays) {
      ymax = math.max(ymax, _maxFinite(d.g, 0) + 5);
    }
    const names = ['Lun', 'Mar', 'Mer', 'Gio', 'Ven', 'Sab', 'Dom'];
    for (var j = 0; j < 7; j++) {
      _label(canvas, names[j], Offset(j * cw + cw / 2, head / 2), center: true, size: 9);
    }
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x559FB3C8)
      ..strokeWidth = 0.5;
    for (final d in a.calDays) {
      final k = d.day - start;
      if (k ~/ 7 >= rows) continue;
      final x0 = (k % 7) * cw, y0 = head + (k ~/ 7) * _kCalCell;
      final cell = Rect.fromLTWH(x0, y0, cw, _kCalCell);
      canvas.drawRect(cell, Paint()..color = const Color(0x1A9FB3C8));
      canvas.drawRect(cell, border);
      double py(double g) =>
          y0 + _kCalCell - 2 - (math.min(math.max(g, 40.0), ymax) - 40) / (ymax - 40) * (_kCalCell - 4);
      double px(double t) => x0 + t / 1440.0 * cw;
      final y70 = py(70), y180 = py(180);
      canvas.drawLine(Offset(x0, y70), Offset(x0 + cw, y70), border);
      canvas.drawLine(Offset(x0, y180), Offset(x0 + cw, y180), border);
      final trace = <Offset>[], hiRun = <Offset>[], loRun = <Offset>[];
      final yellow = Paint()..color = _cHigh1;
      final red = Paint()..color = const Color(0xBFD9534F);
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = _cTrace;
      void flush() {
        if (trace.length > 1) {
          final path = Path()..moveTo(trace.first.dx, trace.first.dy);
          for (final o in trace) {
            path.lineTo(o.dx, o.dy);
          }
          canvas.drawPath(path, line);
        }
        _fillRun(canvas, hiRun, y180, yellow);
        _fillRun(canvas, loRun, y70, red);
        trace.clear();
        hiRun.clear();
        loRun.clear();
      }

      for (var i = 0; i < d.g.length; i++) {
        final g = d.g[i];
        if (!g.isFinite) {
          flush();
          continue;
        }
        final x = px(d.tm[i]);
        trace.add(Offset(x, py(g)));
        hiRun.add(Offset(x, py(math.max(g, 180.0))));
        loRun.add(Offset(x, py(math.min(g, 70.0))));
      }
      flush();
      _label(canvas, _dm(d.day), Offset(x0 + 3, y0 + 7 * kLabelScale), size: 8, color: _cTrace);
    }
  }

  @override
  bool shouldRepaint(covariant _CalendarPainter old) => old.a != a;
}

class _SpikePainter extends CustomPainter {
  final CgmAnalysis a;
  _SpikePainter(this.a);

  @override
  void paint(Canvas canvas, Size size) {
    final sp = a.spikes;
    if (sp.isEmpty) return;
    var lo = 0.0, hi = 1.0;
    for (final e in sp) {
      for (final x in e.trace) {
        if (!x.isFinite) continue;
        if (x < lo) lo = x;
        if (x > hi) hi = x;
      }
    }
    hi = (hi / 20).ceil() * 20.0;
    lo = (lo / 20).floor() * 20.0;
    final p = _Plot(size, -90, 180, lo, hi);
    if (!p.ok) return;
    p.hLines(canvas, [for (var y = lo; y <= hi; y += 20) y]);
    final grid = Paint()
      ..color = _cGrid
      ..strokeWidth = 0.6;
    for (final m in const [-60, 0, 60, 120, 180]) {
      final x = p.px(m.toDouble());
      canvas.drawLine(Offset(x, p.top), Offset(x, p.bottom), grid);
      _label(canvas, '$m', Offset(x, p.bottom + 9 * kLabelScale), center: true, size: 9);
    }
    final thin = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = const Color(0x473E8EDE);
    for (final e in sp) {
      final path = Path();
      var pen = false;
      for (var i = 0; i < e.trace.length; i++) {
        final g = e.trace[i];
        if (!g.isFinite) {
          pen = false;
          continue;
        }
        final x = p.px((i - 18) * 5.0), y = p.py(g);
        if (!pen) {
          path.moveTo(x, y);
          pen = true;
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, thin);
    }
    final heights = [for (final e in sp) e.height]..sort();
    final halfH = cgmPercentile(heights, 50) / 2;
    canvas.drawLine(
        Offset(p.left, p.py(halfH)),
        Offset(p.right, p.py(halfH)),
        Paint()
          ..color = _cRed
          ..strokeWidth = 0.9);
    final med = Path();
    var pen = false;
    for (var i = 0; i < 55; i++) {
      final col = <double>[
        for (final e in sp)
          if (e.trace[i].isFinite) e.trace[i]
      ]..sort();
      if (col.isEmpty) {
        pen = false;
        continue;
      }
      final x = p.px((i - 18) * 5.0), y = p.py(cgmPercentile(col, 50));
      if (!pen) {
        med.moveTo(x, y);
        pen = true;
      } else {
        med.lineTo(x, y);
      }
    }
    canvas.drawPath(
      med,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = _cAgpMedian,
    );
  }

  @override
  bool shouldRepaint(covariant _SpikePainter old) => old.a != a;
}

class _GriPainter extends CustomPainter {
  final CgmAnalysis a;
  _GriPainter(this.a);

  static const _cols = [
    Color(0x592E9E5B),
    Color(0x59F2C94C),
    Color(0x59F2994A),
    Color(0x59E0562D),
    Color(0x598B1A1A),
  ];
  static const _lineCols = [
    Color(0xFF2E9E5B),
    Color(0xFFF2C94C),
    Color(0xFFF2994A),
    Color(0xFFE0562D),
    Color(0xFF8B1A1A),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final p = _Plot(size, 0, 30, 0, 60, b: 30);
    if (!p.ok) return;
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(p.left, p.top, p.right, p.bottom));
    const ks = [20.0, 40.0, 60.0, 80.0, 100.0];
    double lim(double k, double x) => (k - 3 * x) / 1.6;
    final xs = [for (var i = 0; i <= 60; i++) i * 0.5];
    for (var z = 0; z < 5; z++) {
      final path = Path();
      for (var i = 0; i < xs.length; i++) {
        final o = Offset(p.px(xs[i]), p.py(lim(ks[z], xs[i])));
        if (i == 0) {
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      for (var i = xs.length - 1; i >= 0; i--) {
        final yb = z == 0 ? 0.0 : lim(ks[z - 1], xs[i]);
        path.lineTo(p.px(xs[i]), p.py(yb));
      }
      path.close();
      canvas.drawPath(path, Paint()..color = _cols[z]);
      final ln = Path();
      for (var i = 0; i < xs.length; i++) {
        final o = Offset(p.px(xs[i]), p.py(lim(ks[z], xs[i])));
        if (i == 0) {
          ln.moveTo(o.dx, o.dy);
        } else {
          ln.lineTo(o.dx, o.dy);
        }
      }
      canvas.drawPath(
        ln,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = _lineCols[z],
      );
    }
    canvas.restore();
    const zones = [('A', 2.0, 1.5), ('B', 7.5, 4.0), ('C', 12.5, 8.5), ('D', 17.5, 13.5), ('E', 22.0, 19.0)];
    for (final z in zones) {
      _label(canvas, z.$1, Offset(p.px(z.$2), p.py(z.$3)), center: true, size: 12);
    }
    for (final x in const [0.0, 10.0, 20.0, 30.0]) {
      _label(canvas, x.round().toString(), Offset(p.px(x), p.bottom + 9 * kLabelScale), center: true, size: 9);
    }
    for (final y in const [0.0, 20.0, 40.0, 60.0]) {
      _label(canvas, y.round().toString(), Offset(p.left - 4, p.py(y)), right: true);
    }
    _label(canvas, 'componente ipoglicemica (%)', Offset(p.left + p.w / 2, p.bottom + 24 * kLabelScale),
        center: true, size: 9);
    _label(canvas, 'componente iperglicemica (%)', Offset(p.left + 4, p.top + 8 * kLabelScale), size: 9);
    final ipo = a.v['GRI_ipo'], iper = a.v['GRI_iper'];
    if (ipo != null && iper != null) {
      final o = Offset(p.px(math.min(ipo, 30.0)), p.py(math.min(iper, 60.0)));
      canvas.drawCircle(o, 4.5, Paint()..color = const Color(0xFFFFFFFF));
      _label(canvas, 'GRI ${cgmFmt(a.v['GRI']!)}', Offset(o.dx + 8, o.dy - 8),
          color: const Color(0xFFFFFFFF), size: 10);
    }
  }

  @override
  bool shouldRepaint(covariant _GriPainter old) => old.a != a;
}

final Expando<PoincareData> _cgmPoin = Expando<PoincareData>();

CustomPainter _poincarePainter(CgmAnalysis a) {
  final x = <double>[], y = <double>[];
  for (var i = 1; i < a.grid.length; i++) {
    if (a.grid[i].isFinite && a.grid[i - 1].isFinite) {
      x.add(a.grid[i - 1]);
      y.add(a.grid[i]);
    }
  }
  var lo = 1e9, hi = -1e9;
  for (var i = 0; i < x.length; i++) {
    lo = math.min(lo, math.min(x[i], y[i]));
    hi = math.max(hi, math.max(x[i], y[i]));
  }
  lo -= 3;
  hi += 3;
  var d = _cgmPoin[a];
  if (d == null && x.length >= 30) {
    d = buildPoincareData(x, y, lo, hi);
    if (d != null) _cgmPoin[a] = d;
  }
  PoincareEllipse? el;
  if (a.poincare.length >= 5) {
    final pa = a.v['Poincare_a'], pb = a.v['Poincare_b'];
    el = PoincareEllipse(a.poincare[0], a.poincare[1], a.poincare[2], a.poincare[3], a.poincare[4], 'a', 'b',
        pa == null ? 'a' : 'a = ${cgmFmt(pa)} mg/dL', pb == null ? 'b' : 'b = ${cgmFmt(pb)} mg/dL');
  }
  return PoincarePainter(x: x, y: y, data: d, ellipse: el, dot: const Color(0x663E8EDE), lo: lo, hi: hi, axisLabel: 'g(t) mg/dL', dotRadius: 1.5);
}

class _MarkovPainter extends CustomPainter {
  final CgmAnalysis a;
  _MarkovPainter(this.a);

  @override
  void paint(Canvas canvas, Size size) {
    const names = ['<54', '54-70', '70-180', '180-250', '≥250'];
    final vis = <int>[];
    for (var i = 0; i < 5; i++) {
      var rs = 0.0, cs = 0.0;
      for (var j = 0; j < 5; j++) {
        rs += a.markovCounts[i][j];
        cs += a.markovCounts[j][i];
      }
      if (rs > 0 || cs > 0) vis.add(i);
    }
    if (vis.isEmpty) return;
    final left = 52.0 * kLabelScale, top = 6.0, bottom = 34.0 * kLabelScale;
    final n = vis.length;
    final cell = math.min((size.width - left - 6) / n, (size.height - top - bottom) / n);
    if (cell < 10) return;
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < n; j++) {
        final pr = a.markov[vis[i]][vis[j]];
        final col = Color.lerp(const Color(0x223E8EDE), const Color(0xFF3E8EDE), pr) ?? _cBlue;
        final r = Rect.fromLTWH(left + j * cell, top + i * cell, cell - 1, cell - 1);
        canvas.drawRect(r, Paint()..color = col);
        _label(canvas, cgmFmt(pr, 2), r.center, center: true, size: 10, color: pr > 0.5 ? const Color(0xFFFFFFFF) : _cTrace);
      }
      _label(canvas, names[vis[i]], Offset(left - 4, top + i * cell + cell / 2), right: true, size: 9);
      _label(canvas, names[vis[i]], Offset(left + i * cell + cell / 2, top + n * cell + 9 * kLabelScale),
          center: true, size: 9);
    }
    _label(canvas, 'a destra: fascia successiva; a sinistra: fascia corrente',
        Offset(left + n * cell / 2, top + n * cell + 24 * kLabelScale),
        center: true, size: 9);
  }

  @override
  bool shouldRepaint(covariant _MarkovPainter old) => old.a != a;
}

class _TrendPainter extends CustomPainter {
  final CgmAnalysis a;
  _TrendPainter(this.a);

  @override
  void paint(Canvas canvas, Size size) {
    final w = a.trend;
    if (w.length < 2) return;
    final specs = <(String, List<double>, Color)>[
      ('media (mg/dL)', [for (final s in w) s.mean], _cTrace),
      ('CV (%)', [for (final s in w) s.cv], _cBlue),
      ('tempo 70-180 (%)', [for (final s in w) s.tir], _cIn),
      ('tempo sotto 70 (%)', [for (final s in w) s.tbr], _cHigh2),
    ];
    final cw = size.width / 2, ch = size.height / 2;
    final t0 = w.first.end, t1 = w.last.end;
    for (var k = 0; k < 4; k++) {
      final sp = specs[k];
      final ox = (k % 2) * cw, oy = (k ~/ 2) * ch;
      var lo = sp.$2.reduce(math.min), hi = sp.$2.reduce(math.max);
      if (hi - lo < 1e-9) {
        lo -= 1;
        hi += 1;
      }
      final pad = (hi - lo) * 0.15;
      final vlo = lo, vhi = hi;
      lo -= pad;
      hi += pad;
      final p = _Plot(Size(cw, ch), t0, t1, lo, hi, l: 34, t: 16, b: 18);
      if (!p.ok) continue;
      canvas.save();
      canvas.translate(ox, oy);
      _label(canvas, sp.$1, Offset(p.left, 6), size: 9);
      final grid = Paint()
        ..color = _cGrid
        ..strokeWidth = 0.6;
      canvas.drawLine(Offset(p.left, p.bottom), Offset(p.right, p.bottom), grid);
      _label(canvas, cgmFmt(vhi, 0), Offset(p.left - 4, p.py(vhi)), right: true, size: 9);
      _label(canvas, cgmFmt(vlo, 0), Offset(p.left - 4, p.py(vlo)), right: true, size: 9);
      _label(canvas, _my(t0), Offset(p.left, p.bottom + 9 * kLabelScale), size: 9);
      _label(canvas, _my(t1), Offset(p.right, p.bottom + 9 * kLabelScale), right: true, size: 9);
      for (var i = 0; i < w.length; i++) {
        canvas.drawCircle(Offset(p.px(w[i].end), p.py(sp.$2[i])), 3, Paint()..color = sp.$3);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) => old.a != a;
}
