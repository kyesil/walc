import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/app_info.dart';
import '../core/settings.dart';
import 'common.dart';

// ---- renkler (design-system MASTER.md) ----
const pdfNavy = PdfColor.fromInt(0xFF1E3A5F);
const pdfGrey = PdfColor.fromInt(0xFF475569);
const pdfLine = PdfColor.fromInt(0xFFD5DCE5);
const pdfWarn = PdfColor.fromInt(0xFF9A3412);
const pdfWarnBg = PdfColor.fromInt(0xFFFFF7ED);

/// Gömülü Roboto'da olmayan karakterleri benzerleriyle değiştirir (ör. "→" → "›", "H₂O" → "H2O").
String pdfSafe(String s) {
  const map = {
    '→': '›', '←': '‹', '↑': '^', '↓': 'v', '⇒': '=>',
    '₀': '0', '₁': '1', '₂': '2', '₃': '3', '₄': '4', '₅': '5', '₆': '6', '₇': '7', '₈': '8', '₉': '9',
    '⁰': '0', '⁴': '4', '⁵': '5', '⁶': '6', '⁷': '7', '⁸': '8', '⁹': '9', '⁻': '-', '⁺': '+',
    '✓': '+', '✔': '+', '✗': 'x', '⚠': '!', '∅': 'Ø', '⌀': 'Ø', '∠': '°', '≅': '≈', '∝': '~',
  };
  if (!s.runes.any((r) => r > 0x2000)) return s;
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    b.write(map[ch] ?? ch);
  }
  return b.toString();
}

/// Rapor logosu için en büyük dosya boyutu (bayt). Ayarlarda base64 saklanır.
const maxLogoBytes = 300 * 1024;

/// Logo baytlarının türü: `png` | `jpeg` | null (desteklenmeyen / bozuk başlık).
String? reportLogoKind(List<int> b) {
  if (b.length >= 8 &&
      b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 &&
      b[4] == 0x0D && b[5] == 0x0A && b[6] == 0x1A && b[7] == 0x0A) {
    return 'png';
  }
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'jpeg';
  return null;
}

/// Ayardaki logo (base64) geçerliyse baytları; yoksa/bozuksa null.
Uint8List? reportLogoBytes(ReportOptions r) {
  if (r.logoB64.isEmpty) return null;
  try {
    final b = base64Decode(r.logoB64);
    return reportLogoKind(b) == null ? null : b;
  } catch (_) {
    return null;
  }
}

/// Rapor başlığındaki logo bloğu (en çok 120 × 34 pt).
pw.Widget _logoWidget(Uint8List b) => pw.ConstrainedBox(
    constraints: const pw.BoxConstraints(maxWidth: 120, maxHeight: 34),
    child: pw.Image(pw.MemoryImage(b), height: 34, fit: pw.BoxFit.contain));

/// Logo baytları rapora gerçekten gömülebiliyor mu: başlıktaki gibi küçük bir PDF'e çizip kaydeder.
/// Yalnız başlık (sihirli bayt) denetimi yetmez: PNG piksel verisi (IDAT) ancak kayıt sırasında
/// çözülür; yarım inmiş/bozuk bir dosya [reportLogoKind]'dan geçip raporu kırabilir.
Future<bool> reportLogoRenders(List<int> bytes) async {
  if (reportLogoKind(bytes) == null) return false;
  try {
    final b = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final doc = pw.Document();
    doc.addPage(pw.Page(pageFormat: PdfPageFormat.a6, build: (_) => _logoWidget(b)));
    await doc.save();
    return true;
  } catch (_) {
    return false;
  }
}

/// Seçilebilir rapor bölümü.
class ReportSection {
  final String id;
  final String title;

  /// Bölüm içeriği (başlık [PdfKit.sectionTitle] ile otomatik eklenir, [showTitle] false değilse).
  final List<pw.Widget> Function(PdfKit k) build;

