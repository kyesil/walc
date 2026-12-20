// Lane gaz (v3) — gauge/absolute pressure reference (equations always absolute), xlsx export and
// copy-as-image of the gas line and the gas properties tool.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/core/units.dart' show quantities;
import 'package:walc/data/db/user_db.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/gas/gas_core.dart';
import 'package:walc/modules/gas/gas_page.dart';
import 'package:walc/modules/gas/gas_props_page.dart';
import 'package:walc/modules/gas/gas_report.dart';
import 'package:walc/modules/gas/gas_state.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/image_copy.dart';
import 'package:walc/ui/xlsx_kit.dart';

Widget _app(Store store, Widget child) => StoreScope(
      store: store,
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(Brightness.light),
        home: child,
      ),
    );

Future<void> _size(WidgetTester tester, double w, double h) async {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

GasReportData _data(GasDoc doc, AppSettings st) {
  final input = doc.input(st.stdCondition, st.atmPa);
  return GasReportData(
      doc: doc,
      input: input,
      result: solveGasPipe(input),
      settings: st,
      project: 'Line',
      compare: doc.compare ? compareEquations(input) : null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await UserDb.instance.load();
  });

  group('pressure reference: equations stay absolute', () {
    final g = GasFluid(molarMass: 0.6 * mAir, viscosity: 1.1e-5, k: 1.3);
    final base = GasPipeInput(
        gas: g, tK: 288.15, p1: 40e5, massFlow: 2, d: 0.1, length: 5000, roughness: 0.045e-3, zMethod: ZMethod.cnga);

    test('same absolute inputs, different local atmosphere -> identical solution (CNGA Z included)', () {
      for (final u in [GasUnknown.outletPressure, GasUnknown.flow]) {
        final i = u == GasUnknown.flow ? base.copyWith(unknown: u, p2: 30e5) : base;
        final a = solveGasPipe(i);
        final b = solveGasPipe(i.copyWith(pAtm: 90000));
        expect(a.ok && b.ok, isTrue);
        expect(b.p2, a.p2);
        expect(b.massFlow, a.massFlow);
        expect(b.zAvg, a.zAvg);
      }
      final rec = gasById('ng60')!;
      expect(gasState(rec, 288.15, 30e5, zMethod: ZMethod.cnga, pAtm: 90000).z,
          gasState(rec, 288.15, 30e5, zMethod: ZMethod.cnga).z);
    });

    test('document reference: null follows the app setting, an override wins; round trip is exact', () {
      final st = AppSettings()..atmPa = 95000;
      expect(gasDisplayPa(500000, st, null), 405000); // app default: gauge
      expect(gasDisplayPa(500000, st, false), 500000);
      st.gaugePressure = false;
      expect(gasDisplayPa(500000, st, null), 500000);
      expect(gasDisplayPa(500000, st, true), 405000);
      expect(gasAbsPa(gasDisplayPa(123456, st, true), st, true), 123456);
      expect(gasPressureSettings(st, null), same(st));
      expect(gasPressureSettings(st, true).gaugePressure, isTrue);
      expect(st.gaugePressure, isFalse); // the app settings are not changed
    });

    test('gauge vs absolute document: the solver input is the same absolute problem', () {
      final st = AppSettings()..atmPa = 92000;
      final a = GasDoc()..gauge = true;
      final b = GasDoc.fromJson(a.toJson())..gauge = false;
      expect(a.input(st.stdCondition, st.atmPa).p1, b.input(st.stdCondition, st.atmPa).p1);
      final ra = solveGasPipe(a.input(st.stdCondition, st.atmPa));
      final rb = solveGasPipe(b.input(st.stdCondition, st.atmPa));
      expect(ra.p2, rb.p2);
      // report text shows the reference in the unit
      final fa = GasFmt(const T(false), _data(a, st)), fb = GasFmt(const T(false), _data(b, st));
      expect(fa.pressure(ra.p2), endsWith('bar(g)'));
      expect(fb.pressure(rb.p2), endsWith('bar(a)'));
      expect(gasInputRows(const T(false), _data(a, st)).last.$2, contains('92.000'));
    });

    testWidgets('gas line page: typed gauge value is stored absolute with the app atmosphere', (tester) async {
      await _size(tester, 1200, 1500);
      final store = Store();
      await store.load();
      store.updateSettings((s) {
        s.atmPa = 90000;
        s.gaugePressure = true;
      });
      final p = store.create('Ref', module: 'gas');
      await tester.pumpWidget(_app(store, GasPage(projectId: p.id)));
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextField, 'Inlet pressure P1 (gauge)');
      expect(field, findsOneWidget);
      await tester.enterText(field, '4');
      await tester.pumpAndSettle();
      final bar = quantities['pressure']!.unit(store.settings.unitFor('pressure'));
      expect(GasDoc.fromJson(p.ext['gas']).p1, closeTo(bar.toSi(4) + 90000, 1e-6));

      // switching the document to absolute shows the same absolute value; choosing gauge again
      // (= the app setting) stores "follow the app"
      await tester.tap(find.text('Absolute').first);
      await tester.pumpAndSettle();
      expect(GasDoc.fromJson(p.ext['gas']).gauge, isFalse);
      expect(find.widgetWithText(TextField, 'Inlet pressure P1 (absolute)'), findsOneWidget);
      expect(GasDoc.fromJson(p.ext['gas']).p1, closeTo(bar.toSi(4) + 90000, 1e-6));
      await tester.tap(find.text('Gauge').first);
      await tester.pumpAndSettle();
      expect(GasDoc.fromJson(p.ext['gas']).gauge, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('xlsx and image', () {
    test('gas line workbook: numbers as numbers, units in a column, restriction and comparison sheets', () {
      final st = AppSettings();
      final doc = GasDoc()
        ..compare = true
        ..rsOn = true
        ..rsD = 0.03;
      for (final t in [const T(true), const T(false)]) {
        final sheets = gasXlsxSheets(t, _data(doc, st));
        expect(sheets.map((s) => s.name).toList(),
            t.isTr ? ['Girdiler', 'Sonuçlar', 'Karşılaştırma'] : ['Inputs', 'Results', 'Comparison']);
        final inputs = sheets[0].rows, results = sheets[1].rows, cmp = sheets[2].rows;
        expect(inputs.first.length, 3);
        final p1 = inputs.firstWhere((r) => r.first == t('Giriş basıncı P1', 'Inlet pressure P1'));
        expect(p1[1], isA<num>());
        expect(p1[1] as num, closeTo(4, 1e-9)); // default 4 bar gauge
        expect(p1[2], 'bar(g)');
        final drop = results.firstWhere((r) => r.first == t('Kısılma basınç kaybı', 'Restriction pressure drop'));
        expect(drop[1], isA<num>());
        expect(cmp.length, 1 + GasEquation.values.length);
        expect(cmp[1][1], isA<num>());
        final bytes = buildXlsx(sheets);
        expect(String.fromCharCodes(bytes.take(2)), 'PK');
      }
    });

    test('failed solution: status row and the maximum flow are exported', () {
      final st = AppSettings();
      final doc = GasDoc()
        ..rsOn = true
        ..rsD = 0.002;
      final d = _data(doc, st);
      expect(d.result.error, GasError.restrictionChoked);
      final results = gasXlsxSheets(const T(false), d)[1].rows;
      expect(results[1][0], 'Status');
      expect(results[2][1], isA<num>());
      expect(gasCsv(const T(false), d), contains('Maximum flow'));
    });

    testWidgets('gas line: xlsx + image actions; the result area captures as PNG', (tester) async {
      await _size(tester, 1200, 1500);
      final store = Store();
      await store.load();
      final p = store.create('Img', module: 'gas');
      await tester.pumpWidget(_app(store, GasPage(projectId: p.id)));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Save as Excel (xlsx)'), findsOneWidget);
      final btn = tester.widget<CopyImageButton>(find.byType(CopyImageButton));
      final png = await tester.runAsync(() => captureBoundaryPng(btn.boundaryKey, pixelRatio: 1));
      expect(png, isNotNull);
      expect(png!.sublist(1, 4), Uint8List.fromList('PNG'.codeUnits));
      await tester.pump(const Duration(seconds: 5)); // let the store's delayed save run
    });

    testWidgets('gas properties: xlsx + image actions', (tester) async {
      await _size(tester, 1200, 1600);
      final store = Store();
      await store.load();
      await tester.pumpWidget(_app(store, const GasPropsPage()));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Save as Excel (xlsx)'), findsOneWidget);
      final btn = tester.widget<CopyImageButton>(find.byType(CopyImageButton));
      final png = await tester.runAsync(() => captureBoundaryPng(btn.boundaryKey, pixelRatio: 1));
      expect(png, isNotNull);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('gas line phone (390 px, TR): restriction switch, choked flow result, no overflow', (tester) async {
    await _size(tester, 390, 900);
    final store = Store();
    await store.load();
    final p = store.create('Kısılma', module: 'gas');
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(
        locale: const Locale('tr'),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(Brightness.dark),
        home: GasPage(projectId: p.id),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('gas-unknown-flow')));
    await tester.pumpAndSettle();
    final sw = find.byKey(const ValueKey('gas-rs-switch'));
    await tester.scrollUntilVisible(sw, 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(sw);
    await tester.pumpAndSettle();
    expect(find.text('Ağız çapı'), findsOneWidget);
    await tester.scrollUntilVisible(find.widgetWithText(TextField, 'Ağız çapı'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.widgetWithText(TextField, 'Ağız çapı'), '5');
    await tester.pumpAndSettle();
    // discharge to the atmosphere: 0 gauge at the outlet
    final p2f = find.widgetWithText(TextField, 'Çıkış basıncı P2 (gösterge)');
    await tester.scrollUntilVisible(p2f, -200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(p2f, '0');
    await tester.pumpAndSettle();
    final d = GasDoc.fromJson(p.ext['gas']);
    expect(d.rsOn, isTrue);
    expect(d.p2, closeTo(store.settings.atmPa, 1e-6));
    final r = solveGasPipe(d.input(store.settings.stdCondition, store.settings.atmPa));
    expect(r.ok, isTrue);
    expect(r.restriction!.choked, isTrue);
    await tester.scrollUntilVisible(find.text('Kısılma basınç kaybı'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Kısılma basınç kaybı'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });
}
