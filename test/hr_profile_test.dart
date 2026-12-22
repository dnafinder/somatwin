import 'package:flutter_test/flutter_test.dart';
import 'package:digital_twin/core/hr_profile.dart';

void main() {
  test('profilo standard: frequenza a 8 bit con due RR', () {
    // flag 0x10 = RR presenti; 1024 = 1000 ms, 512 = 500 ms
    final s = hrParseMeasurement([0x10, 60, 0x00, 0x04, 0x00, 0x02])!;
    expect(s.hr, 60);
    expect(s.rr.length, 2);
    expect(s.rr[0], closeTo(1000, 1e-9));
    expect(s.rr[1], closeTo(500, 1e-9));
  });

  test('profilo standard: frequenza a 16 bit, energia spesa saltata, un RR', () {
    final s = hrParseMeasurement([0x19, 0x2C, 0x01, 0x05, 0x00, 0x00, 0x04])!;
    expect(s.hr, 300);
    expect(s.rr, [1000.0]);
  });

  test('profilo standard: senza RR e pacchetto troppo corto', () {
    expect(hrParseMeasurement([0x00, 72])!.rr, isEmpty);
    expect(hrParseMeasurement([0x10]), isNull);
    expect(hrParseMeasurement([0x01, 70]), isNull);
  });

  test('registrazione: si ferma al tempo richiesto', () {
    final r = HrRec(3);
    r.add(const HrSample(60, [1000, 1000, 1000, 1000, 1000]));
    expect(r.rr.length, 3);
    expect(r.done, isTrue);
    expect(r.seconds, closeTo(3, 1e-9));
  });
}
