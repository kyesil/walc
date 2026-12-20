// Lane P — pompa sayfası, belge (yük) ve sayısallaştırıcı testleri.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/pump/pump_chart.dart';
import 'package:walc/modules/pump/pump_data.dart';
import 'package:walc/modules/pump/pump_digitiser.dart';
import 'package:walc/modules/pump/pump_doc.dart';
import 'package:walc/modules/pump/pump_page.dart';
import 'package:walc/modules/pump/pump_report.dart';
import 'package:walc/ui/pdf_kit.dart';
import 'package:walc/modules/pump/pump_view.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/ui/common.dart';

Future<Store> _store() async {
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await s.load();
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

/// Video-05 soğutma suyu pompası + tasarım noktası sistemi.
PumpDoc _cwDoc() {
  final d = PumpDoc()
    ..sysMode = 'design'
    ..hs = 20
    ..sysQ = 1650 / 60000
    ..sysH = 46;
  d.loadPump(builtinPumpById('cw2450')!);
  return d;
}

void main() {
  group('P-DOC belge', () {
    test('P-DOC-1 JSON gidiş-dönüş tüm alanları korur', () {
      final d = _cwDoc()
        ..combo = 'parallel'
        ..count = 3
        ..npshMode = 'closed'
        ..pTank = 50000
        ..pv = 3000
        ..profile = [(1.0, 2000), (0.5, 1000)]
        ..show = {'eta', 'por'}
        ..units = {'in.sq': 'L/s'};
      d.my.add(builtinPumpById('es4')!);
      final j = d.toJson();
      expect(j['v'], pumpDocVersion);
      final r = PumpDoc.fromJson(j);
      expect(r.toJson().toString(), j.toString());
      expect(r.pts.length, d.pts.length);
      expect(r.my.single.curve.points.length, builtinPumpById('es4')!.curve.points.length);
    });

    test('P-DOC-2 bozuk yük varsayılanlara döner', () {
      final r = PumpDoc.fromJson({'sys': 'x', 'pump': {'pts': [1, 'a']}, 'op': {'sr': 'q'}});
      expect(r.sysMode, 'design');
      expect(r.pts, isEmpty);
      expect(r.speedRatio, 1);
      expect(PumpDoc.fromJson(null).kind, 'curve');
    });

    test('P-DOC-3 hesap zinciri: çalışma noktası, NPSH, enerji, kontrol', () {
      final c = PumpCalc.run(_cwDoc());
      expect(c.issues, isEmpty);
      final d = c.duty!;
      expect(d.ok, isTrue);
      // 2450 rpm'de pompa 1650 L/min'de ≈43,7 m verir (< 46 m): kesişim tasarımın solunda, ≈1600 L/min
      expect(d.q * 60000, closeTo(1600, 10));
      expect(c.state!.headAt(d.q), closeTo(c.system!.headAt(d.q), 1e-3));
      expect(d.eta, isNotNull);
      expect(c.npsh!.npsha, greaterThan(0));
      expect(c.energy!.annualKWh, greaterThan(0));
      expect(c.control!.savingKWh, greaterThan(0));
    });

    test('P-DOC-4 paralel: grup debisi tek pompadan büyük, paylar dolu', () {
      final doc = _cwDoc()..combo = 'parallel';
      final c = PumpCalc.run(doc);
      expect(c.duty!.ok, isTrue);
      expect(c.duty!.q, greaterThan(c.singleDuty!.q));
      expect(c.shares.length, 2);
    });

    test('P-DOC-5 eğri yok / sistem yok sorunları', () {
      final c = PumpCalc.run(PumpDoc()..sysQ = 0);
      expect(c.issues, containsAll([PumpIssue.noCurve, PumpIssue.noSystem]));
      expect(c.duty, isNull);
      final c2 = PumpCalc.run(PumpDoc()
        ..sysMode = 'project'
        ..sysPts = [(0, 10), (0.01, 20), (0.02, 50)]);
      expect(c2.issues, contains(PumpIssue.projectMissing));
      expect(c2.system, isNotNull);
    });

    test('P-DOC-6 sabit debi / sabit basma pompası', () {
      final a = PumpCalc.run(PumpDoc()
        ..kind = 'flow'
        ..fixQ = 0.01
        ..fixEta = 0.7);
      expect(a.duty!.ok, isTrue);
      expect(a.duty!.q, 0.01);
      expect(a.duty!.shaftPowerW, isNotNull);
      final b = PumpCalc.run(PumpDoc()
        ..kind = 'head'
        ..fixH = 30);
      expect(b.duty!.ok, isTrue);
      expect(b.duty!.h, closeTo(30, 1e-6));
    });

    test('P-DOC-7 pumpSummary: boş projede boş, eğrili projede dolu', () async {
      SharedPreferences.setMockInitialValues({});
      final store = Store();
      await store.load();
      final p = store.create('Pompa', module: 'pump');
      const t = T(true);
      expect(pumpSummary(t, p), '');
      p.ext['pump'] = _cwDoc().toJson();
      final s = pumpSummary(t, p);
      expect(s, contains('m'));
      expect(s.split(' · ').length, greaterThanOrEqualTo(3));
    });
  });

  group('P-DIG sayısallaştırıcı', () {
    test('P-DIG-1 doğrusal eksen eşleme ve sıralama', () {
      // X: 100 px → 0, 500 px → 200 m³/h ; Y: 400 px → 0 m, 100 px → 60 m (yukarı artan)
      const x = AxisCal(100, 0, 500, 200 / 3600);
      const y = AxisCal(400, 0, 100, 60);
      expect(x.valid && y.valid, isTrue);
      final pts = digitisedPoints(const [Offset(300, 200), Offset(100, 100), Offset(520, 400)], x, y);
      expect(pts.first.q, 0);
      expect(pts.first.h, closeTo(60, 1e-9));
      expect(pts[1].q * 3600, closeTo(100, 1e-9));
      expect(pts[1].h, closeTo(40, 1e-9));
      expect(pts.last.h, 0);
      expect(x.pixel(x.value(321)), closeTo(321, 1e-9));
      expect(const AxisCal(10, 0, 11, 5).valid, isFalse);
    });
  });

  group('P-CHART grafik', () {
    testWidgets('P-CHART-1 PNG üretimi (PDF için)', (tester) async {
      final c = PumpCalc.run(_cwDoc());
      const t = T(false);
      final bytes = await tester.runAsync(
          () => renderChartPng(chartData(c), chartFmt(t, AppSettings(), c.doc), {'eta', 'por', 'bep', 'npshr'}));
      expect(bytes, isNotNull);
      expect(bytes!.length, greaterThan(1000));
      expect(bytes.sublist(1, 4), [0x50, 0x4E, 0x47]); // 'PNG'
    });

    test('P-PDF-1 veri sayfası bölümleri PDF üretir (TR/EN, paralel + enerji)', () async {
      final doc = _cwDoc()..combo = 'parallel';
      for (final t in const [T(true), T(false)]) {
        final s = AppSettings();
        final single = PumpCalc.run(_cwDoc());
        final par = PumpCalc.run(doc);
        for (final c in [single, par]) {
          final secs = pumpReportSections(t, s, c, null);
          expect(secs.every((x) => x.id.startsWith('pump.')), isTrue);
          final kit = await PdfKit.load(t, settings: s);
          final bytes = await kit.build(
              title: 'Pompa', project: 'Deneme', sections: secs, include: {for (final x in secs) x.id});
          expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        }
        expect(pumpReportSections(t, s, par, null).map((x) => x.id), contains('pump.combo'));
        expect(pumpReportSections(t, s, single, null).map((x) => x.id), contains('pump.energy'));
      }
    });
  });

  group('P-PAGE sayfa', () {
    for (final lang in ['tr', 'en']) {
      for (final size in const [Size(390, 844), Size(900, 1000), Size(1400, 900)]) {
        testWidgets('P-PAGE-1 boş proje açılır, tüm adımlar gezilir ($lang, ${size.width.toInt()})',
            (tester) async {
          await _size(tester, size);
          final store = await _store();
          final p = store.create('Pompa deneme', module: 'pump');
          await tester.pumpWidget(_app(store, PumpPage(projectId: p.id), lang: lang,
              b: size.width > 1000 ? Brightness.dark : Brightness.light));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final labels = lang == 'tr'
              ? ['Sistem', 'Pompa', 'Çalışma noktası', 'NPSH', 'Devir / çark', 'Seri / paralel', 'Enerji']
              : ['System', 'Pump', 'Operating point', 'NPSH', 'Speed / impeller', 'Series / parallel', 'Energy'];
          for (final l in labels) {
            final f = size.width >= 1100
                ? find.widgetWithText(ListTile, l)
                : find.descendant(of: find.byType(TabBar), matching: find.text(l));
            await tester.ensureVisible(f.first);
            await tester.pumpAndSettle();
            await tester.tap(f.first);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: l);
          }
          // boş eğri uyarısı görünür
          expect(find.textContaining(lang == 'tr' ? 'Pompa eğrisi yok' : 'No pump curve yet'), findsWidgets);
        });
      }
    }

    testWidgets('P-PAGE-2 eğrili proje: grafik, okuma, paralel, kayıt', (tester) async {
      await _size(tester, const Size(390, 844));
      final store = await _store();
      final p = store.create('Soğutma suyu', module: 'pump', ext: {'pump': _cwDoc().toJson()});
      await tester.pumpWidget(_app(store, PumpPage(projectId: p.id)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // açılışta Çalışma noktası sekmesi ve grafik
      expect(find.byType(PumpChart), findsOneWidget);
      // değer okuma
      final chart = find.byType(PumpChart);
      await tester.tapAt(tester.getCenter(chart));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // overlay kapat
      final chip = find.widgetWithText(FilterChip, 'NPSHr');
      await tester.scrollUntilVisible(chip, 300,
          scrollable: find.descendant(of: find.byType(TabBarView), matching: find.byType(Scrollable)).last);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      // seri/paralel sekmesi → paralel
      final tab = find.descendant(of: find.byType(TabBar), matching: find.text('Seri / paralel'));
      await tester.ensureVisible(tab);
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
      Finder list() => find.descendant(of: find.byType(TabBarView), matching: find.byType(Scrollable)).last;
      final par = find.text('Paralel');
      await tester.scrollUntilVisible(par, 300, scrollable: list());
      await tester.pumpAndSettle();
      await tester.tap(par);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(list(), const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Pompa başına'), 200, scrollable: list());
      expect(find.text('Pompa başına'), findsOneWidget);
      // kayıt (500 ms gecikmeli)
      await tester.pump(const Duration(seconds: 1));
      final d = PumpDoc.fromJson(p.ext['pump']);
      expect(d.combo, 'parallel');
      expect(d.show.contains('npshr'), isFalse);
    });

    testWidgets('P-PAGE-3 kütüphane: çalışma noktasına göre arama sonuç verir, seçim yükler',
        (tester) async {
      await _size(tester, const Size(390, 844));
      final store = await _store();
      final doc = PumpDoc()
        ..hs = 20
        ..sysQ = 1650 / 60000
        ..sysH = 46;
      final p = store.create('Seçim', module: 'pump', ext: {'pump': doc.toJson()});
      await tester.pumpWidget(_app(store, PumpPage(projectId: p.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Pompa kütüphanesi'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('uygun seçenek'), findsOneWidget);
      final use = find.widgetWithText(FilledButton, 'Seç').first;
      await tester.ensureVisible(use);
      await tester.pumpAndSettle();
      await tester.tap(use);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
      final d = PumpDoc.fromJson(p.ext['pump']);
      expect(d.pts.length, greaterThanOrEqualTo(4));
      expect(d.libId, isNotNull);
    });

    testWidgets('P-PAGE-4 salt okunur olmayan projede proje bulunamadı mesajı', (tester) async {
      await _size(tester, const Size(390, 844));
      final store = await _store();
      await tester.pumpWidget(_app(store, const PumpPage(projectId: 'yok')));
      await tester.pumpAndSettle();
      expect(find.text('Proje bulunamadı.'), findsOneWidget);
    });
  });
}
