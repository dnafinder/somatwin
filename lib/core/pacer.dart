/// Pacer del respiro: 5 secondi di inspirazione e 5 di espirazione (6 atti al
/// minuto, 0,1 Hz), il ritmo del test fasico.
library;

import 'dart:math' as math;

const double kPacerInS = 5;
const double kPacerOutS = 5;

/// Atti al minuto del pacer.
double get kPacerAtti => 60 / (kPacerInS + kPacerOutS);

/// Riempimento del polmone (0 vuoto, 1 pieno) al tempo [t] in secondi: sale con
/// andamento a coseno durante l'inspirazione e scende durante l'espirazione.
double pacerLivello(double t, {double inS = kPacerInS, double outS = kPacerOutS}) {
  final c = inS + outS;
  var u = t % c;
  if (u < 0) u += c;
  if (u < inS) return 0.5 - 0.5 * math.cos(math.pi * u / inS);
  return 0.5 + 0.5 * math.cos(math.pi * (u - inS) / outS);
}

/// true durante l'inspirazione.
bool pacerInspira(double t, {double inS = kPacerInS, double outS = kPacerOutS}) {
  final c = inS + outS;
  var u = t % c;
  if (u < 0) u += c;
  return u < inS;
}

/// Il respiro misurato e' in linea con quello guidato se dista al piu' 1 atto al minuto.
bool respiroInLinea(double? atti) => atti != null && (atti - kPacerAtti).abs() <= 1.0;
