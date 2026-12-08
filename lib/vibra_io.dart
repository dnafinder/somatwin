import 'package:flutter/services.dart';

const MethodChannel _canale = MethodChannel('somatwin/vibra');

/// Vibrazione diretta del motorino (canale nativo nel MainActivity generato dal workflow).
/// Non dipende dall'impostazione di sistema "feedback al tocco" come HapticFeedback.
Future<void> vibra([int ms = 150]) async {
  try {
    await _canale.invokeMethod<void>('vibra', ms);
  } catch (_) {
    // senza motorino o senza canale: niente
  }
}
