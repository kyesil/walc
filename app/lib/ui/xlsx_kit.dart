/// Küçük, bağımlılığı az xlsx (OOXML elektronik tablo) yazıcısı.
///
/// Dosya bir zip içindeki birkaç XML'den oluşur; zip `archive` paketiyle yazılır.
/// Sayılar sayı hücresi, metinler satır içi metin hücresi olarak saklanır; ilk satır
/// (başlık) kalın yazılır ve dondurulur. Formül, birleştirme, renk yoktur.
/// ```dart
/// await saveXlsx(context, 'pompa', [
///   XlsxSheet(t('Noktalar', 'Points'), rows: [
///     ['Q (m³/h)', 'H (m)'], [10, 32.5], [20, 30.1],
///   ]),
/// ]);
/// ```
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:material_ui/material_ui.dart';

import 'export.dart';

/// xlsx dosyasının MIME türü.
const xlsxMime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/// Bir çalışma sayfası. [rows] hücreleri: `num` → sayı hücresi (NaN/sonsuz → boş),
/// `bool` → mantıksal, `null` → boş, `DateTime` → `yyyy-aa-gg ss:dd` metni,
/// diğer her şey `toString()` metni. [header] true ise ilk satır kalın ve dondurulmuş.
class XlsxSheet {
  final String name;
  final List<List<Object?>> rows;
  final bool header;

  const XlsxSheet(this.name, {required this.rows, this.header = true});
}

/// Sayfa adı kuralları: en çok 31 karakter, `[]:*?/\` yok, boş değil, benzersiz.
List<String> xlsxSheetNames(List<XlsxSheet> sheets) {
  final used = <String>{};
  final out = <String>[];
  for (var i = 0; i < sheets.length; i++) {
    var n = sheets[i].name.replaceAll(RegExp(r"[\[\]:*?/\\]"), ' ').trim();
    n = n.replaceAll(RegExp(r"^'+|'+$"), '');
    if (n.isEmpty) n = 'Sheet${i + 1}';
    if (n.length > 31) n = n.substring(0, 31);
    var cand = n;
    var k = 2;
    while (used.contains(cand.toLowerCase())) {
      final suffix = ' ($k)';
      cand = (n.length + suffix.length > 31 ? n.substring(0, 31 - suffix.length) : n) + suffix;
      k++;
    }
    used.add(cand.toLowerCase());
    out.add(cand);
  }
  return out;
}

/// Sütun harfi (0 → A, 25 → Z, 26 → AA).
String xlsxColumn(int index) {
  var i = index + 1;
  final b = StringBuffer();
  final chars = <int>[];
  while (i > 0) {
    final r = (i - 1) % 26;
    chars.add(65 + r);
    i = (i - 1) ~/ 26;
  }
  for (final c in chars.reversed) {
    b.writeCharCode(c);
  }
  return b.toString();
}

String _esc(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    switch (r) {
      case 0x26:
        b.write('&amp;');
      case 0x3C:
        b.write('&lt;');
      case 0x3E:
        b.write('&gt;');
      case 0x22:
        b.write('&quot;');
      default:
        // XML 1.0'da yasak denetim karakterleri atlanır (sekme, satır sonu kalır)
        if (r < 0x20 && r != 0x09 && r != 0x0A && r != 0x0D) continue;
        if (r == 0xFFFE || r == 0xFFFF) continue;
        b.writeCharCode(r);
    }
  }
  return b.toString();
}

String _num(num v) {
  if (v is int) return '$v';
  final d = v.toDouble();
  if (d == d.truncateToDouble() && d.abs() < 1e15) return d.toInt().toString();
  return d.toString(); // 1.5, 1e-7 (xsd:double sözlüksel biçimi)
}

