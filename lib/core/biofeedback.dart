/// Schemi di respiro guidato per il biofeedback: inspirazione, trattenuta a polmone
/// pieno, espirazione, trattenuta a polmone vuoto (ognuna puo' durare zero secondi).
library;

import 'dart:math' as math;

enum BioFase { inspira, trattieniPieno, espira, trattieniVuoto }

class BioSchema {
  final String nome;
  final double inS;
  final double pienoS;
  final double outS;
  final double vuotoS;

  const BioSchema(this.nome, this.inS, this.pienoS, this.outS, this.vuotoS);

  /// Respiro senza trattenute a [atti] atti al minuto: inspirazione ed espirazione uguali.
  factory BioSchema.respiro(String nome, double atti) =>
      BioSchema(nome, 30.0 / atti, 0, 30.0 / atti, 0);

  double get cicloS => inS + pienoS + outS + vuotoS;
  double get atti => 60.0 / cicloS;

  /// Inspirazione ed espirazione positive, nessuna durata negativa, ciclo da 2 a 60 s.
  bool get valido =>
      nome.trim().isNotEmpty &&
      inS > 0 &&
      outS > 0 &&
      pienoS >= 0 &&
      vuotoS >= 0 &&
      cicloS >= 2 &&
      cicloS <= 60;

  static String _f(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1).replaceAll('.', ',');

  /// "4-0-6-0 s · 6,0 atti/min".
  String get descrizione =>
      '${_f(inS)}-${_f(pienoS)}-${_f(outS)}-${_f(vuotoS)} s · ${atti.toStringAsFixed(1).replaceAll('.', ',')} atti/min';

  double _u(double t) {
    final c = cicloS;
    var u = t % c;
    if (u < 0) u += c;
    return u;
  }

  BioFase fase(double t) {
    final u = _u(t);
    if (u < inS) return BioFase.inspira;
    if (u < inS + pienoS) return BioFase.trattieniPieno;
    if (u < inS + pienoS + outS) return BioFase.espira;
    return BioFase.trattieniVuoto;
  }

  /// Riempimento del polmone (0 vuoto, 1 pieno) al tempo [t]: coseno in salita e in discesa, fermo durante le trattenute.
  double livello(double t) {
    final u = _u(t);
    if (u < inS) return 0.5 - 0.5 * math.cos(math.pi * u / inS);
    if (u < inS + pienoS) return 1;
    if (u < inS + pienoS + outS) return 0.5 + 0.5 * math.cos(math.pi * (u - inS - pienoS) / outS);
    return 0;
  }

  Map<String, dynamic> toJson() => {'nome': nome, 'in': inS, 'pieno': pienoS, 'out': outS, 'vuoto': vuotoS};

  factory BioSchema.fromJson(Map<String, dynamic> j) => BioSchema(
        j['nome'] as String,
        (j['in'] as num).toDouble(),
        (j['pieno'] as num).toDouble(),
        (j['out'] as num).toDouble(),
        (j['vuoto'] as num).toDouble(),
      );
}

/// Schemi forniti con l'app: inspira-trattieni-espira-trattieni, in secondi.
/// Tempi dalla pagina di aiuto di Elite HRV sui ritmi guidati predefiniti
/// (help.elitehrv.com/article/393), letta l'8/12/2026. Altri si aggiungono dalla scheda Biofeedback.
const List<BioSchema> kBioPredefiniti = [
  BioSchema('Fasico 6 atti/min', 5, 0, 5, 0),
  BioSchema('Deep Calm', 4, 1, 8, 1),
  BioSchema('Ease Anxiety', 4, 0, 7, 0),
  BioSchema('Relieve Stress (Box)', 4, 4, 4, 4),
  BioSchema('Balance', 5, 0, 5, 0),
  BioSchema('Awaken', 6, 0, 2, 0),
  BioSchema('Focus', 4, 1, 4, 1),
  BioSchema('Workout Priming', 3, 6, 12, 0),
  BioSchema('Post Workout Recovery', 5, 0, 8, 0),
];
