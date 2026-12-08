import 'package:flutter_test/flutter_test.dart';
import 'package:digital_twin/core/ecg_rec.dart';

void main() {
  group('registrazione ECG', () {
    test('si ferma al numero di campioni richiesto', () {
      final r = EcgRec(10);
      r.add(EcgChunk(List.generate(7, (i) => i), List.generate(7, (i) => 100 + i)));
      expect(r.done, false);
      r.add(EcgChunk(List.generate(7, (i) => 7 + i), List.generate(7, (i) => 107 + i)));
      expect(r.n, 10);
      expect(r.done, true);
      expect(r.uv.last, 109);
      r.add(EcgChunk([99], [999]));
      expect(r.n, 10);
    });

    test('durata dai campioni a 130 Hz', () {
      final r = EcgRec(((kEcgSecondi + kEcgMargine) * kEcgFs).round());
      expect((kEcgSecondi * kEcgFs).round(), 39000);
      r.add(EcgChunk(List.filled(130, 0), List.filled(130, 0)));
      expect((r.seconds - 1.0).abs() < 1e-9, true);
    });

    test('blocco con timestamp e valori di lunghezza diversa: usa il minore', () {
      final r = EcgRec(100);
      r.add(EcgChunk([1, 2, 3], [10, 20]));
      expect(r.n, 2);
      expect(r.ts.length, r.uv.length);
    });

    test('segnale saturo negli ultimi campioni', () {
      final r = EcgRec(1000);
      r.add(EcgChunk(List.filled(100, 0), List.filled(100, 19930)));
      expect(r.saturatedShare(50), 1.0);
      r.add(EcgChunk(List.filled(100, 0), List.filled(100, 300)));
      expect(r.saturatedShare(100), 0.0);
      expect((r.saturatedShare(200) - 0.5).abs() < 1e-9, true);
      expect(EcgRec(5).saturatedShare(10), 0.0);
    });

    test('parte solo dopo un tratto pulito: i campioni prima si scartano', () {
      final r = EcgRec(1000, stabileS: 2); // 260 campioni puliti
      r.add(EcgChunk(List.filled(100, 0), List.filled(100, 19930)));
      expect(r.inAttesa, true);
      expect(r.n, 0);
      r.add(EcgChunk(List.filled(200, 0), List.filled(200, 50)));
      expect(r.inAttesa, true);
      expect((r.secondiPuliti - 200 / 130).abs() < 1e-9, true);
      // un campione saturo azzera il conteggio
      r.add(EcgChunk([0], [19930]));
      expect(r.secondiPuliti, 0.0);
      r.add(EcgChunk(List.filled(300, 0), List.generate(300, (i) => 1000 + i)));
      expect(r.inAttesa, false);
      expect(r.n, 40);
      expect(r.uv.first, 1000 + 260);
      expect(r.recenti.length, 601);
    });

    test('saturazione recente anche durante l\'attesa', () {
      final r = EcgRec(1000, stabileS: 10);
      r.add(EcgChunk(List.filled(130, 0), List.filled(130, 19930)));
      expect(r.saturatedShare(130), 1.0);
      expect(r.n, 0);
    });

  });
}
