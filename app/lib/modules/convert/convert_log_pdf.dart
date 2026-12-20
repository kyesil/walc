/// Birim çevirici günlüğünü PDF olarak üretir (PdfKit ile) ve açar / yazdırır.
library;

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../core/settings.dart';
import '../../ui/common.dart';
import '../../ui/export.dart';
import '../../ui/pdf_kit.dart';
import '../../ui/unit_field.dart' show settingsOf;
import 'convert_log.dart';

/// Günlük PDF'i: en eski kayıt üstte (numaralı), varsa not sütunuyla.
///
/// [settings] kâğıt boyu, yazı ölçeği, firma ve logoyu belirler. Boş günlükte de geçerli
/// (yalnız başlık ve "kayıt yok" notu içeren) bir PDF üretilir.
Future<Uint8List> buildConvertLogPdf(
  T t,
  AppSettings settings,
  List<ConvertLogEntry> log,
) async {
  final kit = await PdfKit.load(t, settings: settings);
  final ordered = log.reversed.toList();
  final hasNote = ordered.any((e) => e.note.isNotEmpty);
  final headers = [
    '#',
    t('Dönüşüm', 'Conversion'),
    if (hasNote) t('Not', 'Note'),
  ];
  final rows = [
    for (final (i, e) in ordered.indexed)
      ['${i + 1}', e.text, if (hasNote) e.note],
  ];
  final sections = [
    ReportSection(
      id: 'c.log',
      title: t('Dönüşümler', 'Conversions'),
      build: (k) => [
        if (rows.isEmpty)
          k.note(t('Günlükte kayıt yok.', 'The log has no entries.'))
        else
          k.dataTable(
            headers: headers,
            rows: rows,
            flex: {0: 0.5, 1: 4, if (hasNote) 2: 3},
          ),
      ],
    ),
  ];
  return kit.build(
    title: t('Birim çevirici günlüğü', 'Unit converter log'),
    project: t('Dönüşüm günlüğü', 'Conversion log'),
    sections: sections,
    summary: [
      kit.summaryBand([(t('Kayıt sayısı', 'Entries'), '${ordered.length}')]),
    ],
  );
}

/// PDF'i dosya olarak verir (web: indirme, mobil: paylaşım sayfası; çoğu cihazda "aç").
Future<void> openConvertLogPdf(
  BuildContext context,
  List<ConvertLogEntry> log,
) async {
  final t = T.of(context);
  final settings = settingsOf(context);
  final bytes = await buildConvertLogPdf(t, settings, log);
  if (!context.mounted) return;
  await saveBytes(
    context,
    'walc-donusum-gunlugu.pdf',
    bytes,
    'application/pdf',
  );
}

/// PDF'i sistemin yazdırma penceresine gönderir.
Future<void> printConvertLog(
  BuildContext context,
  List<ConvertLogEntry> log,
) async {
  final t = T.of(context);
  final settings = settingsOf(context);
  final bytes = await buildConvertLogPdf(t, settings, log);
  try {
    await Printing.layoutPdf(
      name: 'walc-donusum-gunlugu',
      onLayout: (_) async => bytes,
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(t('Yazdırılamadı: $e', 'Could not print: $e'))),
      );
  }
}
