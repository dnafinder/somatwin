import 'dart:convert';
import 'dart:typed_data';

/// Lettura di file RR (zip con un .txt per lettura, un RR in ms per riga) senza dipendenze esterne.

class HrvReading {
  final String name; // nome del file senza cartelle
  final DateTime? start; // dal nome AAAA-MM-GG HH-MM-SS.txt
  final List<double> rr;
  const HrvReading(this.name, this.start, this.rr);
  int get beats => rr.length;
  double get durataS => rr.fold<double>(0, (a, b) => a + b) / 1000.0;
  DateTime? get end => start?.add(Duration(milliseconds: (durataS * 1000).round()));
}

class HrvImportException implements Exception {
  final String message;
  HrvImportException(this.message);
  @override
  String toString() => message;
}

DateTime? hrvParseName(String name) {
  final m = RegExp(r'(\d{4})-(\d{2})-(\d{2})[ T_](\d{2})-(\d{2})-(\d{2})').firstMatch(name);
  if (m == null) return null;
  final v = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
  return DateTime(v[0], v[1], v[2], v[3], v[4], v[5]);
}

/// Una riga per RR; accetta righe vuote, spazi e virgole decimali. Null se il testo non è una serie RR.
List<double>? hrvParseRr(String text) {
  final out = <double>[];
  for (final raw in const LineSplitter().convert(text)) {
    final s = raw.trim().replaceAll(',', '.');
    if (s.isEmpty) continue;
    final v = double.tryParse(s);
    if (v == null || !v.isFinite || v <= 0) return null;
    out.add(v);
  }
  return out;
}

bool _isZip(Uint8List b) => b.length > 4 && b[0] == 0x50 && b[1] == 0x4B;

/// Legge uno zip di letture RR oppure un singolo .txt. Restituisce le letture ordinate per ora di inizio.
List<HrvReading> hrvReadExport(Uint8List bytes, {String fileName = 'lettura.txt'}) {
  if (!_isZip(bytes)) {
    final rr = hrvParseRr(utf8.decode(bytes, allowMalformed: true));
    if (rr == null || rr.length < 2) throw HrvImportException('File non riconosciuto: attesa una serie di RR in ms, uno per riga.');
    return [HrvReading(fileName, hrvParseName(fileName), rr)];
  }
  final out = <HrvReading>[];
  for (final e in zipEntries(bytes)) {
    final base = e.name.split('/').last;
    if (!base.toLowerCase().endsWith('.txt') || base.startsWith('!') || base.startsWith('.')) continue;
    final rr = hrvParseRr(utf8.decode(e.data(), allowMalformed: true));
    if (rr == null || rr.length < 2) continue;
    out.add(HrvReading(base, hrvParseName(base), rr));
  }
  if (out.isEmpty) throw HrvImportException('Nessuna lettura RR trovata nello zip.');
  out.sort((a, b) {
    if (a.start == null || b.start == null) return a.name.compareTo(b.name);
    return a.start!.compareTo(b.start!);
  });
  return out;
}

// ------------------------------------------------------------------ ZIP

class ZipEntry {
  final String name;
  final int method, compSize, size, _offset;
  final Uint8List _src;
  ZipEntry(this.name, this.method, this.compSize, this.size, this._offset, this._src);

  Uint8List data() {
    final bd = ByteData.sublistView(_src);
    if (bd.getUint32(_offset, Endian.little) != 0x04034b50) throw HrvImportException('Zip danneggiato (intestazione locale).');
    final n = bd.getUint16(_offset + 26, Endian.little), m = bd.getUint16(_offset + 28, Endian.little);
    final start = _offset + 30 + n + m;
    if (start + compSize > _src.length || size > 50 << 20) throw HrvImportException('Zip danneggiato (dimensioni).');
    final raw = Uint8List.sublistView(_src, start, start + compSize);
    if (method == 0) return raw;
    if (method == 8) return inflate(raw, size);
    throw HrvImportException('Metodo di compressione zip non supportato ($method).');
  }
}

