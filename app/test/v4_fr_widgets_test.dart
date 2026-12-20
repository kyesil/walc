// Friction lane (v4) screens: user fittings in the line and in the single pipe, symbol
// picker, update from library, unit-aware inputs, per-mode units, Settings limits.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/data/db/db.dart';
import 'package:walc/data/db/fitting_library.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/single/single_model.dart';
import 'package:walc/modules/single/single_page.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/db_pickers.dart';
import 'package:walc/ui/editor_page.dart';
import 'package:walc/ui/iso_shapes.dart';
import 'package:walc/ui/report_page.dart';
import 'package:walc/ui/settings_page.dart';

const _valve =
    FittingRec(id: 'u-v', tr: 'Vanam', en: 'My valve', group: 'valve', k: 4.2, symbol: 'ball', user: true);
const _valveNew =
    FittingRec(id: 'u-v', tr: 'Vanam', en: 'My valve', group: 'valve', k: 9, symbol: 'ball', user: true);

Future<Store> _store(WidgetTester tester, {double w = 1280, double h = 1600}) async {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await tester.runAsync(() async {
    await s.load();
    await UserDb.instance.load();
    await UserDb.instance.clear();
  });
  return s;
}

Widget _app(Store store, Widget child, {String lang = 'en', Brightness b = Brightness.light}) => StoreScope(
      store: store,
      child: MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(b),
        home: child,
      ),
    );

Future<void> _flush(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 6));
}

Finder _single(String key) =>
    find.descendant(of: find.byKey(ValueKey('single.$key')), matching: find.byType(TextField));

String _text(WidgetTester tester, Finder f) => tester.widget<TextField>(f).controller!.text;

