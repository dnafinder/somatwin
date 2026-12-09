/// Dati della compilazione, iniettati dal workflow con --dart-define.
/// In locale (senza define) restano vuoti.
library;

const String kBuildNumero = String.fromEnvironment('BUILD_NUMBER');
const String kBuildCommit = String.fromEnvironment('BUILD_SHA');
const String kBuildData = String.fromEnvironment('BUILD_DATE');

/// "09/12/2026 10:00" da una data ISO 8601 (la compilazione e' in UTC). Con [locale] falso
/// resta in UTC e aggiunge " UTC". Stringa vuota se la data manca o non si legge.
String dataCompilazione(String iso, {bool locale = true}) {
  final d = DateTime.tryParse(iso);
  if (d == null) return '';
  final x = locale ? d.toLocal() : d.toUtc();
  String z(int v) => v.toString().padLeft(2, '0');
  final s = '${z(x.day)}/${z(x.month)}/${x.year} ${z(x.hour)}:${z(x.minute)}';
  return locale ? s : '$s UTC';
}

/// Primi sette caratteri dell'identificativo del commit; vuoto se manca.
String commitBreve(String sha) => sha.length <= 7 ? sha : sha.substring(0, 7);
