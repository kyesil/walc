import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:walc/core/friction_limits.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/iso_view.dart';

Project sampleLine() => Project(name: 'x', flow: 32, p1Bar: 0.3)
  ..els = [
    El('fit', fit: 'entrance_round'),
    El('pipe', len: 3),
    El('fit', fit: 'gate', variant: 'OS&Y'),
    El('fit', fit: 'strainer'),
    El('pipe', len: 6),
    El('elbow', kind: 'lr', to: '+z'),
    El('pipe', len: 12),
    El('elbow', kind: 'std', to: '-y'),
    El('pipe', len: 4),
    El('fit', fit: 'chk_swing'),
    El('fit', fit: 'butterfly', variant: 'Lug'),
    El('tee', kind: 'branch', to: '+x'),
    El('pipe', len: 8),
    El('reducer', spec: PipeSpec('hdpe_sdr11', 'Ø63')),
    El('pipe', len: 25),
    El('elbow', kind: 'mitre', to: '-z'),
    El('pipe', len: 5),
    El('fit', fit: 'meter'),
    El('fit', fit: 'flex'),
    El('elbow', kind: 'sr', angle: 45, to: '-y'),
    El('pipe', len: 9),
    El('custom', name: 'HX', dh: 2),
    El('fit', fit: 'exit'),
  ];

Future<void> _fonts() async {
  final loader = FontLoader('Roboto')
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Roboto-Regular.ttf').readAsBytesSync())))
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync())));
  await loader.load();
}

Future<void> _shot(WidgetTester tester, String dir, String name, Brightness b,
    FrictionView v) async {
  await tester.runAsync(_fonts);
  final p = sampleLine();
  final r = calculate(p);
  final key = GlobalKey();
  await tester.pumpWidget(MaterialApp(
    themeAnimationDuration: Duration.zero,
    theme: buildTheme(b).copyWith(
        textTheme: buildTheme(b).textTheme.apply(fontFamily: 'Roboto')),
    home: Scaffold(
      body: RepaintBoundary(
        key: key,
        child: Container(
          color: buildTheme(b).colorScheme.surfaceContainerLowest,
          width: 1000,
          height: 640,
          child: Builder(builder: (context) {
            final t = T.of(context);
            return IsoView(
                result: r,
                view: v,
                overlay: buildIsoOverlay(t, p, r, v),
                selectedId: p.els[9].id,
                onSelect: (_) {});
          }),
        ),
      ),
    ),
  ));
  await tester.runAsync(() async {
    final ro = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await ro.toImage(pixelRatio: 1.5);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('A-ISO-3 hat çizimi: 3B, şematik, renk ölçeği ve istasyonlar', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final p = sampleLine();
    final r = calculate(p);
    for (final v in [
      const FrictionView(),
      const FrictionView(show: 'v', stations: true),
      const FrictionView(show: 'unit', stations: true, step: 10, style: 'schematic'),
      const FrictionView(show: 'p'),
    ]) {
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(builder: (context) {
            final t = T.of(context);
            return IsoView(result: r, view: v, overlay: buildIsoOverlay(t, p, r, v), onSelect: (_) {});
          }),
        ),
      ));
      expect(tester.takeException(), isNull);
    }
    final dir = Platform.environment['ISO_SHEET'];
    if (dir != null) {
      await _shot(tester, dir, 'line_light_3d', Brightness.light, const FrictionView(stations: true));
      await _shot(tester, dir, 'line_dark_v', Brightness.dark,
          const FrictionView(show: 'v', stations: true));
      await _shot(tester, dir, 'line_light_unit', Brightness.light, const FrictionView(show: 'unit'));
      await _shot(tester, dir, 'line_light_schem', Brightness.light,
          const FrictionView(show: 'v', stations: true, style: 'schematic'));
    }
  });

  testWidgets('A-ISO-4 200 elemanlı hat makul sürede çizilir', (tester) async {
    final els = <El>[];
    const turns = ['+z', '+y', '-z', '+x', '-y', '+x'];
    for (var i = 0; i < 50; i++) {
      els
        ..add(El('pipe', len: 2.0 + i % 7))
        ..add(El('fit', fit: i.isEven ? 'gate' : 'chk_swing'))
        ..add(El('pipe', len: 1))
        ..add(El('elbow', kind: 'lr', to: turns[i % turns.length]));
    }
    final p = Project(flow: 20)..els = els;
    final r = calculate(p);
    expect(r.rows.length, 200);
    const v = FrictionView(show: 'v', stations: true);
    final sw = Stopwatch()..start();
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: Builder(builder: (context) {
          final t = T.of(context);
          return IsoView(result: r, view: v, overlay: buildIsoOverlay(t, p, r, v), onSelect: (_) {});
        }),
      ),
    ));
    sw.stop();
    expect(tester.takeException(), isNull);
    // generous bound for CI machines; typical is far below
    expect(sw.elapsedMilliseconds, lessThan(4000));
  });
}
