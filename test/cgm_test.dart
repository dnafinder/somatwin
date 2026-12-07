import 'dart:math' as math;

import 'package:digital_twin/core/cgm.dart';
import 'package:flutter_test/flutter_test.dart';

/// Serie inventata e deterministica: 15 giorni a 5 minuti, con tre lacune di 15 minuti
/// (non interpolate), una lettura mancante (interpolata), spike e salti bruschi.
/// I valori attesi vengono dallo script di riferimento (cgm_metrics.py) sulla stessa serie.
CgmSeries _synth({int days = 15}) {
  final base = DateTime.utc(2026, 3, 2).millisecondsSinceEpoch / 60000.0;
  final t = <double>[], g = <double>[];
  for (var i = 0; i < days * 288; i++) {
    if (i == 1000 || i == 1001 || i == 1002 || i == 2000) continue;
    final m = i % 288, d = i ~/ 288;
    var x = 120 +
        55 * math.sin(2 * math.pi * i / 288 + 0.5) +
        25 * math.sin(2 * math.pi * i / 96 + 1.0) +
        ((i * 7919) % 13 - 6);
    if (d % 5 == 2) x += 190 * math.exp(-math.pow((m - 150) / 12.0, 2));
    if (d % 3 == 1 && m >= 200 && m < 203) x += 70;
    x = (x + 0.5).floorToDouble();
    x = math.min(math.max(x, 40.0), 400.0);
    t.add(base + i * 5.0);
    g.add(x);
  }
  return CgmSeries(t, g);
}

