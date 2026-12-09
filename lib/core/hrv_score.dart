// Punteggio HRV 0-100: posizione dell'RMSSD tra il 2° e il 98° percentile di riferimento, su scala logaritmica.
// Riferimento: Tegegne BS, Man T, van Roon AM, Snieder H, Riese H. Eur J Prev Cardiol 2020;27(19):2191-2194,
// doi:10.1177/2047487319872567 (Tabella 1, RMSSD non corretto, ECG a riposo di 10 s, coorte Lifelines).
import 'dart:math' as math;

const String kTegegneFonte =
    'Tegegne BS, Man T, van Roon AM, Snieder H, Riese H. Eur J Prev Cardiol 2020;27(19):2191-2194, doi:10.1177/2047487319872567';

const List<String> kTegegneFasce = [
  '15-19', '20-24', '25-29', '30-34', '35-39', '40-44', '45-49', '50-54', '55-59', '60-64', '65-69', '70-74', '75 e oltre',
];

/// Per sesso e fascia d'età: (mediana, 2° percentile, 98° percentile), in ms.
const Map<String, List<(double, double, double)>> kTegegneRmssd = {
  'F': [
    (60.7, 12.4, 225.9), (52.1, 11.3, 205.5), (47.5, 11.5, 180.7), (42.3, 11.5, 161.0), (37.9, 10.8, 141.9),
    (33.9, 9.7, 123.7), (29.2, 8.3, 109.5), (26.6, 7.5, 96.3), (22.5, 6.7, 83.6), (20.5, 5.5, 79.3),
    (17.8, 5.0, 83.0), (18.3, 5.0, 115.8), (16.1, 3.5, 106.2),
  ],
  'M': [
    (59.9, 9.8, 213.2), (47.6, 9.6, 174.0), (42.3, 10.1, 172.7), (36.9, 10.2, 140.8), (32.8, 8.6, 123.8),
    (29.0, 8.1, 105.5), (26.0, 7.1, 95.5), (23.7, 6.7, 87.5), (21.0, 5.5, 89.5), (19.1, 4.8, 86.6),
    (17.7, 4.87, 110.5), (16.0, 4.7, 161.9), (14.9, 3.7, 130.3),
  ],
};

class HrvScore {
  /// Punteggio limitato a 0-100.
  final double punteggio;

  /// Punteggio non limitato: sotto 0 o sopra 100 l'RMSSD è fuori dal 2°-98° percentile.
  final double grezzo;
  final String sesso, fascia;
  final double mediana, p2, p98;
  const HrvScore(this.punteggio, this.grezzo, this.sesso, this.fascia, this.mediana, this.p2, this.p98);
  bool get fuori => grezzo < 0 || grezzo > 100;
}

int? tegegneIndice(int eta) {
  if (eta < 15) return null;
  if (eta >= 75) return kTegegneFasce.length - 1;
  return (eta - 15) ~/ 5;
}

/// 0 = 2° percentile, 100 = 98° percentile della propria fascia di sesso ed età; interpolazione lineare su ln(RMSSD).
HrvScore? hrvScore(double rmssd, String sesso, int eta) {
  final i = tegegneIndice(eta);
  final tab = kTegegneRmssd[sesso];
  if (i == null || tab == null || !(rmssd > 0) || !rmssd.isFinite) return null;
  final (med, p2, p98) = tab[i];
  final g = 100 * (math.log(rmssd) - math.log(p2)) / (math.log(p98) - math.log(p2));
  return HrvScore(g.clamp(0.0, 100.0).toDouble(), g, sesso, kTegegneFasce[i], med, p2, p98);
}

/// Fasce del punteggio: 0-25, 25-50, 50-75, 75-100 (estremo inferiore incluso).
const List<String> kHrvScoreFasce = ['Basso', 'Sotto la media', 'Buono', 'Eccellente'];

int hrvScoreFascia(double punteggio) {
  if (punteggio < 25) return 0;
  if (punteggio < 50) return 1;
  if (punteggio < 75) return 2;
  return 3;
}
