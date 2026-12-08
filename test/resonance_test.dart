import 'dart:math' as math;

import 'package:digital_twin/core/ecg.dart';
import 'package:digital_twin/core/resonance.dart';
import 'package:flutter_test/flutter_test.dart';

/// RR sintetici: 5 gradini da 180 s, modulazione sinusoidale del ritmo alla frequenza del
/// respiro guidato, con ampiezza massima al ritmo [centro].
List<double> _rr({double centro = 5.5, double? skipRitmo, int seed = 3}) {
  final rnd = math.Random(seed);
  final out = <double>[];
  var t = 0.0;
  while (t < kRisoTotaleS) {
    final k = (t / kRisoGradinoS).floor().clamp(0, kRisoRitmi.length - 1).toInt();
    final atti = kRisoRitmi[k];
    final f = atti / 60;
    final a = 10 + 60 * math.exp(-math.pow((atti - centro) / 0.9, 2));
    final tt = t - k * kRisoGradinoS;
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
    test('gradino al secondo', () {
      expect(risoGradinoAl(-1), isNull);
      expect(risoGradinoAl(0), 0);
      expect(risoGradinoAl(179.9), 0);
      expect(risoGradinoAl(180), 1);
      expect(risoGradinoAl(899.9), 4);
      expect(risoGradinoAl(900), isNull);
      expect(kRisoTotaleS, 900);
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
    });
  });
}
