// v4 ağ sayfası: fare balonu, izometrik görünümde düzenleme, orifis türleri arayüzü ve
// PDF'te vektör çizim. Sonuçlar gerçek motordan gelir.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/network/net_canvas.dart';
import 'package:walc/modules/network/net_editor.dart';
import 'package:walc/modules/network/net_hover.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_orifice.dart';
import 'package:walc/modules/network/net_pdf_drawing.dart';
import 'package:walc/modules/network/net_props.dart';
import 'package:walc/modules/network/net_samples.dart';
import 'package:walc/modules/network/network_page.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/pdf_kit.dart';

Future<Store> _store() async {
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await s.load();
  return s;
}

Widget _app(Store store, Widget child, {String lang = 'en'}) => StoreScope(
      store: store,
      child: MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(Brightness.light),
        home: child,
      ),
    );

void _size(WidgetTester tester, Size s) {
  tester.view.physicalSize = s;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

NetEditor _ed(WidgetTester tester) => (tester.widget(find.byType(NetCanvas)) as NetCanvas).ed;

NetXform _xf(WidgetTester tester) => NetXform.of(_ed(tester).net, tester.getSize(find.byType(NetCanvas)));

/// Düğümün ekran (global) konumu.
Offset _at(WidgetTester tester, String id) =>
    tester.getTopLeft(find.byType(NetCanvas)) + _xf(tester).nodeAt(_ed(tester).net.node(id)!);

Network _slope() => Network(nodes: [
      NetNode(id: 'R1', kind: NodeKind.reservoir, x: 0, y: 0, elev: 60),
      NetNode(id: 'J1', x: 100, y: 0, elev: 20, demands: [NetDemand(0.005)]),
      NetNode(id: 'J2', x: 100, y: 80, elev: 5, demands: [NetDemand(0.005)]),
    ], links: [
      NetLink(id: 'P1', from: 'R1', to: 'J1', length: 110, diam: 0.1, rough: 0.05e-3),
      NetLink(id: 'P2', from: 'J1', to: 'J2', length: 85, diam: 0.1, rough: 0.05e-3, status: PipeStatus.cv),
    ]);

Future<void> _open(WidgetTester tester, Network net, {Size size = const Size(1200, 850), String lang = 'en', bool iso = false}) async {
  _size(tester, size);
  final store = await _store();
  final p = store.create('N', module: 'network');
  fitView(net);
  net.view.snap = false;
  net.writeExt(p.ext);
  await tester.pumpWidget(_app(store, NetworkPage(projectId: p.id), lang: lang));
  await tester.pumpAndSettle();
  if (iso) {
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    final item = find.textContaining(lang == 'tr' ? 'zometrik' : 'sometric').last;
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item, warnIfMissed: false); // dokunuşu satırın tamamı alır
    await tester.pumpAndSettle();
    expect(_ed(tester).net.view.iso, isTrue);
  }
  expect(tester.takeException(), isNull);
}

