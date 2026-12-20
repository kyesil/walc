/// Kullanıcı akışkan / boru / bağlantı elemanı kayıtları için CSV dışa ve içe aktarma.
///
/// Saf Dart (Flutter içe aktarmaz). Her tür için tek CSV dosyası vardır; başlıklar
/// aşağıda belgelenmiştir. İçe aktarma **ayırıcıya** (`;` `,` TAB; ilk satırdan
/// otomatik bulunur) ve **ondalık virgüle** (`1,5` ya da `1.5`) toleranslıdır, UTF-8
/// BOM'u ve Excel'in Türkçe ANSI (Windows-1254) kodlamasını tanır. Başlık adları büyük/küçük
/// harf ve Türkçe karakter farkına duyarsızdır; birkaç takma ad kabul edilir
/// (örn. `ad` = `name_tr`).
///
/// Hiçbir şey sessizce yanlış alınmaz: geçersiz hücre içeren her kayıt **bütünüyle**
/// reddedilir ve satır numarası + sütun + gerekçe ile [CsvParse.issues] içinde bildirilir.
/// Reddedilen kayıtların adları [CsvParse.rejected] listesindedir. Geçerli kayıtlar
/// [CsvParse.records] içindedir; uygulamak çağıranın işidir.
///
/// Virgül (`,`) ayırıcılı dosyada her veri satırı başlık kadar hücre içermelidir: tırnaksız
/// ondalık virgül sütunları kaydırır ve yanlış değer okunmasın diye satır reddedilir.
/// `;` ve TAB ayırıcıda satır başlıktan kısa olabilir (eksik hücreler boş sayılır).
///
/// ## Akışkanlar (`fluids`) — her satır bir sıcaklık noktası
/// `id; name_tr; name_en; group; temp_c; density_kg_m3; viscosity_mpa_s; vapour_pressure_kpa; formula`
/// * Zorunlu: `name_tr` (ya da `name_en`), `temp_c` [°C], `density_kg_m3` [kg/m³],
///   `viscosity_mpa_s` [mPa·s = cP, dinamik]. İsteğe bağlı: `vapour_pressure_kpa` [kPa, mutlak].
/// * Aynı `id`'li (id boşsa aynı adlı) satırlar tek akışkanın sıcaklık noktaları olur;
///   ad/grup yalnız ilk satırda yazılabilir (id'li devam satırlarında ad boş olabilir).
///   `group`: water, glycol, alcohol, hydrocarbon, oil, refrigerant, chemical, user
///   (bilinmeyen → `user` + uyarı).
/// * `id` boşsa aynı adlı mevcut kullanıcı kaydı güncellenir, yoksa yeni kayıt açılır.
///
/// ## Borular (`pipes`) — her satır bir ölçü satırı (malzeme alanları her satırda tekrarlanır)
/// `material_id; material_tr; material_en; group; schedule; roughness_mm; standard; nominal; dn_mm; id_mm; od_mm; wall_mm; weight_kg_m`
/// * Zorunlu: `material_tr` (ya da `material_id`; ilk satırda ad şart), `roughness_mm` [mm].
/// * Ölçü satırı: `nominal` zorunlu; iç çap `id_mm` [mm] ya da `od_mm` ve `wall_mm`
///   (iç çap = dış çap − 2·et). Yalnız malzeme alanlı (ölçüsüz) satır ölçüsüz malzeme oluşturur.
/// * Malzeme alanları sonraki satırlarda boş bırakılabilir (ilk satırdan alınır) ama çelişemez.
///   `material_id` yoksa satırlar ad + çizelgeyle eşlenir; çizelgesi boş satır, dosyada o adda
///   önceden tek malzeme varsa ona eklenir (uyarıyla), birden çok varsa (farklı çizelgeler)
///   belirsizdir: satır hata verir ve o adlı malzemelerin hiçbiri alınmaz.
///   `group`: steel, stainless, plastic, copper, iron, concrete, other. Mevcut kullanıcı
///   malzemesi (aynı id ya da aynı ad+çizelge) güncellenir; ölçüleri CSV'dekilerle değişir.
///
/// ## Bağlantı elemanları (`fittings`) — her satır bir eleman
/// `id; name_tr; name_en; group; method; k; size_label; k1; kinf; dia; ki; kd` + isteğe bağlı `symbol`
/// * `method`: `K` (varsayılan; `k` zorunlu), `2K` (`k1`, `kinf` zorunlu; `dia` evet/hayır,
///   boşsa evet), `3K` (`k1`, `ki`, `kd` zorunlu). 2K/3K'da gösterim K'sı hesaplanır, `k` yok sayılır.
/// * `group`: valve, check, elbow, tee, reducer, entrance, exit, other. Tüm K değerleri ≥ 0.
/// * `symbol` (isteğe bağlı sütun): çizim sembolü; `box` ya da katalog kimliği (gate, ball,
///   strainer …). Dışa aktarmada yalnız sembol seçilmiş kayıt varsa yazılır.
library;

import 'dart:convert';
import 'dart:math' as math;

import '../../core/catalog.dart' as cat;
import '../../core/fitting_snapshot.dart' show genericSymbol;
import 'db.dart';

/// CSV'si olan kayıt türleri.
enum CsvKind { fluids, pipes, fittings }

/// İçe aktarma sırasında bulunan bir sorun (hata ya da uyarı).
class CsvIssue {
  /// Dosyadaki satır numarası (1 tabanlı); 0 = dosya düzeyinde.
  final int line;

  /// İlgili sütun (kanonik başlık); yoksa null.
  final String? column;
  final String tr;
  final String en;

  /// true: satır/kayıt reddedildi; false: uyarı (kayıt alındı).
  final bool error;
  const CsvIssue(this.line, this.tr, this.en, {this.column, this.error = true});

  String message(bool isTr) => isTr ? tr : en;

  /// `Satır 5 · temp_c: …` biçiminde tek satır.
  String describe(bool isTr) {
    final where = line > 0 ? (isTr ? 'Satır $line' : 'Line $line') : (isTr ? 'Dosya' : 'File');
    return '$where${column == null ? '' : ' · $column'}: ${message(isTr)}';
  }

  @override
  String toString() => describe(false);
}

/// Bir CSV'nin ayrıştırma sonucu.
class CsvParse<T> {
  /// Geçerli kayıtlar (uygulamaya hazır).
  final List<T> records;

  /// Hatalar ve uyarılar (dosya sırasıyla).
  final List<CsvIssue> issues;

  /// Reddedilen kayıtların (akışkan/malzeme/eleman) adları.
  final List<String> rejected;

  /// Okunan veri satırı sayısı (boş satırlar hariç).
  final int rows;
  const CsvParse(this.records, this.issues, this.rejected, this.rows);

  Iterable<CsvIssue> get errors => issues.where((i) => i.error);
  Iterable<CsvIssue> get warnings => issues.where((i) => !i.error);
  bool get hasErrors => issues.any((i) => i.error);
}

// ====================================================================
// Düşük seviye: kodlama, ayırıcı, hücre ayrıştırma, sayı
// ====================================================================

