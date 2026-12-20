import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'export_save_io.dart' if (dart.library.js_interop) 'export_save_web.dart';

/// Dosya adı için güvenli metin (Türkçe harfler sadeleştirilir, boşluk → _).
String safeFileName(String s, {String fallback = 'walc'}) {
  const map = {
    'ç': 'c', 'Ç': 'C', 'ğ': 'g', 'Ğ': 'G', 'ı': 'i', 'İ': 'I',
    'ö': 'o', 'Ö': 'O', 'ş': 's', 'Ş': 'S', 'ü': 'u', 'Ü': 'U',
  };
  final b = StringBuffer();
  for (final ch in s.trim().split('')) {
    b.write(map[ch] ?? ch);
  }
  final r = b
      .toString()
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
  return r.isEmpty ? fallback : r;
}

void _snack(BuildContext context, String msg) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

/// Baytları dosya olarak verir. Web: tarayıcı indirmesi; mobil: paylaşım sayfası.
/// Hata olursa kullanıcıya bildirim gösterir.
Future<void> saveBytes(
    BuildContext context, String filename, List<int> bytes, String mime) async {
  final t = T.of(context);
  try {
    await platformSaveBytes(filename, bytes, mime);
  } catch (e) {
    if (context.mounted) {
      _snack(context, t('Dosya kaydedilemedi: $e', 'Could not save the file: $e'));
    }
  }
}

/// Metni dosya olarak verir. `.csv` dosyalarına varsayılan olarak UTF-8 BOM eklenir
/// (tablolama programları Türkçe karakterleri doğru açsın).
Future<void> saveText(BuildContext context, String filename, String text,
    {String? mime, bool? bom}) {
  final isCsv = filename.toLowerCase().endsWith('.csv');
  final withBom = bom ?? isCsv;
  final bytes = <int>[if (withBom) ...[0xEF, 0xBB, 0xBF], ...utf8.encode(text)];
  return saveBytes(context, filename, bytes,
      mime ?? (isCsv ? 'text/csv;charset=utf-8' : 'text/plain;charset=utf-8'));
}

/// Panoya kopyalar ve kısa bildirim gösterir.
Future<void> copyText(BuildContext context, String text, {String? message}) async {
  final t = T.of(context);
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) _snack(context, message ?? t('Panoya kopyalandı', 'Copied to clipboard'));
}

/// CSV ayırıcı: Türkçe (ondalık virgül) için `;`, İngilizce için `,`.
String csvSeparator(T t) => t.isTr ? ';' : ',';

/// Satırlardan CSV metni (RFC 4180 tırnaklama, satır sonu CRLF).
String toCsv(List<List<Object?>> rows, {String sep = ','}) {
  String cell(Object? v) {
    final s = v?.toString() ?? '';
    if (s.contains(sep) || s.contains('"') || s.contains('\n') || s.contains('\r')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  return rows.map((r) => r.map(cell).join(sep)).join('\r\n');
}
