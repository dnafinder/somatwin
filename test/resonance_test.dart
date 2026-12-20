import 'dart:math' as math;

import 'package:digital_twin/core/ecg.dart';
import 'package:digital_twin/core/resonance.dart';
import 'package:flutter_test/flutter_test.dart';

/// RR sintetici: 5 gradini a cicli interi (circa 180 s), modulazione sinusoidale del ritmo alla frequenza del
/// respiro guidato, con ampiezza massima al ritmo [centro].
List<double> _rr({double centro = 5.5, double? skipRitmo, int seed = 3}) {
  final rnd = math.Random(seed);
  final out = <double>[];
  var t = 0.0;
  while (t < kRisoTotaleS) {
    final k = risoGradinoAl(t) ?? (kRisoRitmi.length - 1);
    final atti = kRisoRitmi[k];
    final f = atti / 60;
    final a = 10 + 60 * math.exp(-math.pow((atti - centro) / 0.9, 2));
    final tt = t - kRisoInizi[k];
    var rr = 900 + a * math.sin(2 * math.pi * f * tt) + (rnd.nextDouble() - 0.5) * 8;
    if (skipRitmo == atti) {
      // non segue il pacer: respira a 12 atti/min
      rr = 900 + 40 * math.sin(2 * math.pi * 0.2 * tt) + (rnd.nextDouble() - 0.5) * 8;
    }
    out.add(rr);
    t += rr / 1000;
  }
  return out;
}