/// Dosya baytlarını metne çevirir: önce UTF-8 (BOM atılır), olmazsa Windows-1254.
String decodeCsvBytes(List<int> bytes) {
  var b = bytes;
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) b = b.sublist(3);
  try {
    return utf8.decode(b);
  } on FormatException {
    const cp1254 = {
      0xD0: 'Ğ', 0xDD: 'İ', 0xDE: 'Ş', 0xF0: 'ğ', 0xFD: 'ı', 0xFE: 'ş', //
      0x80: '€', 0x92: '’', 0x91: '‘', 0x93: '“', 0x94: '”', 0x96: '–', 0x97: '—',
    };
    final sb = StringBuffer();
    for (final c in b) {
      sb.write(cp1254[c] ?? String.fromCharCode(c));
    }
    return sb.toString();
  }
}

/// Gevşek sayı ayrıştırma: `1.5`, `1,5`, `1.234,5`, `1,234.5`, `1e-3`; boşluklar yok sayılır.
/// Boş metin → null. Belirsiz (`1,234,567`, `1.2.3`) ya da sayı olmayan metin →
/// [FormatException]. Yalnız virgül varsa ondalık sayılır (`1,234` = 1,234).
double? parseLooseNumber(String raw) {
  var s = raw.replaceAll(RegExp(r'[\s\u00A0\u202F]'), '');
  if (s.isEmpty) return null;
  final dots = '.'.allMatches(s).length;
  final commas = ','.allMatches(s).length;
  // binlik ayırıcı yalnız doğru gruplamada (1.234.567 / 1,234,567) kabul edilir
  bool grouped(String intPart, String sep) =>
      RegExp('^[+-]?\\d{1,3}(${RegExp.escape(sep)}\\d{3})+\$').hasMatch(intPart);
  if (dots > 0 && commas > 0) {
    final decimal = s.lastIndexOf('.') > s.lastIndexOf(',') ? '.' : ',';
    final thousands = decimal == '.' ? ',' : '.';
    final at = s.lastIndexOf(decimal);
    if (s.substring(0, at).contains(decimal) || s.substring(at + 1).contains(thousands)) {
      throw FormatException(raw);
    }
    if (!grouped(s.substring(0, at), thousands)) throw FormatException(raw);
    s = '${s.substring(0, at).replaceAll(thousands, '')}.${s.substring(at + 1)}';
  } else if (commas > 0) {
    if (commas != 1) throw FormatException(raw);
    s = s.replaceAll(',', '.');
  } else if (dots > 1) {
    throw FormatException(raw);
  }
  if (!RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$').hasMatch(s)) {
    throw FormatException(raw);
  }
  final v = double.tryParse(s);
  if (v == null || !v.isFinite) throw FormatException(raw);
  return v;
}

/// Ayrıştırılmış tablo satırı: dosyadaki başlangıç satırı + hücreler.
typedef CsvRow = ({int line, List<String> cells});

/// Metni satırlara/hücrelere böler (RFC 4180: tırnaklı hücre, `""`, hücre içi satır sonu).
/// [sep] null ise ilk dolu satırdan (`;` `,` TAB; tırnak dışı sayıma göre) bulunur.
/// Dönen `sep` kullanılan ayırıcıdır; `closed` false ise tırnak kapanmadan dosya bitti.
({List<CsvRow> rows, String sep, bool closed}) parseCsvRows(String text, {String? sep}) {
  if (text.startsWith('﻿')) text = text.substring(1);
  var delim = sep ?? ',';
  if (sep == null) {
    var inQ = false;
    final counts = {';': 0, ',': 0, '\t': 0};
    var seen = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '"') {
        inQ = !inQ;
      } else if (!inQ) {
        if (c == '\n' || c == '\r') {
          if (seen) break;
        } else {
          if (c.trim().isNotEmpty) seen = true;
          if (counts.containsKey(c)) counts[c] = counts[c]! + 1;
        }
      }
    }
    var best = 0;
    for (final e in counts.entries) {
      if (e.value > best) {
        best = e.value;
        delim = e.key;
      }
    }
  }
  final rows = <CsvRow>[];
  var cells = <String>[];
  final cur = StringBuffer();
  var inQuotes = false;
  var line = 1, startLine = 1;

  void endCell() {
    cells.add(cur.toString());
    cur.clear();
  }

  void endRow() {
    endCell();
    if (!(cells.length == 1 && cells.first.trim().isEmpty)) {
      rows.add((line: startLine, cells: cells));
    }
    cells = <String>[];
  }

  var i = 0;
  var atRowStart = true;
  var cellEmpty = true; // tırnak açılabilmesi için hücre başı (yalnız boşluk olabilir)
  while (i < text.length) {
    final c = text[i];
    if (atRowStart) {
      startLine = line;
      atRowStart = false;
    }
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cur.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        if (c == '\n') line++;
        cur.write(c);
      }
    } else if (c == '"' && cellEmpty) {
      inQuotes = true;
      cur.clear();
    } else if (c == delim) {
      endCell();
      cellEmpty = true;
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      endRow();
      line++;
      atRowStart = true;
      cellEmpty = true;
    } else {
      cur.write(c);
      if (c.trim().isNotEmpty) cellEmpty = false;
    }
    i++;
  }
  final closed = !inQuotes;
  if (!atRowStart && closed) endRow();
  return (rows: rows, sep: delim, closed: closed);
}

String _foldKey(String s) => dbFold(s).replaceAll(RegExp(r'[^a-z0-9]'), '');
String _normKey(String s) => dbFold(s).trim();

// ====================================================================
// Tablo / sütun eşleme
// ====================================================================

class _ColDef {
  const _ColDef(this.name, this.aliases, {this.required = false});
  final String name;
  final List<String> aliases;
  final bool required;
}

const _fluidCols = [
  _ColDef('id', ['id', 'kimlik']),
  _ColDef('name_tr', ['nametr', 'adtr', 'ad', 'adi', 'tr', 'name', 'isim']),
  _ColDef('name_en', ['nameen', 'aden', 'en']),
  _ColDef('group', ['group', 'grup', 'tur', 'kategori']),
  _ColDef('temp_c', ['tempc', 'temp', 'temperature', 'sicaklik', 'sicaklikc', 'tc', 't'],
      required: true),
  _ColDef('density_kg_m3',
      ['densitykgm3', 'density', 'rho', 'yogunluk', 'yogunlukkgm3'],
      required: true),
  _ColDef('viscosity_mpa_s',
      ['viscositympas', 'viscositycp', 'viscosity', 'mu', 'viskozite', 'viskozitecp', 'viskozitempas'],
      required: true),
  _ColDef('vapour_pressure_kpa', [
    'vapourpressurekpa', 'vaporpressurekpa', 'vapourpressure', 'vaporpressure', 'pvkpa', 'pv',
    'buharbasinci', 'buharbasincikpa'
  ]),
  _ColDef('formula', ['formula', 'note', 'not', 'aciklama']),
];

const _pipeCols = [
  _ColDef('material_id', ['materialid', 'id', 'kimlik', 'malzemeid']),
  _ColDef('material_tr', ['materialtr', 'nametr', 'ad', 'adi', 'tr', 'name', 'material', 'malzeme']),
  _ColDef('material_en', ['materialen', 'nameen', 'aden', 'en']),
  _ColDef('group', ['group', 'grup', 'tur', 'kategori']),
  _ColDef('schedule', ['schedule', 'sch', 'cizelge', 'sinif', 'seri', 'series']),
  _ColDef('roughness_mm',
      ['roughnessmm', 'roughness', 'puruzluluk', 'puruzlulukmm', 'eps', 'k', 'kmm'],
      required: true),
  _ColDef('standard', ['standard', 'standart']),
  _ColDef('nominal', ['nominal', 'size', 'olcu', 'anmaolcusu', 'anma']),
  _ColDef('dn_mm', ['dnmm', 'dn']),
  _ColDef('id_mm', ['idmm', 'innerdiametermm', 'innerdiameter', 'icap', 'icapmm', 'di']),
  _ColDef('od_mm', ['odmm', 'outerdiametermm', 'outerdiameter', 'discap', 'discapmm', 'do']),
  _ColDef('wall_mm', ['wallmm', 'wall', 'thicknessmm', 'etkalinligi', 'etkalinligimm', 'et']),
  _ColDef('weight_kg_m', ['weightkgm', 'kgm', 'weight', 'agirlik', 'agirlikkgm']),
];

