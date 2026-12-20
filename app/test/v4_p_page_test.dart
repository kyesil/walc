// Lane pompa (v4) — sayfa testleri: eğri ayarı, ölçülmüş çaplar, katalog görseli,
// ağ projesinden sistem, sayısallaştırıcı sayfası, rapor ve xlsx.
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/network/net_samples.dart';
import 'package:walc/modules/pump/pump_chart.dart';
import 'package:walc/modules/pump/pump_core.dart';
import 'package:walc/modules/pump/pump_data.dart';
import 'package:walc/modules/pump/pump_digitise_session.dart';
import 'package:walc/modules/pump/pump_digitiser.dart';
import 'package:walc/modules/pump/pump_doc.dart';
import 'package:walc/modules/pump/pump_extras.dart';
import 'package:walc/modules/pump/pump_family.dart';
import 'package:walc/modules/pump/pump_imaging.dart';
import 'package:walc/modules/pump/pump_network.dart';
import 'package:walc/modules/pump/pump_page.dart';
import 'package:walc/modules/pump/pump_report.dart';
import 'package:walc/modules/pump/pump_store.dart';
import 'package:walc/modules/pump/pump_view.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/pdf_kit.dart';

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

List<PumpPoint> _scaled(PumpCurve c, double d, double k) {
  final r = d / c.diameterM;
  return [for (final p in c.points) PumpPoint(p.q * r, p.h * r * r * k, eta: p.eta, npshr: p.npshr)];
}

PumpDoc _famDoc() => _cwDoc()
  ..meas = [MeasuredCurve(dia: 0.19, pts: _scaled(builtinPumpById('cw2450')!.curve, 0.19, 0.9))]
  ..diaRatio = 0.21 / 0.233;

Finder _list() => find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;

Future<void> _tab(WidgetTester tester, String label) async {
  final tab = find.widgetWithText(Tab, label);
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

Future<void> _to(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 250, scrollable: _list(), maxScrolls: 80);
  await tester.pumpAndSettle();
}

PumpChartData _chart(WidgetTester tester) => tester.widget<PumpChart>(find.byType(PumpChart).first).data;

PumpDoc _saved(Store s, String id) => PumpDoc.fromJson(s.byId(id)!.ext['pump']);