void main() {
  group('risonanza', () {
    test('cicli interi per gradino', () {
      expect(risoCicli(6.5), 20);
      expect(risoCicli(6.0), 18);
      expect(risoCicli(5.5), 17);
      expect(risoCicli(5.0), 15);
      expect(risoCicli(4.5), 14);
      expect(risoDurataGradinoS(6.0), closeTo(180, 1e-9));
      expect(risoDurataGradinoS(5.0), closeTo(180, 1e-9));
      expect(risoDurataGradinoS(6.5), closeTo(184.615, 0.001));
      expect(risoDurataGradinoS(5.5), closeTo(185.4545, 0.001));
      expect(risoDurataGradinoS(4.5), closeTo(186.6667, 0.001));
      for (final r in kRisoRitmi) {
        final d = risoDurataGradinoS(r);
        expect(d >= 180, true);
        expect(d < 180 + 60 / r, true);
        // la durata e' un multiplo esatto del ciclo: il gradino finisce a espirazione completata
        expect(d / (60 / r), closeTo((d / (60 / r)).roundToDouble(), 1e-9));
      }
    });

    test('inizi dei gradini e durata totale', () {
      expect(kRisoInizi.length, 6);
      expect(kRisoInizi.first, 0);
      expect(kRisoInizi[1], closeTo(184.615, 0.001));
      expect(kRisoInizi[2], closeTo(364.615, 0.001));
      expect(kRisoInizi[3], closeTo(550.070, 0.001));
      expect(kRisoInizi[4], closeTo(730.070, 0.001));
      expect(kRisoTotaleS, closeTo(916.737, 0.001));
    });

    test('gradino al secondo', () {
      expect(risoGradinoAl(-1), isNull);
      expect(risoGradinoAl(0), 0);
      expect(risoGradinoAl(184.6), 0);
      expect(risoGradinoAl(184.7), 1);
      expect(risoGradinoAl(364.6), 1);
      expect(risoGradinoAl(364.7), 2);
      expect(risoGradinoAl(730.0), 3);
      expect(risoGradinoAl(730.2), 4);
      expect(risoGradinoAl(916.7), 4);
      expect(risoGradinoAl(916.8), isNull);
    });

    test('mezzo ciclo del pacer', () {
      expect(risoMezzoCicloS(6), 5);
      expect(risoMezzoCicloS(6.5), closeTo(4.615, 0.001));
      expect(risoMezzoCicloS(4.5), closeTo(6.667, 0.001));
    });

    test('trova il ritmo di risonanza costruito a 5,5', () {
      final e = risoAnalizza(_rr(centro: 5.5))!;
      expect(e.gradini.length, 5);
      expect(e.gradini.where((g) => g.valido).length, 5);
      expect(e.migliore, 5.5);
      expect(e.aEstremo, false);
    });

    test('trova la risonanza a 6,5 e la segnala come estremo', () {
      final e = risoAnalizza(_rr(centro: 6.5))!;
      expect(e.migliore, 6.5);
      expect(e.aEstremo, true);
    });

    test('trova la risonanza a 4,5', () {
      final e = risoAnalizza(_rr(centro: 4.5))!;
      expect(e.migliore, 4.5);
    });

    test('un gradino in cui non segue il pacer e\' escluso', () {
      final e = risoAnalizza(_rr(centro: 5.5, skipRitmo: 5.5))!;
      final g = e.gradini[2];
      expect(g.atti, 5.5);
      expect(g.inLinea, false);
      expect(g.valido, false);
      expect(e.migliore, isNot(5.5));
    });

    test('troppo corto: niente', () {
      expect(risoAnalizza([for (var i = 0; i < 100; i++) 900.0]), isNull);
    });

    test('salvataggio e lettura', () {
      final e = risoAnalizza(_rr())!;
      final j = e.toJson();
      final b = RisoEsito.fromJson(j);
      expect(b.migliore, e.migliore);
      expect(b.gradini.length, 5);
      expect(b.gradini[2].atti, 5.5);
      expect(b.gradini[2].lf, closeTo(e.gradini[2].lf!, 0.1));
      expect(b.inizi.length, 6);
      expect(b.inizi[3], closeTo(e.inizi[3], 0.01));
    });

    test('seduta salvata prima dei cicli interi: gradini da 180 s', () {
      final j = risoAnalizza(_rr())!.toJson()..remove('inizi');
      final b = RisoEsito.fromJson(j);
      expect(b.inizi, [0, 180, 360, 540, 720, 900]);
    });

    test('i confini del gradino cadono su un ciclo intero', () {
      final e = risoAnalizza(_rr())!;
      for (var k = 0; k < 5; k++) {
        final d = e.inizi[k + 1] - e.inizi[k];
        final c = d / (60 / kRisoRitmi[k]);
        expect(c, closeTo(c.roundToDouble(), 1e-6));
      }
    });

    test('tratti: uno per gradino, senza i primi 50 s', () {
      final rr = _rr();
      final e = risoAnalizza(rr)!;
      final tratti = risoTratti(rr, e.inizi);
      expect(tratti.length, 5);
      for (var k = 0; k < 5; k++) {
        final dur = tratti[k].fold<double>(0, (a, b) => a + b) / 1000;
        final attesa = e.inizi[k + 1] - e.inizi[k] - kRisoScartoS;
        // il tratto copre la durata attesa a meno di un intervallo RR
        expect((dur - attesa).abs() < 1.5, true, reason: 'gradino $k: $dur contro $attesa');
      }
      // senza scarto i tratti coprono tutta la registrazione utile
      final interi = risoTratti(rr, e.inizi, scartoS: 0);
      final tot = interi.fold<double>(0, (a, b) => a + b.fold<double>(0, (x, y) => x + y)) / 1000;
      expect((tot - kRisoTotaleS).abs() < 1.5, true);
    });

    test('dettaglio: la potenza al pacer e la SDNN sono massime al gradino della risonanza', () {
      final rr = _rr(centro: 5.5);
      final e = risoAnalizza(rr)!;
      final d = risoDettaglio(rr, e);
      expect(d.length, 5);
      for (var k = 0; k < 5; k++) {
        expect(d[k].atti, kRisoRitmi[k]);
        expect(d[k].valido, true);
        expect(d[k].inLinea, true);
        expect(d[k].rmssd, isNotNull);
        expect(d[k].sdnn, isNotNull);
        expect(d[k].potPacer! > 0, true);
        expect(d[k].quotaPacer! > 0 && d[k].quotaPacer! <= 100, true);
      }
      int argmax(double Function(RisoDettaglio) f) {
        var b = 0;
        for (var k = 1; k < d.length; k++) {
          if (f(d[k]) > f(d[b])) b = k;
        }
        return b;
      }

      expect(argmax((x) => x.potPacer!), 2);
      expect(argmax((x) => x.sdnn!), 2);
    });

    test('dettaglio: spettro fino a 0,25 Hz, con il picco al ritmo guidato', () {
      final rr = _rr(centro: 5.5);
      final e = risoAnalizza(rr)!;
      final d = risoDettaglio(rr, e);
      for (var k = 0; k < 5; k++) {
        final x = d[k];
        expect(x.f.length, x.p.length);
        expect(x.f.length > 10, true);
        expect(x.f.last <= 0.25, true);
        var imax = 0;
        for (var i = 1; i < x.p.length; i++) {
          if (x.p[i] > x.p[imax]) imax = i;
        }
        // risoluzione circa 0,008 Hz: il picco sta entro un passo dalla frequenza guidata
        expect((x.f[imax] - kRisoRitmi[k] / 60).abs() <= 0.0085, true, reason: 'gradino $k: picco a ${x.f[imax]}');
      }
    });

    test('dettaglio: un gradino fuori dal pacer resta, segnato come tale', () {
      final rr = _rr(centro: 5.5, skipRitmo: 5.5);
      final e = risoAnalizza(rr)!;
      final d = risoDettaglio(rr, e);
      expect(d[2].inLinea, false);
      expect(d[2].valido, true);
      // respira a 0,2 Hz: nella banda del pacer (0,092 Hz) c'e' poca potenza
      expect(d[2].quotaPacer! < d[1].quotaPacer!, true);
    });

    test('dettaglio: registrazione corta o gradino senza dati', () {
      final rr = _rr();
      final e = risoAnalizza(rr)!;
      // solo i primi due gradini e un poco: gli altri non hanno dati
      var t = 0.0;
      var n = 0;
      while (n < rr.length && t < e.inizi[2] + 10) {
        t += rr[n] / 1000;
        n++;
      }
      final d = risoDettaglio(rr.sublist(0, n), e);
      expect(d.length, 5);
      expect(d[0].valido, true);
      expect(d[1].valido, true);
      expect(d[3].valido, false);
      expect(d[3].rmssd, isNull);
      expect(d[3].f, isEmpty);
      expect(d[3].rr, isEmpty);
      expect(d[3].sd1, isNull);
    });

    test('dettaglio: RR del tratto e assi di Poincare coerenti con RMSSD', () {
      final rr = _rr(centro: 5.5);
      final e = risoAnalizza(rr)!;
      final d = risoDettaglio(rr, e);
      for (var k = 0; k < 5; k++) {
        final x = d[k];
        expect(x.rr.length > 100, true);
        expect(x.sd1, isNotNull);
        expect(x.sd2, isNotNull);
        // SD1 = RMSSD / radice di 2 quando la media delle differenze e' nulla
        expect(x.sd1!, closeTo(x.rmssd! / math.sqrt2, x.rmssd! * 0.03));
        expect(x.sd2! > x.sd1!, true, reason: 'gradino $k: con oscillazione lenta SD2 supera SD1');
      }
    });

    test('spettrogramma: la banda piu\' intensa segue il ritmo del pacer', () {
      final rr = _rr(centro: 5.5);
      final e = risoAnalizza(rr)!;
      final g = risoSpettrogramma(rr)!;
      final sg = g.sg;
      expect(sg.t.length > 50, true);
      expect(g.t0 >= 0 && g.t0 < 5, true);
      var controllate = 0;
      for (var k = 0; k < 5; k++) {
        final f0 = kRisoRitmi[k] / 60;
        for (var j = 0; j < sg.t.length; j++) {
          final tc = g.t0 + sg.t[j];
          // finestra di 64 s tutta dentro il gradino (con 3 s di margine)
          if (tc < e.inizi[k] + 35 || tc > e.inizi[k + 1] - 35) continue;
          var im = 0;
          for (var i = 0; i < sg.f.length; i++) {
            if (sg.f[i] < 0.04) continue;
            if (sg.f[im] < 0.04 || sg.s[i][j] > sg.s[im][j]) im = i;
          }
          expect((sg.f[im] - f0).abs() <= 0.0165, true, reason: 'gradino $k t=$tc picco a ${sg.f[im]} contro $f0');
          controllate++;
        }
      }
      expect(controllate > 20, true);
    });

    test('spettrogramma: registrazione troppo corta', () {
      expect(risoSpettrogramma([for (var i = 0; i < 100; i++) 900.0]), isNull);
    });

    test('incertezza: il ritmo della risonanza ha la probabilita piu alta ed e compatibile', () {
      final rr = _rr(centro: 5.5);
      final u = risoIncertezza(risoDettaglio(rr, risoAnalizza(rr)!))!;
      expect(u.atti.length >= 3, true);
      expect(u.pMax.fold<double>(0, (a, b) => a + b), closeTo(1, 1e-9));
      final i = u.atti.indexOf(5.5);
      expect(i >= 0, true);
      expect(u.pMax[i] > 0.9, true);
      expect(u.compatibili.contains(5.5), true);
      for (var k = 0; k < u.atti.length; k++) {
        expect(u.ampLo[k] <= u.ampMedia[k] && u.ampMedia[k] <= u.ampHi[k], true);
        expect(u.cicli[k] >= 4, true);
      }
    });

    test('incertezza: senza almeno tre gradini utilizzabili non si stima', () {
      final rr = _rr(centro: 5.5, skipRitmo: 5.5);
      final d = risoDettaglio(rr, risoAnalizza(rr)!);
      final cinque = risoIncertezza(d);
      expect(cinque == null || cinque.atti.length <= 4, true);
      expect(risoIncertezza(d.sublist(0, 2)), isNull);
    });

    test('confronto: intersezione con poche sedute, ricampionamento delle sedute da otto', () {
      final sedute = <RisoIncertezza?>[
        for (var s = 1; s <= 8; s++) () {
          final rr = _rr(centro: 5.5, seed: s);
          return risoIncertezza(risoDettaglio(rr, risoAnalizza(rr)!));
        }()
      ];
      final poche = risoConfronta(sedute.sublist(0, 3));
      expect(poche.sedute, 3);
      expect(poche.compatibili, isNull);
      expect(poche.migliore, isNull);
      expect(poche.comuni.contains(5.5), true);
      final tutte = risoConfronta(sedute);
      expect(tutte.seduteComplete, 8);
      expect(tutte.migliore, 5.5);
      expect(tutte.compatibili!.contains(5.5), true);
      expect(tutte.compatibili!.length < 5, true);
      expect(risoConfronta([null, null]).sedute, 0);
    });
  });
}
