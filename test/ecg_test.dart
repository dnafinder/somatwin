import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:digital_twin/core/ecg.dart';
import 'package:digital_twin/core/ecg_ref.dart';
import 'package:digital_twin/core/pacer.dart';

/// ECG sintetico a 130 Hz: onde gaussiane, ritmo di 60 bpm con modulazione
/// respiratoria a 0,25 Hz (15 atti/min) su RR e su ampiezza di R.
List<int> sintetico({double secondi = 120, bool invertito = false, bool ectopico = false, double fresp = 0.25}) {
  const fs = 130.0;
  final n = (secondi * fs).round();
  final x = List<double>.filled(n, 0);
  double g(double t, double c, double s, double a) => a * math.exp(-0.5 * math.pow((t - c) / s, 2));
  var t = 0.8;
  var nb = 0;
  var seed = 12345;
  double rnd() {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    return seed / 0x7fffffff - 0.5;
  }

  while (t < secondi - 1) {
    final mod = math.sin(2 * math.pi * fresp * t);
    final ar = 1 + 0.1 * mod;
    final i0 = ((t - 0.5) * fs).floor() < 0 ? 0 : ((t - 0.5) * fs).floor();
    final i1 = ((t + 0.7) * fs).ceil() >= n ? n - 1 : ((t + 0.7) * fs).ceil();
    for (var i = i0; i <= i1; i++) {
      final u = i / fs - t;
      x[i] += g(u, -0.16, 0.025, 60) +
          g(u, -0.022, 0.006, -80) +
          g(u, 0, 0.010, 800 * ar) +
          g(u, 0.025, 0.008, -200) +
          g(u, 0.26, 0.045, 250);
    }
    nb++;
    if (ectopico && nb == 40) {
      t += 0.55; // battito prematuro
    } else if (ectopico && nb == 41) {
      t += 1.45; // pausa compensatoria
    } else {
      t += 1.0 + 0.06 * mod;
    }
  }
  return [for (var i = 0; i < n; i++) ((x[i] + 10 * rnd() + 30 * math.sin(2 * math.pi * 0.2 * i / fs)) * (invertito ? -1 : 1)).round()];
}

