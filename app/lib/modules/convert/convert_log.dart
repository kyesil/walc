/// Birim çevirici günlüğü: kayıt, not, saklama biçimi ve metin çıktısı (saf Dart).
///
/// Günlük `tool.convert.log` tercihinde saklanır. Biçim geriye uyumludur: notu olmayan kayıt
/// düz metin satırı (`String`, eski sürümlerle aynı), notu olan kayıt
/// `{'l': satır, 'n': not}` olarak yazılır; okuyucu ikisini de kabul eder.
library;

/// Günlükte tutulan en çok kayıt sayısı.
const convertLogMax = 100;

/// En uzun not (karakter).
const convertNoteMax = 300;

/// Günlük satırı: dönüşüm metni ve isteğe bağlı not.
class ConvertLogEntry {
  ConvertLogEntry(this.text, {this.note = ''});

  /// Dönüşüm satırı, ör. `1 bar = 14,5038 psi`.
  final String text;

  /// Kullanıcı notu ('' = not yok).
  String note;

  /// Saklama değeri: notsuz `String`, notlu `Map`.
  Object toJson() => note.isEmpty ? text : {'l': text, 'n': note};

  /// `String` veya `Map` ({'l','n'}); anlaşılamazsa null.
  static ConvertLogEntry? fromJson(Object? j) {
    if (j is String) return j.isEmpty ? null : ConvertLogEntry(j);
    if (j is Map) {
      final l = j['l'];
      if (l is! String || l.isEmpty) return null;
      final n = j['n'];
      return ConvertLogEntry(l, note: n is String ? _clip(n) : '');
    }
    return null;
  }

  /// Tek satır metin: `satır` veya `satır  — not`.
  String toLine() => note.isEmpty ? text : '$text  — $note';
}

String _clip(String s) {
  final v = s.trim();
  return v.length > convertNoteMax ? v.substring(0, convertNoteMax) : v;
}

/// Not metnini temizler (kırpar, çok satırı tek satıra indirir, uzunluğu sınırlar).
String cleanConvertNote(String s) =>
    _clip(s.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' '));

/// Saklanan değerden günlük (en yeni başta, en çok [convertLogMax] kayıt).
List<ConvertLogEntry> parseConvertLog(Object? raw) {
  if (raw is! List) return [];
  final out = <ConvertLogEntry>[];
  for (final e in raw) {
    final x = ConvertLogEntry.fromJson(e);
    if (x != null) out.add(x);
    if (out.length >= convertLogMax) break;
  }
  return out;
}

/// Saklanacak JSON-güvenli liste (notsuz kayıtlar düz metin).
List<Object> encodeConvertLog(List<ConvertLogEntry> log) => [
  for (final e in log) e.toJson(),
];

/// Günlüğü eskiden yeniye, satır başına bir kayıt olarak yazar.
String convertLogText(List<ConvertLogEntry> log, {String eol = '\n'}) =>
    log.reversed.map((e) => e.toLine()).join(eol);
