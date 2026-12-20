// Lane A — friction module screens: editor (view options, suggestions, apply
// + undo), report (velocities, suggestions, line profile) and the PDF.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/friction_limits.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/data/store.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/editor_page.dart';
import 'package:walc/ui/friction_widgets.dart';
import 'package:walc/ui/report_page.dart';

Future<Store> _store() async {
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await s.load();
  return s;
}

Widget _app(Store store, Widget child, {String lang = 'tr', Brightness b = Brightness.light}) =>
    StoreScope(
      store: store,
      child: MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(b),
        home: child,
      ),
    );

/// Lets the store's delayed persist timer fire before the test ends.
Future<void> _flush(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

Future<void> _size(WidgetTester tester, double w, double h) async {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// DN50 at 30 m³/h with a globe valve: high unit loss and velocity.
List<El> _lossyLine() => [
      El('fit', fit: 'entrance'),
      El('pipe', len: 40),
      El('fit', fit: 'globe'),
      El('elbow', kind: 'std', to: '+z'),
      El('pipe', len: 12),
      El('elbow', kind: 'std', to: '+x'),
      El('pipe', len: 30),
      El('fit', fit: 'exit'),
    ];

Project _lossy(Store s) {
  final p = s.create('Hat A')
    ..flow = 30
    ..els = _lossyLine();
  s.touch(p);
  return p;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (w, h) in [(1280.0, 900.0), (820.0, 1000.0), (390.0, 844.0)]) {
    for (final b in Brightness.values) {
      testWidgets('A-UI-1 editör ${w.toInt()}px ${b.name}: çizim, öneriler, görünüm', (tester) async {
        await _size(tester, w, h);
        final s = await _store();
        final p = _lossy(s);
        await tester.pumpWidget(_app(s, EditorPage(p.id), b: b));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(IsoViewButton), findsOneWidget);
        if (w >= 1100) {
          expect(find.byType(AdvicePanel), findsOneWidget);
          expect(find.byType(AdviceCard), findsWidgets);
        } else {
          expect(find.byType(AdviceButton), findsOneWidget);
          await tester.tap(find.byType(AdviceButton));
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.byType(AdviceCard), findsWidgets);
          expect(tester.takeException(), isNull);
        }
        await _flush(tester);
      });
    }
  }

  testWidgets('A-UI-2 öneri uygulanır, geri al eski hale döner', (tester) async {
    await _size(tester, 1280, 900);
    final s = await _store();
    final p = _lossy(s);
    final before = calculate(p).hTotal;
    final size0 = p.startSpec.size;
    final fits0 = [for (final e in p.els) e.fit].join(',');
    await tester.pumpWidget(_app(s, EditorPage(p.id)));
    await tester.pump();
    final apply = find.widgetWithText(FilledButton, 'Uygula').first;
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pump();
    final after = calculate(p).hTotal;
    expect(after, lessThan(before));
    await tester.tap(find.byTooltip('Geri al'));
    await tester.pump();
    expect(calculate(p).hTotal, closeTo(before, 1e-9));
    expect(p.startSpec.size, size0);
    expect([for (final e in p.els) e.fit].join(','), fits0);
    await _flush(tester);
  });

  testWidgets('A-UI-3 görünüm seçenekleri kalıcı ve geri alma geçmişine girmez', (tester) async {
    await _size(tester, 390, 844);
    final s = await _store();
    final p = _lossy(s);
    await tester.pumpWidget(_app(s, EditorPage(p.id)));
    await tester.pump();
    await tester.tap(find.byType(IsoViewButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hız').last);
    await tester.pump();
    await tester.tap(find.text('Şematik').last);
    await tester.pump();
    await tester.ensureVisible(find.text('Kayıp istasyonları'));
    await tester.tap(find.text('Kayıp istasyonları'));
    await tester.pump();
    await tester.ensureVisible(find.text('10 m').last);
    await tester.pump();
    await tester.tap(find.text('10 m').last);
    await tester.pump();
    final v = FrictionView.of(p);
    expect(v.show, 'v');
    expect(v.schematic, isTrue);
    expect(v.stations, isTrue);
    expect(v.step, 10);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.byType(IsoViewOptions))).pop();
    await tester.pump(const Duration(milliseconds: 400));
    final undo = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo));
    expect(undo.onPressed, isNull);
    await _flush(tester);
  });

  for (final lang in ['tr', 'en']) {
    testWidgets('A-UI-4 rapor ($lang): hızlar, öneriler, hat profili', (tester) async {
      await _size(tester, 1280, 1400);
      final s = await _store();
      final p = _lossy(s);
      await tester.pumpWidget(_app(s, ReportPage(p.id), lang: lang));
      await tester.pump();
      await tester.scrollUntilVisible(find.byType(StationTable), 400,
          scrollable: find.byType(Scrollable).at(1));
      expect(find.byType(ProfileChart), findsOneWidget);
      expect(find.byType(StationTable), findsOneWidget);
      expect(find.byType(AdvicePanel), findsOneWidget);
      final chip = find.widgetWithText(ChoiceChip, '10 m');
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pump();
      expect(tester.takeException(), isNull);
      await _flush(tester);
    });
  }

  testWidgets('A-UI-5 dengeli hat: sakin durum', (tester) async {
    await _size(tester, 1280, 900);
    final s = await _store();
    final p = s.create('Dengeli')
      ..flow = 8
      ..els = [El('pipe', len: 20), El('elbow', kind: 'lr', to: '+z'), El('pipe', len: 5)];
    s.touch(p);
    await tester.pumpWidget(_app(s, EditorPage(p.id)));
    await tester.pump();
    expect(find.text('Hat dengeli'), findsOneWidget);
    await _flush(tester);
  });

  test('A-PDF-1 rapor PDF: hızlar, öneriler, hat profili (TR/EN, adım 1 ve 10)', () async {
    final p = Project(name: 'Şantiye hattı', flow: 30)..els = _lossyLine();
    final balanced = Project(name: 'Dengeli', flow: 8)..els = [El('pipe', len: 20)];
    for (final tr in [true, false]) {
      for (final step in [1.0, 10.0]) {
        final bytes = await buildPdf(T(tr), p, calculate(p), null, step: step);
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      }
      final b = await buildPdf(T(tr), balanced, calculate(balanced), null);
      expect(String.fromCharCodes(b.take(5)), '%PDF-');
    }
  });

  test('A-VEL-2 hız özeti: bant dışı boy payı', () {
    final p = Project(flow: 30)..els = _lossyLine();
    final r = calculate(p);
    final st = velocityStats(r, velocityBand(LineRole.discharge, p.nu))!;
    expect(st.vMax, greaterThan(3));
    expect(st.shareOut, closeTo(1, 1e-9));
    expect(st.lenTotal, closeTo(82, 1e-9));
    final lines = velocitySummaryLines(const T(true), p, r);
    expect(lines.length, 3);
  });
}