List<ZipEntry> zipEntries(Uint8List b) {
  final bd = ByteData.sublistView(b);
  var eocd = -1;
  for (var i = b.length - 22; i >= 0 && i >= b.length - 22 - 65535; i--) {
    if (bd.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw HrvImportException('Zip non valido (directory centrale assente).');
  final count = bd.getUint16(eocd + 10, Endian.little);
  var p = bd.getUint32(eocd + 16, Endian.little);
  final out = <ZipEntry>[];
  for (var i = 0; i < count; i++) {
    if (p + 46 > b.length || bd.getUint32(p, Endian.little) != 0x02014b50) throw HrvImportException('Zip danneggiato (directory centrale).');
    final flags = bd.getUint16(p + 8, Endian.little);
    final method = bd.getUint16(p + 10, Endian.little);
    final cs = bd.getUint32(p + 20, Endian.little), us = bd.getUint32(p + 24, Endian.little);
    final nl = bd.getUint16(p + 28, Endian.little), el = bd.getUint16(p + 30, Endian.little), cl = bd.getUint16(p + 32, Endian.little);
    final off = bd.getUint32(p + 42, Endian.little);
    final nameBytes = b.sublist(p + 46, p + 46 + nl);
    final name = (flags & 0x800) != 0 ? utf8.decode(nameBytes, allowMalformed: true) : latin1.decode(nameBytes);
    if (!name.endsWith('/')) out.add(ZipEntry(name, method, cs, us, off, b));
    p += 46 + nl + el + cl;
  }
  return out;
}

// ------------------------------------------------------------------ DEFLATE (RFC 1951)

const List<int> _lenBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258];
const List<int> _lenExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0];
const List<int> _distBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577];
const List<int> _distExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13];
const List<int> _clOrder = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];

class _Huff {
  final List<int> counts = List<int>.filled(16, 0);
  late final List<int> symbols;
  _Huff(List<int> lengths) {
    for (final l in lengths) {
      counts[l]++;
    }
    counts[0] = 0;
    final offs = List<int>.filled(16, 0);
    for (var i = 1; i < 15; i++) {
      offs[i + 1] = offs[i] + counts[i];
    }
    symbols = List<int>.filled(lengths.length, 0);
    for (var s = 0; s < lengths.length; s++) {
      if (lengths[s] != 0) symbols[offs[lengths[s]]++] = s;
    }
  }
}

class _Bits {
  final Uint8List src;
  int pos = 0, bitBuf = 0, bitCnt = 0;
  _Bits(this.src);
  int bit() {
    if (bitCnt == 0) {
      if (pos >= src.length) throw HrvImportException('Dati compressi troncati.');
      bitBuf = src[pos++];
      bitCnt = 8;
    }
    final v = bitBuf & 1;
    bitBuf >>= 1;
    bitCnt--;
    return v;
  }

  int bits(int n) {
    var v = 0;
    for (var i = 0; i < n; i++) {
      v |= bit() << i;
    }
    return v;
  }

  int decode(_Huff h) {
    var code = 0, first = 0, index = 0;
    for (var len = 1; len <= 15; len++) {
      code |= bit();
      final count = h.counts[len];
      if (code - count < first) return h.symbols[index + (code - first)];
      index += count;
      first += count;
      first <<= 1;
      code <<= 1;
    }
    throw HrvImportException('Dati compressi non validi.');
  }
}

Uint8List inflate(Uint8List src, [int sizeHint = 0]) {
  var buf = Uint8List(sizeHint > 0 ? sizeHint + 16 : 1 << 16);
  var n = 0;
  void put(int b) {
    if (n == buf.length) {
      final nb = Uint8List(buf.length * 2);
      nb.setRange(0, n, buf);
      buf = nb;
    }
    buf[n++] = b;
  }

  final br = _Bits(src);
  late final _Huff fixedL, fixedD;
  var fixedReady = false;
  int last;
  do {
    last = br.bit();
    final type = br.bits(2);
    if (type == 0) {
      br.bitCnt = 0;
      if (br.pos + 4 > src.length) throw HrvImportException('Dati compressi troncati.');
      final len = src[br.pos] | (src[br.pos + 1] << 8);
      br.pos += 4;
      if (br.pos + len > src.length) throw HrvImportException('Dati compressi troncati.');
      for (var i = 0; i < len; i++) {
        put(src[br.pos++]);
      }
    } else if (type == 1 || type == 2) {
      _Huff lit, dist;
      if (type == 1) {
        if (!fixedReady) {
          final l = List<int>.filled(288, 8);
          for (var i = 144; i < 256; i++) {
            l[i] = 9;
          }
          for (var i = 256; i < 280; i++) {
            l[i] = 7;
          }
          fixedL = _Huff(l);
          fixedD = _Huff(List<int>.filled(30, 5));
          fixedReady = true;
        }
        lit = fixedL;
        dist = fixedD;
      } else {
        final nlen = br.bits(5) + 257, ndist = br.bits(5) + 1, ncode = br.bits(4) + 4;
        final cl = List<int>.filled(19, 0);
        for (var i = 0; i < ncode; i++) {
          cl[_clOrder[i]] = br.bits(3);
        }
        final clh = _Huff(cl);
        final lens = List<int>.filled(nlen + ndist, 0);
        var i = 0;
        while (i < nlen + ndist) {
          final sym = br.decode(clh);
          if (sym < 16) {
            lens[i++] = sym;
          } else {
            var prev = 0;
            int rep;
            if (sym == 16) {
              if (i == 0) throw HrvImportException('Dati compressi non validi.');
              prev = lens[i - 1];
              rep = 3 + br.bits(2);
            } else if (sym == 17) {
              rep = 3 + br.bits(3);
            } else {
              rep = 11 + br.bits(7);
            }
            if (i + rep > nlen + ndist) throw HrvImportException('Dati compressi non validi.');
            while (rep-- > 0) {
              lens[i++] = prev;
            }
          }
        }
        lit = _Huff(lens.sublist(0, nlen));
        dist = _Huff(lens.sublist(nlen));
      }
      while (true) {
        final sym = br.decode(lit);
        if (sym < 256) {
          put(sym);
        } else if (sym == 256) {
          break;
        } else {
          final s = sym - 257;
          if (s >= 29) throw HrvImportException('Dati compressi non validi.');
          final len = _lenBase[s] + br.bits(_lenExtra[s]);
          final ds = br.decode(dist);
          if (ds >= 30) throw HrvImportException('Dati compressi non validi.');
          final d = _distBase[ds] + br.bits(_distExtra[ds]);
          if (d > n) throw HrvImportException('Dati compressi non validi.');
          for (var k = 0; k < len; k++) {
            put(buf[n - d]);
          }
        }
      }
    } else {
      throw HrvImportException('Dati compressi non validi.');
    }
  } while (last == 0);
  return Uint8List.fromList(Uint8List.sublistView(buf, 0, n));
}

