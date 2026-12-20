import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'core/absi_table.dart';
import 'core/biofeedback.dart';
import 'core/cgm.dart';
import 'core/ecg.dart';
import 'core/hrv_history.dart';
import 'core/hrv_import.dart';
import 'core/models.dart';

/// Soggetto del registro: i dati che non cambiano mai.
class Subject {
  final String id;
  final String name;
  final String surname;
  final Sex sex;
  final DateTime birth;

  const Subject({
    required this.id,
    required this.name,
    required this.surname,
    required this.sex,
    required this.birth,
  });

  String get fullName => '$surname $name'.trim();

  Subject copyWith({String? name, String? surname, Sex? sex, DateTime? birth}) => Subject(
        id: id,
        name: name ?? this.name,
        surname: surname ?? this.surname,
        sex: sex ?? this.sex,
        birth: birth ?? this.birth,
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'surname': surname, 'sex': sex.code, 'birth': birth.toIso8601String()};

  factory Subject.fromJson(Map<String, dynamic> j) => Subject(
        id: j['id'] as String,
        name: j['name'] as String,
        surname: j['surname'] as String,
        sex: (j['sex'] as num).toInt() == 0 ? Sex.male : Sex.female,
        birth: DateTime.parse(j['birth'] as String),
      );
}

/// Una misura, associata a un soggetto.
class Record {
  final String id;
  final String subjectId;
  final Measurements m;
  final Anamnesis an;

  const Record(this.id, this.m, this.an, {this.subjectId = ''});

  Record withSubject(String sid) => Record(id, m, an, subjectId: sid);

  Map<String, dynamic> toJson() => {'id': id, 'sid': subjectId, 'm': m.toJson(), 'an': an.toJson()};

  factory Record.fromJson(Map<String, dynamic> j) => Record(
        j['id'] as String,
        Measurements.fromJson(j['m'] as Map<String, dynamic>),
        Anamnesis.fromJson(j['an'] as Map<String, dynamic>),
        subjectId: (j['sid'] as String?) ?? '',
      );
}

/// Contenuto di un file di backup, gia' letto e controllato.
class Backup {
  final List<Subject> subjects;
  final List<Record> records;

  /// Registrazioni per soggetto (HRV, ECG, glicemia) e schemi di biofeedback,
  /// come testo grezzo delle chiavi di SharedPreferences. Mancano nei backup vecchi.
  final Map<String, String> extras;
  const Backup(this.subjects, this.records, [this.extras = const {}]);
}

/// Esito (o anteprima) di un'importazione.
class ImportSummary {
  final int subjectsAdded;
  final int subjectsSkipped;
  final int recordsAdded;
  final int recordsSkipped;
  final int extrasAdded;
  const ImportSummary(this.subjectsAdded, this.subjectsSkipped, this.recordsAdded, this.recordsSkipped,
      [this.extrasAdded = 0]);

  bool get nothingToAdd => subjectsAdded == 0 && recordsAdded == 0 && extrasAdded == 0;
}

/// Registro e storico locali (solo sul dispositivo).
class Storage {
  static const _key = 'records_v1';
  static const _subjectsKey = 'subjects_v1';

