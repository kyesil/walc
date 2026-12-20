// Lane pompa (v3) — sayfa testleri: ağız basınçları, grafik kopyalama ve xlsx
// düğmeleri, kütlesel debi girişi, çark zarfı kartı, kullanıcı kütüphanesi
// (ekleme, eski proje pompalarını taşıma).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/pump/pump_core.dart';
import 'package:walc/modules/pump/pump_data.dart';
import 'package:walc/modules/pump/pump_doc.dart';
import 'package:walc/modules/pump/pump_extras.dart';
import 'package:walc/modules/pump/pump_page.dart';
import 'package:walc/modules/pump/pump_store.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/image_copy.dart';

Future<Store> _store() async {
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await s.load();
  await PumpLibraryStore.shared.load();
  await PumpLibraryStore.shared.db.clearItems(pumpItemKind);
  return s;
}

Widget _app(Store store, Widget child, {String lang = 'tr', Brightness b = Brightness.light}) => StoreScope(
      store: store,
      child: MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(b),
        home: child,
      ),
    );

Future<void> _size(WidgetTester tester, Size s) async {
  tester.view.physicalSize = s;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

PumpDoc _cwDoc() {
  final d = PumpDoc()
    ..sysMode = 'design'
    ..hs = 20
    ..sysQ = 1650 / 60000
    ..sysH = 46;
  d.loadPump(builtinPumpById('cw2450')!);
  return d;
}

/// Görünür adımın dikey listesi (yatay sekme/sayfa ve metin alanı kaydırıcıları hariç).
Finder _list() => find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;

void main() {
  for (final lang in ['tr', 'en']) {
    testWidgets('V3-P-PAGE-1 çalışma noktası: emme/basma basıncı, kopyala ve xlsx düğmeleri ($lang)', (tester) async {
      await _size(tester, const Size(390, 844));
      final store = await _store();
      final p = store.create('Soğutma', module: 'pump', ext: {'pump': _cwDoc().toJson()});
      await tester.pumpWidget(_app(store, PumpPage(projectId: p.id), lang: lang));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final tr = lang == 'tr';
      expect(find.byTooltip(tr ? 'Excel tablosu (xlsx)' : 'Spreadsheet (xlsx)'), findsOneWidget);
      expect(find.byType(CopyImageButton), findsOneWidget);
      // lejantta zarf ve eş-verim
      expect(find.text(tr ? 'Çark zarfı' : 'Impeller envelope'), findsOneWidget);
      expect(find.text(tr ? 'Eş-verim' : 'Iso-efficiency'), findsOneWidget);
      await tester.scrollUntilVisible(find.text(tr ? 'Emme basıncı' : 'Suction pressure'), 200, scrollable: _list());
      expect(find.text(tr ? 'Emme basıncı' : 'Suction pressure'), findsOneWidget);
      expect(find.text(tr ? 'Basma basıncı' : 'Discharge pressure'), findsOneWidget);
      // gösterge basıncı etiketi (varsayılan ayar)
      expect(find.textContaining('(g)'), findsWidgets);
      // grafik seçimlerinde zarf/eş-verim çipleri
      await tester.scrollUntilVisible(find.widgetWithText(FilterChip, tr ? 'Eş-verim' : 'Iso-efficiency'), 200,
          scrollable: _list());
      expect(find.widgetWithText(FilterChip, tr ? 'Çark zarfı' : 'Impeller envelope'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('V3-P-PAGE-2 sabit debi: kütlesel giriş ve hacimsel tabana dönüş', (tester) async {
    await _size(tester, const Size(390, 844));
    final store = await _store();
    final doc = PumpDoc()
      ..kind = 'flow'
      ..fixBasis = 'mass'
      ..fixM = 20
      ..rho = 1000;
    final p = store.create('Kütlesel', module: 'pump', ext: {'pump': doc.toJson()});
    await tester.pumpWidget(_app(store, PumpPage(projectId: p.id)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Pompa'));
    await tester.pumpAndSettle();
    expect(find.text('Kütlesel debi'), findsOneWidget);
    expect(find.textContaining('ρ ='), findsOneWidget);
    await tester.tap(find.text('Hacimsel'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    final r = PumpDoc.fromJson(p.ext['pump']);
    expect(r.fixBasis, 'vol');
    expect(r.fixQ, closeTo(0.02, 1e-12));
    expect(find.text('Pompa debisi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('V3-P-PAGE-3 Pompalarıma ekle kullanıcı kütüphanesine yazar (proje yüküne değil)', (tester) async {
    await _size(tester, const Size(390, 844));
    final store = await _store();
    final p = store.create('Ekle', module: 'pump', ext: {'pump': (_cwDoc()..name = 'Kule pompası').toJson()});
    await tester.pumpWidget(_app(store, PumpPage(projectId: p.id)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Pompa'));
    await tester.pumpAndSettle();
    final add = find.text('Pompalarıma ekle');
    await tester.scrollUntilVisible(add, 300, scrollable: _list());
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(PumpLibraryStore.shared.pumps.map((e) => e.nameTr), ['Kule pompası']);
    expect(PumpLibraryStore.shared.pumps.single.maxDiameterM, closeTo(0.254, 1e-12));
    await tester.pump(const Duration(seconds: 1));
    expect(PumpDoc.fromJson(p.ext['pump']).my, isEmpty);
    // ikinci kez eklemek çoğaltmaz
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(PumpLibraryStore.shared.pumps.length, 1);
    expect(find.textContaining('zaten'), findsOneWidget);
  });

  testWidgets('V3-P-PAGE-4 kütüphane: eski proje pompası listelenir ve kütüphaneye taşınır', (tester) async {
    await _size(tester, const Size(390, 844));
    final store = await _store();
    final doc = _cwDoc()..my = [withUser(builtinPumpById('es4')!, id: 'my-eski')];
    final p = store.create('Eski', module: 'pump', ext: {'pump': doc.toJson()});
    await tester.pumpWidget(_app(store, PumpPage(projectId: p.id)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Pompa kütüphanesi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pompalarım (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Bu projede saklı pompalar (eski kayıt)'), findsOneWidget);
    expect(find.text('Dosyadan içe aktar'), findsOneWidget);
    await tester.tap(find.text('Tümünü taşı'));
    await tester.pumpAndSettle();
    expect(PumpLibraryStore.shared.pumps.single.id, 'my-eski');
    expect(find.text('Bu projede saklı pompalar (eski kayıt)'), findsNothing);
    expect(find.byTooltip('Dosya olarak ver'), findsOneWidget);
    // proje yükü değişmez (eski kayıt okunmaya devam eder)
    expect(PumpDoc.fromJson(p.ext['pump']).my.single.id, 'my-eski');
    expect(tester.takeException(), isNull);
  });

  testWidgets('V3-P-PAGE-5 geniş ekran: devir/çark adımında zarf kartı, zarf temizlenir', (tester) async {
    await _size(tester, const Size(1400, 900));
    final store = await _store();
    final p = store.create('Geniş', module: 'pump', ext: {'pump': _cwDoc().toJson()});
    await tester.pumpWidget(_app(store, PumpPage(projectId: p.id), b: Brightness.dark));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Devir / çark'));
    await tester.pumpAndSettle();
    expect(find.text('En küçük çap'), findsOneWidget);
    expect(find.textContaining('Eş-verim çizgileri benzeşim'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Temizle'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    final r = PumpDoc.fromJson(p.ext['pump']);
    expect(r.hasEnvelope, isFalse);
    expect(PumpCalc.run(r).envelope, isNull);
    expect(tester.takeException(), isNull);
  });

  test('V3-P-PAGE-6 özet satırı kütlesel debili projede dolu', () async {
    final store = await _store();
    final p = store.create('Özet', module: 'pump', ext: {
      'pump': (PumpDoc()
            ..kind = 'flow'
            ..fixBasis = 'mass'
            ..fixM = 10
            ..fixEta = 0.7)
          .toJson()
    });
    expect(pumpSummary(const T(true), p), isNotEmpty);
    expect(DutyWarning.values, isNotEmpty);
  });
}