void main() {
  group('metriche contro lo script di riferimento', () {
    final a = analyzeCgm(_synth());
    final v = a.v;

    test('periodo scelto: ultime 14 giornate, valido', () {
      expect(a.start, 29541595.0);
      expect(a.end, 29561755.0);
      expect(a.days, closeTo(14.0, 1e-9));
      expect(a.valid, true);
      expect(v['n_letture'], 4028);
      expect(v['n_griglia'], 4029);
      expect(v['copertura_%'], closeTo(99.90079365079364, 1e-9));
      expect(v['giorni_validi_calendario'], 14);
    });

    test('tendenza centrale, percentili, GMI', () {
      expect(v['Media'], closeTo(123.29138744105236, 1e-9));
      expect(v['Mediana'], closeTo(130.0, 1e-9));
      expect(v['Min'], 50.0);
      expect(v['Max'], 257.0);
      expect(v['P5'], closeTo(62.0, 1e-9));
      expect(v['P25'], closeTo(81.0, 1e-9));
      expect(v['P75'], closeTo(162.0, 1e-9));
      expect(v['P95'], closeTo(181.5999999999999, 1e-9));
      expect(v['SD'], closeTo(43.77422413811345, 1e-9));
      expect(v['CV_%'], closeTo(35.504689375843576, 1e-9));
      expect(v['GMI_%'], closeTo(6.259129987589972, 1e-9));
    });

    test('tempo nelle fasce', () {
      expect(v['TBR_<54_%'], closeTo(0.7446016381236039, 1e-9));
      expect(v['TBR_54-70_%'], closeTo(10.498883097542814, 1e-9));
      expect(v['TIR_70-180_%'], closeTo(82.25366095805411, 1e-9));
      expect(v['TAR_180-250_%'], closeTo(6.229833705634152, 1e-9));
      expect(v['TAR_>=250_%'], closeTo(0.2730206006453214, 1e-9));
    });

    test('variabilità', () {
      expect(v['MAG'], closeTo(45.57437298236901, 1e-9));
      expect(v['GVP_%'], closeTo(36.575888905333834, 1e-9));
      expect(v['J-index'], closeTo(27.910918572320707, 1e-9));
      expect(v['LI_rGV_k60'], closeTo(579.6694070752367, 1e-7));
      expect(v['MODD_paper'], closeTo(11.97565543071161, 1e-9));
      expect(v['CONGA1_paper'], closeTo(24.079299315361975, 1e-9));
      expect(v['CONGA2_paper'], closeTo(38.8100993225662, 1e-9));
      expect(v['CONGA4_paper'], closeTo(53.965257587497845, 1e-9));
    });

    test('MAGE e indici di rischio', () {
      expect(v['MAGE+'], closeTo(67.8, 1e-9));
      expect(v['MAGE-'], closeTo(-68.0, 1e-9));
      expect(v['MAGE'], closeTo(67.9, 1e-9));
      expect(v['MAGE_n+'], 5);
      expect(v['MAGE_n-'], 5);
      expect(v['LBGI_rGV'], closeTo(5.669297999901451, 1e-9));
      expect(v['HBGI_rGV'], closeTo(4.648638708991751, 1e-9));
    });

    test('aree e ADRR', () {
      expect(v['AUC_mgh/dl'], closeTo(41374.25, 1e-6));
      expect(v['AUC100_mgh/dl'], closeTo(11023.791666666666, 1e-6));
      expect(v['AUC_sonno_mgh/dl'], closeTo(982.4851190476192, 1e-6));
      expect(v['AUC_veglia_mgh/dl'], closeTo(1946.139880952381, 1e-6));
      expect(v['ADRR_rGV'], closeTo(31.45971247967372, 1e-9));
      expect(v['LR_rGV'], closeTo(18.94923850835934, 1e-9));
      expect(v['HR_rGV'], closeTo(12.51047397131438, 1e-9));
    });

    test('GRADE, M-value, GRI, COGI', () {
      expect(v['GRADE_rGV'], closeTo(5.379607929861118, 1e-9));
      expect(v['GRADE_rGV_basso_%'], closeTo(14.321934856148477, 1e-9));
      expect(v['GRADE_rGV_target_%'], closeTo(8.450804718489039, 1e-9));
      expect(v['GRADE_rGV_alto_%'], closeTo(77.22726042536249, 1e-9));
      expect(v['M-value_rGV'], closeTo(5.974764936522527, 1e-9));
      expect(v['GRI_ipo'], closeTo(9.143708116157855, 1e-9));
      expect(v['GRI_iper'], closeTo(3.3879374534623974, 1e-9));
      expect(v['GRI'], closeTo(32.8518242740134, 1e-9));
      expect(cgmGriZone(v['GRI']!), 'B');
      expect(v['COGI'], closeTo(60.59632873945318, 1e-9));
      expect(v['COGI_TBR'], closeTo(25.04343509555722, 1e-9));
      expect(v['COGI_GV'], closeTo(71.36197317987394, 1e-9));
    });

    test('Poincaré e Markov', () {
      expect(v['Poincare_a'], closeTo(123.51584551045765, 1e-9));
      expect(v['TIR_70-140_%'], closeTo(41.449491188880614, 1e-9));
      expect(v['Ell60_SD1'], closeTo(17.026635832113044, 1e-9));
      expect(v['Ell60_SD2'], closeTo(59.518560718721965, 1e-9));
      expect(v['Ell60_AFE'], closeTo(3183.6926925482117, 1e-6));
      expect(v['Ell60_SFE'], closeTo(3.4956148299399894, 1e-9));
      expect(v['Ell15_AFE'], closeTo(1456.3621663182341, 1e-6));
      expect(v['Asim_Porta_%'], closeTo(22.204344328238133, 1e-9));
      expect(v['Asim_Guzik_%'], closeTo(31.809104644288247, 1e-9));
      expect(v['TRC_su_%'], closeTo(0.7457121551081283, 1e-9));
      expect(v['TRC_giu_%'], closeTo(1.1682823763360677, 1e-9));
      expect(v['TRC_%'], closeTo(1.913994531444196, 1e-9));
      expect(v['Poincare_b'], closeTo(8.696171366569613, 1e-9));
      expect(v['Poincare_ecc'], closeTo(0.9975184671744286, 1e-12));
      expect(v['Entropia_Markov'], closeTo(0.2850171460391032, 1e-9));
      expect(a.markovCounts[2][2], 3160);
      expect(a.markovCounts[4][4], 5);
      expect(a.markov[0][1], closeTo(0.613636, 1e-6));
    });

    test('spike', () {
      expect(v['Spike_giorni_idonei'], 14);
      expect(v['Spike_n'], 78);
      expect(v['Spike_freq_die'], closeTo(5.571428571428571, 1e-12));
      expect(v['Spike_altezza_media'], closeTo(50.52564102564103, 1e-9));
      expect(v['Spike_n_risolti'], 28);
      expect(v['Spike_larghezza_media'], closeTo(134.58892930644964, 1e-8));
      expect(v['Spike_larghezza_mediana'], closeTo(149.4230769239366, 1e-8));
      expect(a.spikes.length, 78);
      expect(a.spikes.first.height, 31.0);
      expect(a.spikes.first.width.isNaN, true);
      expect(a.spikes[1].height, 84.0);
      expect(a.spikes[1].width, closeTo(16.254901960492134, 1e-9));
      expect(a.spikes.first.trace.length, 55);
    });

    test('giorni di calendario validi e andamento', () {
      expect(a.calDays.length, 14);
      expect(a.trend.length, 1);
      expect(a.trend.first.mean, closeTo(v['Media']!, 1e-9));
    });

    test('AGP: 48 fasce con percentili ordinati', () {
      expect(a.agp.length, 48);
      for (final f in a.agp) {
        expect(f.length, 5);
        for (var i = 1; i < 5; i++) {
          expect(f[i] >= f[i - 1], true);
        }
      }
    });
  });

  group('segnalazioni', () {
    test('sulla serie inventata scatta solo il tempo sotto 70', () {
      final a = analyzeCgm(_synth());
      expect(a.flags.length, 1);
      expect(a.flags.first.title, 'Tempo sotto 70 mg/dL');
      expect(a.flags.first.text.contains('medico'), true);
    });

    test('record corto: tutte le metriche, periodo non valido, nessun confronto con le soglie', () {
      final a = analyzeCgm(_synth(days: 6));
      expect(a.valid, false);
      expect(a.hasMetrics, true);
      expect(a.flags, isEmpty);
      expect(a.notes.any((n) => n.contains('Nessuna finestra')), true);
    });

    test('soglie del consenso', () {
      expect(cgmFlags({'TIR_70-180_%': 71.0, 'TBR_<70_%': 3.9, 'TBR_<54_%': 0.9, 'TAR_>180_%': 24.9, 'TAR_>=250_%': 4.9, 'CV_%': 36.0}), isEmpty);
      expect(cgmFlags({'TIR_70-180_%': 69.9}).length, 1);
      expect(cgmFlags({'TBR_<54_%': 1.0}).length, 1);
      expect(cgmFlags({'TAR_>=250_%': 5.0}).length, 1);
      expect(cgmFlags({'CV_%': 36.1}).length, 1);
    });
  });

  group('lettura dei file', () {
    test('CSV semplice', () {
      const csv = 'datetime,glucose_mg_dL\n'
          '2026-03-02 08:05:00,101\n'
          '2026-03-02 08:00:00,99.5\n'
          '2026-03-02 08:10:00,\n'
          '2026-03-02 08:15:00,105\n';
      final s = parseCgm(csv);
      expect(s.length, 3);
      expect(s.g, [99.5, 101.0, 105.0]);
      expect(s.t[1] - s.t[0], 5.0);
      expect(s.sensor, isNull);
    });

    test('Dexcom Clarity: solo EGV, sensore dal file, Basso scartato', () {
      const csv = 'Index;Timestamp (YYYY-MM-DDThh:mm:ss);Event Type;Event Subtype;Patient Info;Device Info;Source Device ID;Glucose Value (mg/dL)\n'
          '1;;FirstName;;Test;;;\n'
          '2;;Device;;;G6;;\n'
          '3;;Sensor;;;G6 Sensor;;\n'
          '4;2026-03-02T08:00:17;EGV;;;;;100\n'
          '5;2026-03-02T08:05:17;EGV;;;;;Low\n'
          '6;2026-03-02T08:10:17;EGV;;;;;108\n'
          '7;2026-03-02T08:12:00;Calibration;;;;;120\n';
      final s = parseCgm(csv);
      expect(s.length, 2);
      expect(s.g, [100.0, 108.0]);
      expect(s.sensor, 'Dexcom G6 (sensore G6 Sensor)');
      expect(s.notes.any((n) => n.contains('Basso/Alto')), true);
      expect(s.t[0], closeTo(DateTime.utc(2026, 3, 2, 8, 0, 17).millisecondsSinceEpoch / 60000.0, 1e-9));
    });

    test('Clarity con virgola come separatore e indice tra virgolette (export recente)', () {
      const csv = '"ï»¿""Indice""",Data e ora (AAAA-MM-GGThh:mm:ss),Tipo di evento,Sottotipo di evento,'
          'Informazioni del paziente,Info dispositivo,ID dispositivo sorgente,Valore del glucosio (mg/dL),Valore insulina (u)\n'
          '1,,Nome,,Test,,,,\n'
          '4,,Dispositivo,,,Dexcom ONE,iOS DexcomOne,,\n'
          '5,,Sensore,,,G6,iOS DexcomOne,,\n'
          '6,,Avviso,Alto,,,iOS DexcomOne,250,\n'
          '9,2026-03-02 08:00:36,EGV,,,,iOS DexcomOne,108,\n'
          '10,2026-03-02 08:05:36,EGV,,,,iOS DexcomOne,110,\n';
      final s = parseCgm(csv);
      expect(s.g, [108.0, 110.0]);
      expect(s.sensor, 'Dexcom ONE (sensore G6)');
    });

    test('unione di serie: niente doppioni, storico conservato, ordine per tempo', () {
      final a = CgmSeries([10.0, 15.0, 20.0], [100.0, 101.0, 102.0], sensor: 'X', notes: ['n1']);
      final b = CgmSeries([20.0, 25.0, 5.0], [999.0, 103.0, 99.0], sensor: 'Y', notes: ['n1', 'n2']);
      final m = mergeCgm(a, b);
      expect(m.t, [5.0, 10.0, 15.0, 20.0, 25.0]);
      expect(m.g, [99.0, 100.0, 101.0, 102.0, 103.0]);
      expect(m.sensor, 'X + Y');
      expect(m.notes.where((n) => n == 'n1').length, 1);
      final again = mergeCgm(m, m);
      expect(again.length, 5);
      expect(again.notes.where((n) => n.startsWith('Dati uniti da')).length, 1);
      expect(mergeCgm(a, a).sensor, 'X');
    });

    test('Clarity in mmol/L: rifiutato', () {
      const csv = 'Index;Timestamp (YYYY-MM-DDThh:mm:ss);Event Type;Glucose Value (mmol/L)\n'
          '1;2026-03-02T08:00:17;EGV;5,5\n';
      expect(() => parseCgm(csv), throwsA(isA<FormatException>()));
    });

    test('Abbott LibreView: storico a 5 minuti, sensore a 15 minuti escluso, scansioni ignorate', () {
      const csv = 'Rapporto paziente,Generato il:,02-03-2026\n'
          'Nome Inventato,01-01-1970\n'
          'Dispositivo,Numero di serie,Timestamp del dispositivo,Tipo di documento,Storico del glucosio mg/dL,Scansione del glucosio mg/dL\n'
          'FreeStyle Libre 3,AAA1,02-03-2026 08:00,0,100,\n'
          'FreeStyle Libre 3,AAA1,02-03-2026 08:05,0,104,\n'
          'FreeStyle Libre 3,AAA1,02-03-2026 08:10,0,110,\n'
          'FreeStyle Libre 3,AAA1,02-03-2026 08:12,1,,111\n'
          'FreeStyle Libre 3,AAA1,02-03-2026 08:15,0,118,\n'
          'FreeStyle LibreLink,ZZZ9,02-03-2026 08:00,0,90,\n'
          'FreeStyle LibreLink,ZZZ9,02-03-2026 08:15,0,95,\n'
          'FreeStyle LibreLink,ZZZ9,02-03-2026 08:30,0,99,\n';
      final s = parseCgm(csv);
      expect(s.length, 4);
      expect(s.g, [100.0, 104.0, 110.0, 118.0]);
      expect(s.sensor, 'Abbott FreeStyle Libre 3');
      expect(s.notes.any((n) => n.contains('Esclusi')), true);
      expect(s.notes.any((n) => n.contains('scansioni')), true);
    });

    test('LibreView: ore a una cifra (0:14) e minuti a cavallo della mezzanotte', () {
      const csv = 'Rapporto paziente,Generato il:,02-03-2026\n'
          'Nome Inventato,01-01-1970\n'
          'Dispositivo,Numero di serie,Timestamp del dispositivo,Tipo di documento,Storico del glucosio mg/dL\n'
          'FreeStyle Libre 3,AAA1,01-03-2026 23:55,0,100\n'
          'FreeStyle Libre 3,AAA1,02-03-2026 0:00,0,104\n'
          'FreeStyle Libre 3,AAA1,02-03-2026 0:05,0,110\n'
          'FreeStyle Libre 3,AAA1,02-03-2026 9:10,0,118\n';
      final s = parseCgm(csv);
      expect(s.length, 4);
      expect(s.t[1] - s.t[0], 5.0);
      expect(s.t[2] - s.t[1], 5.0);
      expect(parseCgmTime('2/3/2026 9:05'), parseCgmTime('02-03-2026 09:05'));
    });

    test('formato sconosciuto: errore leggibile', () {
      expect(() => parseCgm('a,b\n1,2\n'), throwsA(isA<FormatException>()));
      expect(() => parseCgm(''), throwsA(isA<FormatException>()));
    });

    test('salvataggio e rilettura della serie', () {
      final s = _synth(days: 2);
      final back = CgmSeries.fromJson(s.toJson());
      expect(back.length, s.length);
      expect(back.g.first, s.g.first);
      expect(back.t.last, closeTo(s.t.last, 1e-9));
    });
  });

  test('lettura descrittiva del periodo', () {
    final c = cgmComments(analyzeCgm(_synth()));
    expect(c.first.contains('soddisfa il requisito'), true);
    expect(c.any((l) => l.contains('oltre due SD sopra la media della coorte')), true);
    expect(c.any((l) => l.contains('Fuori dagli obiettivi del consenso')), true);
    expect(c.any((l) => l.contains('sopra la soglia di stabilità del 36%') || l.contains('sotto la soglia di stabilità del 36%')), true);
    expect(c.last.contains('non una diagnosi'), true);
    expect(cgmComments(analyzeCgm(_synth(days: 10))).any((l) => l.contains('non è fatto')), true);
    expect(cgmComments(analyzeCgm(CgmSeries(const [0.0], const [100.0]))), isEmpty);
  });
}
