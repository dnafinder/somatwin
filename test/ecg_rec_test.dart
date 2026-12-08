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
      final r = EcgRec((kEcgSecondi * kEcgFs).round());
      expect((kEcgSecondi * kEcgFs).round(), 23400);
      r.add(EcgChunk(List.filled(130, 0), List.filled(130, 0)));
      expect((r.seconds - 1.0).abs() < 1e-9, true);
    });

    test('blocco con timestamp e valori di lunghezza diversa: usa il minore', () {
      final r = EcgRec(100);
      r.add(EcgChunk([1, 2, 3], [10, 20]));
      expect(r.n, 2);
      expect(r.ts.length, r.uv.length);
    });

    test('CSV come quello del Logix Pulse', () {
      final r = EcgRec(5);
      r.add(EcgChunk([1000, 2000], [-12, 345]));
      expect(r.toCsv(), 'timestamp_ns,microvolts\n1000,-12\n2000,345\n');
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

    test('nome del file', () {
      expect(ecgFileName(DateTime(2026, 12, 8, 7, 5, 9)), 'ecg_2026-12-08_07-05-09.csv');
    });
  });
}
