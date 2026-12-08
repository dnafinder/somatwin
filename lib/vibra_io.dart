import 'package:vibration/vibration.dart';

/// Vibrazione diretta del motorino, che non dipende dall'impostazione
/// di sistema "feedback al tocco" come invece HapticFeedback.
Future<void> vibra([int ms = 150]) async {
  try {
    await Vibration.vibrate(duration: ms);
  } catch (_) {
    // senza motorino o senza permesso: niente
  }
}
