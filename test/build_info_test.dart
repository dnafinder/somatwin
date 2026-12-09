import 'package:digital_twin/build_info.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('build_info', () {
    test('data di compilazione in UTC', () {
      expect(dataCompilazione('2026-12-09T09:00:14Z', locale: false), '09/12/2026 09:00 UTC');
      expect(dataCompilazione('2026-01-05T23:07:59Z', locale: false), '05/01/2026 23:07 UTC');
    });
    test('data mancante o illeggibile', () {
      expect(dataCompilazione(''), '');
      expect(dataCompilazione('boh'), '');
    });
    test('data locale ha il formato gg/mm/aaaa hh:mm', () {
      expect(RegExp(r'^\d{2}/\d{2}/\d{4} \d{2}:\d{2}$').hasMatch(dataCompilazione('2026-12-09T09:00:14Z')), true);
    });
    test('commit breve', () {
      expect(commitBreve('5d5ba28d1bd37d643a78b603db1768f178705fe4'), '5d5ba28');
      expect(commitBreve('abc'), 'abc');
      expect(commitBreve(''), '');
    });
  });
}
