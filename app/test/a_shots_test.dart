// Lane A — review screenshots of the friction screens. Runs only when
// ISO_SHEET=<dir> is set; otherwise it is a no-op.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/friction_limits.dart';
import 'package:walc/core/model.dart';
import 'package:walc/data/store.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/editor_page.dart';
import 'package:walc/ui/report_page.dart';

Future<void> _fonts() async {
  final loader = FontLoader('Roboto')
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Roboto-Regular.ttf').readAsBytesSync())))
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync())));
  await loader.load();
}

void main() {
  final dir = Platform.environment['ISO_SHEET'];
  testWidgets('A-SHOT ekran görüntüleri', (tester) async {
    if (dir == null) return;
    await tester.runAsync(_fonts);
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await tester.runAsync(s.load);
    final p = s.create('Kazan dairesi besleme')
      ..flow = 30
      ..els = [
        El('fit', fit: 'entrance'),
        El('pipe', len: 40),
        El('fit', fit: 'globe'),
        El('elbow', kind: 'std', to: '+z'),
        El('pipe', len: 12),
        El('fit', fit: 'chk_lift'),
        El('elbow', kind: 'std', to: '+x'),
        El('pipe', len: 30),
        El('fit', fit: 'strainer'),
        El('elbow', kind: 'lr', to: '+y'),
        El('pipe', len: 18),
        El('fit', fit: 'exit'),
      ];
    const FrictionView(show: 'v', stations: true, step: 10).store(p);
    for (final (name, w, h, b, page) in [
      ('editor_wide', 1400.0, 900.0, Brightness.light, EditorPage(p.id)),
      ('editor_phone_dark', 390.0, 844.0, Brightness.dark, EditorPage(p.id)),
      ('report_wide', 1300.0, 2600.0, Brightness.light, ReportPage(p.id)),
    ]) {
      tester.view.physicalSize = Size(w, h);
      tester.view.devicePixelRatio = 1;
      final key = GlobalKey();
      final theme = buildTheme(b);
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: StoreScope(
          store: s,
          child: MaterialApp(
            locale: const Locale('tr'),
            supportedLocales: const [Locale('tr'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            themeAnimationDuration: Duration.zero,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: 'Roboto')),
            home: page,
          ),
        ),
      ));
      await tester.pump();
      await tester.runAsync(() async {
        final ro = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await ro.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    tester.view.reset();
  });
}