  Future<List<Record>> _loadRaw() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List<dynamic>)
        .map((e) => Record.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<Subject>> _loadSubjectsRaw() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_subjectsKey);
    if (raw == null) return [];
    return (jsonDecode(raw) as List<dynamic>)
        .map((e) => Subject.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> _save(List<Record> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(list.map((r) => r.toJson()).toList()));
  }

  Future<void> _saveSubjects(List<Subject> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_subjectsKey, jsonEncode(list.map((s) => s.toJson()).toList()));
  }

  /// Le misure salvate prima del registro non hanno soggetto: ne viene creato
  /// uno per ogni coppia sesso e data di nascita, da rinominare a mano.
  Future<void> _migrate() async {
    final records = await _loadRaw();
    if (records.every((r) => r.subjectId.isNotEmpty)) return;
    final subjects = await _loadSubjectsRaw();
    final byKey = <String, Subject>{};
    var n = subjects.length;
    final out = <Record>[];
    for (final r in records) {
      if (r.subjectId.isNotEmpty) {
        out.add(r);
        continue;
      }
      final k = '${r.m.sex.code}|${r.m.birthDate.toIso8601String()}';
      var s = byKey[k];
      if (s == null) {
        n++;
        s = Subject(
          id: 'old${DateTime.now().microsecondsSinceEpoch}_$n',
          name: '$n',
          surname: 'Soggetto',
          sex: r.m.sex,
          birth: r.m.birthDate,
        );
        byKey[k] = s;
        subjects.add(s);
      }
      out.add(r.withSubject(s.id));
    }
    await _saveSubjects(subjects);
    await _save(out);
  }

  Future<List<Subject>> loadSubjects() async {
    await _migrate();
    final list = await _loadSubjectsRaw();
    list.sort((a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
    return list;
  }

  Future<void> addSubject(Subject s) async {
    final list = await _loadSubjectsRaw();
    list.add(s);
    await _saveSubjects(list);
  }

  /// Modifica un soggetto e allinea sesso e data di nascita delle sue misure.
  Future<void> updateSubject(Subject s) async {
    final list = await _loadSubjectsRaw();
    final i = list.indexWhere((x) => x.id == s.id);
    if (i >= 0) list[i] = s;
    await _saveSubjects(list);
    final records = await _loadRaw();
    final fixed = [
      for (final r in records)
        r.subjectId == s.id
            ? Record(r.id, r.m.withIdentity(s.sex, s.birth), r.an, subjectId: s.id)
            : r,
    ];
    await _save(fixed);
  }

  static String _cgmKey(String subjectId) => 'cgm_v1_$subjectId';

  /// Serie glicemica importata per il soggetto (una sola, l'ultima), oppure null.
  Future<CgmSeries?> loadCgm(String subjectId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cgmKey(subjectId));
    if (raw == null) return null;
    try {
      return CgmSeries.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCgm(String subjectId, CgmSeries s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cgmKey(subjectId), jsonEncode(s.toJson()));
  }

  Future<void> deleteCgm(String subjectId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cgmKey(subjectId));
  }

  static String _hrvKey(String subjectId) => 'hrv_v1_$subjectId';
  static String _hrvPairsKey(String subjectId) => 'hrv_v2_$subjectId';

  static Map<String, dynamic>? _hrvOne(HrvReading? r) => r == null
      ? null
      : {
          'name': r.name,
          'start': r.start?.toIso8601String(),
          'rr': [for (final v in r.rr) v == v.roundToDouble() ? v.toInt() : v],
        };

  static HrvReading? _hrvRead(dynamic j) {
    if (j == null) return null;
    final m = j as Map<String, dynamic>;
    return HrvReading(
      m['name'] as String,
      m['start'] == null ? null : DateTime.parse(m['start'] as String),
      [for (final v in m['rr'] as List) (v as num).toDouble()],
    );
  }

  /// Sessioni HRV salvate per il soggetto (tonico e fasico), dalla più vecchia. Legge anche il formato precedente, con una sola coppia.
  Future<List<HrvPair>> loadHrvPairs(String subjectId) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = prefs.getString(_hrvPairsKey(subjectId));
      if (raw != null) {
        return [
          for (final j in jsonDecode(raw) as List)
            HrvPair(_hrvRead((j as Map<String, dynamic>)['tonico']), _hrvRead(j['fasico'])),
        ];
      }
      final old = prefs.getString(_hrvKey(subjectId));
      if (old != null) {
        final j = jsonDecode(old) as Map<String, dynamic>;
        final p = HrvPair(_hrvRead(j['tonico']), _hrvRead(j['fasico']));
        if (p.ton != null || p.fas != null) return [p];
      }
    } catch (_) {}
    return [];
  }

  Future<void> saveHrvPairs(String subjectId, List<HrvPair> pairs) async {
    final prefs = await SharedPreferences.getInstance();
    if (pairs.isEmpty) {
      await prefs.remove(_hrvPairsKey(subjectId));
    } else {
      await prefs.setString(
          _hrvPairsKey(subjectId), jsonEncode([for (final p in pairs) {'tonico': _hrvOne(p.ton), 'fasico': _hrvOne(p.fas)}]));
    }
    await prefs.remove(_hrvKey(subjectId)); // formato precedente, ormai migrato
  }

  Future<void> deleteHrv(String subjectId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_hrvKey(subjectId));
    await prefs.remove(_hrvPairsKey(subjectId));
    await prefs.remove(_hrvHistKey(subjectId));
  }

  static String _hrvHistKey(String subjectId) => 'hrv_hist_v1_$subjectId';

  /// Storico delle letture HRV (solo misure del dominio del tempo), ordinato per data.
  Future<List<HrvPoint>> loadHrvHistory(String subjectId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_hrvHistKey(subjectId));
    if (raw == null) return [];
    try {
      return [for (final j in jsonDecode(raw) as List) HrvPoint.fromJson(j as Map<String, dynamic>)];
    } catch (_) {
      return [];
    }
  }

  /// Aggiunge punti allo storico HRV riletto dal disco (una scheda aperta potrebbe averne uno vecchio) e lo restituisce.
  Future<List<HrvPoint>> addHrvPoints(String subjectId, List<HrvPoint> add) async {
    final merged = hrvMergePoints(await loadHrvHistory(subjectId), add);
    await saveHrvHistory(subjectId, merged);
    return merged;
  }

  Future<void> saveHrvHistory(String subjectId, List<HrvPoint> pts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_hrvHistKey(subjectId), jsonEncode([for (final p in pts) p.toJson()]));
  }

  static String _ecgKey(String subjectId) => 'ecg_v1_$subjectId';

  /// Schemi di biofeedback aggiunti dall'utente (validi per tutti i soggetti).
  Future<List<BioSchema>> loadBioSchemi() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('bio_schemi_v1');
    if (raw == null) return [];
    final out = <BioSchema>[];
    try {
      for (final j in jsonDecode(raw) as List) {
        try {
          final b = BioSchema.fromJson(j as Map<String, dynamic>);
          if (b.valido) out.add(b);
        } catch (_) {}
      }
    } catch (_) {}
    return out;
  }

  Future<void> saveBioSchemi(List<BioSchema> l) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('bio_schemi_v1', jsonEncode([for (final b in l) b.toJson()]));
  }

  /// Ultima fascia ECG usata (id e nome), per ricollegarla senza cercarla; null se non c'e'.
  Future<({String id, String name})?> loadFascia() async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getStringList('ecg_fascia_v1');
    if (v == null || v.length != 2 || v[0].isEmpty) return null;
    return (id: v[0], name: v[1]);
  }

  Future<void> saveFascia(String id, String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('ecg_fascia_v1', [id, name]);
  }

  Future<void> forgetFascia() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('ecg_fascia_v1');
  }

  /// Analisi ECG salvate per il soggetto, la piu' recente per prima.
  Future<List<EcgSalvato>> loadEcg(String subjectId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_ecgKey(subjectId));
    if (raw == null) return [];
    final out = <EcgSalvato>[];
    try {
      for (final j in jsonDecode(raw) as List) {
        try {
          out.add(EcgSalvato.fromJson(j as Map<String, dynamic>));
        } catch (_) {}
      }
    } catch (_) {}
    out.sort((a, b) => b.quando.compareTo(a.quando));
    return out;
  }

  Future<void> _saveEcg(String subjectId, List<EcgSalvato> list) async {
    final prefs = await SharedPreferences.getInstance();
    if (list.isEmpty) {
      await prefs.remove(_ecgKey(subjectId));
    } else {
      await prefs.setString(_ecgKey(subjectId), jsonEncode([for (final e in list) e.toJson()]));
    }
  }

  Future<void> addEcg(String subjectId, EcgSalvato e) async {
    final list = await loadEcg(subjectId);
    list.add(e);
    await _saveEcg(subjectId, list);
  }

  Future<void> deleteEcg(String subjectId, DateTime quando) async {
    final list = await loadEcg(subjectId);
    list.removeWhere((e) => e.quando == quando);
    await _saveEcg(subjectId, list);
  }

  /// Elimina il soggetto e tutte le sue misure.
  Future<void> deleteSubject(String id) async {
    await deleteCgm(id);
    await deleteHrv(id);
    await _saveEcg(id, []);
    final list = await _loadSubjectsRaw();
    list.removeWhere((s) => s.id == id);
    await _saveSubjects(list);
    final records = await _loadRaw();
    records.removeWhere((r) => r.subjectId == id);
    await _save(records);
  }

  /// Misure di un soggetto, la piu' recente per prima.
  Future<List<Record>> load(String subjectId) async {
    await _migrate();
    final list = (await _loadRaw()).where((r) => r.subjectId == subjectId).toList();
    list.sort((a, b) => b.m.takenOn.compareTo(a.m.takenOn));
    return list;
  }

  /// Numero di misure per soggetto.
  Future<Map<String, int>> counts() async {
    final out = <String, int>{};
    for (final r in await _loadRaw()) {
      out[r.subjectId] = (out[r.subjectId] ?? 0) + 1;
    }
    return out;
  }

  Future<void> add(Record r) async {
    final list = await _loadRaw();
    list.add(r);
    await _save(list);
  }

  /// Sostituisce una misura esistente (correzione di un errore di inserimento).
  Future<void> update(Record r) async {
    final list = await _loadRaw();
    final i = list.indexWhere((x) => x.id == r.id);
    if (i >= 0) {
      list[i] = r;
    } else {
      list.add(r);
    }
    await _save(list);
  }

  Future<void> delete(String id) async {
    final list = await _loadRaw();
    list.removeWhere((r) => r.id == id);
    await _save(list);
  }

  /// Chiavi per soggetto che finiscono nel backup, oltre a misure e soggetti.
  static const _extraPrefixes = ['cgm_v1_', 'hrv_v1_', 'hrv_v2_', 'hrv_hist_v1_', 'ecg_v1_'];
  static const _bioKey = 'bio_schemi_v1';

  /// Tutto il registro, per il backup.
  Future<Backup> loadAll() async {
    await _migrate();
    final subjects = await _loadSubjectsRaw();
    final prefs = await SharedPreferences.getInstance();
    final extras = <String, String>{};
    for (final k in [for (final s in subjects) for (final p in _extraPrefixes) '$p${s.id}', _bioKey]) {
      final v = prefs.getString(k);
      if (v != null) extras[k] = v;
    }
    return Backup(subjects, await _loadRaw(), extras);
  }

  /// Unisce un backup al registro. Si riconosce tutto dall'id: un soggetto o
  /// una misura gia' presenti non vengono toccati, una misura il cui soggetto
  /// non e' ne' nel registro ne' nel file viene saltata. Con [dryRun] calcola
  /// l'esito senza scrivere.
  Future<ImportSummary> importBackup(Backup b, {bool dryRun = false}) async {
    await _migrate();
    final subjects = await _loadSubjectsRaw();
    final records = await _loadRaw();
    final subjectIds = {for (final s in subjects) s.id};
    final recordIds = {for (final r in records) r.id};
    var subjectsAdded = 0, subjectsSkipped = 0, recordsAdded = 0, recordsSkipped = 0;
    for (final s in b.subjects) {
      if (subjectIds.add(s.id)) {
        subjects.add(s);
        subjectsAdded++;
      } else {
        subjectsSkipped++;
      }
    }
    for (final r in b.records) {
      if (!subjectIds.contains(r.subjectId) || !recordIds.add(r.id)) {
        recordsSkipped++;
        continue;
      }
      records.add(r);
      recordsAdded++;
    }
    // Le registrazioni si aggiungono solo dove manca la chiave e il soggetto esiste.
    final prefs = await SharedPreferences.getInstance();
    final extrasNew = {
      for (final e in b.extras.entries)
        if (!prefs.containsKey(e.key) &&
            (e.key == _bioKey || _extraPrefixes.any((p) => e.key.startsWith(p) && subjectIds.contains(e.key.substring(p.length)))))
          e.key: e.value,
    };
    if (!dryRun) {
      await _saveSubjects(subjects);
      await _save(records);
      for (final e in extrasNew.entries) {
        await prefs.setString(e.key, e.value);
      }
    }
    return ImportSummary(subjectsAdded, subjectsSkipped, recordsAdded, recordsSkipped, extrasNew.length);
  }
}

Future<AbsiTable> loadAbsiTable() async {
  final m = await rootBundle.loadString('assets/absi_male.csv');
  final f = await rootBundle.loadString('assets/absi_female.csv');
  return AbsiTable.parse(m, f);
}