const _fittingCols = [
  _ColDef('id', ['id', 'kimlik']),
  _ColDef('name_tr', ['nametr', 'adtr', 'ad', 'adi', 'tr', 'name', 'isim'], required: true),
  _ColDef('name_en', ['nameen', 'aden', 'en']),
  _ColDef('group', ['group', 'grup', 'tur', 'kategori']),
  _ColDef('method', ['method', 'yontem']),
  _ColDef('k', ['k', 'kvalue', 'kdegeri']),
  _ColDef('size_label', ['sizelabel', 'size', 'olcu', 'anmaolcusu']),
  _ColDef('k1', ['k1']),
  _ColDef('kinf', ['kinf', 'kinfinity', 'kinfty']),
  _ColDef('dia', ['dia', 'diameterterm', 'capterimi']),
  _ColDef('ki', ['ki']),
  _ColDef('kd', ['kd']),
  _ColDef('symbol', ['symbol', 'sembol', 'simge']),
];

/// Sütun şablonu başlıkları (dışa aktarma ve şablon dosyası bu sırayı kullanır);
/// isteğe bağlı ek sütunlar [csvOptionalHeaders] içindedir.
List<String> csvHeaders(CsvKind kind) => [
      for (final c in _colsOf(kind))
        if (!csvOptionalHeaders(kind).contains(c.name)) c.name
    ];

/// Şablonda bulunmayan, isteğe bağlı ek sütunlar.
List<String> csvOptionalHeaders(CsvKind kind) =>
    kind == CsvKind.fittings ? const ['symbol'] : const [];

List<_ColDef> _colsOf(CsvKind k) => switch (k) {
      CsvKind.fluids => _fluidCols,
      CsvKind.pipes => _pipeCols,
      CsvKind.fittings => _fittingCols,
    };

/// Başlığa bağlanmış tablo: kanonik sütun adı → hücre sırası.
class _Sheet {
  _Sheet(this.rows, this.index);
  final List<CsvRow> rows; // veri satırları (başlık hariç)
  final Map<String, int> index;
  String cell(CsvRow r, String col) {
    final i = index[col];
    if (i == null || i >= r.cells.length) return '';
    return r.cells[i].trim();
  }
}

class _Ctx {
  _Ctx(this.newId);
  final String Function() newId;
  final issues = <CsvIssue>[];
  final rejected = <String>[];
  var rowCount = 0;

  void err(int line, String? col, String tr, String en) =>
      issues.add(CsvIssue(line, tr, en, column: col));
  void warn(int line, String? col, String tr, String en) =>
      issues.add(CsvIssue(line, tr, en, column: col, error: false));

  /// Satır numarasına göre kararlı sıralama.
  List<CsvIssue> sorted() {
    final idx = {for (var i = 0; i < issues.length; i++) issues[i]: i};
    return [...issues]..sort((a, b) {
        final d = a.line.compareTo(b.line);
        return d != 0 ? d : idx[a]!.compareTo(idx[b]!);
      });
  }
}

/// Başlığı çözer, dosya düzeyi hataları (kapanmamış tırnak, eksik zorunlu sütun) bildirir.
/// Başarısızsa null.
_Sheet? _openSheet(String text, CsvKind kind, _Ctx ctx) {
  final t = parseCsvRows(text);
  if (!t.closed) {
    ctx.err(0, null, 'Kapanmamış tırnak (") — dosya bozuk görünüyor.',
        'Unclosed quote (") — the file looks damaged.');
    return null;
  }
  if (t.rows.isEmpty) {
    ctx.err(0, null, 'Dosya boş.', 'The file is empty.');
    return null;
  }
  final head = t.rows.first;
  final defs = _colsOf(kind);
  final byAlias = <String, _ColDef>{};
  for (final d in defs) {
    byAlias[_foldKey(d.name)] = d;
  }
  for (final d in defs) {
    for (final a in d.aliases) {
      byAlias.putIfAbsent(a, () => d);
    }
  }
  final index = <String, int>{};
  for (var i = 0; i < head.cells.length; i++) {
    final raw = head.cells[i].trim();
    if (raw.isEmpty) continue;
    final d = byAlias[_foldKey(raw)];
    if (d == null) {
      ctx.warn(head.line, raw, 'Bilinmeyen sütun yok sayıldı.', 'Unknown column ignored.');
    } else if (index.containsKey(d.name)) {
      ctx.warn(head.line, raw, 'Yinelenen sütun yok sayıldı (ilki kullanıldı).',
          'Duplicate column ignored (the first one is used).');
    } else {
      index[d.name] = i;
    }
  }
  var ok = true;
  void missing(String col) {
    ok = false;
    ctx.err(head.line, col, 'Zorunlu sütun yok: $col.', 'Required column missing: $col.');
  }

  for (final d in defs) {
    if (d.required && !index.containsKey(d.name)) missing(d.name);
  }
  if (kind == CsvKind.fluids && !index.containsKey('name_tr') && !index.containsKey('name_en')) {
    missing('name_tr');
  }
  if (kind == CsvKind.pipes &&
      !index.containsKey('material_tr') &&
      !index.containsKey('material_id')) {
    missing('material_tr');
  }
  if (kind == CsvKind.pipes) {
    final hasNominal = index.containsKey('nominal');
    final hasDia = index.containsKey('id_mm') || index.containsKey('od_mm');
    if (hasNominal != hasDia) {
      ok = false;
      ctx.err(
          head.line,
          'nominal',
          'Ölçü sütunları eksik: nominal ile id_mm (veya od_mm + wall_mm) birlikte olmalı.',
          'Size columns incomplete: nominal must come with id_mm (or od_mm + wall_mm).');
    }
  }
  if (!ok) return null;
  final width = head.cells.length;
  // Virgül ayırıcıda tırnaksız ondalık virgül (`45,5`) sonraki tüm hücreleri bir sütun
  // kaydırır; kayan hücre boş bir isteğe bağlı sütuna düşerse fazla hücre de boş kalır.
  // Bu yüzden virgüllü dosyada her satır başlık kadar hücre içermek zorundadır (dışa
  // aktarma ve hesap tablosu programları hep böyle yazar). `;` ve TAB'da ondalık virgül
  // kayma yapamaz: orada yalnız dolu fazla hücre hatadır.
  final strict = t.sep == ',';
  final data = <CsvRow>[];
  for (final r in t.rows.skip(1)) {
    if (r.cells.every((c) => c.trim().isEmpty)) continue;
    ctx.rowCount++;
    final n = r.cells.length;
    final bad = strict
        ? n != width
        : n > width && r.cells.skip(width).any((c) => c.trim().isNotEmpty);
    if (bad) {
      ctx.err(
          r.line,
          null,
          strict
              ? 'Satırda $n hücre var, başlıkta $width. Virgülle ayrılmış dosyada her satır başlık '
                  'kadar hücre içermeli; tırnaksız ondalık virgül (örn. 45,5) sütunları kaydırır. '
                  'Ondalık virgüllü sayıları tırnak içine alın ya da dosyayı ";" ayırıcıyla kaydedin.'
              : 'Satırda $n hücre var, başlıkta $width. Fazla hücreleri silin ya da başlığa sütun ekleyin.',
          strict
              ? 'The row has $n cells but the header has $width. In a comma separated file every row '
                  'must have as many cells as the header; an unquoted decimal comma (e.g. 45,5) shifts '
                  'the columns. Quote numbers with a decimal comma or save the file with ";" as separator.'
              : 'The row has $n cells but the header has $width. Delete the extra cells or add a '
                  'column to the header.');
      continue;
    }
    data.add(r);
  }
  return _Sheet(data, index);
}