void main() {
  for (final lang in ['tr', 'en']) {
    final tr = lang == 'tr';
    testWidgets('V4-P-PAGE-1 eğri ayarı: canlı önizleme, kesikli ayarsız eğri, sıfırlama ($lang)', (tester) async {
      await _size(tester, const Size(1400, 900));
      final store = await _store();
      final p = store.create('A', module: 'pump', ext: {'pump': _cwDoc().toJson()});
      await tester.pumpWidget(_app(store, PumpPage(projectId: p.id), lang: lang));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, tr ? 'Pompa' : 'Pump'));
      await tester.pumpAndSettle();
      expect(_chart(tester).raw, isNull);
      final h0 = _chart(tester).pump.first.$2;
      // geniş ekranda iki liste var: girişler ortadaki
      final inputs = find.ancestor(
          of: find.text(tr ? 'Eğri noktaları' : 'Curve points'), matching: find.byType(Scrollable));
      final shift = find.byKey(const ValueKey('p.ah'));
      await tester.scrollUntilVisible(shift, 250, scrollable: inputs.first);
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: shift, matching: find.byType(TextField)), '2');
      await tester.pumpAndSettle();
      expect(_chart(tester).pump.first.$2, closeTo(h0 + 2, 1e-6));
      expect(_chart(tester).raw!.first.$2, closeTo(h0, 1e-9));
      expect(find.text(tr ? 'Ayarsız eğri' : 'Unadjusted curve'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(_saved(store, p.id).adjH, closeTo(2, 1e-9));
      expect(_saved(store, p.id).pts.first.h, closeTo(h0, 1e-9));
      final reset = find.text(tr ? 'Sıfırla' : 'Reset');
      await tester.ensureVisible(reset);
      await tester.pumpAndSettle();
      await tester.tap(reset);
      await tester.pump(const Duration(seconds: 1));
      expect(_chart(tester).raw, isNull);
      expect(_saved(store, p.id).hasAdjust, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('V4-P-PAGE-2 ölçülmüş çaplar: yöntem ekranda, grafikte aile eğrileri ($lang)', (tester) async {
      await _size(tester, const Size(390, 844));
      final store = await _store();
      // hedef = tasarım noktası: ölçülmüş iki çapın arasında bir çap gerekir
      final doc = _famDoc()
        ..sysQ = 1200 / 60000
        ..sysH = 40;
      final p = store.create('A', module: 'pump', ext: {'pump': doc.toJson()});
      await tester.pumpWidget(_app(store, PumpPage(projectId: p.id), lang: lang));
      await tester.pumpAndSettle();
      expect(_chart(tester).family.length, 2);
      expect(_chart(tester).marks, isEmpty, reason: 'ara değer eğrisinin noktaları ölçüm değil');
      expect(find.text(tr ? 'Ölçülmüş çaplar' : 'Measured diameters'), findsOneWidget);
      await _tab(tester, tr ? 'Devir / çark' : 'Speed / impeller');
      final method = find.textContaining(tr ? 'arasında ara değer' : 'interpolated between');
      await _to(tester, method);
      expect(method, findsOneWidget);
      await _to(tester, find.textContaining(tr ? 'Gereken çap (' : 'Required diameter ('));
      // uygula: hedef nokta ölçümlerden bulunan çapta tutturulur
      final apply = find.text(tr ? 'Kırpma olarak uygula' : 'Apply as trim');
      await _to(tester, apply);
      await tester.tap(apply);
      await tester.pump(const Duration(seconds: 1));
      final c = PumpCalc.run(_saved(store, p.id));
      expect(c.diaMethod, DiameterMethod.interpolated);
      expect(c.duty!.q, closeTo(1200 / 60000, 1e-5));
      expect(c.duty!.h, closeTo(40, 0.02));
      expect(tester.takeException(), isNull);
    });

    testWidgets('V4-P-PAGE-2b hedef en büyük ölçülmüş çapı aşıyorsa kırpma uygulanamaz ($lang)', (tester) async {
      await _size(tester, const Size(390, 844));
      final store = await _store();
      final need = diameterForDuty(PumpCalc.run(_famDoc()).family!, 1650 / 60000, 46)!;
      expect(need.diameterM, greaterThan(0.2331));
      expect(need.method, DiameterMethod.affinityNearest);
      final p = store.create('A', module: 'pump', ext: {'pump': _famDoc().toJson()});
      await tester.pumpWidget(_app(store, PumpPage(projectId: p.id), lang: lang));
      await tester.pumpAndSettle();
      await _tab(tester, tr ? 'Devir / çark' : 'Speed / impeller');
      final apply = find.widgetWithText(OutlinedButton, tr ? 'Kırpma olarak uygula' : 'Apply as trim');
      await _to(tester, apply);
      expect(tester.widget<OutlinedButton>(apply).onPressed, isNull);
    });

    testWidgets('V4-P-PAGE-3 ağ projesinden sistem: çöz ve al, basınçlar, ağ değişince uyarı ($lang)', (tester) async {
      await _size(tester, const Size(390, 844));
      final store = await _store();
      final ext = <String, dynamic>{};
      pumpedTransfer().writeExt(ext);
      final np = store.create('Aktarma', module: 'network', ext: ext);
      final p = store.create('A', module: 'pump', ext: {'pump': _cwDoc().toJson()});
      await tester.pumpWidget(_app(store, PumpPage(projectId: p.id), lang: lang));
      await tester.pumpAndSettle();
      await _tab(tester, tr ? 'Sistem' : 'System');
      await tester.tap(find.widgetWithText(ChoiceChip, tr ? 'Boru ağı' : 'Network'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr ? 'Boru ağı projesi' : 'Pipe network project'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aktarma').last);
      await tester.pumpAndSettle();
      final read = find.text(tr ? 'Ağı çöz ve al' : 'Solve network and read');
      await _to(tester, read);
      // gerçek motor ayrı iş parçacığında/eşzamansız yüklenebilir
      await tester.runAsync(() async {
        await tester.tap(read);
        for (var i = 0; i < 200 && _saved(store, p.id).net == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final d = _saved(store, p.id);
      expect(d.sysMode, 'network');
      expect(d.net!.linkId, 'PU1');
      expect(d.net!.hasCurve, isTrue);
      expect(d.suctionFromNet, isTrue);
      await _to(tester, find.text(tr ? 'Ağ çözümünde debi' : 'Flow in the network solution'));
      final stale = find.textContaining(tr ? 'okumadan sonra değişti' : 'changed since it was read');
      expect(stale, findsNothing);
      // ağ değişince
      final net = pumpedTransfer();
      net.links.first.length += 100;
      net.writeExt(np.ext);
      store.touch(np);
      await tester.pumpAndSettle();
      expect(stale, findsOneWidget);
      await _tab(tester, 'NPSH');
      expect(find.textContaining(tr ? 'boru ağı çözümünden (Aktarma' : 'network solution (Aktarma'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('V4-P-PAGE-4 projedeki görsel: açılışta grafiğin altına gelir, kaldırılır ($lang)', (tester) async {
      await _size(tester, const Size(390, 844));
      final store = await _store();
      late PumpPicture pic;
      await tester.runAsync(() async {
        final rec = ui.PictureRecorder();
        ui.Canvas(rec).drawCircle(const Offset(100, 60), 40, ui.Paint());
        final small = (await shrinkImage(await rec.endRecording().toImage(200, 120)))!;
        pic = PumpPicture.fromBytes(small.bytes, small.width, small.height, edges: (0, 0.04, 60, 0));
      });
      final p = store.create('A', module: 'pump', ext: {'pump': (_cwDoc()..picture = pic).toJson()});
      await tester.pumpWidget(_app(store, PumpPage(projectId: p.id), lang: lang));
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && _chart(tester).backdrop == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(_chart(tester).backdrop!.qRight, 0.04);
      await _tab(tester, tr ? 'Pompa' : 'Pump');
      final remove = find.text(tr ? 'Projeden kaldır' : 'Remove from project');
      await _to(tester, remove);
      await tester.tap(remove);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(_saved(store, p.id).picture, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('V4-P-PAGE-5 sayısallaştırıcı: köşeler, verim ekseni ve aktarma ($lang)', (tester) async {
      await _size(tester, const Size(1400, 900));
      final store = await _store();
      late ui.Image img;
      await tester.runAsync(() async {
        final rec = ui.PictureRecorder();
        ui.Canvas(rec).drawColor(const Color(0xFFFFFFFF), BlendMode.src);
        img = await rec.endRecording().toImage(800, 600);
      });
      final s = DigitiserSession(img)
        ..skew = true
        ..vx2 = 0.04
        ..vy2 = 60
        ..ve2 = 1;
      DigitiseResult? res;
      await tester.pumpWidget(_app(
          store,
          Builder(
              builder: (c) => Scaffold(
                  body: TextButton(
                      onPressed: () async => res = await openDigitiser(c, session: s, target: 'Ø 210 mm'),
                      child: const Text('aç')))),
          lang: lang));
      await tester.tap(find.text('aç'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ø 210 mm'), findsOneWidget);
      final box = tester.getRect(find.byKey(const ValueKey('dig.canvas')));
      final k = (box.width / 800) < (box.height / 600) ? box.width / 800 : box.height / 600;
      final o = box.center - Offset(400 * k, 300 * k);
      Future<void> tap(double x, double y) async {
        await tester.tapAt(o + Offset(x * k, y * k));
        await tester.pumpAndSettle();
      }

      expect(find.textContaining(tr ? 'Sol alt köşe' : 'Bottom left:'), findsOneWidget);
      await tap(100, 520);
      await tap(700, 560);
      await tap(660, 80);
      await tap(120, 60);
      expect(s.corners.every((c) => c != null), isTrue);
      expect(find.textContaining(tr ? 'Eğri üzerinde noktalara' : 'Tap points on the curve'), findsOneWidget);
      await tap(125, 100);
      await tap(350, 150);
      await tap(550, 300);
      await tester.tap(find.text(tr ? 'Verim' : 'Efficiency'));
      await tester.pumpAndSettle();
      expect(find.textContaining('E1:'), findsOneWidget);
      await tap(740, 560);
      await tap(700, 80);
      await tap(200, 400);
      await tap(400, 200);
      expect(s.etaCal, isNotNull);
      expect(s.pts[DigSeries.eta]!.length, 2);
      final send = find.text(tr ? 'Tabloya aktar' : 'Send to table');
      await tester.scrollUntilVisible(send, 250,
          scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(send);
        for (var i = 0; i < 100 && res == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(res!.points.where((p) => p.eta != null).length, 2);
      expect(res!.points.length, inInclusiveRange(4, 5));
      expect(res!.backdrop(), isNotNull);
      expect(tester.takeException(), isNull);
    });

    test('V4-P-REP-1 PDF ve xlsx: ölçülen çap tabloları, yöntem, ağ kaynağı, isteğe bağlı görsel ($lang)', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final t = T(tr);
      final s = AppSettings();
      final d = _famDoc()
        ..adjK = 0.05
        ..sysMode = 'network'
        ..netProjName = 'Aktarma'
        ..net = const NetPumpSnapshot(
            linkId: 'PU1', q: 0.02, h: 35, suctionPa: 20000, dischargePa: 362000, atmPa: 101325, hash: 1,
            pts: [(0.01, 25, 25000), (0.02, 35, 20000), (0.03, 52, 12000)]);
      final c = PumpCalc.run(d);
      expect(c.diaMethod, DiameterMethod.interpolated);
      final tables = measuredTables(c);
      expect(tables.map((e) => e.$1), [0.19, 0.233]);
      expect(tables.last.$2.length, d.pts.length);
      final png = await renderChartPng(chartData(c), chartFmt(t, s, d), {'eta', 'iso', 'env', 'bep'});
      final sections = pumpReportSections(t, s, c, png, picture: png);
      final pic = sections.singleWhere((x) => x.id == 'pump.picture');
      expect(pic.defaultOn, isFalse);
      expect(pumpReportSections(t, s, c, png).any((x) => x.id == 'pump.picture'), isFalse);
      final kit = await PdfKit.load(t, settings: s);
      final bytes = await kit.build(
          title: 'x', project: 'y', sections: sections, include: {for (final x in sections) x.id}, summary: const []);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      final sheets = pumpXlsxSheets(t, s, c);
      final cells = [for (final r in sheets.first.rows) for (final v in r) '$v'];
      expect(cells.any((v) => v.contains(tr ? 'arasında ara değer' : 'interpolated between')), isTrue);
      expect(cells.any((v) => v.contains('Aktarma · PU1')), isTrue);
      expect(cells.any((v) => v.contains(tr ? 'eğrilik' : 'curvature')), isTrue);
      final pts = sheets.singleWhere((x) => x.name == (tr ? 'Noktalar' : 'Points'));
      expect(pts.rows.first.length, 6);
      expect(pts.rows.length, 1 + d.pts.length + d.meas.first.pts.length);
    });
  }

  testWidgets('V4-P-PAGE-7 devir alanları devir/dakika gösterir ve saklar', (tester) async {
    await _size(tester, const Size(390, 844));
    final store = await _store();
    final p = store.create('A', module: 'pump', ext: {'pump': _cwDoc().toJson()});
    await tester.pumpWidget(_app(store, PumpPage(projectId: p.id)));
    await tester.pumpAndSettle();
    Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField));
    String text(String key) => tester.widget<TextField>(field(key)).controller!.text;
    await _tab(tester, 'Devir / çark');
    await _to(tester, field('p.ns'));
    expect(text('p.ns'), '2450');
    await tester.enterText(field('p.ns'), '1225');
    await tester.pump(const Duration(seconds: 1));
    expect(_saved(store, p.id).speedRatio, closeTo(0.5, 1e-9));
    await _tab(tester, 'Pompa');
    await _to(tester, field('p.n'));
    expect(text('p.n'), '2450');
    await tester.enterText(field('p.n'), '2900');
    await tester.pump(const Duration(seconds: 1));
    expect(_saved(store, p.id).speed, closeTo(2900, 1e-9));
  });

  testWidgets('V4-P-PAGE-6 telefonda Pompa ve Devir adımları taşmadan çizilir (koyu, büyük yazı)', (tester) async {
    await _size(tester, const Size(360, 740));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final store = await _store();
    final d = _famDoc()
      ..adjH = 1
      ..meas.add(MeasuredCurve(dia: 0.233));
    final p = store.create('A', module: 'pump', ext: {'pump': d.toJson()});
    await tester.pumpWidget(_app(store, PumpPage(projectId: p.id), b: Brightness.dark));
    await tester.pumpAndSettle();
    for (final (tab, last) in [('Pompa', 'Ölçülmüş çap ekle'), ('Devir / çark', 'Kırpma olarak uygula')]) {
      await _tab(tester, tab);
      await _to(tester, find.text(last));
      expect(tester.takeException(), isNull, reason: tab);
    }
    await _tab(tester, 'Pompa');
    await _to(tester, find.text('Ölçülmüş çap ekle'));
    expect(find.text('Bu çap zaten girilmiş; hesapta kullanılmaz.'), findsOneWidget);
    await tester.tap(find.text('Ölçülmüş çap ekle'));
    await tester.pump(const Duration(seconds: 1));
    expect(_saved(store, p.id).meas.length, 3);
    expect(tester.takeException(), isNull);
  });
}
