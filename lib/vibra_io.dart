import 'package:flutter/services.dart';

const MethodChannel _canale = MethodChannel('somatwin/vibra');

/// Vibrazione diretta del motorino (canale nativo nel MainActivity generato dal workflow),
/// con uso "sveglia": non dipende dall'impostazione di sistema "feedback al tocco" come HapticFeedback.
/// Restituisce true se la richiesta e' partita verso il motorino.
Future<bool> vibra([int ms = 150]) async {
  try {
    return await _canale.invokeMethod<bool>('vibra', ms) ?? false;
  } catch (_) {
    // senza canale nativo o senza motorino: niente
    return false;
  }
}

/// Descrizione del telefono e del motorino, per capire perche' non vibra.
Future<String> vibraInfo() async {
  try {
    return await _canale.invokeMethod<String>('info') ?? 'nessuna risposta dal canale nativo';
  } catch (e) {
    return 'canale nativo non raggiungibile: $e';
  }
}