// ====================================================================
// Ortak doğrulayıcılar
// ====================================================================

final _slug = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');

class _Num {
  _Num(this.value, this.ok);
  final double? value;
  final bool ok;
}

/// Hücreyi sayıya çevirir; bozuksa hata yazar ve ok=false döner.
_Num _readNum(_Ctx c, _Sheet s, CsvRow r, String col) {
  final raw = s.cell(r, col);
  try {
    return _Num(parseLooseNumber(raw), true);
  } on FormatException {
    c.err(r.line, col, '"$raw" sayı değil.', '"$raw" is not a number.');
    return _Num(null, false);
  }
}

/// Aralık denetimi; ihlalde hata yazar. Boş değer (null) denetlenmez.
bool _inRange(_Ctx c, int line, String col, double? v, double lo, double hi,
    {bool loOpen = false, String? hintTr, String? hintEn}) {
  if (v == null) return true;
  final bad = v > hi || v < lo || (loOpen && v == lo);
  if (!bad) return true;
  final op = loOpen ? '>' : '≥';
  c.err(
      line,
      col,
      'Değer ${_fmt(v)} geçersiz ($op ${_fmt(lo)} ve ≤ ${_fmt(hi)} olmalı).${hintTr == null ? '' : ' $hintTr'}',
      'Value ${_fmt(v)} is out of range (must be $op ${_fmt(lo)} and ≤ ${_fmt(hi)}).${hintEn == null ? '' : ' $hintEn'}');
  return false;
}

/// `id` hücresini doğrular (boşsa id null, hata değil).
({String? id, bool ok}) _readId(_Ctx c, CsvRow r, String raw, bool Function(String id) builtIn,
    {String col = 'id'}) {
  if (raw.isEmpty) return (id: null, ok: true);
  if (!_slug.hasMatch(raw)) {
    c.err(
        r.line,
        col,
        '"$raw" geçerli bir kimlik değil (harf, rakam, "_", "-", "." ve en çok 64 karakter).',
        '"$raw" is not a valid id (letters, digits, "_", "-", "." and at most 64 characters).');
    return (id: null, ok: false);
  }
  if (builtIn(raw)) {
    c.err(
        r.line,
        col,
        '"$raw" kimliği yerleşik bir kayıtla çakışıyor; başka bir kimlik seçin ya da boş bırakın.',
        'Id "$raw" collides with a built-in record; choose another id or leave it empty.');
    return (id: null, ok: false);
  }
  return (id: raw, ok: true);
}

/// Aynı kayda ait satırlar.
class _Grp {
  _Grp(this.key);
  final String key;
  final rows = <CsvRow>[];
}

/// Satırları kimliğe / ada göre kayıtlara toplar. Kimliği ve adı olmayan satır `orphans`a girer.
({List<_Grp> groups, List<CsvRow> orphans}) _group(
    _Sheet s, String idCol, String Function(CsvRow r) nameKey) {
  final groups = <_Grp>[];
  final byId = <String, _Grp>{};
  final byName = <String, _Grp>{};
  final orphans = <CsvRow>[];
  for (final r in s.rows) {
    final id = s.cell(r, idCol);
    final nk = nameKey(r);
    _Grp? g;
    if (id.isNotEmpty) {
      g = byId[id];
      if (g == null) {
        g = _Grp('id:$id');
        groups.add(g);
        byId[id] = g;
      }
      if (nk.isNotEmpty) byName.putIfAbsent(nk, () => g!);
    } else if (nk.isNotEmpty) {
      g = byName[nk];
      if (g == null) {
        g = _Grp('n:$nk');
        groups.add(g);
        byName[nk] = g;
      }
    } else {
      orphans.add(r);
      continue;
    }
    g.rows.add(r);
  }
  return (groups: groups, orphans: orphans);
}

String _groupLabel(_Sheet s, _Grp g, String c1, String c2) {
  for (final r in g.rows) {
    final a = s.cell(r, c1);
    if (a.isNotEmpty) return a;
    final b = s.cell(r, c2);
    if (b.isNotEmpty) return b;
  }
  return g.key.startsWith('id:') ? g.key.substring(3) : '?';
}

// ====================================================================
// Akışkanlar
// ====================================================================

/// Akışkan CSV'sini ayrıştırır. [existing]: ad eşleştirmesi için mevcut kullanıcı
/// akışkanları (kimliksiz satır aynı adlı kaydı günceller). [newId]: yeni kimlik üreticisi.
CsvParse<FluidRec> parseFluidsCsv(String text,
    {List<FluidRec> existing = const [], String Function()? newId}) {
  final c = _Ctx(newId ?? UserDb.instance.newId);
  final s = _openSheet(text, CsvKind.fluids, c);
  if (s == null) return CsvParse(const [], c.sorted(), const [], c.rowCount);
  String nameOf(CsvRow r) {
    final tr = s.cell(r, 'name_tr');
    return _normKey(tr.isNotEmpty ? tr : s.cell(r, 'name_en'));
  }

  final g = _group(s, 'id', nameOf);
  for (final r in g.orphans) {
    c.err(r.line, 'name_tr', 'Ad (name_tr) ya da id gerekli.',
        'A name (name_tr) or an id is required.');
  }
  final out = <FluidRec>[];
  final used = <String>{};
  for (final grp in g.groups) {
    final before = c.issues.length;
    final rec = _buildFluid(c, s, grp, existing, used);
    final failed = c.issues.skip(before).any((i) => i.error);
    if (failed || rec == null) {
      c.rejected.add(_groupLabel(s, grp, 'name_tr', 'name_en'));
    } else {
      out.add(rec);
    }
  }
  return CsvParse(out, c.sorted(), c.rejected, c.rowCount);
}