  /// Seçim sayfasında varsayılan olarak işaretli mi.
  final bool defaultOn;
  final bool showTitle;

  const ReportSection({
    required this.id,
    required this.title,
    required this.build,
    this.defaultOn = true,
    this.showTitle = true,
  });
}

/// Ortak PDF rapor iskeleti: fontlar, başlık/altbilgi, tablolar, uyarı kutusu, görsel.
/// ```dart
/// final kit = await PdfKit.load(t, settings: store.settings);
/// final bytes = await kit.build(title: t('POMPA RAPORU','PUMP REPORT'), project: p.name,
///     sections: sections, include: chosenIds, summary: [kit.summaryBand([...])]);
/// await saveBytes(context, '${safeFileName(p.name)}.pdf', bytes, 'application/pdf');
/// ```
class PdfKit {
  final T t;
  final AppSettings settings;
  final pw.Font regular, bold;

  PdfKit._(this.t, this.settings, this.regular, this.bold);

  /// Logo kayıt sırasında çözülemediyse true: [header] logosuz çizer (rapor yine üretilir).
  bool _logoOff = false;

  static pw.Font? _r, _b;

  /// Fontları yükler (bir kez önbelleğe alınır).
  static Future<PdfKit> load(T t, {AppSettings? settings}) async {
    _r ??= pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Regular.ttf'));
    _b ??= pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
    return PdfKit._(t, settings ?? AppSettings(), _r!, _b!);
  }

  /// Yazı boyutu × rapor ölçeği.
  double _f(double v) => v * settings.report.fontScale;

  /// Ayardaki kağıt (A4 / Letter).
  PdfPageFormat get pageFormat => settings.report.paper == 'Letter' ? PdfPageFormat.letter : PdfPageFormat.a4;

  pw.ThemeData get theme => pw.ThemeData.withFont(base: regular, bold: bold);

