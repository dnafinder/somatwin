/// Soglie del consenso internazionale sull'ECG negli atleti (Drezner, Sharma e
/// altri, Br J Sports Med 2017;51:704-731; stesso documento di Sharma et al.,
/// J Am Coll Cardiol 2017;69:1057-1075).
///
/// Sono limiti oltre i quali si consiglia una valutazione, scritti per l'ECG a
/// 12 derivazioni: applicati a una derivazione sola sono un'indicazione, non
/// un giudizio. Non sono intervalli di normalita' della popolazione.
library;

class EcgRif {
  /// Soglia in parole, da mostrare sotto il valore.
  final String soglia;

  /// Non nullo se il valore e' oltre la soglia.
  final String? avviso;
  const EcgRif(this.soglia, this.avviso);

  bool get fuori => avviso != null;
}

const String kEcgRifFonte =
    'Soglie dal consenso internazionale sull\'ECG negli atleti (Drezner, Sharma e altri, Br J Sports Med 2017;51:704). '
    'Valgono per l\'ECG a 12 derivazioni: qui sono applicate a una derivazione sola, quindi sono un\'indicazione e non un giudizio.';

/// PR: oltre 200 ms e' un blocco di primo grado, di solito benigno negli atleti;
/// da 400 ms in su va valutato. Sotto 120 ms conta solo con l'onda delta.
EcgRif? ecgRifPr(double? ms) {
  if (ms == null || ms.isNaN) return null;
  const s = '120–200 ms; oltre 200 PR lungo; da 400 ms da valutare';
  if (ms >= 400) return const EcgRif(s, 'Da 400 ms: va valutato.');
  if (ms > 200) return const EcgRif(s, 'Oltre 200 ms: PR lungo, spesso benigno negli atleti.');
  if (ms < 120) return const EcgRif(s, 'Sotto 120 ms: da sola non è valutabile, conta con l\'onda delta.');
  return const EcgRif(s, null);
}

/// QRS: da 140 ms in su il consenso parla di ritardo di conduzione marcato.
EcgRif? ecgRifQrs(double? ms) {
  if (ms == null || ms.isNaN) return null;
  const s = 'sotto 140 ms';
  if (ms >= 140) return const EcgRif(s, 'Da 140 ms: ritardo di conduzione marcato, da valutare.');
  return const EcgRif(s, null);
}

/// QTc (Bazett, la formula raccomandata dal consenso): da 470 ms negli uomini e
/// da 480 ms nelle donne va valutato; sotto 320 ms e' corto.
EcgRif? ecgRifQtcB(double? ms, {required bool maschio}) {
  if (ms == null || ms.isNaN) return null;
  final lim = maschio ? 470 : 480;
  final s = 'sotto $lim ms (${maschio ? 'uomini' : 'donne'}); sotto 320 ms è corto';
  if (ms >= lim) return EcgRif(s, 'Da $lim ms: da valutare.');
  if (ms < 320) return EcgRif(s, 'Sotto 320 ms: QT corto.');
  return EcgRif(s, null);
}

/// Punto J: un sottoslivellamento oltre 0,05 mV (50 uV) e' anomalo; un
/// sopraslivellamento da 0,1 mV (100 uV) e' ripolarizzazione precoce, di solito benigna.
EcgRif? ecgRifJ(double? uv) {
  if (uv == null || uv.isNaN) return null;
  const s = 'non sotto −50 µV';
  if (uv < -50) return const EcgRif(s, 'Sotto −50 µV: sottoslivellamento oltre la soglia.');
  if (uv >= 100) return const EcgRif(s, 'Da +100 µV: ripolarizzazione precoce, di solito benigna.');
  return const EcgRif(s, null);
}