FluidRec? _buildFluid(_Ctx c, _Sheet s, _Grp g, List<FluidRec> existing, Set<String> used) {
  final first = g.rows.first;
  var idCell = '';
  for (final r in g.rows) {
    final v = s.cell(r, 'id');
    if (v.isNotEmpty) {
      idCell = v;
      break;
    }
  }
  final idr = _readId(c, first, idCell, (id) {
    final b = Db.fluidById(id);
    return b != null && !b.user;
  });
  var tr = '', en = '', group = '', formula = '';
  for (final r in g.rows) {
    final x = s.cell(r, 'name_tr');
    if (x.isNotEmpty) {
      if (tr.isEmpty) {
        tr = x;
      } else if (_normKey(x) != _normKey(tr)) {
        c.err(r.line, 'name_tr', 'Aynı akışkanın satırlarında farklı ad: "$x" ≠ "$tr".',
            'Different names within one fluid: "$x" ≠ "$tr".');
      }
    }
    if (en.isEmpty) en = s.cell(r, 'name_en');
    if (group.isEmpty) group = s.cell(r, 'group');
    if (formula.isEmpty) formula = s.cell(r, 'formula');
  }
  if (tr.isEmpty) tr = en;
  if (tr.isEmpty) {
    c.err(first.line, 'name_tr', 'Ad (name_tr) gerekli.', 'A name (name_tr) is required.');
  }
  var group2 = 'user';
  if (group.isNotEmpty) {
    final m = [...Db.fluidGroups, 'user'].where((e) => e == group.toLowerCase());
    if (m.isEmpty) {
      c.warn(first.line, 'group', '"$group" bilinen bir grup değil; "user" kullanıldı.',
          '"$group" is not a known group; "user" was used.');
    } else {
      group2 = m.first;
    }
  }
  final pts = <Map<String, Object?>>[];
  final seenT = <double>{};
  for (final r in g.rows) {
    final t = _readNum(c, s, r, 'temp_c');
    final rho = _readNum(c, s, r, 'density_kg_m3');
    final mu = _readNum(c, s, r, 'viscosity_mpa_s');
    final pv = _readNum(c, s, r, 'vapour_pressure_kpa');
    var ok = t.ok && rho.ok && mu.ok && pv.ok;
    if (t.ok && t.value == null) {
      ok = false;
      c.err(r.line, 'temp_c', 'Sıcaklık gerekli.', 'Temperature is required.');
    }
    if (rho.ok && rho.value == null) {
      ok = false;
      c.err(r.line, 'density_kg_m3', 'Yoğunluk gerekli.', 'Density is required.');
    }
    if (mu.ok && mu.value == null) {
      ok = false;
      c.err(r.line, 'viscosity_mpa_s', 'Viskozite gerekli.', 'Viscosity is required.');
    }
    if (!ok) continue;
    ok = _inRange(c, r.line, 'temp_c', t.value, -273.15, 1500) &&
        _inRange(c, r.line, 'density_kg_m3', rho.value, 10, 30000,
            hintTr: 'Birim kg/m³ (g/cm³ girmediğinizden emin olun).',
            hintEn: 'Unit is kg/m³ (make sure you did not enter g/cm³).') &&
        _inRange(c, r.line, 'viscosity_mpa_s', mu.value, 0.005, 1e7,
            hintTr: 'Birim mPa·s = cP (Pa·s girmediğinizden emin olun).',
            hintEn: 'Unit is mPa·s = cP (make sure you did not enter Pa·s).') &&
        _inRange(c, r.line, 'vapour_pressure_kpa', pv.value, 0, 1e6);
    if (!ok) continue;
    if (!seenT.add(t.value!)) {
      c.err(r.line, 'temp_c', 'Bu akışkanda ${_fmt(t.value!)} °C iki kez var.',
          'This fluid lists ${_fmt(t.value!)} °C twice.');
      continue;
    }
    if (rho.value! > 2500) {
      c.warn(r.line, 'density_kg_m3', 'Yoğunluk ${_fmt(rho.value!)} kg/m³ olağandışı yüksek.',
          'Density ${_fmt(rho.value!)} kg/m³ is unusually high.');
    }
    pts.add({
      't': t.value,
      'rho': rho.value,
      'mu': mu.value! / 1000.0,
      if (pv.value != null) 'pv': pv.value! * 1000.0,
    });
  }
  if (!idr.ok || tr.isEmpty || pts.length != g.rows.length) return null;
  String? id = idr.id;
  if (id == null) {
    for (final e in existing) {
      if (_normKey(e.tr) == _normKey(tr)) {
        id = e.id;
        break;
      }
    }
  }
  id ??= c.newId();
  if (!used.add(id)) {
    c.err(first.line, 'id', '"$id" kimliği dosyada başka bir akışkanla paylaşılıyor.',
        'Id "$id" is shared with another fluid in this file.');
    return null;
  }
  return FluidRec.fromJson({
    'id': id,
    'tr': tr,
    'en': en.isEmpty ? tr : en,
    'group': group2,
    if (formula.isNotEmpty) 'formula': formula,
    'points': pts,
  });
}

// ====================================================================
// Borular
// ====================================================================

/// Bir boru malzemesi ve ölçüleri.
typedef CsvPipe = ({PipeMaterial material, List<PipeSize> sizes});

/// Boru CSV'sini ayrıştırır (malzeme + ölçü satırları). [existing]: ad+çizelge eşleştirmesi
/// için mevcut kullanıcı malzemeleri.
CsvParse<CsvPipe> parsePipesCsv(String text,
    {List<PipeMaterial> existing = const [], String Function()? newId}) {
  final c = _Ctx(newId ?? UserDb.instance.newId);
  final s = _openSheet(text, CsvKind.pipes, c);
  if (s == null) return CsvParse(const [], c.sorted(), const [], c.rowCount);
  final g = _groupPipes(c, s);
  for (final r in g.orphans) {
    c.err(r.line, 'material_tr', 'Malzeme adı (material_tr) ya da material_id gerekli.',
        'A material name (material_tr) or material_id is required.');
  }
  final out = <CsvPipe>[];
  final used = <String>{};
  for (final grp in g.groups) {
    final before = c.issues.length;
    final rec = _buildPipe(c, s, grp, existing, used);
    final failed = c.issues.skip(before).any((i) => i.error);
    if (failed || rec == null || g.tainted.contains(grp)) {
      c.rejected.add(_groupLabel(s, grp, 'material_tr', 'material_id'));
    } else {
      out.add(rec);
    }
  }
  return CsvParse(out, c.sorted(), c.rejected, c.rowCount);
}

/// Boru satırlarını malzemelere toplar. `material_id` varsa ona göre; yoksa ad + çizelgeye
/// göre. Çizelgesi boş satır, dosyada o adda önceden açılmış **tek** malzeme varsa ona
/// eklenir (çizelgesi doluysa bir kez uyarı yazılır); birden çok varsa satır belirsizdir:
/// hata yazılır ve o adlı malzemelerin hepsi `tainted` olur (hiçbiri alınmaz).
({List<_Grp> groups, List<CsvRow> orphans, Set<_Grp> tainted}) _groupPipes(_Ctx c, _Sheet s) {
  final groups = <_Grp>[];
  final byId = <String, _Grp>{};
  final byName = <String, List<_Grp>>{}; // ad → o adlı malzemeler (dosya sırasıyla)
  final sched = <_Grp, String>{}; // malzemenin ilk dolu çizelgesi (ham)
  final orphans = <CsvRow>[];
  final tainted = <_Grp>{};
  final warned = <_Grp>{};

  _Grp open(String key) {
    final g = _Grp(key);
    groups.add(g);
    return g;
  }

  for (final r in s.rows) {
    final id = s.cell(r, 'material_id');
    final rawName = s.cell(r, 'material_tr');
    final name = _normKey(rawName);
    final schRaw = s.cell(r, 'schedule');
    final sch = _normKey(schRaw);
    _Grp g;
    if (id.isNotEmpty) {
      g = byId[id] ??= open('id:$id');
    } else if (name.isEmpty) {
      orphans.add(r);
      continue;
    } else {
      final cands = byName[name] ?? const <_Grp>[];
      if (sch.isNotEmpty) {
        final hit = cands.where((x) => _normKey(sched[x] ?? '') == sch);
        g = hit.isNotEmpty ? hit.first : open('n:$name|$sch');
      } else if (cands.isEmpty) {
        g = open('n:$name|');
      } else if (cands.length == 1) {
        g = cands.first;
        final has = sched[g];
        if (has != null && warned.add(g)) {
          final at = g.rows.first.line;
          c.warn(
              r.line,
              'schedule',
              'Çizelge boş; satır, "$rawName" adlı tek malzemeye (çizelge "$has", satır $at) eklendi.',
              'Schedule is empty; the row was added to the only "$rawName" material '
                  '(schedule "$has", line $at).');
        }
      } else {
        final list = [for (final x in cands) '"${sched[x] ?? ''}"'].join(', ');
        c.err(
            r.line,
            'schedule',
            'Çizelge boş ama dosyada "$rawName" adlı birden çok malzeme var (çizelgeler: $list); '
                'satırın hangisine ait olduğu belli değil. schedule ya da material_id doldurun. '
                'Bu adlı malzemelerin hiçbiri alınmadı.',
            'Schedule is empty but the file has more than one "$rawName" material (schedules: $list); '
                'it is unclear which one the row belongs to. Fill in schedule or material_id. '
                'None of the materials with this name were imported.');
        tainted.addAll(cands);
        continue;
      }
    }
    if (schRaw.isNotEmpty) sched.putIfAbsent(g, () => schRaw);
    if (name.isNotEmpty) {
      final l = byName.putIfAbsent(name, () => <_Grp>[]);
      if (!l.contains(g)) l.add(g);
    }
    g.rows.add(r);
  }
  return (groups: groups, orphans: orphans, tainted: tainted);
}