void main() {
  group('V4-N-HOVER', () {
    testWidgets('mouse shows id, inputs and results; touch and leaving hide it', (tester) async {
      await _open(tester, _slope());
      await tester.runAsync(() => _ed(tester).solve());
      await tester.pumpAndSettle();
      expect(_ed(tester).hasResults, isTrue);

      final m = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await m.addPointer(location: _at(tester, 'J1') + const Offset(150, -90));
      addTearDown(m.removePointer);
      await m.moveTo(_at(tester, 'J1'));
      await tester.pump();
      final card = find.byType(NetHoverCard);
      expect(card, findsOneWidget);
      Finder inCard(String s) => find.descendant(of: card, matching: find.textContaining(s));
      expect(inCard('J1'), findsOneWidget);
      for (final s in ['Elevation', 'Demand', 'Pressure', 'Head']) {
        expect(inCard(s), findsOneWidget, reason: s);
      }
      // boru üzeri
      final pts = linkPoints(_ed(tester).net, _ed(tester).net.link('P1')!, _xf(tester));
      await m.moveTo(tester.getTopLeft(find.byType(NetCanvas)) + Offset.lerp(pts.first, pts.last, 0.4)!);
      await tester.pump();
      for (final s in ['P1', 'R1 → J1', 'Length', 'Inner diameter', 'Flow', 'Velocity', 'Head loss']) {
        expect(inCard(s), findsOneWidget, reason: s);
      }
      // düğmeye basınca ve dışarı çıkınca gizlenir
      await m.down(_at(tester, 'J1'));
      await tester.pump();
      expect(card, findsNothing);
      await m.up();
      await tester.pumpAndSettle();
      await m.moveTo(_at(tester, 'J2'));
      await tester.pump();
      expect(card, findsOneWidget);
      await m.moveTo(Offset.zero);
      await tester.pump();
      expect(card, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('touch never shows the card; content is bilingual and stays inside the canvas', (tester) async {
      await _open(tester, _slope(), size: const Size(390, 844), lang: 'tr');
      await tester.tapAt(_at(tester, 'J1'));
      await tester.pumpAndSettle();
      expect(find.byType(NetHoverCard), findsNothing);
      final ed = _ed(tester);
      final c = tester.element(find.byType(NetCanvas));
      final info = netHoverInfo(T.of(c), AppSettings(), ed, const NetHit('link', 'P2'))!;
      expect(info.inputs.map((r) => r.$1), containsAll(['Uçlar', 'Uzunluk', 'İç çap', 'Durum']));
      expect(info.results, isEmpty); // hesap yok
      expect(netHoverInfo(T.of(c), AppSettings(), ed, const NetHit('node', 'yok')), isNull);
      // köşelerde tuval dışına taşmaz
      for (final a in [Offset.zero, const Offset(389, 5), const Offset(389, 599), const Offset(2, 599)]) {
        final o = NetHoverLayout(a).getPositionForChild(const Size(390, 600), const Size(240, 180));
        expect(Rect.fromLTWH(0, 0, 390, 600).contains(o), isTrue);
        expect(o.dx + 240 <= 390 && o.dy + 180 <= 600, isTrue, reason: '$a');
      }
    });
  });

  group('V4-N-ISO', () {
    test('the projection is inverted on any elevation plane', () {
      const x = NetXform(30, -12, 2.5, Size(800, 600), iso: true, zScale: 1);
      for (final (a, b, z) in [(0.0, 0.0, 0.0), (120.0, -45.0, 33.0), (-70.0, 15.0, -8.0)]) {
        final w = x.toWorld(x.toScreen(a, b, z), z);
        expect(w.dx, closeTo(a, 1e-9));
        expect(w.dy, closeTo(b, 1e-9));
        // öteleme düzlemden bağımsız
        const d = Offset(37, -22);
        final m = x.deltaToWorld(d);
        final moved = x.toScreen(a + m.dx, b + m.dy, z) - x.toScreen(a, b, z);
        expect((moved - d).distance, lessThan(1e-9));
      }
      // plan görünümü değişmez
      const p = NetXform(30, -12, 2.5, Size(800, 600));
      expect((p.toWorld(p.toScreen(5, 6), 99) - const Offset(5, 6)).distance, lessThan(1e-9));
    });

    testWidgets('select, move and edit properties in the isometric view', (tester) async {
      await _open(tester, _slope(), iso: true);
      final ed = _ed(tester);
      // bütün düğümler görünür (sığdırma izdüşüme göre)
      final area = tester.getRect(find.byType(NetCanvas));
      for (final n in ed.net.nodes) {
        expect(area.contains(_at(tester, n.id)), isTrue, reason: n.id);
      }
      await tester.tapAt(_at(tester, 'J2'));
      await tester.pumpAndSettle();
      expect(ed.selNodes, {'J2'});
      expect(find.byType(NetPropsPanel), findsOneWidget); // geniş ekranda yan panel

      final from = _at(tester, 'J2');
      const d = Offset(60, -35);
      await tester.dragFrom(from, d, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final n = ed.net.node('J2')!;
      expect(n.elev, 5);
      expect((n.x, n.y), isNot((100.0, 80.0)));
      // düğüm işaretçiyi izler
      final moved = _at(tester, 'J2') - from;
      expect((moved - d).distance, lessThan(0.01));
      expect(ed.net.nodes.length, 3);
      ed.undo();
      await tester.pumpAndSettle();
      expect((ed.net.node('J2')!.x, ed.net.node('J2')!.y), (100.0, 80.0));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1)); // kayıt gecikmesi
    });

    testWidgets('new nodes land on the drawing plane; a sloped pipe splits at the tapped point', (tester) async {
      await _open(tester, _slope(), iso: true);
      final ed = _ed(tester);
      ed.isoPlane = 12;
      ed.setTool(NetTool.junction);
      await tester.pumpAndSettle();
      final tl = tester.getTopLeft(find.byType(NetCanvas));
      final p = tester.getSize(find.byType(NetCanvas)).center(const Offset(-120, 130));
      final want = _xf(tester).toWorld(p, 12);
      expect(hitTest(ed.net, _xf(tester), p), isNull);
      await tester.tapAt(tl + p);
      await tester.pumpAndSettle();
      final added = ed.net.nodes.last;
      expect(ed.net.nodes.length, 4);
      expect(added.elev, 12);
      expect((Offset(added.x, added.y) - want).distance, lessThan(1e-9));

      // eğimli P1'in ortası: plan (50, 0), kot aradeğer
      final pts = linkPoints(ed.net, ed.net.link('P1')!, _xf(tester));
      final q = planPointOnLink(ed.net, ed.net.link('P1')!, _xf(tester), Offset.lerp(pts.first, pts.last, 0.5)!)!;
      expect((q - const Offset(50, 0)).distance, lessThan(1e-9));
      // farklı kotta üst üste düşen düğümler birleşmez: J2, ekranda R1 üzerine taşınır
      ed.setTool(NetTool.select);
      ed.clearSelection();
      await tester.pumpAndSettle();
      final count = ed.net.nodes.length;
      await tester.dragFrom(_at(tester, 'J2'), _at(tester, 'R1') - _at(tester, 'J2'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(ed.net.nodes.length, count);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('drawing elevation chip: dialog sets the plane, phone width, Turkish', (tester) async {
      await _open(tester, _slope(), size: const Size(390, 844), lang: 'tr', iso: true);
      final ed = _ed(tester);
      expect(ed.isoPlane, 5); // en alt düğüm
      await tester.tap(find.byType(ActionChip).first);
      await tester.pumpAndSettle();
      expect(find.text('Çizim kotu'), findsOneWidget);
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).first, '17.5');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Uygula'));
      await tester.pumpAndSettle();
      expect(ed.isoPlane, 17.5);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('V4-N-ORIFICE-UI bevelled orifice is sized, inserted and edited (phone)', (tester) async {
    await _open(tester, _slope(), size: const Size(390, 844));
    final ed = _ed(tester);
    await tester.runAsync(() => ed.solve());
    await tester.pumpAndSettle();
    showOrificeSizer(tester.element(find.byType(NetCanvas)), ed, 'P1');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('orifice.edge')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bevelled').last);
    await tester.pumpAndSettle();
    expect(find.text('Bevel depth t'), findsOneWidget);
    expect(find.text('Bevel angle ψ'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final calc = find.widgetWithText(FilledButton, 'Compute and verify');
    await tester.ensureVisible(calc);
    await tester.pumpAndSettle();
    // motor ayrı süreçtir: dokunuş gerçek zaman bölgesinde başlatılır, sonuç görünene kadar beklenir
    await tester.runAsync(() => tester.tap(calc));
    for (var i = 0; i < 200 && find.text('VERIFICATION RUN').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    expect(find.text('VERIFICATION RUN'), findsOneWidget);
    expect(find.text('The solver run failed.'), findsNothing);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final insert = find.widgetWithText(FilledButton, 'Add the orifice to the pipe');
    await tester.ensureVisible(insert);
    await tester.pumpAndSettle();
    await tester.tap(insert);
    await tester.pumpAndSettle();
    final f = ed.net.link('P1')!.fittings.single;
    expect((f.kind, f.edge, f.bevel), ('orifice', OrificeEdge.bevel, 45.0));
    expect(f.edgeDim, closeTo(0.005, 1e-9));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  group('V4-N-PDF', () {
    testWidgets('drawing is vector: no image object, real text, both languages', (tester) async {
      final net = _slope()
        ..nodes.add(NetNode(id: 'T1', kind: NodeKind.tank, x: 180, y: 80, elev: 2, tMax: 4, tInit: 2))
        ..nodes.add(NetNode(id: 'J3', x: 180, y: 0, elev: 2))
        ..links.add(NetLink(id: 'V1', from: 'J1', to: 'J3', kind: LinkKind.valve, diam: 0.1, vtype: ValveType.tcv, setting: 5))
        ..links.add(NetLink(id: 'P3', from: 'J3', to: 'T1', length: 80, diam: 0.1, rough: 0.05e-3))
        ..labels.add(NetLabel(x: 20, y: 60, text: 'Bölge A 漢'));
      final ed = NetEditor(net);
      await tester.runAsync(() => ed.solve());
      expect(ed.hasResults, isTrue, reason: '${ed.run?.pre}');
      for (final tr in [true, false]) {
        final bytes = await tester.runAsync(() async {
          final k = await PdfKit.load(T(tr), settings: AppSettings());
          final doc = pw.Document(compress: false, theme: k.theme)
            ..addPage(pw.Page(build: (_) => pw.Column(children: [networkDrawing(k, ed)])));
          return doc.save();
        });
        final s = latin1.decode(bytes!);
        expect(s.contains('/Subtype/Image') || s.contains('/Subtype /Image'), isFalse);
        expect(RegExp(r'\b[1-7] Tr\b').hasMatch(s), isFalse); // bütün metin dolgulu (görünür)
        expect(RegExp(r'\bBT\b').allMatches(s).length, greaterThan(10)); // metin nesneleri
        expect(RegExp(r' l\b').allMatches(s).length, greaterThan(20)); // çizgi parçaları
        final out = Platform.environment['V4_PDF'];
        if (out != null) File('$out/ag-${tr ? 'tr' : 'en'}.pdf').writeAsBytesSync(bytes);
      }
      // boş ağ ve tek düğüm çizimi kırılmaz
      await tester.runAsync(() async {
        final k = await PdfKit.load(T(true), settings: AppSettings());
        for (final n in [Network(), Network(nodes: [NetNode(id: 'J1')])]) {
          final doc = pw.Document()..addPage(pw.Page(build: (_) => networkDrawing(k, NetEditor(n))));
          await doc.save();
        }
      });
    });
  });

  // inceleme görüntüleri: yalnız V4_SHOTS=<klasör> tanımlıysa
  testWidgets('V4-N-SHOT', (tester) async {
    final dir = Platform.environment['V4_SHOTS'];
    if (dir == null) return;
    await tester.runAsync(() async {
      for (final (fam, files) in [
        ('Roboto', ['assets/fonts/Roboto-Regular.ttf', 'assets/fonts/Roboto-Bold.ttf']),
        ('MaterialIcons', ['C:/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf']),
      ]) {
        final l = FontLoader(fam);
        for (final f in files) {
          l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
        }
        await l.load();
      }
    });
    Future<void> shot(String name) async {
      await tester.runAsync(() async {
        final img = await captureImage(tester.element(find.byType(NetworkPage)));
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    await _open(tester, _slope(), size: const Size(390, 844), lang: 'tr', iso: true);
    await tester.tapAt(_at(tester, 'J2'));
    await tester.pumpAndSettle();
    await shot('iso_phone');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await _open(tester, _slope(), iso: true);
    await tester.runAsync(() => _ed(tester).solve());
    _ed(tester).edit((m) => m.link('P1')!.fittings = [
          NetFitting(kind: 'orifice', value: 0.05, edge: OrificeEdge.bevel, edgeDim: 0.005, d2: orificeDischarge),
        ]);
    _ed(tester).select('link', 'P1');
    await tester.pumpAndSettle();
    final m = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await m.addPointer(location: Offset.zero);
    addTearDown(m.removePointer);
    await m.moveTo(_at(tester, 'J1'));
    await tester.pumpAndSettle();
    await shot('iso_wide');
    await tester.pump(const Duration(seconds: 1));
  });
}