  /// Rapor tarih metni (gg.aa.yyyy ss:dd).
  static String dateText(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  pw.TextStyle get _small => pw.TextStyle(fontSize: _f(8), color: pdfGrey);

  /// Sayfa başlığı: tür başlığı, proje adı, çalışma alanı, tarih, (varsa) firma/logo.
  pw.Widget header({required String title, required String project, String? workspace, DateTime? date}) {
    final r = settings.report;
    pw.Widget? logo;
    final logoBytes = _logoOff ? null : reportLogoBytes(r);
    if (logoBytes != null) {
      try {
        logo = _logoWidget(logoBytes);
      } catch (_) {}
    }
    final meta = [
      if (r.company.isNotEmpty) r.company,
      if (workspace != null && workspace.isNotEmpty) workspace,
      dateText(date ?? DateTime.now()),
      if (r.author.isNotEmpty) '${t('Hazırlayan', 'Prepared by')}: ${r.author}',
    ];
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        if (logo != null) ...[logo, pw.SizedBox(width: 10)],
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(pdfSafe(title.toUpperCase()),
                style: pw.TextStyle(fontSize: _f(9), fontWeight: pw.FontWeight.bold, color: pdfNavy)),
            pw.Text(pdfSafe(project), style: pw.TextStyle(fontSize: _f(20), fontWeight: pw.FontWeight.bold)),
          ]),
        ),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          for (final m in meta) pw.Text(pdfSafe(m), style: pw.TextStyle(fontSize: _f(8.5), color: pdfGrey)),
        ]),
      ]),
      pw.Divider(color: pdfNavy, thickness: 1.5),
    ]);
  }

  /// Altbilgi: "Walculator" + sayfa x / y.
  pw.Widget footer(pw.Context c) =>
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text(appName, style: _small),
        pw.Text('${c.pageNumber} / ${c.pagesCount}', style: _small),
      ]);

  pw.Widget sectionTitle(String s) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
      child: pw.Text(pdfSafe(s.toUpperCase()),
          style: pw.TextStyle(fontSize: _f(9), fontWeight: pw.FontWeight.bold, color: pdfNavy)));

  /// Ana sonuç bandı (lacivert zemin, beyaz büyük değerler).
  pw.Widget summaryBand(List<(String, String)> items) => pw.Container(
        padding: const pw.EdgeInsets.all(12),
        color: pdfNavy,
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          for (final (k, v) in items)
            pw.Flexible(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text(pdfSafe(k), style: pw.TextStyle(fontSize: _f(8), color: PdfColors.white)),
                pw.Text(pdfSafe(v),
                    style: pw.TextStyle(fontSize: _f(15), fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
              ]),
            ),
        ]),
      );

  /// İki sütunlu anahtar–değer tablosu.
  pw.Widget kvTable(List<(String, String)> rows, {double keyFlex = 2, double valueFlex = 3}) => pw.Table(
        border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: pdfLine, width: 0.5)),
        columnWidths: {0: pw.FlexColumnWidth(keyFlex), 1: pw.FlexColumnWidth(valueFlex)},
        children: [
          for (final (k, v) in rows)
            pw.TableRow(children: [
              pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 3),
                  child: pw.Text(pdfSafe(k), style: pw.TextStyle(fontSize: _f(9), color: pdfGrey))),
              pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 3),
                  child: pw.Text(pdfSafe(v), style: pw.TextStyle(fontSize: _f(9), fontWeight: pw.FontWeight.bold))),
            ]),
        ],
      );

  /// Veri tablosu (lacivert başlık). [numeric] sütunları sağa hizalanır.
  pw.Widget dataTable({
    required List<String> headers,
    required List<List<String>> rows,
    Set<int> numeric = const {},
    Map<int, double>? flex,
    double fontSize = 8,
  }) =>
      pw.TableHelper.fromTextArray(
        headerStyle: pw.TextStyle(fontSize: _f(fontSize), fontWeight: pw.FontWeight.bold, color: PdfColors.white),
        headerDecoration: const pw.BoxDecoration(color: pdfNavy),
        cellStyle: pw.TextStyle(fontSize: _f(fontSize)),
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: pdfLine, width: 0.5)),
        columnWidths: flex == null ? null : {for (final e in flex.entries) e.key: pw.FlexColumnWidth(e.value)},
        headerAlignments: {for (final i in numeric) i: pw.Alignment.centerRight},
        cellAlignments: {for (final i in numeric) i: pw.Alignment.centerRight},
        headers: [for (final h in headers) pdfSafe(h)],
        data: [
          for (final r in rows) [for (final c in r) pdfSafe(c)]
        ],
      );

  /// Uyarı kutusu (boş listede boş widget).
  pw.Widget warningBox(List<String> warnings, {String? title}) {
    if (warnings.isEmpty) return pw.SizedBox();
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 8),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
          color: pdfWarnBg, border: pw.Border.all(color: pdfWarn, width: 0.8)),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(pdfSafe(title ?? t('Uyarılar', 'Warnings')),
            style: pw.TextStyle(fontSize: _f(9), fontWeight: pw.FontWeight.bold, color: pdfWarn)),
        for (final w in warnings)
          pw.Padding(
              padding: const pw.EdgeInsets.only(top: 2),
              child: pw.Text('• ${pdfSafe(w)}', style: pw.TextStyle(fontSize: _f(9), color: pdfWarn))),
      ]),
    );
  }

  /// Görsel bloğu (PNG/JPEG baytları), isteğe bağlı alt yazı.
  pw.Widget imageBlock(Uint8List bytes, {String? caption, double height = 230}) =>
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Container(
            height: height,
            alignment: pw.Alignment.center,
            decoration: pw.BoxDecoration(border: pw.Border.all(color: pdfLine, width: 0.5)),
            child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain)),
        if (caption != null)
          pw.Padding(
              padding: const pw.EdgeInsets.only(top: 3),
              child: pw.Text(pdfSafe(caption), style: _small)),
      ]);

  /// Küçük gri açıklama metni (yöntem notu vb.).
  pw.Widget note(String s) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 10),
      child: pw.Text(pdfSafe(s), style: pw.TextStyle(fontSize: _f(7.5), color: pdfGrey)));

  /// Raporu üretir. [include] null ise `settings.report.hidden` dışındaki varsayılan-açık bölümler.
  ///
  /// Ayardaki logo kayıt sırasında çözülemezse (ör. PNG piksel verisi bozuk) rapor logosuz
  /// yeniden üretilir; logo genel bir ayar olduğundan tek bozuk dosya hiçbir raporu kırmamalı.
  Future<Uint8List> build({
    required String title,
    required String project,
    String? workspace,
    required List<ReportSection> sections,
    Set<String>? include,
    List<pw.Widget> summary = const [],
    PdfPageFormat? pageFormat,
  }) async {
    final ids = include ?? defaultSectionIds(sections, settings);
    final now = DateTime.now();
    Future<Uint8List> compose() {
      final doc = pw.Document(theme: theme, title: pdfSafe('$title - $project'), creator: appName);
      doc.addPage(pw.MultiPage(
        pageFormat: pageFormat ?? this.pageFormat,
        margin: const pw.EdgeInsets.all(32),
        header: (c) => c.pageNumber == 1
            ? header(title: title, project: project, workspace: workspace, date: now)
            : pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 6),
                child: pw.Text(pdfSafe('$project · $title'), style: _small)),
        footer: footer,
        build: (c) => [
          ...summary,
          for (final s in sections)
            if (ids.contains(s.id)) ...[
              if (s.showTitle) sectionTitle(s.title),
              ...s.build(this),
            ],
        ],
      ));
      return doc.save();
    }

    try {
      return await compose();
    } catch (_) {
      // Hata logodan mı? Logo tek başına çizilebiliyorsa sorun başka yerde: hatayı aynen ilet.
      final logo = _logoOff ? null : reportLogoBytes(settings.report);
      if (logo == null || await reportLogoRenders(logo)) rethrow;
      _logoOff = true; // bu kit için logo kapalı kalır (aynı bayt yine bozulur)
      return compose();
    }
  }
}