CsvPipe? _buildPipe(_Ctx c, _Sheet s, _Grp g, List<PipeMaterial> existing, Set<String> used) {
  final first = g.rows.first;
  var idCell = '';
  for (final r in g.rows) {
    final v = s.cell(r, 'material_id');
    if (v.isNotEmpty) {
      idCell = v;
      break;
    }
  }
  final idr = _readId(c, first, idCell, (id) {
    final b = Db.materialById(id);
    return b != null && !b.user;
  }, col: 'material_id');

  // malzeme alanları: ilk dolu değer; sonrakiler çelişemez
  String pick(String col) {
    var v = '';
    for (final r in g.rows) {
      final x = s.cell(r, col);
      if (x.isEmpty) continue;
      if (v.isEmpty) {
        v = x;
      } else if (_normKey(x) != _normKey(v)) {
        c.err(r.line, col, 'Aynı malzemenin satırlarında farklı $col: "$x" ≠ "$v".',
            'Different $col within one material: "$x" ≠ "$v".');
      }
    }
    return v;
  }

  final tr = pick('material_tr');
  final en = pick('material_en');
  final group = pick('group');
  final schedule = pick('schedule');
  final standard = pick('standard');
  if (tr.isEmpty) {
    c.err(first.line, 'material_tr', 'Malzeme adı (material_tr) gerekli.',
        'A material name (material_tr) is required.');
  }
  var group2 = 'other';
  if (group.isNotEmpty) {
    final m = Db.materialGroups.where((e) => e == group.toLowerCase());
    if (m.isEmpty) {
      c.warn(first.line, 'group', '"$group" bilinen bir grup değil; "other" kullanıldı.',
          '"$group" is not a known group; "other" was used.');
    } else {
      group2 = m.first;
    }
  }
  double? rough;
  var roughOk = true;
  for (final r in g.rows) {
    final n = _readNum(c, s, r, 'roughness_mm');
    if (!n.ok) {
      roughOk = false;
      continue;
    }
    if (n.value == null) continue;
    if (!_inRange(c, r.line, 'roughness_mm', n.value, 0, 100)) {
      roughOk = false;
      continue;
    }
    if (rough == null) {
      rough = n.value;
    } else if ((rough - n.value!).abs() > 1e-12) {
      roughOk = false;
      c.err(
          r.line,
          'roughness_mm',
          'Aynı malzemenin satırlarında farklı pürüzlülük: ${_fmt(n.value!)} ≠ ${_fmt(rough)}.',
          'Different roughness within one material: ${_fmt(n.value!)} ≠ ${_fmt(rough)}.');
    }
  }
  if (rough == null && roughOk) {
    c.err(first.line, 'roughness_mm', 'Pürüzlülük (roughness_mm) gerekli.',
        'Roughness (roughness_mm) is required.');
  }

  final sizes = <PipeSize>[];
  final seen = <String>{};
  var sizeOk = true;
  const sizeCols = ['nominal', 'dn_mm', 'id_mm', 'od_mm', 'wall_mm', 'weight_kg_m'];
  for (final r in g.rows) {
    if (sizeCols.every((k) => s.cell(r, k).isEmpty)) continue; // ölçüsüz malzeme satırı
    final nominal = s.cell(r, 'nominal');
    if (nominal.isEmpty) {
      sizeOk = false;
      c.err(r.line, 'nominal', 'Ölçü satırında anma ölçüsü (nominal) gerekli.',
          'A size row needs a nominal size (nominal).');
      continue;
    }
    final dn = _readNum(c, s, r, 'dn_mm');
    final id = _readNum(c, s, r, 'id_mm');
    final od = _readNum(c, s, r, 'od_mm');
    final wall = _readNum(c, s, r, 'wall_mm');
    final kg = _readNum(c, s, r, 'weight_kg_m');
    var ok = dn.ok && id.ok && od.ok && wall.ok && kg.ok;
    if (ok && dn.value != null && (dn.value! < 0 || dn.value! != dn.value!.roundToDouble())) {
      ok = false;
      c.err(r.line, 'dn_mm', 'DN tam sayı ve ≥ 0 olmalı.', 'DN must be a whole number ≥ 0.');
    }
    if (ok) {
      ok = _inRange(c, r.line, 'id_mm', id.value, 0, 20000, loOpen: true) &&
          _inRange(c, r.line, 'od_mm', od.value, 0, 20000, loOpen: true) &&
          _inRange(c, r.line, 'wall_mm', wall.value, 0, 5000, loOpen: true) &&
          _inRange(c, r.line, 'weight_kg_m', kg.value, 0, 1e5);
    }
    double? inner = id.value;
    if (ok) {
      if (inner == null) {
        if (od.value != null && wall.value != null) {
          inner = od.value! - 2 * wall.value!;
          if (inner <= 0) {
            ok = false;
            c.err(
                r.line,
                'wall_mm',
                'Et kalınlığı dış çapın yarısından küçük olmalı (iç çap ≤ 0).',
                'Wall thickness must be less than half the outer diameter (inner diameter ≤ 0).');
          }
        } else {
          ok = false;
          c.err(r.line, 'id_mm', 'İç çap yok: id_mm ya da od_mm + wall_mm girin.',
              'Inner diameter missing: give id_mm or od_mm + wall_mm.');
        }
      } else if (od.value != null && od.value! <= inner) {
        ok = false;
        c.err(r.line, 'od_mm', 'Dış çap iç çaptan büyük olmalı.',
            'Outer diameter must be larger than the inner diameter.');
      } else if (od.value != null && wall.value != null) {
        final calc = od.value! - 2 * wall.value!;
        if ((calc - inner).abs() > math.max(0.5, 0.02 * inner)) {
          c.warn(
              r.line,
              'id_mm',
              'id_mm (${_fmt(inner)}) ile od_mm − 2·wall_mm (${_fmt(calc)}) uyuşmuyor; id_mm kullanıldı.',
              'id_mm (${_fmt(inner)}) disagrees with od_mm − 2·wall_mm (${_fmt(calc)}); id_mm was used.');
        }
      }
    }
    if (ok && !seen.add(_normKey(nominal))) {
      ok = false;
      c.err(r.line, 'nominal', 'Bu malzemede "$nominal" ölçüsü iki kez var.',
          'This material lists size "$nominal" twice.');
    }
    if (!ok) {
      sizeOk = false;
      continue;
    }
    sizes.add(PipeSize(
        materialId: '',
        nominal: nominal,
        dnMm: dn.value?.round(),
        idMm: inner!,
        odMm: od.value,
        wallMm: wall.value,
        weightKgM: kg.value));
  }
  if (!idr.ok || tr.isEmpty || rough == null || !roughOk || !sizeOk) return null;

  String? id = idr.id;
  if (id == null) {
    final nk = '${_normKey(tr)}|${_normKey(schedule)}';
    for (final e in existing) {
      if ('${_normKey(e.tr)}|${_normKey(e.schedule)}' == nk) {
        id = e.id;
        break;
      }
    }
  }
  id ??= c.newId();
  if (!used.add(id)) {
    c.err(first.line, 'material_id', '"$id" kimliği dosyada başka bir malzemeyle paylaşılıyor.',
        'Id "$id" is shared with another material in this file.');
    return null;
  }
  final list = [
    for (final z in sizes)
      PipeSize(
          materialId: id,
          nominal: z.nominal,
          dnMm: z.dnMm,
          idMm: z.idMm,
          odMm: z.odMm,
          wallMm: z.wallMm,
          weightKgM: z.weightKgM)
  ]..sort((a, b) => a.idMm.compareTo(b.idMm));
  final m = PipeMaterial.fromJson({
    'id': id,
    'tr': tr,
    'en': en.isEmpty ? tr : en,
    'group': group2,
    'schedule': schedule,
    'roughMm': rough,
    if (standard.isNotEmpty) 'standard': standard,
  }, sizeCount: list.length);
  if (m == null) return null;
  return (material: m, sizes: list);
}

