import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:digital_twin/core/hrv.dart';
import 'package:digital_twin/core/hrv_compare.dart';
import 'package:digital_twin/core/hrv_history.dart';
import 'package:digital_twin/core/hrv_import.dart';
import 'package:flutter_test/flutter_test.dart';

import 'hrv_gold.dart';
import 'hrv_gold2.dart';
import 'hrv_gold3.dart';

/// Valori attesi generati dagli script di riferimento della skill hrv-tonico-fasico (hrv_report.py, hrv_tf.py, hrv_voss.py)
/// su due serie RR sintetiche e deterministiche (tonico di 345 battiti con 2 artefatti, fasico di 165 battiti a 0,1 Hz).
const String _zipDeflate = 'UEsDBBQAAAAIAAUEiF2nsZlSDAAAAAoAAAAWAAAAIUFib3V0IFRoaXMgRXhwb3J0LnR4dHPNySxJVfAICuMCAFBLAwQUAAAACAAFBIhd2qD+lqAAAADgAQAAHgAAAGV4cG9ydC8yMDI2LTEyLTAxIDA4LTA3LTAwLnR4dMXQSQEDQQzAsL/RJJkcXv7ECqOCICPwHV5jJY4Yg114H9biPszAPrTxJa6Yg1Poh2/xHlbgHEZjJ55Yg1sYH/aiD1/gHmbjJCq+wSvMD2cxHnbgHVbjJobYgxbWh7uYDyfQw9d4iSnOYBS+D2+xHm5gHHajiSXuYBb2hy6+hxeYh9MYiU+8wSqcD2OxHxpYh9uYiS06+Ar3w1ych396/gFQSwMEFAAAAAgABQSIXenCugZtAAAA7wAAAB4AAABleHBvcnQvMjAyNi0xMi0wMSAwOC0wMC0wMC50eHQFwTkBwEAMwLDdaPJfzZ9YJSNwG/swxSjcxf6wEmNwH05gNcbhilNYi/HhJc5gPczAa5zDErPwFufDTszBe7iB3ZiHJ25hL+aHkbiD/bACo3EPW6zCWNwPJ7EG4+EFTmMdhniFs1gfZuINzvsBUEsBAhQDFAAAAAgABQSIXaexmVIMAAAACgAAABYAAAAAAAAAAAAAAIABAAAAACFBYm91dCBUaGlzIEV4cG9ydC50eHRQSwECFAMUAAAACAAFBIhd2qD+lqAAAADgAQAAHgAAAAAAAAAAAAAAgAFAAAAAZXhwb3J0LzIwMjYtMTItMDEgMDgtMDctMDAudHh0UEsBAhQDFAAAAAgABQSIXenCugZtAAAA7wAAAB4AAAAAAAAAAAAAAIABHAEAAGV4cG9ydC8yMDI2LTEyLTAxIDA4LTAwLTAwLnR4dFBLBQYAAAAAAwADANwAAADFAQAAAAA=';
const String _zipStored = 'UEsDBBQAAAAAAAUEiF1YfGHpdwAAAHcAAAAXAAAAMjAyNi0xMi0wMiAwNy0wMC0wMC50eHQ4NTAKODYxCjg3Mgo4ODMKODU0Cjg2NQo4NzYKODg3Cjg1OAo4NjkKODgwCjg1MQo4NjIKODczCjg4NAo4NTUKODY2Cjg3Nwo4ODgKODU5Cjg3MAo4ODEKODUyCjg2Mwo4NzQKODg1Cjg1Ngo4NjcKODc4Cjg4OVBLAQIUAxQAAAAAAAUEiF1YfGHpdwAAAHcAAAAXAAAAAAAAAAAAAACAAQAAAAAyMDI2LTEyLTAyIDA3LTAwLTAwLnR4dFBLBQYAAAAAAQABAEUAAACsAAAAAAA=';

void _close(String name, double got, double exp, [double rel = 1e-6]) {
  if (exp.isNaN) {
    expect(got.isNaN, true, reason: name);
    return;
  }
  expect(got.isNaN, false, reason: name);
  expect((got - exp).abs() <= rel * (exp.abs() > 1 ? exp.abs() : 1), true, reason: '$name: $got contro $exp');
}