void main() {
  group('pacer del respiro', () {
    test('livello e fase su un ciclo di 10 s', () {
      expect(kPacerAtti, 6.0);
      expect(pacerLivello(0), 0.0);
      expect((pacerLivello(2.5) - 0.5).abs() < 1e-9, true);
      expect((pacerLivello(5) - 1.0).abs() < 1e-9, true);
      expect((pacerLivello(7.5) - 0.5).abs() < 1e-9, true);
      expect(pacerLivello(10) < 1e-9, true);
      expect((pacerLivello(12.5) - 0.5).abs() < 1e-9, true);
      expect(pacerInspira(0), true);
      expect(pacerInspira(4.99), true);
      expect(pacerInspira(5), false);
      expect(pacerInspira(9.99), false);
      expect(pacerInspira(10), true);
    });
    test('respiro in linea entro 1 atto al minuto', () {
      expect(respiroInLinea(6.0), true);
      expect(respiroInLinea(6.9), true);
      expect(respiroInLinea(5.0), true);
      expect(respiroInLinea(7.2), false);
      expect(respiroInLinea(null), false);
    });
  });

  group('soglie del consenso', () {
    test('PR', () {
      expect(ecgRifPr(160)!.fuori, false);
      expect(ecgRifPr(200)!.fuori, false);
      expect(ecgRifPr(201)!.fuori, true);
      expect(ecgRifPr(399)!.avviso!.contains('PR lungo'), true);
      expect(ecgRifPr(400)!.avviso!.contains('valutato'), true);
      expect(ecgRifPr(119)!.fuori, true);
      expect(ecgRifPr(null) == null, true);
    });
    test('QRS', () {
      expect(ecgRifQrs(139)!.fuori, false);
      expect(ecgRifQrs(140)!.fuori, true);
    });
    test('QTc per sesso', () {
      expect(ecgRifQtcB(469, maschio: true)!.fuori, false);
      expect(ecgRifQtcB(470, maschio: true)!.fuori, true);
      expect(ecgRifQtcB(475, maschio: false)!.fuori, false);
      expect(ecgRifQtcB(480, maschio: false)!.fuori, true);
      expect(ecgRifQtcB(319, maschio: true)!.avviso!.contains('corto'), true);
      expect(ecgRifQtcB(double.nan, maschio: true) == null, true);
    });
    test('punto J', () {
      expect(ecgRifJ(-50)!.fuori, false);
      expect(ecgRifJ(-51)!.fuori, true);
      expect(ecgRifJ(99)!.fuori, false);
      expect(ecgRifJ(100)!.fuori, true);
    });
  });

  group('analisi ECG', () {
    final a = ecgAnalizza(sintetico())!;

    test('frequenza e battiti', () {
      expect((a.fc - 60).abs() < 2, true);
      expect(a.battiti >= 110 && a.battiti <= 120, true);
      expect(a.battitiMedia > 90, true);
    });

    test('respirazione a 15 atti/min dal ritmo e dall\'ampiezza di R', () {
      expect(a.respRr != null && (a.respRr! - 15).abs() < 1.5, true);
      expect(a.respR != null && (a.respR! - 15).abs() < 1.5, true);
    });

    test('intervalli e ampiezze nell\'ordine di grandezza atteso', () {
      expect(a.pr != null && a.pr! > 120 && a.pr! < 220, true);
      expect(a.qrs > 50 && a.qrs < 120, true);
      expect(a.qt != null && a.qt! > 250 && a.qt! < 450, true);
      expect(a.ampR! > 600 && a.ampR! < 900, true);
      expect(a.ampT! > 150 && a.ampT! < 300, true);
      expect(a.ampP! > 30 && a.ampP! < 90, true);
    });

    test('ordine dei punti sul battito medio', () {
      expect(a.iPon! < a.iPpk!, true);
      expect(a.iPpk! < a.iQon!, true);
      expect(a.iQon! < a.iR, true);
      expect(a.iR < a.iJ!, true);
      expect(a.iJ! < a.iTpk!, true);
      expect(a.iTpk! < a.iTend!, true);
    });

    test('variabilita\' coerente con la modulazione', () {
      expect(a.rmssd > 10 && a.rmssd < 100, true);
      expect(a.sdnn > 20 && a.sdnn < 100, true);
    });

    test('J, ST, onde T positive, pNN20 e conteggi', () {
      expect(a.ampJ != null && a.ampJ!.abs() < 80, true);
      expect(a.st60 != null && a.st60!.abs() < 60, true);
      expect(a.tPositive != null && a.tPositive! > 90, true);
      expect(a.pnn20 >= a.pnn50 && a.pnn20 <= 100, true);
      expect(a.atipici, 0);
      expect(a.rrMs.length, a.battiti - 1);
      expect(a.rrMs.every((v) => v > 800 && v < 1250), true);
      expect(a.formaScartati >= 0 && a.formaScartati < 10, true);
    });

    test('battito prematuro: riconosciuto e fuori dalla variabilita\'', () {
      final e = ecgAnalizza(sintetico(ectopico: true))!;
      expect(e.atipici >= 1 && e.atipici <= 4, true);
      expect((e.rmssd - a.rmssd).abs() < 4, true);
      expect((e.sdnn - a.sdnn).abs() < 5, true);
      expect((e.fc - a.fc).abs() < 1, true);
    });

    test('salvataggio e ripristino dell\'analisi', () {
      final j = jsonDecode(jsonEncode(EcgSalvato(DateTime(2026, 12, 8, 20, 5), a, fasico: true).toJson())) as Map<String, dynamic>;
      final b = EcgSalvato.fromJson(j);
      expect(b.fasico, true);
      expect(b.quando, DateTime(2026, 12, 8, 20, 5));
      final r = b.ris;
      expect((r.fc - a.fc).abs() < 1e-9, true);
      expect(r.media.length, a.media.length);
      expect(r.iTend, a.iTend);
      expect(r.pr, a.pr);
      expect(r.qt, a.qt);
      expect(r.tPositive, a.tPositive);
      expect(r.avvisi, a.avvisi);
      expect(r.sovrapposti.length <= 30, true);
      expect(r.sovrapposti.first.length, a.sovrapposti.first.length);
      var d = 0.0;
      for (var i = 0; i < a.media.length; i++) {
        d = math.max(d, (a.media[i] - r.media[i]).abs());
      }
      expect(d <= 0.05 + 1e-9, true);
    });

    test('valori assenti o NaN sopravvivono al salvataggio', () {
      final j = a.toJson();
      j['rmssd'] = null;
      j['pr'] = null;
      j['iPon'] = null;
      final r = EcgAnalisi.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
      expect(r.rmssd.isNaN, true);
      expect(r.pr == null && r.iPon == null, true);
    });

    test('respiro guidato a 6 atti/min riconosciuto con la banda bassa', () {
      final g = ecgAnalizza(sintetico(secondi: 120, fresp: 0.1), guidato: true)!;
      expect(g.respRr != null && (g.respRr! - 6).abs() < 1.0, true);
      expect(g.respR != null && (g.respR! - 6).abs() < 1.0, true);
      expect(respiroInLinea(g.respRr), true);
      final corto = ecgAnalizza(sintetico(secondi: 62, fresp: 0.1), guidato: true)!;
      expect(corto.respRr != null && (corto.respRr! - 6).abs() < 1.5, true);
    });

    test('segnale capovolto: stessa frequenza e stesse ampiezze', () {
      final b = ecgAnalizza(sintetico(invertito: true))!;
      expect((b.fc - a.fc).abs() < 0.5, true);
      expect((b.ampR! - a.ampR!).abs() < 30, true);
    });

    test('registrazione troppo breve o piatta: nessuna analisi', () {
      expect(ecgAnalizza(sintetico(secondi: 15)) == null, true);
      expect(ecgAnalizza(List<int>.filled(130 * 60, 0)) == null, true);
    });
  });
}