Project _line(Store s, List<El> els) {
  final p = s.create('Hat')
    ..flow = 30
    ..p1Bar = 2.5
    ..p2Bar = 1
    ..els = els;
  s.touch(p);
  return p;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('friction: a user fitting is added from the picker with its definition', (tester) async {
    final s = await _store(tester);
    await tester.runAsync(() => UserDb.instance.upsertFitting(_valve));
    final p = _line(s, [El('pipe', len: 20)]);
    await tester.pumpWidget(_app(s, EditorPage(p.id)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valve').first);
    await tester.pumpAndSettle();
    expect(find.text('MY FITTINGS'), findsOneWidget);
    await tester.ensureVisible(find.text('My valve'));
    await tester.tap(find.text('My valve'));
    await tester.pumpAndSettle();
    final e = p.els.last;
    expect(e.type, 'custom');
    expect(e.rec, snapshotOf(_valve));
    expect(calculate(p).rows.last.k, 4.2);
    expect(find.text('My valve'), findsWidgets);
    expect(tester.takeException(), isNull);
    await _flush(tester);
  });

  testWidgets('friction: hint when the library differs; update takes the new definition', (tester) async {
    final s = await _store(tester);
    await tester.runAsync(() => UserDb.instance.upsertFitting(_valveNew));
    final p = _line(s, [
      El('pipe', len: 20),
      El('custom', name: 'Vanam', k: 4.2, rec: snapshotOf(_valve)),
    ]);
    final hm = calculate(p).hTotal;
    await tester.pumpWidget(_app(s, EditorPage(p.id)));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.sync_problem), findsOneWidget);
    await tester.tap(find.text('My valve').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('The library entry differs'), findsOneWidget);
    expect(calculate(p).hTotal, hm); // opening the form changes nothing
    await tester.tap(find.text('Update from library'));
    await tester.pumpAndSettle();
    expect(find.textContaining('The library entry differs'), findsNothing);
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(calculate(p).rows.last.k, 9);
    expect(find.byIcon(Icons.sync_problem), findsNothing);
    await _flush(tester);
  });

  testWidgets('friction: pipe length is entered in feet, stored in metres; untouched value is exact',
      (tester) async {
    final s = await _store(tester);
    s.settings.units['length'] = 'ft';
    final p = _line(s, [El('pipe', len: 12.345678)]);
    await tester.pumpWidget(_app(s, EditorPage(p.id)));
    await tester.pumpAndSettle();
    expect(find.textContaining('40.5 ft'), findsWidgets);

    Future<void> open() async {
      await tester.tap(find.textContaining('Pipe · 40.5').first);
      await tester.pumpAndSettle();
    }

    Future<void> save() async {
      final b = find.widgetWithText(FilledButton, 'Save');
      await tester.ensureVisible(b);
      await tester.tap(b);
      await tester.pumpAndSettle();
    }

    await open();
    await save();
    expect(p.els.single.len, 12.345678);
    await open();
    await tester.enterText(find.widgetWithText(TextField, 'Length'), '100');
    await save();
    expect(p.els.single.len, closeTo(30.48, 1e-9));
    await _flush(tester);
  });

  testWidgets('friction: line pressures follow the pressure unit and the reference', (tester) async {
    final s = await _store(tester, w: 700, h: 1000);
    s.settings.units['pressure'] = 'kPa';
    final p = _line(s, [El('pipe', len: 20)]);
    await tester.pumpWidget(_app(s, EditorPage(p.id)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Line settings'));
    await tester.pumpAndSettle();
    final start = find.widgetWithText(TextField, 'At start');
    await tester.scrollUntilVisible(start, 200, scrollable: find.byType(Scrollable).last);
    expect(_text(tester, start), '250');
    expect(find.text('kPa(g)'), findsNWidgets(2));
    await tester.enterText(start, '300');
    await tester.pump();
    expect(p.p1Bar, closeTo(3, 1e-9));
    expect(p.p2Bar, 1);
    await _flush(tester);
  });

  testWidgets('friction: flow is typed in the Settings unit, the project unit stays', (tester) async {
    final s = await _store(tester);
    s.settings.units['flow'] = 'L/s';
    final p = _line(s, [El('pipe', len: 20)]);
    final unit = p.flowUnit;
    await tester.pumpWidget(_app(s, EditorPage(p.id)));
    await tester.pumpAndSettle();
    expect(find.textContaining('8.33'), findsWidgets);
    await _flush(tester);
    expect(p.flowUnit, unit);
    expect(p.flow, 30);
  });

  for (final lang in ['tr', 'en']) {
    for (final w in [390.0, 900.0, 1400.0]) {
      testWidgets('friction: editor and report in imperial units ($lang, ${w.toInt()})', (tester) async {
        final s = await _store(tester, w: w, h: 900);
        s.settings.setSystem('imperial');
        final p = _line(s, [
          El('fit', fit: 'entrance'),
          El('pipe', len: 40),
          El('custom', name: 'Vanam', k: 4.2, rec: snapshotOf(_valve)),
          El('elbow', kind: 'std', to: '+z'),
          El('pipe', len: 12),
        ]);
        await tester.pumpWidget(_app(s, EditorPage(p.id), lang: lang, b: Brightness.dark));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(_app(s, ReportPage(p.id), lang: lang));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('ft'), findsWidgets);
        await _flush(tester);
      });
    }
  }

  testWidgets('symbol picker: chosen symbol is saved and drawn', (tester) async {
    final s = await _store(tester, w: 500, h: 1200);
    FittingRec? saved;
    await tester.pumpWidget(_app(
        s,
        Builder(
            builder: (c) => Scaffold(
                body: FilledButton(
                    onPressed: () async => saved = await showFittingForm(c, group: 'other'),
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('By type (automatic)'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('fitting-symbol')));
    await tester.tap(find.byKey(const ValueKey('fitting-symbol')));
    await tester.pumpAndSettle();
    final ball = find.byKey(const ValueKey('symbol-ball'));
    await tester.scrollUntilVisible(ball, 200, scrollable: find.byType(Scrollable).last);
    expect(tester.getSize(ball).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(ball);
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, 'Deneme');
    final k = find.widgetWithText(TextField, 'K');
    await tester.enterText(k.evaluate().isEmpty ? fields.last : k.first, '2');
    final ok = find.widgetWithText(FilledButton, 'Save');
    await tester.ensureVisible(ok);
    await tester.tap(ok);
    await tester.pumpAndSettle();
    expect(saved?.symbol, 'ball');
    expect(UserDb.instance.fittings.single.symbol, 'ball');
    await _flush(tester);
  });

  test('drawing spec of a user fitting equals the chosen catalogue glyph', () {
    final e = El('custom', name: 'x', k: 1, rec: snapshotOf(_valve));
    expect(IsoSpec.el(e).fit, IsoSpec.fit('ball').fit);
    expect(IsoSpec.el(El('custom', name: 'x', k: 1)).fit, isNot(IsoSpec.fit('ball').fit));
  });

  testWidgets('single: hint and update from library', (tester) async {
    final s = await _store(tester, w: 1000, h: 2600);
    await tester.runAsync(() => UserDb.instance.upsertFitting(_valveNew));
    final st = SingleState()
      ..fittings = [FitEntry(id: 'u-v', name: 'My valve', k: 4.2, qty: 2, snap: snapshotOf(_valve))];
    final p = s.create('S', module: 'single');
    p.ext['single'] = st.toJson();
    await tester.pumpWidget(_app(s, SinglePage(projectId: p.id)));
    await tester.pumpAndSettle();
    expect(find.text('2 × K 4.20'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('snap-update-u-v')));
    await tester.pumpAndSettle();
    expect(find.text('2 × K 9.00'), findsOneWidget);
    expect(find.byKey(const ValueKey('snap-update-u-v')), findsNothing);
    expect(SingleState.fromJson(p.ext['single']).fittings.single.snap!['k'], 9);
    // deleted in the library: the project keeps its definition
    await tester.runAsync(() => UserDb.instance.deleteFitting('u-v'));
    await tester.pumpAndSettle();
    expect(find.text('2 × K 9.00'), findsOneWidget);
    expect(find.textContaining('Not in this device'), findsOneWidget);
    await _flush(tester);
  });

  testWidgets('single: list editor keeps a fitting that is missing from the library', (tester) async {
    final s = await _store(tester, w: 1000, h: 2600);
    final p = s.create('S', module: 'single');
    p.ext['single'] = (SingleState()
          ..fittings = [FitEntry(id: 'u-v', name: 'My valve', k: 4.2, qty: 2, snap: snapshotOf(_valve))])
        .toJson();
    await tester.pumpWidget(_app(s, SinglePage(projectId: p.id)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('single.editFittings')));
    await tester.pumpAndSettle();
    expect(find.text('My valve'), findsWidgets);
    await tester.tap(find.widgetWithText(FilledButton, 'Done').last);
    await tester.pumpAndSettle();
    final f = SingleState.fromJson(p.ext['single']).fittings.single;
    expect((f.qty, f.snap!['k']), (2, 4.2));
    await _flush(tester);
  });

  testWidgets('single: switching modes brings back the units of that mode', (tester) async {
    final s = await _store(tester, w: 1000, h: 2600);
    final p = s.create('S', module: 'single');
    p.ext['single'] = (SingleState()
          ..units = {'L': 'ft'}
          ..modeUnits = {
            'q': {'L': 'km'}
          })
        .toJson();
    await tester.pumpWidget(_app(s, SinglePage(projectId: p.id)));
    await tester.pumpAndSettle();
    expect(double.parse(_text(tester, _single('L'))), closeTo(328.084, 0.01));
    await tester.tap(find.text('Flow').first);
    await tester.pumpAndSettle();
    expect(double.parse(_text(tester, _single('L'))), closeTo(0.1, 1e-6));
    await tester.tap(find.text('Pressure drop').first);
    await tester.pumpAndSettle();
    expect(double.parse(_text(tester, _single('L'))), closeTo(328.084, 0.01));
    await _flush(tester);
  });

  testWidgets('Settings: limits are named after the single pipe and keep min < max', (tester) async {
    final s = await _store(tester, w: 900, h: 6000);
    await tester.pumpWidget(_app(s, const SettingsPage()));
    await tester.pumpAndSettle();
    expect(find.text('SINGLE PIPE: VELOCITY WARNING LIMITS'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-vlimits-friction-note')), findsOneWidget);
    final max = s.settings.vMax;
    final min = find.widgetWithText(TextField, 'Minimum').first;
    await tester.enterText(min, '${max + 1}');
    await tester.pump();
    expect(s.settings.vMin, lessThan(s.settings.vMax));
    await tester.enterText(min, '0.7');
    await tester.pump();
    expect(s.settings.vMin, closeTo(0.7, 1e-12));
    await _flush(tester);
  });
}
