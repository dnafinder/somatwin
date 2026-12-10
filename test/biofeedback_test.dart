import 'package:digital_twin/core/biofeedback.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('schema biofeedback', () {
    test('respiro semplice a 6 atti/min', () {
      final s = BioSchema.respiro('x', 6);
      expect(s.inS, 5);
      expect(s.outS, 5);
      expect(s.cicloS, 10);
      expect(s.atti, 6);
      expect(s.valido, true);
    });

    test('fasi con le quattro tappe', () {
      const s = BioSchema('box', 4, 4, 4, 4);
      expect(s.fase(0), BioFase.inspira);
      expect(s.fase(3.9), BioFase.inspira);
      expect(s.fase(4), BioFase.trattieniPieno);
      expect(s.fase(8), BioFase.espira);
      expect(s.fase(12), BioFase.trattieniVuoto);
      expect(s.fase(16), BioFase.inspira);
      expect(s.fase(-1), BioFase.trattieniVuoto);
    });

    test('livello fermo nelle trattenute', () {
      const s = BioSchema('box', 4, 4, 4, 4);
      expect(s.livello(0), closeTo(0, 1e-9));
      expect(s.livello(2), closeTo(0.5, 1e-9));
      expect(s.livello(4), closeTo(1, 1e-9));
      expect(s.livello(6), 1);
      expect(s.livello(10), closeTo(0.5, 1e-9));
      expect(s.livello(13), 0);
    });

    test('senza trattenute coincide col vecchio pacer', () {
      final s = BioSchema.respiro('x', 6);
      expect(s.livello(2.5), closeTo(0.5, 1e-9));
      expect(s.livello(7.5), closeTo(0.5, 1e-9));
      expect(s.fase(5), BioFase.espira);
    });

    test('validita', () {
      expect(const BioSchema('', 4, 0, 6, 0).valido, false);
      expect(const BioSchema('a', 0, 0, 6, 0).valido, false);
      expect(const BioSchema('a', 4, -1, 6, 0).valido, false);
      expect(const BioSchema('a', 0.5, 0, 0.5, 0).valido, false);
      expect(const BioSchema('a', 40, 0, 40, 0).valido, false);
      expect(const BioSchema('a', 4, 0, 6, 0).valido, true);
    });

    test('descrizione e salvataggio', () {
      const s = BioSchema('Relax', 4, 0, 6, 0);
      expect(s.descrizione, '4-0-6-0 s · 6.0 atti/min');
      expect(BioSchema.respiro('r', 5.5).descrizione.contains('5.5 atti/min'), true);
      final b = BioSchema.fromJson(s.toJson());
      expect(b.nome, 'Relax');
      expect(b.outS, 6);
    });
    test('predefiniti: tutti validi, nomi unici, tempi attesi', () {
      final nomi = kBioPredefiniti.map((e) => e.nome).toSet();
      expect(nomi.length, kBioPredefiniti.length);
      for (final x in kBioPredefiniti) {
        expect(x.valido, true);
      }
      final box = kBioPredefiniti.firstWhere((e) => e.nome == 'Scarica lo stress (quadrato)');
      expect(box.descrizione, '4-4-4-4 s · 3.8 atti/min');
      final w = kBioPredefiniti.firstWhere((e) => e.nome == 'Attivazione pre-allenamento');
      expect(w.cicloS, 21);
      final d = kBioPredefiniti.firstWhere((e) => e.nome == 'Calma profonda');
      expect(d.cicloS, 14);
    });
    test('forma descrittiva', () {
      expect(const BioSchema('a', 4, 4, 4, 4).forma, 'quadrato, simmetrico');
      expect(const BioSchema('a', 4, 1, 4, 1).forma, 'rettangolare, simmetrico');
      expect(const BioSchema('a', 4, 1, 8, 1).forma, 'rettangolare, asimmetrico');
      expect(const BioSchema('a', 4, 7, 8, 0).forma, 'triangolare, asimmetrico');
      expect(const BioSchema('a', 4, 4, 4, 0).forma, 'triangolare, simmetrico');
      expect(const BioSchema('a', 5, 0, 5, 0).forma, 'a onda, simmetrico');
      expect(const BioSchema('a', 5, 0, 8, 0).forma, 'a onda, asimmetrico');
    });

    test('contatore X/N per tappa', () {
      const f = BioSchema('f', 5, 0, 5, 0);
      expect(f.contatore(0), '1/5');
      expect(f.contatore(0.99), '1/5');
      expect(f.contatore(1.0), '2/5');
      expect(f.contatore(4.99), '5/5');
      expect(f.contatore(5.0), '1/5');
      expect(f.contatore(9.99), '5/5');
      expect(f.contatore(10.0), '1/5');
      expect(f.tappa(7).fase, BioFase.espira);
      const b = BioSchema('b', 4, 1, 8, 1);
      expect(b.contatore(4.2), '1/1');
      expect(b.contatore(5.0), '1/8');
      expect(b.contatore(12.9), '8/8');
      expect(b.contatore(13.5), '1/1');
      const w = BioSchema('w', 4, 7, 8, 0);
      expect(w.contatore(10.5), '7/7');
      expect(w.contatore(11.0), '1/8');
      expect(w.contatore(18.99), '8/8');
      expect(w.contatore(19.0), '1/4');
      const r = BioSchema('r', 4.6, 0, 4.6, 0);
      expect(r.contatore(0), '1/4.6');
      expect(r.contatore(4.5), '5/4.6');
    });

    test('cicliPer: atti completi che coprono la durata', () {
      const f = BioSchema('f', 5, 0, 5, 0); // 10 s
      expect(f.cicliPer(180), 18);
      expect(f.cicliPer(300), 30);
      expect(f.cicliPer(181), 19);
      const w = BioSchema('w', 4, 7, 8, 0); // 19 s
      expect(w.cicliPer(300), 16); // 304 s
      expect(w.cicliPer(300) * w.cicloS, 304);
      expect(w.cicliPer(180), 10); // 190 s
      const b = BioSchema('b', 4, 4, 4, 4); // 16 s
      expect(b.cicliPer(180), 12); // 192 s
      expect(b.cicliPer(192), 12);
      expect(b.cicliPer(193), 13);
      const r = BioSchema('r', 4, 1, 8, 1); // 14 s
      expect(r.cicliPer(900), 65); // 910 s
      for (final x in kBioPredefiniti) {
        for (final d in [180.0, 300.0, 600.0, 900.0]) {
          final n = x.cicliPer(d);
          expect(n * x.cicloS >= d, true);
          expect((n - 1) * x.cicloS < d, true);
        }
      }
    });

    test('4-7-8 presente', () {
      final x = kBioPredefiniti.firstWhere((e) => e.nome == 'Sonno di Weil');
      expect(x.cicloS, 19);
      expect(x.descrizione, '4-7-8-0 s · 3.2 atti/min');
    });
  });
}
