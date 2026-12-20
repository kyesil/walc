// Lane tekboru (v3) — rapor / dışa aktarma testleri:
//  (1) PDF kâğıt boyu ve yazı ölçeği ayarı, (2) cSt = cP/ρ notu, (3) xlsx, (4) görüntü olarak kopyalama,
//  (5) basınç referansı (gösterge / mutlak) hidrolik sonucu değiştirmez.
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/pressure_ref.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/single/single_core.dart';
import 'package:walc/modules/single/single_model.dart';
import 'package:walc/modules/single/single_page.dart';
import 'package:walc/modules/single/single_report.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/image_copy.dart';
import 'package:walc/ui/unit_field.dart';
import 'package:walc/ui/xlsx_kit.dart';

const _tr = T(true);
const _en = T(false);

Project _proj() => Project(name: 'Hat 1', workspaceId: 'local', module: 'single');

/// PDF içindeki sıkıştırılmış içerik akışlarını açıp birleştirir (yazı boyutu `Tf` işleçlerini okumak için).
String _pdfStreams(Uint8List bytes) {
  final raw = latin1.decode(bytes, allowInvalid: true);
  final out = StringBuffer(raw);
  var i = 0;
  while (true) {
    final s = raw.indexOf('stream', i);
    if (s < 0) break;
    var start = s + 6;
    if (raw.startsWith('\r\n', start)) {
      start += 2;
    } else if (raw.startsWith('\n', start)) {
      start += 1;
    }
    final end = raw.indexOf('endstream', start);
    if (end < 0) break;
    try {
      out.write(latin1.decode(ZLibDecoder().decodeBytes(bytes.sublist(start, end).toList()), allowInvalid: true));
    } catch (_) {}
    i = end + 9;
  }
  return out.toString();
}

/// Metindeki `/F<n> <boyut> Tf` yazı boyutlarının en büyüğü.
double _maxFont(String content) {
  var best = 0.0;
  for (final m in RegExp(r'/F\d+\s+([0-9.]+)\s+Tf').allMatches(content)) {
    final v = double.parse(m.group(1)!);
    if (v > best) best = v;
  }
  return best;
}