// ====================================================================
// Bağlantı elemanları
// ====================================================================

/// Bağlantı elemanı CSV'sini ayrıştırır. Her satır bir elemandır.
CsvParse<FittingRec> parseFittingsCsv(String text,
    {List<FittingRec> existing = const [], String Function()? newId}) {
  final c = _Ctx(newId ?? UserDb.instance.newId);
  final s = _openSheet(text, CsvKind.fittings, c);
  if (s == null) return CsvParse(const [], c.sorted(), const [], c.rowCount);
  final out = <FittingRec>[];
  final used = <String>{};
  final names = <String>{};
  for (final r in s.rows) {
    final before = c.issues.length;
    final rec = _buildFitting(c, s, r, existing, used, names);
    final failed = c.issues.skip(before).any((i) => i.error);
    if (failed || rec == null) {
      final n = s.cell(r, 'name_tr');
      c.rejected.add(n.isEmpty ? (s.cell(r, 'id').isEmpty ? '?' : s.cell(r, 'id')) : n);
    } else {
      out.add(rec);
    }
  }
  return CsvParse(out, c.sorted(), c.rejected, c.rowCount);
}

FittingRec? _buildFitting(_Ctx c, _Sheet s, CsvRow r, List<FittingRec> existing,
    Set<String> used, Set<String> names) {
  final tr = s.cell(r, 'name_tr');
  var ok = true;
  if (tr.isEmpty) {
    ok = false;
    c.err(r.line, 'name_tr', 'Ad (name_tr) gerekli.', 'A name (name_tr) is required.');
  }
  final idr = _readId(c, r, s.cell(r, 'id'), (id) {
    final b = Db.fittingById(id);
    return b != null && !b.user;
  });
  ok = ok && idr.ok;
  final method = s.cell(r, 'method').isEmpty ? 'K' : s.cell(r, 'method').toUpperCase();
  if (!const ['K', '2K', '3K'].contains(method)) {
    ok = false;
    c.err(
        r.line,
        'method',
        '"${s.cell(r, 'method')}" yöntemi kullanıcı elemanı için geçersiz (K, 2K ya da 3K).',
        'Method "${s.cell(r, 'method')}" is not allowed for user fittings (K, 2K or 3K).');
  }
  final group0 = s.cell(r, 'group');
  var group = 'other';
  if (group0.isNotEmpty) {
    final m = Db.fittingGroups.where((e) => e == group0.toLowerCase());
    if (m.isEmpty) {
      c.warn(r.line, 'group', '"$group0" bilinen bir grup değil; "other" kullanıldı.',
          '"$group0" is not a known group; "other" was used.');
    } else {
      group = m.first;
    }
  }
  final k = _readNum(c, s, r, 'k');
  final k1 = _readNum(c, s, r, 'k1');
  final kinf = _readNum(c, s, r, 'kinf');
  final ki = _readNum(c, s, r, 'ki');
  final kd = _readNum(c, s, r, 'kd');
  ok = ok && k.ok && k1.ok && kinf.ok && ki.ok && kd.ok;
  var dia = true;
  final diaRaw = s.cell(r, 'dia').toLowerCase();
  if (diaRaw.isNotEmpty) {
    if (const ['1', 'true', 'yes', 'evet', 'e', 'y', 'x'].contains(diaRaw)) {
      dia = true;
    } else if (const ['0', 'false', 'no', 'hayir', 'hayır', 'h', 'n'].contains(diaRaw)) {
      dia = false;
    } else {
      ok = false;
      c.err(r.line, 'dia', '"${s.cell(r, 'dia')}" evet/hayır değil.',
          '"${s.cell(r, 'dia')}" is not yes/no.');
    }
  }
  if (!ok) return null;
  for (final e in {
    'k': k.value,
    'k1': k1.value,
    'kinf': kinf.value,
    'ki': ki.value,
    'kd': kd.value
  }.entries) {
    ok = _inRange(c, r.line, e.key, e.value, 0, 1e6) && ok;
  }
  if (!ok) return null;
  double kRef;
  Map<String, Object?> params = const {};
  switch (method) {
    case 'K':
      if (k.value == null) {
        c.err(r.line, 'k', 'K değeri (k) gerekli.', 'A K value (k) is required.');
        return null;
      }
      kRef = k.value!;
      if (kRef > 200) {
        c.warn(r.line, 'k', 'K = ${_fmt(kRef)} olağandışı yüksek.',
            'K = ${_fmt(kRef)} is unusually high.');
      }
    case '2K':
      if (k1.value == null || kinf.value == null) {
        c.err(r.line, k1.value == null ? 'k1' : 'kinf', '2K için k1 ve kinf gerekli.',
            '2K needs k1 and kinf.');
        return null;
      }
      kRef = kinf.value! * (dia ? 1 + 1 / 4.026 : 1);
      params = {'k1': k1.value, 'kinf': kinf.value, 'dia': dia};
    default:
      if (k1.value == null || ki.value == null || kd.value == null) {
        c.err(r.line, 'k1', '3K için k1, ki ve kd gerekli.', '3K needs k1, ki and kd.');
        return null;
      }
      kRef = ki.value! * (1 + kd.value! / math.pow(4.0, 0.3));
      params = {'k1': k1.value, 'ki': ki.value, 'kd': kd.value};
  }
  String? id = idr.id;
  if (id == null) {
    for (final e in existing) {
      if (_normKey(e.tr) == _normKey(tr)) {
        id = e.id;
        break;
      }
    }
  }
  id ??= c.newId();
  if (!used.add(id)) {
    c.err(r.line, 'id', '"$id" kimliği dosyada başka bir elemanla paylaşılıyor.',
        'Id "$id" is shared with another fitting in this file.');
    return null;
  }
  if (!names.add(_normKey(tr))) {
    c.warn(r.line, 'name_tr', '"$tr" adı dosyada birden çok kez geçiyor.',
        'The name "$tr" appears more than once in the file.');
  }
  final en = s.cell(r, 'name_en');
  final size = s.cell(r, 'size_label');
  // sembol: boşsa/sütun yoksa güncellenen kaydın sembolü korunur
  final symRaw = s.cell(r, 'symbol').toLowerCase();
  String? symbol;
  if (symRaw.isEmpty) {
    for (final e in existing) {
      if (e.id == id) symbol = e.symbol;
    }
  } else if (symRaw == genericSymbol || cat.fitCatalog.any((f) => f.id == symRaw)) {
    symbol = symRaw;
  } else {
    c.warn(r.line, 'symbol', '"$symRaw" bilinen bir sembol değil; türe göre sembol kullanılır.',
        '"$symRaw" is not a known symbol; the symbol follows the type.');
  }
  return FittingRec(
    id: id,
    tr: tr,
    en: en.isEmpty ? tr : en,
    group: group,
    sizeLabel: size.isEmpty ? null : size,
    k: kRef,
    method: method,
    params: params,
    symbol: symbol,
    user: true,
  );
}

