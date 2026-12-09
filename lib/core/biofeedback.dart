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

  /// Atti completi che servono per coprire almeno [durataS] secondi: la sessione finisce a espirazione conclusa.
  int cicliPer(double durataS) => (durataS / cicloS - 1e-9).ceil();

  static String _f(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1).replaceAll('.', ',');

  /// "4-0-6-0 s · 6,0 atti/min".
  String get descrizione =>
      '${_f(inS)}-${_f(pienoS)}-${_f(outS)}-${_f(vuotoS)} s · ${atti.toStringAsFixed(1).replaceAll('.', ',')} atti/min';

  /// Forma dello schema, solo descrittiva: da due tappe "a onda", con tre "triangolare",
  /// con quattro "quadrato" se uguali e "rettangolare" altrimenti. Simmetrico: nel triangolo
  /// le tre tappe uguali; altrimenti inspirazione ed espirazione uguali e le due trattenute pure.
  String get forma {
    final n = [inS, pienoS, outS, vuotoS].where((v) => v > 0).length;
    final base = switch (n) {
      <= 2 => 'a onda',
      3 => 'triangolare',
      _ => (inS == pienoS && inS == outS && inS == vuotoS) ? 'quadrato' : 'rettangolare',
    };
    final v = [inS, pienoS, outS, vuotoS].where((x) => x > 0).toList();
    final sim = n == 3 ? v[0] == v[1] && v[1] == v[2] : inS == outS && pienoS == vuotoS;
    return '$base, ${sim ? 'simmetrico' : 'asimmetrico'}';
  }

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

  /// Tappa corrente al tempo [t]: quale, da quanti secondi dura e quanto dura in tutto.
  ({BioFase fase, double trascorsoS, double durataS}) tappa(double t) {
    final u = _u(t);
    if (u < inS) return (fase: BioFase.inspira, trascorsoS: u, durataS: inS);
    if (u < inS + pienoS) return (fase: BioFase.trattieniPieno, trascorsoS: u - inS, durataS: pienoS);
    if (u < inS + pienoS + outS) {
      return (fase: BioFase.espira, trascorsoS: u - inS - pienoS, durataS: outS);
    }
    return (fase: BioFase.trattieniVuoto, trascorsoS: u - inS - pienoS - outS, durataS: vuotoS);
  }

  /// Contatore "X/N": X è il secondo in corso nella tappa (1, 2, ...), N la durata della tappa.
  /// Con durata non intera N ha una cifra decimale (virgola) e X arriva al primo intero sopra N.
  String contatore(double t) {
    final k = tappa(t);
    final tot = k.durataS.ceil();
    final x = (k.trascorsoS.floor() + 1).clamp(1, tot).toInt();
    final intera = (k.durataS - k.durataS.roundToDouble()).abs() < 1e-9;
    final n = intera ? '${k.durataS.round()}' : k.durataS.toStringAsFixed(1).replaceAll('.', ',');
    return '$x/$n';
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
  BioSchema('Calma profonda', 4, 1, 8, 1),
  BioSchema('Allenta l\'ansia', 4, 0, 7, 0),
  BioSchema('Scarica lo stress (quadrato)', 4, 4, 4, 4),
  BioSchema('Equilibrio', 5, 0, 5, 0),
  BioSchema('Risveglio', 6, 0, 2, 0),
  BioSchema('Concentrazione', 4, 1, 4, 1),
  BioSchema('Attivazione pre-allenamento', 3, 6, 12, 0),
  BioSchema('Recupero post-allenamento', 5, 0, 8, 0),
  BioSchema('Sonno di Weil', 4, 7, 8, 0),
];
