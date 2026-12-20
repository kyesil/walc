// Friction lane (v3) screens: copy-drawing-as-image, gauge/absolute pressure fields,
// user velocity band in the report, xlsx buttons and the PDF section picker.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/data/store.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/editor_page.dart';
import 'package:walc/ui/image_copy.dart';
import 'package:walc/ui/iso_view.dart';
import 'package:walc/ui/report_page.dart';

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

Future<void> _flush(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

void _size(WidgetTester tester, double w, double h) {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Project _lossy(Store s) {
  final p = s.create('Hat A')
    ..flow = 30
    ..p1Bar = 2.5
    ..p2Bar = 1.0
    ..els = [
      El('fit', fit: 'entrance'),
      El('pipe', len: 40),
      El('fit', fit: 'globe'),
      El('elbow', kind: 'std', to: '+z'),
      El('pipe', len: 12),
      El('elbow', kind: 'std', to: '+x'),
      El('pipe', len: 30),
      El('fit', fit: 'exit'),
    ];
  s.touch(p);
  return p;
}

GlobalKey _isoBoundaryKey(WidgetTester tester) {
  final f = find.ancestor(
      of: find.byType(IsoView),
      matching: find.byWidgetPredicate((w) => w is RepaintBoundary && w.key is GlobalKey));
  final isoSize = tester.getSize(find.byType(IsoView));
  // the editor's own boundary has exactly the size of the drawing
  final own = f.evaluate().where((e) => (e.renderObject! as RenderBox).size == isoSize);
  expect(own.length, 1);
  return (own.single.widget as RepaintBoundary).key! as GlobalKey;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('V3-FR-UI-1 editör: çizimi görüntü olarak kopyalama düğmesi PNG yakalar', (tester) async {
    _size(tester, 1280, 900);
    final s = await _store();
    final p = _lossy(s);
    await tester.pumpWidget(_app(s, EditorPage(p.id)));
    await tester.pump();
    expect(find.byType(IsoCopyButton), findsOneWidget);
    // web: "Görüntü olarak kopyala", diğer platformlar: "Görüntü olarak paylaş"
    expect(find.byTooltip(copyImageLabel(const T(true))), findsOneWidget);
    // the semantic label is on the button, the legend / drawing stay inside the captured boundary
    final key = _isoBoundaryKey(tester);
    final png = await tester.runAsync(() => captureBoundaryPng(key, pixelRatio: 1, background: Colors.white));
    expect(png, isNotNull);
    expect(png!.sublist(1, 4), [0x50, 0x4E, 0x47]); // PNG signature
    // pressing the button does not throw even when the platform has no share sheet
    await tester.runAsync(() async {
      await tester.tap(find.byType(IsoCopyButton));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _flush(tester);
  });

  for (final lang in ['tr', 'en']) {
    testWidgets('V3-FR-UI-2 hat ayarları ($lang): basınç alanları gösterge / mutlak ayarına uyar',
        (tester) async {
      _size(tester, 700, 1000);
      final s = await _store();
      final p = _lossy(s);
      final tr = lang == 'tr';
      await tester.pumpWidget(_app(s, EditorPage(p.id), lang: lang));
      await tester.pump();

      Future<void> openSettings() async {
        await tester.tap(find.byTooltip(tr ? 'Hat ayarları' : 'Line settings'));
        await tester.pumpAndSettle();
      }

      String field(String label) =>
          tester.widget<TextField>(find.widgetWithText(TextField, label)).controller!.text;
      final startLabel = tr ? 'Hat başı' : 'At start';
      final endLabel = tr ? 'Hat sonu (istenen)' : 'At end (required)';

      // gauge (default)
      await openSettings();
      await tester.scrollUntilVisible(find.text(startLabel), 200,
          scrollable: find.byType(Scrollable).last);
      expect(find.text(tr ? 'BASINÇLAR (GÖSTERGE)' : 'PRESSURES (GAUGE)'), findsOneWidget);
      expect(find.text('bar(g)'), findsNWidgets(2));
      expect(field(startLabel), '2.5');
      expect(field(endLabel), '1');
      await tester.tap(find.text(tr ? 'Tamam' : 'Done'));
      await tester.pumpAndSettle();

      // absolute: 1 atm added; typing an absolute value stores the gauge value
      s.updateSettings((st) => st.gaugePressure = false);
      await tester.pump();
      await openSettings();
      await tester.scrollUntilVisible(find.text(startLabel), 200,
          scrollable: find.byType(Scrollable).last);
      expect(find.text(tr ? 'BASINÇLAR (MUTLAK)' : 'PRESSURES (ABSOLUTE)'), findsOneWidget);
      expect(find.text('bar(a)'), findsNWidgets(2));
      expect(field(startLabel), '3.51325');
      expect(field(endLabel), '2.01325');
      await tester.enterText(find.widgetWithText(TextField, startLabel), '4.01325');
      await tester.pump();
      expect(p.p1Bar, closeTo(3.0, 1e-9));
      expect(p.p2Bar, closeTo(1.0, 1e-9)); // untouched
      // absolute pressure cannot go negative: the model keeps the last valid value
      await tester.enterText(find.widgetWithText(TextField, startLabel), '-1');
      await tester.pump();
      expect(p.p1Bar, closeTo(3.0, 1e-9));
      // a gauge model value below atmosphere is still representable
      await tester.enterText(find.widgetWithText(TextField, endLabel), '0.5');
      await tester.pump();
      expect(p.p2Bar, closeTo(-0.51325, 1e-9));
      expect(tester.takeException(), isNull);
      await _flush(tester);
    });
  }

  testWidgets('V3-FR-UI-3 rapor: basınçlar bar(a), hız bandı kullanıcının bandı, xlsx düğmeleri',
      (tester) async {
    _size(tester, 1280, 1600);
    final s = await _store();
    final p = _lossy(s);
    s.updateSettings((st) {
      st.gaugePressure = false;
      st.friction.setBand('discharge', 1.2, 4.0);
    });
    await tester.pumpWidget(_app(s, ReportPage(p.id)));
    await tester.pump();
    expect(find.byKey(const ValueKey('report-xlsx')), findsOneWidget);
    expect(find.byTooltip('Elektronik tablo (xlsx) olarak dışa aktar'), findsOneWidget);
    // pressure difference card: absolute values with the unit label
    expect(find.textContaining('bar(a)'), findsWidgets);
    expect(find.textContaining('3,513 → 2,013 bar(a)'), findsOneWidget);
    // velocity summary line carries the user band
    expect(find.text('Basma hattı · önerilen 1,2–4,0 m/s'), findsOneWidget);
    // the colour legend note shows the same band
    expect(find.text('Önerilen: 1,2–4,0 m/s'), findsOneWidget);
    // the profile card has CSV and XLSX buttons
    await tester.scrollUntilVisible(find.byKey(const ValueKey('profile-xlsx')), 400,
        scrollable: find.byType(Scrollable).at(1));
    expect(find.text('CSV'), findsOneWidget);
    expect(find.text('XLSX'), findsOneWidget);
    // station table header names the reference
    expect(find.text('Basınç bar(a)'), findsOneWidget);
    // exporting does not throw (no share sheet in tests -> snackbar)
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('profile-xlsx')));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _flush(tester);
  });

  testWidgets('V3-FR-UI-4 rapor: gevşek hız bandında hız uyarısı çıkmaz, varsayılanda çıkar',
      (tester) async {
    _size(tester, 1280, 1600);
    final s = await _store();
    final p = _lossy(s);
    expect(calculate(p).vMax, greaterThan(3));
    await tester.pumpWidget(_app(s, ReportPage(p.id)));
    await tester.pump();
    expect(find.textContaining('Hız yüksek'), findsOneWidget);
    s.updateSettings((st) => st.friction.setBand('discharge', 1.0, 50.0));
    await tester.pump();
    expect(find.textContaining('Hız yüksek'), findsNothing);
    await _flush(tester);
  });

  testWidgets('V3-FR-UI-5 rapor: PDF düğmesi bölüm seçimini açar (kağıt/yazı ayarlı PdfKit raporu)',
      (tester) async {
    _size(tester, 1280, 1600);
    final s = await _store();
    final p = _lossy(s);
    await tester.pumpWidget(_app(s, ReportPage(p.id)));
    await tester.pump();
    await tester.tap(find.text('PDF'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Rapor bölümleri'), findsOneWidget);
    expect(find.text('Girdiler ve sonuçlar'), findsOneWidget);
    expect(find.text('Hat profili · her 5 m'), findsOneWidget);
    // dismiss: the busy state clears and nothing is shared
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _flush(tester);
  });
}