/// Ayarlara göre varsayılan seçili bölüm kimlikleri.
Set<String> defaultSectionIds(List<ReportSection> sections, AppSettings settings) => {
      for (final s in sections)
        if (s.defaultOn && settings.report.shows(s.id)) s.id
    };

/// Bölüm seçim sayfası (AG-164, TB-075/076). Seçilen kimlikleri döndürür; vazgeçilirse null.
/// Seçim ayarlara kaydedilir (bir sonraki raporda hatırlanır).
Future<Set<String>?> showReportOptions(BuildContext context, List<ReportSection> sections,
    {Set<String>? initial}) async {
  final store = context.getInheritedWidgetOfExactType<StoreScope>()?.notifier;
  final settings = store?.settings ?? AppSettings();
  final chosen = {...(initial ?? defaultSectionIds(sections, settings))};
  final t = T.of(context);
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(t('Rapor bölümleri', 'Report sections'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final s in sections)
                  CheckboxListTile(
                    value: chosen.contains(s.id),
                    title: Text(s.title),
                    onChanged: (v) => setS(() => v == true ? chosen.add(s.id) : chosen.remove(s.id)),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                onPressed: chosen.isEmpty ? null : () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: Text(t('PDF oluştur', 'Create PDF')),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
  if (ok != true) return null;
  if (store != null) {
    final hidden = {...settings.report.hidden};
    for (final s in sections) {
      chosen.contains(s.id) ? hidden.remove(s.id) : hidden.add(s.id);
    }
    store.updateSettings((st) => st.report.hidden = hidden.toList());
  }
  return chosen;
}
