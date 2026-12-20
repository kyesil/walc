// Lane G — smoke tests of the gas line page and the gas properties tool.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/model.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/gas/gas_core.dart';
import 'package:walc/modules/gas/gas_page.dart';
import 'package:walc/modules/gas/gas_props_page.dart';
import 'package:walc/modules/gas/gas_report.dart';
import 'package:walc/modules/gas/gas_state.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/pdf_kit.dart';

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

Future<void> _size(WidgetTester tester, double w, double h) async {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('report: copy text, CSV and a PDF with all sections (TR and EN)', () async {
    final doc = GasDoc()
      ..compare = true
      ..z1 = 10
      ..z2 = 40;
    final st = AppSettings();
    final input = doc.input(st.stdCondition, st.atmPa);
    final d = GasReportData(
        doc: doc,
        input: input,
        result: solveGasPipe(input),
        settings: st,
        project: 'Hat → A',
        compare: compareEquations(input));
    for (final t in [const T(true), const T(false)]) {
      final txt = gasSummaryText(t, d);
      expect(txt, contains(equationName(t, GasEquation.general)));
      final csv = gasCsv(t, d);
      expect(csv.split('\n').length, greaterThan(30));
      expect(csv, contains('Weymouth'));
      final c = gasCompareTable(t, d);
      expect(c.rows.length, 7);
      final secs = gasReportSections(t, d);
      expect(secs.map((s) => s.id).toSet(),
          {'gas.inputs', 'gas.results', 'gas.warnings', 'gas.compare', 'gas.method'});
      final kit = await PdfKit.load(t, settings: st);
      final bytes = await kit.build(title: 'Gaz', project: d.project, sections: secs);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    }
  });

  test('GasDoc payload round trip and defaults solve', () {
    final d = GasDoc()
      ..equation = GasEquation.aga
      ..unknown = GasUnknown.diameter
      ..gasId = 'custom'
      ..customName = 'Biogas'
      ..customM = 0.025
      ..customK = null
      ..fittings = [(id: 'std-sb', qty: 3)]
      ..units['q'] = 'Nm3/h'
      ..gauge = false
      ..fixedFriction = 0.02;
    final j = d.toJson();
    final e = GasDoc.fromJson(j);
    expect(e.toJson(), j);
    expect(e.customK, isNull);
    expect(e.normalFlowUnit, isTrue);
    // default document solves (outlet pressure)
    final g = GasDoc();
    final r = solveGasPipe(g.input('15C_101325', pStdAtm));
    expect(r.ok, isTrue);
    expect(r.p2 > pStdAtm && r.p2 < g.p1, isTrue);
    // garbage payload falls back to defaults
    expect(GasDoc.fromJson({'eq': 'nope', 'gas': 'unknown-gas', 'd': 'x'}).toJson(), GasDoc().toJson());
    expect(stdIdFromSetting('60F_14.696psi'), '60F');
    expect(stdIdFromSetting('0C_101325'), '0C');
    expect(stdIdFromSetting('weird'), defaultStdConditionId);
  });

  testWidgets('GasPage wide (1200 px, TR): live result, unknown switch, compare mode, payload saved', (tester) async {
    await _size(tester, 1200, 1400);
    final store = await _store();
    final p = store.create('Hat 1', module: 'gas');
    await tester.pumpWidget(_app(store, GasPage(projectId: p.id)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Ne hesaplanacak?'), findsOneWidget);
    expect(find.textContaining('Çıkış basıncı ('), findsWidgets); // main result tile label

    // solve for diameter
    await tester.tap(find.byKey(const ValueKey('gas-unknown-diameter')));
    await tester.pumpAndSettle();
    expect(find.text('Gereken en küçük iç çap'), findsOneWidget);
    final saved = GasDoc.fromJson(p.ext['gas']);
    expect(saved.unknown, GasUnknown.diameter);
    expect(gasSummary(const T(true), p), contains('İç çap'));

    // compare mode
    await tester.ensureVisible(find.text('Tüm denklemleri karşılaştır'));
    await tester.tap(find.text('Tüm denklemleri karşılaştır'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('Weymouth'), findsWidgets);
    expect(GasDoc.fromJson(p.ext['gas']).compare, isTrue);
  });

  testWidgets('GasPage invalid input shows the waiting state, no crash', (tester) async {
    await _size(tester, 1200, 1400);
    final store = await _store();
    final p = store.create('Hat 2', module: 'gas');
    await tester.pumpWidget(_app(store, GasPage(projectId: p.id), lang: 'en'));
    await tester.pumpAndSettle();
    final length = find.widgetWithText(TextField, 'Pipe length');
    expect(length, findsOneWidget);
    await tester.enterText(length, '0');
    await tester.pumpAndSettle();
    expect(find.text('Waiting for valid inputs'), findsOneWidget);
    await tester.enterText(length, '2500');
    await tester.pumpAndSettle();
    expect(find.text('Waiting for valid inputs'), findsNothing);
    expect(GasDoc.fromJson(p.ext['gas']).length, 2500);
  });

  for (final w in [390.0, 700.0]) {
    testWidgets('GasPage narrow ($w px, dark, EN): bottom result bar, no overflow', (tester) async {
      await _size(tester, w, 900);
      final store = await _store();
      final p = store.create('Line', module: 'gas');
      await tester.pumpWidget(_app(store, GasPage(projectId: p.id), lang: 'en', b: Brightness.dark));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final bar = find.byKey(const ValueKey('gas-bottom-bar'));
      expect(bar, findsOneWidget);
      expect(find.descendant(of: bar, matching: find.text('Outlet pressure')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('gas-unknown-flow')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.descendant(of: bar, matching: find.text('Flow')), findsOneWidget);
      expect(find.descendant(of: bar, matching: find.textContaining('Sm³/h')), findsOneWidget);
    });
  }

  testWidgets('GasPage unknown project id', (tester) async {
    final store = await _store();
    await tester.pumpWidget(_app(store, const GasPage(projectId: 'missing'), lang: 'en'));
    expect(find.text('Project not found.'), findsOneWidget);
  });

  testWidgets('GasPropsPage: properties, all-gases table, use in a calculation', (tester) async {
    await _size(tester, 1200, 1600);
    final store = await _store();
    await tester.pumpWidget(_app(store, const GasPropsPage(), lang: 'en'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Density'), findsOneWidget);
    expect(find.text('Air'), findsWidgets);

    await tester.ensureVisible(find.text('All gases table'));
    await tester.tap(find.text('All gases table'));
    await tester.pumpAndSettle();
    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('Methane'), findsWidgets);

    final n = store.visibleProjects.length;
    await tester.ensureVisible(find.text('Use in a gas line calculation'));
    await tester.tap(find.text('Use in a gas line calculation'));
    await tester.pumpAndSettle();
    expect(store.visibleProjects.length, n + 1);
    final created = store.visibleProjects.firstWhere((Project x) => x.module == 'gas');
    expect(GasDoc.fromJson(created.ext['gas']).gasId, 'air');
    expect(find.text('Solve for'), findsOneWidget);
  });

  testWidgets('GasPropsPage phone (390 px, TR) renders', (tester) async {
    await _size(tester, 390, 900);
    final store = await _store();
    await tester.pumpWidget(_app(store, const GasPropsPage()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Gaz özellikleri'), findsOneWidget);
  });
}
