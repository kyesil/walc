import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/data/store.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/help_page.dart';
import 'package:walc/ui/image_copy.dart';
import 'package:walc/ui/pdf_kit.dart';
import 'package:walc/ui/settings_page.dart';
import 'package:walc/ui/unit_field.dart';

/// 1×1 PNG.
const _png1 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

/// [_png1] with its signature and IHDR intact but the IDAT payload damaged
/// (as in a half-downloaded file): passes the header check, fails when decoded.
Uint8List _damagedPng() {
  final b = Uint8List.fromList(base64Decode(_png1));
  final idat = latin1.decode(b).indexOf('IDAT');
  expect(idat, greaterThan(8));
  for (var i = idat + 4; i < idat + 4 + 13; i++) {
    b[i] ^= 0x5A;
  }
  return b;
}

Future<Store> _store() async {
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await s.load();
  return s;
}

Widget _app(Store store, Widget child, {String lang = 'tr'}) => StoreScope(
      store: store,
      child: MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(Brightness.light),
        home: child,
      ),
    );

String _fieldText(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

void main() {
  testWidgets('v3 ortak UnitField pressureRef: absolute SI shown as gauge, typed gauge returns absolute',
      (tester) async {
    final store = await _store();
    double? si = 301325; // 3 bar mutlak = 2 bar(g)
    await tester.pumpWidget(_app(
        store,
        Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => UnitField(
              quantity: 'pressure',
              si: si,
              unit: 'bar',
              pressureRef: true,
              min: 0,
              onChanged: (v) => set(() => si = v),
            ),
          ),
        )));
    expect(_fieldText(tester), '2');
    expect(find.text('bar(g)'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '-0,5'); // vakum: gösterge negatif olabilir
    await tester.pump();
    expect(si, closeTo(51325, 1e-6));

    // mutlak sıfırın altı: min (mutlak 0) gösterge cinsinden hata
    await tester.enterText(find.byType(TextField), '-2');
    await tester.pump();
    expect(si, isNull);
    expect(find.textContaining('En az'), findsOneWidget);

    // ayar mutlağa geçince alan yeniden çizilir
    await tester.enterText(find.byType(TextField), '1');
    await tester.pump();
    expect(si, closeTo(201325, 1e-6));
    store.updateSettings((s) => s.gaugePressure = false);
    await tester.pump();
    expect(find.text('bar(a)'), findsOneWidget);
    expect(parseNum(_fieldText(tester)), closeTo(2.01325, 1e-9));
  });

  testWidgets('v3 ortak UnitField / ResultTile default behaviour unchanged without the flag', (tester) async {
    final store = await _store();
    await tester.pumpWidget(_app(
        store,
        Scaffold(
          body: Column(children: [
            UnitField(quantity: 'pressure', si: 301325, unit: 'bar', onChanged: (_) {}),
            const ResultTile(label: 'p', quantity: 'pressure', si: 301325, unit: 'bar'),
          ]),
        )));
    expect(_fieldText(tester), '3,01325');
    expect(find.text('bar'), findsNWidgets(2));
    expect(find.textContaining('(g)'), findsNothing);
  });

  testWidgets('v3 ortak ResultTile + fmtSi pressureRef', (tester) async {
    final store = await _store();
    await tester.pumpWidget(_app(
        store,
        const Scaffold(
          body: ResultTile(
              label: 'Çıkış basıncı', quantity: 'pressure', si: 351325, unit: 'bar', digits: 2, pressureRef: true),
        )));
    expect(find.text('2,50'), findsOneWidget);
    expect(find.text('bar(g)'), findsOneWidget);

    final t = T(true);
    final s = AppSettings();
    expect(fmtSi(t, s, 'pressure', 351325, unit: 'bar', digits: 2, pressureRef: true), '2,50 bar(g)');
    expect(fmtSi(t, s, 'pressure', 351325, unit: 'bar', digits: 2), '3,51 bar');
    // dp referanstan bağımsız
    expect(fmtSi(t, s, 'dp', 1e5, unit: 'bar', digits: 1, pressureRef: true), '1,0 bar');
    s.gaugePressure = false;
    expect(fmtSi(t, s, 'pressure', 351325, unit: 'psi', digits: 1, pressureRef: true), endsWith('psia'));
  });

  testWidgets('v3 ortak settings: reset with confirmation keeps report identity by default', (tester) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = await _store();
    store.updateSettings((s) => s
      ..setSystem('imperial')
      ..atmPa = 90000
      ..report.company = 'Firma A'
      ..report.logoB64 = _png1
      ..friction.unitWarn = 2);
    await tester.pumpWidget(_app(store, const SettingsPage()));
    await tester.pumpAndSettle();

    // sürtünme bölümü görünür
    await tester.dragUntilVisible(find.text('Emme hattı'), find.byType(ListView), const Offset(0, -300));
    expect(find.text('Emme hattı'), findsOneWidget);
    // logo önizlemesi ve kaldır düğmesi görünür
    await tester.dragUntilVisible(find.text('Kaldır'), find.byType(ListView), const Offset(0, -300));
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Hız ve eşikleri varsayılana döndür'), findsOneWidget);

    final reset = find.text('Tüm ayarları varsayılana döndür');
    await tester.dragUntilVisible(reset, find.byType(ListView), const Offset(0, -300));
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(find.text('Ayarlar sıfırlansın mı?'), findsOneWidget);
    // vazgeç: değişmez
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(store.settings.system, 'imperial');

    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sıfırla'));
    await tester.pumpAndSettle();
    expect(store.settings.system, 'metric');
    expect(store.settings.atmPa, 101325);
    expect(store.settings.friction.isDefault, isTrue);
    expect(store.settings.report.company, 'Firma A');
    expect(store.settings.report.logoB64, _png1);
    expect(find.text('Firma A'), findsOneWidget); // metin alanı korunan değeri gösterir

    // logo kaldır
    await tester.dragUntilVisible(find.text('Kaldır'), find.byType(ListView), const Offset(0, 300));
    await tester.tap(find.text('Kaldır'));
    await tester.pumpAndSettle();
    expect(store.settings.report.logoB64, '');
    expect(find.text('Logo yok'), findsOneWidget);
    expect(find.text('Logo seç'), findsOneWidget);
  });

  testWidgets('v3 ortak settings: friction band edit is stored and validated', (tester) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = await _store();
    await tester.pumpWidget(_app(store, const SettingsPage(), lang: 'en'));
    await tester.pumpAndSettle();
    final suction = find.ancestor(of: find.text('Suction line'), matching: find.byType(Column)).first;
    final fields = find.descendant(of: suction, matching: find.byType(TextField));
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.at(1), '1,8');
    await tester.pump();
    expect(store.settings.friction.band('suction'), (0.6, 1.8));
    await tester.enterText(fields.at(1), '0,5'); // min'den küçük: kaydedilmez
    await tester.pump();
    expect(store.settings.friction.band('suction'), (0.6, 1.8));
  });

  test('v3 ortak logo validation: type and size', () {
    final t = T(false);
    final png = base64Decode(_png1);
    expect(reportLogoKind(png), 'png');
    expect(reportLogoKind([0xFF, 0xD8, 0xFF, 0xE0]), 'jpeg');
    expect(reportLogoKind(utf8.encode('GIF89a')), isNull);
    expect(logoPickError(t, png), isNull);
    expect(logoPickError(t, utf8.encode('GIF89a')), contains('PNG or JPEG'));
    expect(logoPickError(t, List.filled(maxLogoBytes + 1, 0)), contains('larger than'));
    expect(reportLogoBytes(ReportOptions(logoB64: _png1)), isNotNull);
    expect(reportLogoBytes(ReportOptions(logoB64: 'not base64!')), isNull);
    expect(reportLogoBytes(ReportOptions(logoB64: base64Encode(utf8.encode('GIF89a')))), isNull);
  });

  test('v3 ortak logo with intact header but damaged pixel data is rejected at pick and skipped in reports',
      () async {
    final bad = _damagedPng();
    // başlık denetimi bu dosyayı geçirir ve PDF görseli de kurulur: hata ancak kayıtta çıkar
    expect(reportLogoKind(bad), 'png');
    expect(logoPickError(T(false), bad), isNull);
    expect(() => pw.MemoryImage(bad), returnsNormally);
    final raw = pw.Document()..addPage(pw.Page(build: (_) => pw.Image(pw.MemoryImage(bad), height: 34)));
    await expectLater(raw.save(), throwsA(anything));

    // seçimde tam çözme denetimi
    expect(await reportLogoRenders(base64Decode(_png1)), isTrue);
    expect(await reportLogoRenders(bad), isFalse);
    expect(await reportLogoRenders(utf8.encode('GIF89a')), isFalse);
    expect(await logoFileError(T(false), base64Decode(_png1)), isNull);
    expect(await logoFileError(T(false), bad), contains('could not be read'));
    expect(await logoFileError(T(true), bad), contains('okunamadı'));
    expect(await logoFileError(T(false), utf8.encode('GIF89a')), contains('PNG or JPEG'));
  });

  testWidgets('v3 ortak PdfKit builds the report without the logo when the stored logo cannot be decoded',
      (tester) async {
    await tester.runAsync(() async {
      String txt(List<int> b) => latin1.decode(b, allowInvalid: true);
      final s = AppSettings()
        ..report.logoB64 = base64Encode(_damagedPng())
        ..report.company = 'Firma A';
      final kit = await PdfKit.load(T(true), settings: s);
      final sections = [
        ReportSection(id: 'x.a', title: 'A', build: (k) => [k.kvTable([('a', 'b')])]),
      ];
      final bytes = await kit.build(title: 'Rapor', project: 'Proje', sections: sections);
      final pdf = txt(bytes);
      expect(pdf, startsWith('%PDF'));
      expect(pdf, isNot(contains(RegExp(r'/Image(?![A-Za-z])'))));
      // aynı kitle ikinci rapor da üretilir
      expect(txt(await kit.build(title: 'Rapor', project: 'Proje', sections: sections)), startsWith('%PDF'));

      // logodan bağımsız hata yutulmaz
      final good = await PdfKit.load(T(true), settings: AppSettings()..report.logoB64 = _png1);
      await expectLater(
          good.build(title: 'Rapor', project: 'Proje', sections: [
            ReportSection(id: 'x.b', title: 'B', build: (k) => throw StateError('bölüm hatası')),
          ]),
          throwsA(isA<StateError>()));
    });
  });

  testWidgets('v3 ortak PdfKit honours logo, paper size and font scale', (tester) async {
    await tester.runAsync(() async {
      Future<List<int>> build(AppSettings s) async {
        final kit = await PdfKit.load(T(true), settings: s);
        return kit.build(title: 'Rapor', project: 'Proje', sections: [
          ReportSection(id: 'x.a', title: 'A', build: (k) => [k.kvTable([('a', 'b')]), pw.Text('x')]),
        ]);
      }

      String txt(List<int> b) => latin1.decode(b, allowInvalid: true);
      final image = RegExp(r'/Image(?![A-Za-z])');
      final plain = await build(AppSettings());
      final withLogo = await build(AppSettings()..report.logoB64 = _png1);
      final badLogo = await build(AppSettings()..report.logoB64 = base64Encode(utf8.encode('GIF89a....')));
      expect(txt(plain), isNot(contains(image)));
      expect(txt(withLogo), contains(image));
      expect(txt(badLogo), isNot(contains(image))); // bozuk logo raporu bozmaz
      // kâğıt: A4 595.28 × 841.89 pt, Letter 612 × 792 pt
      expect(txt(plain), contains('/MediaBox[0 0 595.27559 841.88976]'));
      final letter = await build(AppSettings()..report.paper = 'Letter');
      expect(txt(letter), contains('/MediaBox[0 0 612 792]'));
      final kit = await PdfKit.load(T(true), settings: AppSettings()..report.fontScale = 1.2);
      expect(kit.pageFormat.width, closeTo(595.28, 0.01));
    });
  });

  testWidgets('v3 ortak image copy: capture a RepaintBoundary as PNG; button renders', (tester) async {
    final store = await _store();
    final key = GlobalKey();
    await tester.pumpWidget(_app(
        store,
        Scaffold(
          appBar: AppBar(actions: [CopyImageButton(boundaryKey: key, fileName: 'deneme')]),
          body: Center(
            child: RepaintBoundary(
              key: key,
              child: Container(width: 120, height: 60, color: const Color(0xFF1E3A5F)),
            ),
          ),
        )));
    expect(find.byTooltip('Görüntü olarak paylaş'), findsOneWidget);
    final png = await tester.runAsync(() => captureBoundaryPng(key, pixelRatio: 2, background: Colors.white));
    expect(png, isNotNull);
    expect(reportLogoKind(png!), 'png');
    // IHDR genişlik/yükseklik = 240 × 120
    final w = (png[16] << 24) | (png[17] << 16) | (png[18] << 8) | png[19];
    final h = (png[20] << 24) | (png[21] << 16) | (png[22] << 8) | png[23];
    expect((w, h), (240, 120));
    // bağlı olmayan anahtar
    expect(await tester.runAsync(() => captureBoundaryPng(GlobalKey())), isNull);
  });

  testWidgets('v3 ortak help page: guides per module and validation section, both languages', (tester) async {
    final store = await _store();
    for (final lang in ['tr', 'en']) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(store, const HelpPage(initialModule: 'pump'), lang: lang));
      await tester.pumpAndSettle();
      final tr = lang == 'tr';
      expect(find.text(tr ? 'Yardım ve doğrulama' : 'Help and validation'), findsOneWidget);
      expect(find.byType(ExpansionTile), findsNWidgets(helpGuides.length));
      // pompa kılavuzu açık başlar
      expect(find.textContaining(tr ? 'Sistem eğrisini' : 'Build the system curve'), findsOneWidget);
      // ve ekranda görünür (yardım ipuçları uzasa da açılan kılavuza kaydırılır)
      final r = tester.getRect(find.textContaining(tr ? 'Sistem eğrisini' : 'Build the system curve'));
      expect(r.top, greaterThanOrEqualTo(0));
      expect(r.bottom, lessThanOrEqualTo(tester.view.physicalSize.height / tester.view.devicePixelRatio));
      await tester.scrollUntilVisible(find.textContaining('52/52'), 300);
      expect(find.textContaining('52/52'), findsOneWidget);
      await tester.scrollUntilVisible(find.text(tr ? 'Doğrulanmayanlar' : 'Not verified'), 300);
    }
  });
}