String _dateText(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

/// Hücre metninin genişlik tahmini için gösterim uzunluğu.
int _displayLen(Object? v) => switch (v) {
      null => 0,
      num n => (n.isNaN || n.isInfinite) ? 0 : _num(n).length,
      DateTime _ => 16,
      _ => v.toString().split('\n').map((l) => l.length).fold(0, math.max),
    };

String _sheetXml(XlsxSheet s) {
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n')
    ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">');
  final hasHeader = s.header && s.rows.isNotEmpty;
  if (hasHeader) {
    b.write('<sheetViews><sheetView workbookViewId="0">'
        '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
        '</sheetView></sheetViews>');
  }
  // sütun genişlikleri (karakter sayısından; 8…60)
  final widths = <int>[];
  for (final row in s.rows) {
    for (var c = 0; c < row.length; c++) {
      final l = _displayLen(row[c]);
      if (c >= widths.length) widths.add(0);
      if (l > widths[c]) widths[c] = l;
    }
  }
  if (widths.isNotEmpty) {
    b.write('<cols>');
    for (var c = 0; c < widths.length; c++) {
      final w = (widths[c] + 2).clamp(8, 60);
      b.write('<col min="${c + 1}" max="${c + 1}" width="$w" customWidth="1"/>');
    }
    b.write('</cols>');
  }
  b.write('<sheetData>');
  for (var r = 0; r < s.rows.length; r++) {
    final row = s.rows[r];
    final style = hasHeader && r == 0 ? ' s="1"' : '';
    b.write('<row r="${r + 1}">');
    for (var c = 0; c < row.length; c++) {
      final ref = '${xlsxColumn(c)}${r + 1}';
      final v = row[c];
      switch (v) {
        case null:
          if (style.isNotEmpty) b.write('<c r="$ref"$style/>');
        case num n when n.isNaN || n.isInfinite:
          if (style.isNotEmpty) b.write('<c r="$ref"$style/>');
        case num n:
          b.write('<c r="$ref"$style><v>${_num(n)}</v></c>');
        case bool x:
          b.write('<c r="$ref"$style t="b"><v>${x ? 1 : 0}</v></c>');
        default:
          final txt = v is DateTime ? _dateText(v) : v.toString();
          final keep = txt != txt.trim() || txt.contains('\n') ? ' xml:space="preserve"' : '';
          b.write('<c r="$ref"$style t="inlineStr"><is><t$keep>${_esc(txt)}</t></is></c>');
      }
    }
    b.write('</row>');
  }
  b.write('</sheetData></worksheet>');
  return b.toString();
}

const _contentTypesHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/xl/workbook.xml" '
    'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
    '<Override PartName="/xl/styles.xml" '
    'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>';

const _rootRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" '
    'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
    'Target="xl/workbook.xml"/></Relationships>';

const _styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<fonts count="2"><font><sz val="11"/></font>'
    '<font><b/><sz val="11"/></font></fonts>'
    '<fills count="2"><fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill></fills>'
    '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
    '</styleSheet>';

/// Sayfalardan xlsx dosya baytları (saf; Flutter gerektirmez).
/// Boş listede tek boş sayfa yazılır (dosya yine geçerli olsun).
Uint8List buildXlsx(List<XlsxSheet> sheets) {
  final list = sheets.isEmpty ? const [XlsxSheet('Sheet1', rows: [])] : sheets;
  final names = xlsxSheetNames(list);
  final a = Archive();
  void add(String name, String xml) => a.addFile(ArchiveFile.bytes(name, utf8.encode(xml)));

  final ct = StringBuffer(_contentTypesHead);
  final wb = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>');
  final rels = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
  for (var i = 0; i < list.length; i++) {
    final n = i + 1;
    ct.write('<Override PartName="/xl/worksheets/sheet$n.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    wb.write('<sheet name="${_esc(names[i])}" sheetId="$n" r:id="rId$n"/>');
    rels.write('<Relationship Id="rId$n" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
        'Target="worksheets/sheet$n.xml"/>');
  }
  final stylesId = list.length + 1;
  rels.write('<Relationship Id="rId$stylesId" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
      'Target="styles.xml"/></Relationships>');
  ct.write('</Types>');
  wb.write('</sheets></workbook>');

  add('[Content_Types].xml', ct.toString());
  add('_rels/.rels', _rootRels);
  add('xl/workbook.xml', wb.toString());
  add('xl/_rels/workbook.xml.rels', rels.toString());
  add('xl/styles.xml', _styles);
  for (var i = 0; i < list.length; i++) {
    add('xl/worksheets/sheet${i + 1}.xml', _sheetXml(list[i]));
  }
  return ZipEncoder().encodeBytes(a);
}

/// xlsx dosyasını üretir ve dışa verir (web: indirme, mobil: paylaşım sayfası).
/// [fileName] `.xlsx` ile bitmiyorsa eklenir; ad [safeFileName] ile sadeleştirilir.
Future<void> saveXlsx(BuildContext context, String fileName, List<XlsxSheet> sheets) {
  var name = fileName.toLowerCase().endsWith('.xlsx')
      ? fileName.substring(0, fileName.length - 5)
      : fileName;
  name = '${safeFileName(name)}.xlsx';
  return saveBytes(context, name, buildXlsx(sheets), xlsxMime);
}
