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
      expect(s.descrizione, '4-0-6-0 s · 6,0 atti/min');
      expect(BioSchema.respiro('r', 5.5).descrizione.contains('5,5 atti/min'), true);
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
      expect(box.descrizione, '4-4-4-4 s · 3,8 atti/min');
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

    test('4-7-8 presente', () {
      final x = kBioPredefiniti.firstWhere((e) => e.nome == 'Addormentamento 4-7-8');
      expect(x.cicloS, 19);
      expect(x.descrizione, '4-7-8-0 s · 3,2 atti/min');
    });
  });
}