void main() {
  test('DFA: scale del referto e retta di F(n)', () {
    final sc = hrvDfaScale(4, 16);
    expect(sc.first, 4);
    expect(sc.last, 16);
    final rnd = math.Random(7);
    final rr = [for (var i = 0; i < 1500; i++) 900 + 40 * (rnd.nextDouble() - 0.5)];
    final fit = hrvDfaRetta(hrvDfaF(rr, sc));
    expect(fit.length, 2);
    expect(fit[0], closeTo(hrvDfa(rr, 4, 16), 1e-12));
    expect(fit[0], closeTo(0.5, 0.2));
    expect(hrvDfaRetta(hrvDfaF(rr.sublist(0, 5), sc)), isEmpty);
  });

  test('menu sessioni: ultime 5, più la selezionata se più vecchia', () {
    expect(hrvRecenti(3, 1), [2, 1, 0]);
    expect(hrvRecenti(8, 7), [7, 6, 5, 4, 3]);
    expect(hrvRecenti(8, 1), [7, 6, 5, 4, 3, 1]);
    expect(hrvRecenti(0, -1), isEmpty);
  });
  test('bimodalità: sinusoide sopra soglia, gaussiana sotto, serie corta nulla', () {
    final sin = [for (var i = 0; i < 300; i++) 1000 + 100 * math.sin(2 * math.pi * i / 10)];
    final rnd = math.Random(7);
    final gau = [for (var i = 0; i < 2000; i++) 1000 + 50 * (List.generate(12, (_) => rnd.nextDouble()).reduce((a, b) => a + b) - 6)];
    expect(hrvBimodalita(sin)!, greaterThan(kBimodSoglia));
    expect(hrvBimodalita(gau)!, lessThan(0.45));
    expect(hrvBimodalita([1, 2, 3]), isNull);
    expect(hrvBimodalita(List.filled(20, 800.0)), isNull);
  });
  test('forma attesa: sinusoide più rumore, frequenza ritrovata e intervalli ordinati', () {
    final rnd = math.Random(11);
    final rr = [for (var i = 0; i < 320; i++) 950 + 60 * math.sin(2 * math.pi * i / 10) + 15 * (rnd.nextDouble() - 0.5)];
    final f = hrvForma(rr, nsur: 120)!;
    expect(f.freq, closeTo(1 / (10 * 0.95), 0.01));
    expect(f.r2, greaterThan(0.8));
    for (final i in [f.sarleI, f.valleI, f.distI]) {
      expect(i[0], lessThanOrEqualTo(i[1]));
    }
    final g = hrvForma(rr, nsur: 120)!;
    expect(g.sarleI, f.sarleI);
    expect(hrvForma(rr.sublist(0, 40)), isNull);
    expect(hrvForma(List.filled(100, 800.0)), isNull);
  });

  final t = analyzeHrv(kGoldTonRr)!;
  final p = analyzeHrv(kGoldFasRr)!;

  group('misure contro lo script di riferimento', () {
    test('tonico', () {
      kGoldTonM.forEach((k, v) => _close('tonico $k', t.m[k] ?? double.nan, v));
    });
    test('fasico', () {
      kGoldFasM.forEach((k, v) => _close('fasico $k', p.m[k] ?? double.nan, v));
    });
    test('validità per durata', () {
      expect(t.isValid('VLF_ms2'), false); // 296 s: la VLF chiede 300 s
      expect(t.isValid('LF_ms2'), true);
      expect(p.isValid('LF_ms2'), true); // 141 s
      expect(p.isValid('VLF_ms2'), false);
      expect(hrvReportable(t, 'RSA_ampiezza_bpm', role: 'tonico'), false);
      expect(hrvReportable(p, 'RSA_ampiezza_bpm', role: 'fasico'), true);
      expect(hrvReportable(p, 'DFA_alfa1_(4-16)', role: 'fasico'), false); // meno di 1000 battiti
    });
  });

  group('confronto tonico-fasico', () {
    test('righe, sovrapposizione e profilo', () {
      final rows = hrvConfronto(t, p);
      expect(rows.length, kGoldRighe.length);
      for (final (k, a, b, c, d) in kGoldRighe) {
        final r = rows.firstWhere((x) => x.key == k);
        _close('$k tonico', r.tonico, a);
        _close('$k fasico', r.fasico, b);
        _close('$k assoluta', r.assoluta, c);
        _close('$k %', r.percento ?? double.nan, d);
      }
      final o = hrvOverlap(t, p, grid: 800)!;
      _close('jaccard', o.jaccard, kGoldOverlap[0], 2e-3);
      _close('area comune', o.comune, kGoldOverlap[1], 2e-3);
      final pr = hrvProfile(t, p, overlap: o)!;
      _close('BC', pr.bc, kGoldProf['BC']!);
      _close('DB spostamento', pr.dbSpostamento, kGoldProf['DB_spostamento']!);
      _close('DB forma', pr.dbForma, kGoldProf['DB_forma']!);
      _close('q', pr.q!, kGoldProf['q']!, 2e-3);
      _close('r', pr.r, kGoldProf['r']!);
      _close('d ln SD1', pr.dLnSd1, kGoldProf['d_lnSD1']!);
      _close('d ln SD2', pr.dLnSd2, kGoldProf['d_lnSD2']!);
      expect(hrvReadingLines(pr, o).length, greaterThanOrEqualTo(4));
    });
  });

  group('riferimento Voss 2015 e classe della FC', () {
    test('indici e posizione', () {
      kGoldTonVoss.forEach((k, v) {
        final idx = hrvVossIndices(t.rr);
        _close('voss $k', idx[k] ?? double.nan, v);
      });
      final (v, why) = hrvVossReference(t, 'M', 52);
      expect(why, null);
      expect(v!.decade, '45–54');
      expect(v.n, 235);
      for (final (k, val, pos) in kGoldVossRows) {
        final r = v.righe.firstWhere((x) => x.key == k);
        _close('voss riga $k', r.valore, val);
        expect(r.posizione, pos, reason: k);
      }
    });
    test('non applicabile', () {
      expect(hrvVossReference(t, 'M', 20).$1, null);
      expect(hrvVossReference(t, null, 52).$1, null);
      expect(hrvVossReference(p, 'M', 52).$1, null); // fasico di 141 s
    });
    test('classe FC a riposo', () {
      final c = hrvClasseFcRiposo(t.m['FC_mediana']!, 'M', 52)!;
      expect('${c.classe}|${c.fascia}', '${kGoldFc[0]}|${kGoldFc[1]}');
      expect(hrvClasseFcRiposo(70, 'F', 60), null); // donne oltre 55 anni: nessuna classe
      expect(hrvClasseFcRiposo(70, null, 40), null);
      expect(hrvClasseFcRiposo(50, 'M', 52)!.classe.startsWith('sotto il campo tabellato'), true);
      expect(hrvClasseFcRiposo(90, 'M', 52)!.classe, 'Critico (IHR)');
    });
  });

  group('importazione degli zip di letture RR', () {
    test('zip compresso, con cartella e file di descrizione', () {
      final r = hrvReadExport(base64Decode(_zipDeflate));
      expect(r.length, 2); // il file !About è ignorato
      expect(r.first.name, '2026-12-01 08-00-00.txt'); // ordinate per ora di inizio
      expect(r.first.start, DateTime(2026, 12, 1, 8, 0, 0));
      expect(r.first.beats, 60);
      expect(r.last.beats, 120);
      expect(r.first.rr.first, 900.0);
      expect(r.last.rr[1], 837.0);
      expect(r.last.rr.fold<double>(0, (a, b) => a + b), 101340.0);
      expect(r.first.rr.fold<double>(0, (a, b) => a + b), 56040.0);
    });
    test('zip non compresso e file singolo', () {
      final s = hrvReadExport(base64Decode(_zipStored));
      expect(s.single.beats, 30);
      expect(s.single.start, DateTime(2026, 12, 2, 7, 0, 0));
      final one = hrvReadExport(Uint8List.fromList(utf8.encode('800\n810\r\n\n790\n')), fileName: '2026-12-03 09-30-00.txt');
      expect(one.single.rr, [800.0, 810.0, 790.0]);
      expect(one.single.start, DateTime(2026, 12, 3, 9, 30, 0));
    });
    test('righe non valide: nan, infinito, zero e negativi respingono il file', () {
      for (final bad in ['nan', 'Infinity', '0', '-800']) {
        expect(hrvParseRr('800\n$bad\n810'), isNull, reason: bad);
      }
    });
    test('file non valido', () {
      expect(() => hrvReadExport(Uint8List.fromList(utf8.encode('non sono RR'))), throwsA(isA<HrvImportException>()));
      expect(() => hrvReadExport(Uint8List.fromList([0x50, 0x4B, 1, 2, 3, 4, 5])), throwsA(isA<HrvImportException>()));
    });
    test('proposta tonico-fasico', () {
      HrvReading mk(int sec, DateTime d) => HrvReading('x', d, List<double>.filled(sec, 1000.0));
      final t0 = mk(300, DateTime(2026, 12, 1, 8)), f0 = mk(120, DateTime(2026, 12, 1, 8, 7));
      expect(hrvProposePair([t0, f0]) != null, true);
      expect(hrvProposePair([t0]), null);
      expect(hrvProposePair([mk(120, DateTime(2026, 12, 1, 8)), f0]), null); // durata non da tonico
    });
  });

  group('storico delle letture', () {
    test('punto veloce uguale all\'analisi completa', () {
      final r = HrvReading('x', DateTime(2026, 12, 1, 8), kGoldTonRr.toList());
      final q = hrvQuickPoint(r)!;
      _close('ln RMSSD', q.lnRmssd, t.m['lnRMSSD']!);
      _close('RMSSD', q.rmssd, t.m['RMSSD']!);
      _close('SDNN', q.sdnn, t.m['SDNN']!);
      _close('FC mediana', q.fc, t.m['FC_mediana']!);
      expect(hrvQuickPoint(HrvReading('x', null, kGoldTonRr.toList())), null); // senza ora di inizio
      expect(hrvQuickPoint(HrvReading('x', DateTime(2026, 12, 1), kGoldFasRr.toList())), null); // sotto 270 s
      final back = HrvPoint.fromJson(q.toJson());
      expect(back.start, q.start);
      _close('json', back.lnRmssd, q.lnRmssd, 1e-12);
    });
    test('unione senza doppioni e media a 7 giorni', () {
      HrvPoint pt(int day, double l) => HrvPoint(DateTime(2026, 12, day, 8), 300, l, 40, 60, 50);
      final a = [pt(1, 3.0), pt(2, 3.2), pt(4, 3.4)];
      final m = hrvMergePoints(a, [pt(4, 3.4), pt(9, 3.0), pt(3, 3.1)]);
      expect(m.length, 5);
      expect(m.first.start, DateTime(2026, 12, 1, 8));
      final r = hrvRolling(m, (q) => q.lnRmssd);
      // la prima media possibile è al 3 dicembre (3 letture); al 9 dicembre restano 4, 9: finestra (2/12 08:00, 9/12 08:00]
      expect(r.first.t, DateTime(2026, 12, 3, 8));
      expect(r.first.n, 3);
      _close('media 3/12', r.first.mean, (3.0 + 3.2 + 3.1) / 3);
      expect(r.last.t, DateTime(2026, 12, 9, 8));
      expect(r.last.n, 3); // 3, 4, 9 dicembre; la lettura del 2/12 alle 08:00 è fuori (finestra aperta a sinistra)
      _close('media 9/12', r.last.mean, (3.1 + 3.4 + 3.0) / 3);
      expect(hrvRolling([pt(1, 3.0), pt(2, 3.0)], (q) => q.lnRmssd), isEmpty);
    });
  });

  group('spettrogramma e densità', () {
    test('spettrogramma come scipy.signal.spectrogram', () {
      for (final e in [('ton', kGoldTonRr), ('fas', kGoldFasRr)]) {
        final r = analyzeHrv(e.$2)!;
        final nper = ((r.durata / 2 < 60 ? r.durata / 2 : 60) * kHrvFs).toInt();
        final sp = hrvSpectrogram(r.x, kHrvFs, nper, (nper * 0.9).toInt());
        final g = kGoldSpecgram[e.$1]!;
        var sum = 0.0, mx = 0.0;
        for (final row in sp.s) {
          for (final v in row) {
            sum += v;
            if (v > mx) mx = v;
          }
        }
        expect(nper.toDouble(), g['nper']);
        expect(sp.f.length.toDouble(), g['nf']);
        expect(sp.t.length.toDouble(), g['nt']);
        _close('${e.$1} somma', sum, g['sum']!);
        _close('${e.$1} max', mx, g['max']!);
        _close('${e.$1} e00', sp.s[0][0], g['e00']!);
        _close('${e.$1} e5_3', sp.s[5][3], g['e5_3']!);
        _close('${e.$1} ultimo', sp.s.last.last, g['elast']!);
      }
    });
    test('KDE come scipy.stats.gaussian_kde', () {
      final rr = kGoldTonRr;
      final lo = rr.reduce((a, b) => a < b ? a : b) - 40, hi = rr.reduce((a, b) => a > b ? a : b) + 40;
      final xs = [for (var i = 0; i < 5; i++) lo + (hi - lo) * i / 4];
      final k1 = hrvKde1(rr.sublist(0, rr.length - 1), xs);
      _close('kde1 [0]', k1[0], 2.715525335613749e-07);
      _close('kde1 [2]', k1[2], 0.014109965280055049);
      final z = hrvKde2(rr.sublist(0, rr.length - 1), rr.sublist(1), lo, hi, 7);
      var s = 0.0;
      for (final row in z) {
        for (final v in row) {
          s += v;
        }
      }
      _close('kde2 [3][3]', z[3][3], 0.00021628513631195164);
      _close('kde2 somma', s, 0.00021632648477594302);
    });
  });

  group('sessioni multiple', () {
    HrvReading rd(String name, DateTime? st, int beats) => HrvReading(name, st, List<double>.filled(beats, 1000));
    test('hrvFindPairs abbina tonico e fasico e lascia i tonici soli', () {
      final all = [
        rd('a', DateTime(2026, 12, 1, 8, 0, 0), 300),
        rd('b', DateTime(2026, 12, 1, 8, 7, 0), 70),
        rd('c', DateTime(2026, 12, 2, 8, 0, 0), 300),
        rd('d', DateTime(2026, 12, 2, 8, 30, 0), 120),
        rd('e', DateTime(2026, 12, 3, 8, 0, 0), 300),
        rd('f', DateTime(2026, 12, 3, 8, 6, 0), 40),
        rd('g', DateTime(2026, 12, 4, 8, 0, 0), 300),
        rd('h', DateTime(2026, 12, 4, 8, 5, 30), 90),
      ];
      final p = hrvFindPairs(all);
      expect(p.length, 4);
      expect(p[0].ton!.name, 'a');
      expect(p[0].fas!.name, 'b');
      expect(p[1].ton!.name, 'c');
      expect(p[1].fas == null, true); // il fasico parte 30 minuti dopo: non è abbinato
      expect(p[2].ton!.name, 'e');
      expect(p[2].fas == null, true); // fasico troppo corto
      expect(p[3].fas!.name, 'h');
    });
    test('hrvMergePairs sostituisce la stessa sessione e ordina', () {
      final a = HrvPair(rd('a', DateTime(2026, 12, 1, 8), 300), null);
      final b = HrvPair(rd('b', DateTime(2026, 12, 2, 8), 300), null);
      final a2 = HrvPair(rd('a', DateTime(2026, 12, 1, 8), 300), null);
      final m = hrvMergePairs([b], [a, a2]);
      expect(m.length, 2);
      expect(m[0].ton!.name, 'a');
      expect(m[1].ton!.name, 'b');
    });
  });
}