// ------------------------------------------------------------------ scelta tonico / fasico

/// Proposta di scelta: tonico di circa 300 s, fasico di almeno 60 s più vicino dopo il tonico.
/// Restituisce (tonico, fasico) solo se la scelta è univoca: letture recenti al massimo due e durate coerenti; altrimenti null.
(HrvReading, HrvReading)? hrvProposePair(List<HrvReading> all) {
  if (all.length < 2) return null;
  final recent = all.sublist(all.length - 2);
  final t = recent[0], p = recent[1];
  final okT = t.durataS >= 270 && t.durataS <= 330;
  final okP = p.durataS >= 60;
  if (!okT || !okP) return null;
  if (t.start != null && p.start != null && p.start!.isBefore(t.start!)) return null;
  return (t, p);
}

/// Una sessione: tonico e fasico (uno dei due può mancare).
class HrvPair {
  final HrvReading? ton, fas;
  const HrvPair(this.ton, this.fas);
  DateTime? get start => ton?.start ?? fas?.start;

  /// Identità della sessione: le ore di inizio (o i nomi dei file) delle due letture.
  String get key => '${(ton?.start ?? ton?.name) ?? '-'}|${(fas?.start ?? fas?.name) ?? '-'}';
}

/// Tutte le sessioni riconoscibili in un export, dalla più vecchia: ogni lettura di circa 300 s è un tonico,
/// e la lettura seguente di almeno 60 s, partita entro 15 minuti dalla fine del tonico, è il suo fasico.
/// Un tonico senza fasico vicino resta da solo. Le letture che non rientrano non sono proposte (si scelgono a mano).
List<HrvPair> hrvFindPairs(List<HrvReading> all) {
  final out = <HrvPair>[];
  var i = 0;
  while (i < all.length) {
    final t = all[i];
    if (t.durataS < 270 || t.durataS > 330) {
      i++;
      continue;
    }
    HrvReading? f;
    if (i + 1 < all.length) {
      final c = all[i + 1];
      var ok = c.durataS >= 60;
      if (ok && t.end != null && c.start != null) {
        final gap = c.start!.difference(t.end!).inMinutes;
        ok = gap >= -1 && gap <= 15;
      }
      if (ok) f = c;
    }
    out.add(HrvPair(t, f));
    i += f == null ? 1 : 2;
  }
  return out;
}

/// Aggiunge [add] a [cur]; una sessione con la stessa identità sostituisce quella già presente. Ordine dalla più vecchia.
List<HrvPair> hrvMergePairs(List<HrvPair> cur, List<HrvPair> add) {
  final m = <String, HrvPair>{for (final p in cur) p.key: p};
  for (final p in add) {
    m[p.key] = p;
  }
  final out = m.values.toList();
  out.sort((a, b) {
    final x = a.start, y = b.start;
    if (x == null || y == null) return 0;
    return x.compareTo(y);
  });
  return out;
}