// ====================================================================
// Dışa aktarma
// ====================================================================

/// Sayıyı kısa ve gidiş-dönüşe dayanıklı yazar (10 anlamlı basamak; tam sayılarda ondalık yok).
String _fmt(double v, {bool comma = false}) {
  if (!v.isFinite) return '';
  final d = double.parse(v.toStringAsPrecision(10));
  final s = (d == d.roundToDouble() && d.abs() < 1e15) ? d.toInt().toString() : d.toString();
  return comma ? s.replaceAll('.', ',') : s;
}

/// Satırlardan CSV metni (RFC 4180 tırnaklama, CRLF).
String csvEncode(List<List<String>> rows, {String sep = ','}) {
  String cell(String v) {
    if (v.contains(sep) ||
        v.contains('"') ||
        v.contains('\n') ||
        v.contains('\r') ||
        v != v.trim()) {
      return '"${v.replaceAll('"', '""')}"';
    }
    return v;
  }

  return rows.map((r) => r.map(cell).join(sep)).join('\r\n');
}

/// Kullanıcı akışkanlarını CSV'ye çevirir (her sıcaklık noktası bir satır, kimlik her satırda).
/// [decimalComma] true ise sayılarda ondalık virgül (ayırıcı `;` olmalı).
String fluidsToCsv(List<FluidRec> list, {String sep = ',', bool decimalComma = false}) {
  String n(double? v) => v == null ? '' : _fmt(v, comma: decimalComma);
  final rows = <List<String>>[csvHeaders(CsvKind.fluids)];
  for (final f in list) {
    final pts = f.points.isEmpty ? [FluidPoint(f.tempC, f.rho, f.mu, f.pvPa)] : f.points;
    for (var i = 0; i < pts.length; i++) {
      final p = pts[i];
      rows.add([
        f.id,
        i == 0 ? f.tr : '',
        i == 0 ? (f.en == f.tr ? '' : f.en) : '',
        i == 0 ? f.group : '',
        n(p.tempC),
        n(p.rho),
        n(p.mu * 1000),
        n(p.pvPa == null ? null : p.pvPa! / 1000),
        i == 0 ? (f.formula ?? '') : '',
      ]);
    }
  }
  return csvEncode(rows, sep: sep);
}

/// Kullanıcı boru malzemelerini (ölçüleriyle) CSV'ye çevirir; malzeme alanları her satırda tekrarlanır.
String pipesToCsv(List<PipeMaterial> list, List<PipeSize> Function(String materialId) sizesOf,
    {String sep = ',', bool decimalComma = false}) {
  String n(double? v) => v == null ? '' : _fmt(v, comma: decimalComma);
  final rows = <List<String>>[csvHeaders(CsvKind.pipes)];
  for (final m in list) {
    List<String> head() => [
          m.id,
          m.tr,
          m.en == m.tr ? '' : m.en,
          m.group,
          m.schedule,
          n(m.roughMm),
          m.standard ?? '',
        ];
    final sizes = sizesOf(m.id);
    if (sizes.isEmpty) rows.add([...head(), '', '', '', '', '', '']);
    for (final z in sizes) {
      rows.add([
        ...head(),
        z.nominal,
        z.dnMm?.toString() ?? '',
        n(z.idMm),
        n(z.odMm),
        n(z.wallMm),
        n(z.weightKgM),
      ]);
    }
  }
  return csvEncode(rows, sep: sep);
}

/// Kullanıcı bağlantı elemanlarını CSV'ye çevirir (K / 2K / 3K).
String fittingsToCsv(List<FittingRec> list, {String sep = ',', bool decimalComma = false}) {
  String n(Object? v) => v is num ? _fmt(v.toDouble(), comma: decimalComma) : '';
  final sym = list.any((f) => f.symbol != null);
  final rows = <List<String>>[
    [...csvHeaders(CsvKind.fittings), if (sym) ...csvOptionalHeaders(CsvKind.fittings)]
  ];
  for (final f in list) {
    rows.add([
      f.id,
      f.tr,
      f.en == f.tr ? '' : f.en,
      f.group,
      f.method,
      f.method == 'K' ? n(f.k) : '',
      f.sizeLabel ?? '',
      n(f.params['k1']),
      n(f.params['kinf']),
      f.method == '2K' ? (((f.params['dia'] as bool?) ?? true) ? 'yes' : 'no') : '',
      n(f.params['ki']),
      n(f.params['kd']),
      if (sym) f.symbol ?? '',
    ]);
  }
  return csvEncode(rows, sep: sep);
}

/// Şablon: başlık + örnek satırlar (örnek kayıtların adları "ÖRNEK" ile başlar; silinmeli).
String csvTemplate(CsvKind kind, {String sep = ',', bool decimalComma = false}) {
  String d(String v) => decimalComma ? v.replaceAll('.', ',') : v;
  final head = csvHeaders(kind);
  final List<List<String>> ex = switch (kind) {
    CsvKind.fluids => [
        ['', 'ÖRNEK akışkan', 'SAMPLE fluid', 'oil', '20', '870', d('45.5'), '', ''],
        ['', 'ÖRNEK akışkan', '', '', '40', '858', d('21.2'), '', ''],
      ],
    CsvKind.pipes => [
        ['', 'ÖRNEK boru', 'SAMPLE pipe', 'plastic', 'PN10', d('0.007'), '', '63 mm', '', d('51.4'), '63', d('5.8'), ''],
        ['', 'ÖRNEK boru', 'SAMPLE pipe', 'plastic', 'PN10', d('0.007'), '', '75 mm', '', '', '75', d('6.8'), ''],
      ],
    CsvKind.fittings => [
        ['', 'ÖRNEK vana', 'SAMPLE valve', 'valve', 'K', d('2.5'), '', '', '', '', '', ''],
        ['', 'ÖRNEK 2K dirsek', 'SAMPLE 2K elbow', 'elbow', '2K', '', '', '800', d('0.25'), 'yes', '', ''],
      ],
  };
  return csvEncode([head, ...ex], sep: sep);
}
