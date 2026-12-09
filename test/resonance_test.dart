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
  });
}