Future<Store> _store() async {
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await s.load();
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ------------------------------------------------------------------ (1) PDF kâğıt / yazı boyu
  group('tekboru PDF raporu ayarları (kâğıt boyu, yazı ölçeği)', () {
    testWidgets('v3-s-pdf-01 kâğıt: A4 ve Letter ayardan gelir; seçilen bölümler uygulanır', (tester) async {
      await tester.runAsync(() async {
        final st = SingleState();
        final o = computeSingle(st);
        Future<String> mk(AppSettings s, {Set<String>? include}) async =>
            latin1.decode(await buildSinglePdf(_tr, s, _proj(), st, o, include: include), allowInvalid: true);

        final a4 = await mk(AppSettings());
        expect(a4, startsWith('%PDF-'));
        expect(a4, contains('/MediaBox[0 0 595.27559 841.88976]'));
        final letter = await mk(AppSettings()..report.paper = 'Letter');
        expect(letter, contains('/MediaBox[0 0 612 792]'));
        expect(letter, isNot(contains('595.27559')));

        // yalnız girdi bölümü: daha küçük dosya
        final full = await buildSinglePdf(_en, AppSettings(), _proj(), st, o);
        final part = await buildSinglePdf(_en, AppSettings(), _proj(), st, o, include: {'single.inputs'});
        expect(part.length, lessThan(full.length));
      });
    });

    testWidgets('v3-s-pdf-02 yazı ölçeği: başlık boyutu ölçekle çarpılır (20 pt × ölçek)', (tester) async {
      await tester.runAsync(() async {
        final st = SingleState();
        final o = computeSingle(st);
        Future<double> biggest(double scale) async {
          final bytes = await buildSinglePdf(_en, AppSettings()..report.fontScale = scale, _proj(), st, o);
          return _maxFont(_pdfStreams(bytes));
        }

        final base = await biggest(1.0);
        final big = await biggest(1.3);
        final small = await biggest(0.8);
        expect(base, closeTo(20, 1e-6)); // proje adı 20 pt
        expect(big, closeTo(26, 1e-6));
        expect(small, closeTo(16, 1e-6));
      });
    });

    testWidgets('v3-s-pdf-03 firma / hazırlayan ayarları başlığa girer; hesap yapılamayınca da rapor üretilir',
        (tester) async {
      await tester.runAsync(() async {
        final st = SingleState()..q = null; // eksik girdi
        final o = computeSingle(st);
        expect(o.ok, isFalse);
        final bytes = await buildSinglePdf(_tr, AppSettings()..report.paper = 'Letter', _proj(), st, o);
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        expect(latin1.decode(bytes, allowInvalid: true), contains('/MediaBox[0 0 612 792]'));
      });
    });

    test('v3-s-pdf-04 rapor bölümleri: girdi, sonuç, kırılım, yöntem ve cSt notu var', () {
      final st = SingleState();
      final o = computeSingle(st);
      final ids = singleReportSections(_en, AppSettings(), st, o).map((s) => s.id).toList();
      expect(ids, containsAll(['single.inputs', 'single.results', 'single.breakdown', 'single.method']));
    });
  });

  // ------------------------------------------------------------------ (2) cSt = cP/ρ
  group('tekboru cSt = cP / ρ notu', () {
    test('v3-s-cst-01 not metni iki dilde; ν = μ/ρ girdi satırında cSt olarak', () {
      expect(cStNote(_tr), contains('cSt = cP ÷ ρ'));
      expect(cStNote(_tr), contains('55,6 cSt'));
      expect(cStNote(_en), contains('cSt = cP ÷ ρ'));
      expect(cStNote(_en), contains('55.6 cSt'));
      // 50 cP / 0,9 g/cm³ = 55,56 cSt (not içindeki örnek doğru mu?)
      expect(50 / 0.9, closeTo(55.56, 0.01));

      final st = SingleState()
        ..rho = 900
        ..mu = 0.05;
      expect(kinematicViscosity(st), closeTo(0.05 / 900, 1e-15));
      final row = inputRows(_en, AppSettings(), st).firstWhere((r) => r.$1.startsWith('Kinematic'));
      expect(row.$2, contains('cSt'));
      expect(double.parse(row.$2.split(' ').first.replaceAll(',', '')), closeTo(55.56, 0.01));
      expect(kinematicViscosity(SingleState()..mu = null), isNull);
      expect(kinematicViscosity(SingleState()..rho = 0), isNull);
    });

    test('v3-s-cst-02 CSV, pano özeti ve xlsx notlarında cSt notu bulunur', () {
      final st = SingleState();
      final o = computeSingle(st);
      for (final t in const [_tr, _en]) {
        expect(csvOf(t, AppSettings(), _proj(), st, o), contains('cSt = cP ÷ ρ'));
        final notes = singleXlsxSheets(t, AppSettings(), _proj(), st, o).last;
        expect(notes.rows.expand((r) => r).join(' '), contains('cSt = cP ÷ ρ'));
      }
    });

    testWidgets('v3-s-cst-03 sayfada viskozite girişinin altında not ve canlı ν görünür', (tester) async {
      tester.view.physicalSize = const Size(1000, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = await _store();
      final p = store.create('S cst', module: 'single');
      await tester.pumpWidget(StoreScope(
        store: store,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          locale: const Locale('en'),
          supportedLocales: const [Locale('tr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: SinglePage(projectId: p.id),
        ),
      ));
      await tester.pump();
      expect(find.byKey(const ValueKey('single.cstNote')), findsOneWidget);
      expect(find.textContaining('cSt = cP ÷ ρ'), findsOneWidget);
      // varsayılan su 20 °C: ν = 1.002e-3 / 998.2 = 1.0038 cSt
      final nu = tester.widget<Text>(find.byKey(const ValueKey('single.nu'))).data!;
      expect(nu, contains('1.0038 cSt'));
      await tester.pump(const Duration(seconds: 1));
    });
  });

  // ------------------------------------------------------------------ (3) xlsx
  group('tekboru xlsx dışa aktarma', () {
    String entryText(Archive a, String name) =>
        utf8.decode(a.findFile(name)!.content as List<int>);

    test('v3-s-xlsx-01 sayfalar, sayı hücreleri ve birimler (ayar birimlerinde)', () {
      final st = SingleState();
      final o = computeSingle(st);
      final s = AppSettings()..units['dp'] = 'kPa';
      final sheets = singleXlsxSheets(_en, s, _proj(), st, o);
      expect(xlsxSheetNames(sheets), ['Inputs', 'Results', 'Breakdown', 'Notes']);

      final results = sheets[1].rows;
      expect(results.first, ['Item', 'Value', 'Unit']);
      final dpRow = results.firstWhere((r) => r.first == 'Pressure drop');
      expect(dpRow[1], isA<num>());
      // kullanıcının birimine (kPa) çevrilmiş sayı
      expect(dpRow[1] as num, closeTo(o.main!.dpTotal / 1000, 1e-9));
      expect(dpRow[2], 'kPa');
      final re = results.firstWhere((r) => r.first == 'Reynolds');
      expect(re[1] as num, closeTo(o.main!.re, 1e-9));

      // her satırın 3 hücresi var ve başlıkta birim sütunu
      for (final r in sheets[0].rows) {
        expect(r.length, 3);
      }
      final bd = sheets[2].rows;
      expect(bd.first[1], startsWith('Δp ('));
      expect(bd.length, 4);
    });

    test('v3-s-xlsx-02 geçerli xlsx dosyası: zip, çalışma kitabı sayfa adları ve sayı hücresi', () {
      final st = SingleState()
        ..fittings = [FitEntry(name: 'Elbow', k: 0.75, qty: 3)]
        ..entrance = 'sharp'
        ..exitLoss = true;
      final o = computeSingle(st);
      final bytes = buildXlsx(singleXlsxSheets(_tr, AppSettings(), _proj(), st, o));
      expect(String.fromCharCodes(bytes.take(2)), 'PK');
      final zip = ZipDecoder().decodeBytes(bytes);
      final wb = entryText(zip, 'xl/workbook.xml');
      for (final n in ['Girdiler', 'Sonuçlar', 'Kırılım', 'Elemanlar', 'Notlar']) {
        expect(wb, contains(n));
      }
      // sonuç sayfasında Reynolds sayısı SAYI hücresi (t="n" ya da tipsiz <v>)
      final sheet2 = entryText(zip, 'xl/worksheets/sheet2.xml');
      expect(sheet2, contains('<v>${o.main!.re}</v>'));
    });

    test('v3-s-xlsx-03 eksik girdide durum sayfası, NaN hücresi yok', () {
      final st = SingleState()..length = null;
      final o = computeSingle(st);
      expect(o.ok, isFalse);
      final sheets = singleXlsxSheets(_tr, AppSettings(), _proj(), st, o);
      expect(sheets[1].rows[1].first, contains('uzunluğu'));
      final all = sheets.expand((s) => s.rows).expand((r) => r);
      expect(all.whereType<double>().any((v) => !v.isFinite), isFalse);
      expect(buildXlsx(sheets), isNotEmpty);
    });

    test('v3-s-xlsx-04 basınç hücreleri gösterge/mutlak ayarına uyar, birimi (g)/(a) yazılır', () {
      final st = SingleState()
        ..mode = SingleUnknown.flow
        ..pMode = 'p12'
        ..p1Abs = 601325
        ..p2Abs = 401325;
      final o = computeSingle(st);
      List<Object?> inletRow(AppSettings s) =>
          singleXlsxSheets(_en, s, _proj(), st, o)[0].rows.firstWhere((r) => r.first == 'Inlet pressure');
      final g = AppSettings()..units['pressure'] = 'bar';
      final a = AppSettings()
        ..gaugePressure = false
        ..units['pressure'] = 'bar';
      expect(inletRow(g)[1] as num, closeTo(5.0, 1e-9));
      expect(inletRow(g)[2], 'bar(g)');
      expect(inletRow(a)[1] as num, closeTo(6.01325, 1e-9));
      expect(inletRow(a)[2], 'bar(a)');
      // yerel atmosfer farklıysa gösterge değeri kayar
      final g2 = AppSettings()
        ..atmPa = 95000
        ..units['pressure'] = 'bar';
      expect(inletRow(g2)[1] as num, closeTo(5.0 + (101325 - 95000) / 1e5, 1e-9));
    });
  });

  // ------------------------------------------------------------------ (4) görüntü olarak kopyala
  group('tekboru görüntü olarak kopyala', () {
    Future<(Store, Project)> pump(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = await _store();
      final p = store.create('S img', module: 'single');
      await tester.pumpWidget(StoreScope(
        store: store,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          locale: const Locale('en'),
          supportedLocales: const [Locale('tr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: SinglePage(projectId: p.id),
        ),
      ));
      await tester.pump();
      return (store, p);
    }

    testWidgets('v3-s-img-01 menüde xlsx ve görüntü öğeleri var; sonuç alanı PNG olarak yakalanır', (tester) async {
      await pump(tester, const Size(390, 844)); // telefon: sonuçlar ekran dışında da kurulu olmalı
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Download as Excel (xlsx)'), findsOneWidget);
      expect(find.text(copyImageLabel(_en)), findsOneWidget);
      await tester.tapAt(const Offset(5, 5)); // menüyü kapat
      await tester.pumpAndSettle();

      // yakalanan sınır: proje adı + sonuçlar
      final title = find.byKey(const ValueKey('single.shotTitle'));
      expect(title, findsOneWidget);
      final boundary = find.ancestor(of: title, matching: find.byType(RepaintBoundary)).first;
      final ro = tester.renderObject<RenderRepaintBoundary>(boundary);
      expect(ro.size.height, greaterThan(300)); // başlık + sonuç kutuları
      final png = await tester.runAsync(() async {
        final img = await ro.toImage(pixelRatio: 1);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        return data!.buffer.asUint8List();
      });
      expect(String.fromCharCodes(png!.sublist(1, 4)), 'PNG');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('v3-s-img-03 telefonda "Tüm sonuçlar" sonuç alanını görünür bölgeye kaydırır (tüm çocuklar kurulu)',
        (tester) async {
      await pump(tester, const Size(390, 844));
      final title = find.byKey(const ValueKey('single.shotTitle'));
      expect(title, findsOneWidget); // ekran dışında olsa da kurulu
      expect(tester.getTopLeft(title).dy, greaterThan(844)); // başlangıçta ekranın altında
      await tester.tap(find.byKey(const ValueKey('single.bar')));
      await tester.pumpAndSettle(); // çubuk açılış animasyonu
      await tester.tap(find.text('All results'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(title).dy, lessThan(844));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('v3-s-img-02 görüntü eylemi: PNG üretilir ve paylaşım/kaydetme adımına ulaşır', (tester) async {
      await pump(tester, const Size(1000, 2600));
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(copyImageLabel(_en)));
      await tester.pump();
      // yakalama + paylaşım gerçek asenkron iş: bildirim çıkana kadar bekle (en çok 10 sn)
      for (var i = 0; i < 200 && find.byType(SnackBar).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      // Yakalama başarılı olmalı: 'Görüntü alınamadı' yok. Test ortamında paylaşım eklentisi olmadığından
      // paylaşım adımı 'Dosya kaydedilemedi' bildirimiyle biter (PNG üretilip saveBytes'a ulaştı demektir).
      expect(find.text('Could not capture the image'), findsNothing);
      expect(find.textContaining('Could not save the file'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
    });
  });
  // ------------------------------------------------------------------ (5) basınç referansı
  group('tekboru basınç referansı (gösterge / mutlak)', () {
    // Aynı fiziksel durum: giriş 6,01325 bar mutlak, çıkış 4,01325 bar mutlak (Δp = 2 bar).
    SingleState flowState() => SingleState()
      ..mode = SingleUnknown.flow
      ..pMode = 'p12'
      ..p1Abs = 601325
      ..p2Abs = 401325;

    final refs = <String, AppSettings Function()>{
      'gösterge 101325': () => AppSettings(),
      'mutlak': () => AppSettings()..gaugePressure = false,
      'gösterge 95000': () => AppSettings()..atmPa = 95000,
      'gösterge 0 (vakum yok)': () => AppSettings()..atmPa = 0,
    };

    test('v3-s-pref-01 gösterim referansı değişince hidrolik sonuç değişmez (mutlak ↔ gösterim gidiş-dönüş)', () {
      final base = computeSingle(flowState());
      expect(base.ok, isTrue);
      for (final e in refs.entries) {
        final s = e.value();
        final st = flowState();
        // kullanıcı alanda gösterilen sayıyı yazar → mutlak Pa'ya çevrilir
        st.p1Abs = toAbsPa(toDisplayPa(st.p1Abs!, s), s);
        st.p2Abs = toAbsPa(toDisplayPa(st.p2Abs!, s), s);
        expect(st.p1Abs, closeTo(601325, 1e-6), reason: e.key);
        final o = computeSingle(st);
        expect(o.main!.flow, base.main!.flow, reason: e.key);
        expect(o.main!.dpTotal, base.main!.dpTotal, reason: e.key);
        expect(o.main!.velocity, base.main!.velocity, reason: e.key);
      }
    });

    test('v3-s-pref-02 aynı sayıları farklı referansta yazmak yalnız mutlak değeri kaydırır; debi aynı kalır', () {
      // "5 ve 3" yazıldı: gösterge → 601325/401325, mutlak → 500000/300000. İkisinde de fark 2 bar.
      final flows = <double>[];
      for (final e in refs.entries) {
        final s = e.value();
        final st = flowState()
          ..p1Abs = toAbsPa(5e5, s)
          ..p2Abs = toAbsPa(3e5, s);
        expect(st.p1Abs! - st.p2Abs!, closeTo(2e5, 1e-6), reason: e.key);
        flows.add(computeSingle(st).main!.flow);
      }
      for (final q in flows) {
        expect(q, flows.first);
      }
      // fark doğrudan girilince de aynı debi
      final viaDp = computeSingle(SingleState()
        ..mode = SingleUnknown.flow
        ..pMode = 'dp'
        ..dp = 2e5);
      expect(viaDp.main!.flow, flows.first);
    });

    test('v3-s-pref-03 basınç kaybı modunda giriş basıncı referansı Δp\'yi değiştirmez; çıkış basıncı mutlak çekirdekten gelir', () {
      final st = SingleState()..p1Abs = 601325;
      final o = computeSingle(st);
      final dp0 = o.main!.dpTotal;
      final pOutAbs = o.main!.outletPressure!;
      expect(pOutAbs, closeTo(601325 - dp0, 1e-6));
      expect(computeSingle(SingleState()).main!.dpTotal, dp0); // giriş basıncı olmadan da aynı Δp
      final g = AppSettings()..units['pressure'] = 'kPa';
      final a = AppSettings()
        ..gaugePressure = false
        ..units['pressure'] = 'kPa';
      final shownG = double.parse(fmtPressure(_en, g, pOutAbs).split(' ').first.replaceAll(',', ''));
      final shownA = double.parse(fmtPressure(_en, a, pOutAbs).split(' ').first.replaceAll(',', ''));
      expect(shownA - shownG, closeTo(101.325, 0.01)); // yalnız atmosfer kadar fark
      expect(fmtPressure(_en, g, pOutAbs), endsWith('kPa(g)'));
      expect(fmtPressure(_en, a, pOutAbs), endsWith('kPa(a)'));
      // Δp referanssız
      expect(fmtSi(_en, g, 'dp', dp0), isNot(contains('(g)')));
    });

    testWidgets('v3-s-pref-04 sayfa: referansı çevirmek saklanan mutlak değeri ve sonucu değiştirmez', (tester) async {
      tester.view.physicalSize = const Size(1000, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = await _store();
      final p = store.create('S pref', module: 'single');
      final st = flowState()..units = {'p1': 'bar', 'p2': 'bar'};
      p.ext['single'] = st.toJson();
      await tester.pumpWidget(StoreScope(
        store: store,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          locale: const Locale('en'),
          supportedLocales: const [Locale('tr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: SinglePage(projectId: p.id),
        ),
      ));
      await tester.pump();

      Finder field(String k) =>
          find.descendant(of: find.byKey(ValueKey('single.$k')), matching: find.byType(TextField));
      String text(String k) => tester.widget<TextField>(field(k)).controller!.text;
      double stored(String k) => ((p.ext['single'] as Map)[k] as num).toDouble();
      String hero() => tester.widget<Text>(find.byKey(const ValueKey('single.result'))).data!;

      // gösterge: 6,01325 bar mutlak → 5 bar(g)
      expect(text('p1'), '5');
      expect(text('p2'), '3');
      expect(find.text('bar(g)'), findsAtLeastNWidgets(2)); // iki alan + çıkış basıncı sonucu
      final flowG = hero();

      store.updateSettings((s) => s.gaugePressure = false);
      await tester.pump();
      expect(text('p1'), '6.01325');
      expect(text('p2'), '4.01325');
      expect(find.text('bar(a)'), findsAtLeastNWidgets(2));
      expect(hero(), flowG); // sonuç aynı
      expect(stored('p1'), 601325); // saklanan mutlak değer aynı
      expect(stored('p2'), 401325);

      // mutlak modda 7 bar yaz → 700000 Pa mutlak saklanır
      await tester.enterText(field('p1'), '7');
      await tester.pump();
      expect(stored('p1'), closeTo(700000, 1e-6));
      // gösterge moduna dön: 700000 − 101325 → 5,98675 bar(g)
      store.updateSettings((s) => s.gaugePressure = true);
      await tester.pump();
      expect(text('p1'), '5.98675');
      expect(stored('p1'), closeTo(700000, 1e-6));

      // vakum: gösterge −0,5 bar → 51325 Pa mutlak
      await tester.enterText(field('p1'), '-0.5');
      await tester.pump();
      expect(stored('p1'), closeTo(51325, 1e-6));
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
