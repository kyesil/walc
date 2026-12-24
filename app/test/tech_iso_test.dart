// Teknik izometri görünümü ve malzeme listesi.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:walc/core/friction_limits.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/profile.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/friction_units.dart';
import 'package:walc/ui/iso_bom.dart';
import 'package:walc/ui/iso_view.dart';
import 'package:walc/ui/pill_nav.dart';
import 'package:walc/ui/report_page.dart';

PipeSpec _dn(String s) => PipeSpec('steel_sch40', s);

Project _line() => Project(
      name: 'Teknik',
      flow: 30,
      startSpec: _dn('DN50'),
      els: [
        El('fit', fit: 'entrance'),
        El('pipe', len: 20),
        El('fit', fit: 'gate', pn: 'PN16'),
        El('pipe', len: 4.5),
        El('fit', fit: 'gate', pn: 'PN16'),
        El('fit', fit: 'gate', pn: 'PN10'),
        El('tee', kind: 'run', to: '+z', spec: _dn('DN40'), draw: 8 / 3600, side: [
          El('pipe', len: 6),
          El('elbow', kind: 'lr', to: '+x'),
          El('pipe', len: 5),
        ]),
        El('reducer', spec: _dn('DN40')),
        El('pipe', len: 8),
        El('elbow', kind: 'lr', to: '+y'),
        El('reducer', spec: _dn('DN50')),
        for (final f in ['ball', 'globe', 'butterfly', 'chk_swing', 'strainer', 'meter', 'flex', 'exit']) El('fit', fit: f),
        El('custom', name: 'Eşanjör', k: 3),
        El('tee', kind: 'branch', to: '-z'),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const t = T(true);

  test('görünüm seçimi projede saklanır', () {
    final p = _line();
    const FrictionView(style: 'technical').store(p);
    expect(FrictionView.of(p).technical, isTrue);
    p.ext['friction'] = {'style': 'bilinmeyen'};
    expect(FrictionView.of(p).style, '3d');
  });

  test('malzeme listesi aynı parçaları toplar, depo ağzını saymaz', () {
    final r = calculate(_line());
    final b = buildBom(t, r, const FrictionUnits(null));
    BomItem of(String desc, [String? size]) =>
        b.items.singleWhere((x) => x.desc == desc && (size == null || x.size == size));
    expect(of('Boru', 'DN50').qty, 24.5);
    expect(of('Boru', 'DN40').qty, 19); // 8 ana hatta + 11 kolda
    expect(b.items.where((x) => x.desc == 'Sürgülü vana').map((x) => (x.qty, x.pclass)), [(2, 'PN16'), (1, 'PN10')]);
    expect(of('İnegal te').size, 'DN50×DN40');
    expect(of('Redüksiyon').qty, 2); // daralma ve genişleme aynı parça
    expect(of('90° dirsek, Uzun radyus (patent)').qty, 2);
    expect(b.items.map((x) => x.no), [for (var i = 1; i <= b.items.length; i++) i]);
    expect(b.ofRow.first, 0);
    expect(b.ofRow, hasLength(r.rows.length));
    expect(b.ofRow.where((n) => n == 0), hasLength(2)); // giriş ve çıkış ağzı
  });

  for (final (name, size, view) in const [
    ('telefon', Size(360, 340), FrictionView(style: 'technical')),
    ('geniş', Size(1200, 700), FrictionView(style: 'technical', show: 'v', stations: true)),
    ('çok küçük', Size(80, 60), FrictionView(style: 'technical')),
  ]) {
    testWidgets('teknik izometri çizilir: $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final p = _line(), r = calculate(p);
      final key = GlobalKey();
      IsoHit? hit;
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('tr'),
          supportedLocales: const [Locale('tr')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: buildTheme(Brightness.light),
          home: Builder(
              builder: (c) => RepaintBoundary(
                  key: key,
                  child: IsoView(
                      result: r, view: view, overlay: buildIsoOverlay(t, p, r, view), onSelect: (h) => hit = h)))));
      expect(tester.takeException(), isNull);
      if (name != 'geniş') return;
      final layout = layoutIso(r, size, t, pad: 84);
      await tester.tapAt(layout.segs[2].mid);
      await tester.pump(const Duration(milliseconds: 400));
      expect(hit?.id, p.els[2].id);
      final dir = Platform.environment['ISO_SHEET'];
      const FrictionView(style: 'technical').store(p);
      await tester.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 2);
        final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        final ids = frictionPdfSections(t, AppSettings(), p, r, png).map((s) => s.id);
        expect(ids, containsAllInOrder(['f.iso', 'f.bom', 'f.elements']));
        final pdf = await buildPdf(t, p, r, png);
        expect(pdf.length, greaterThan(1000));
        if (dir != null) File('$dir/tech.pdf').writeAsBytesSync(pdf);
      });
      final sheets = buildReportSheets(t, AppSettings(), p, r, lossProfile(r));
      expect(sheets.last.name, 'Malzeme listesi');
      expect(sheets.last.rows[1][1], 24.5);
    });
  }

  testWidgets('sekme çubuğu ortada, dar; dokunma sekmeyi ve düğmeyi çağırır', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var tab = 0, added = 0, under = 0;
    await tester.pumpWidget(MaterialApp(
        home: StatefulBuilder(
            builder: (c, set) => Scaffold(
                  extendBody: true,
                  body: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => under++, child: const SizedBox.expand()),
                  bottomNavigationBar: PillNav(
                    index: tab,
                    onTap: (i) => set(() => tab = i),
                    items: const [
                      (icon: Icons.folder, selected: null, label: 'Projeler'),
                      (icon: Icons.handyman, selected: null, label: 'Araçlar'),
                    ],
                    action: (icon: Icons.add, label: 'Yeni', onTap: () => added++),
                  ),
                ))));
    await tester.tap(find.text('Araçlar'));
    await tester.tap(find.byIcon(Icons.add));
    await tester.tapAt(const Offset(12, 806)); // hapın yanındaki boşluk içeriğe geçer
    await tester.pumpAndSettle();
    expect((tab, added, under), (1, 1, 1));
    final left = tester.getRect(find.text('Projeler')).left, right = tester.getRect(find.byIcon(Icons.add)).right;
    expect(left, greaterThan(50));
    expect(right, lessThan(340));
    expect(tester.takeException(), isNull);
  });

  testWidgets('üç sekme 320 genişlikte ve büyük yazıda taşmaz', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            bottomNavigationBar: PillNav(index: 1, onTap: (_) {}, items: const [
      (icon: Icons.water, selected: null, label: 'Kanal'),
      (icon: Icons.circle, selected: null, label: 'Kısmi dolu boru'),
      (icon: Icons.waves, selected: null, label: 'Savak'),
    ]))));
    expect(tester.takeException(), isNull);
  });
}
