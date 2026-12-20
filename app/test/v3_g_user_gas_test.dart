// Lane gaz (v3) — "My gases": custom gases in the user-level database (UserDb kind 'gas'), shared by every
// gas line project and the gas properties tool, with edit and delete; old per-project custom gases load.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/model.dart';
import 'package:walc/data/db/user_db.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/gas/gas_core.dart';
import 'package:walc/modules/gas/gas_page.dart';
import 'package:walc/modules/gas/gas_props_page.dart';
import 'package:walc/modules/gas/gas_state.dart';
import 'package:walc/modules/gas/gas_user.dart';
import 'package:walc/ui/common.dart';

/// Store plus an empty "My gases" list. UserDb.instance is a process-wide singleton: it is loaded once in
/// setUpAll (real zone) and changed here only through runAsync, so no test awaits a future that belongs to
/// an earlier test's fake-async zone.
Future<Store> _store(WidgetTester tester) async {
  final s = Store();
  await s.load();
  await tester.runAsync(() => UserDb.instance.clearItems(userGasKind));
  return s;
}

Future<UserGas> _save(WidgetTester tester, UserGas g) async =>
    (await tester.runAsync(() => saveUserGas(UserDb.instance, g)))!;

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

const _biogas = UserGas(name: 'Biogas 60/40', molarMass: 0.0276, viscosity: 1.2e-5, k: 1.32);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await UserDb.instance.load();
  });

  group('UserGas model', () {
    test('json round trip, validation of stored items', () {
      final j = _biogas.copyWith(id: 'u-1').toJson();
      expect(j, {'id': 'u-1', 'name': 'Biogas 60/40', 'v': 1, 'molarMass': 0.0276, 'viscosity': 1.2e-5, 'k': 1.32});
      final back = UserGas.fromJson(j)!;
      expect(back.sameAs(_biogas), isTrue);
      expect(back.id, 'u-1');
      expect(UserGas.fromJson({...j, 'k': null})!.k, isNull);
      expect(UserGas.fromJson({...j, 'k': 1.0}), isNull); // k must exceed 1
      expect(UserGas.fromJson({...j, 'molarMass': -1}), isNull);
      expect(UserGas.fromJson({...j, 'viscosity': 'x'}), isNull);
      expect(UserGas.fromJson('nope'), isNull);
    });

    test('properties calculator record: constant viscosity and k, ideal-gas Z by default', () {
      final rec = _biogas.copyWith(id: 'u-1').toRecord();
      expect(rec.id, '${userGasRefPrefix}u-1');
      expect(defaultZMethod(rec), ZMethod.ideal);
      final a = gasState(rec, 273.15, 5e5), b = gasState(rec, 323.15, 5e5);
      expect(a.viscosity, 1.2e-5);
      expect(b.viscosity, 1.2e-5);
      expect(a.k, closeTo(1.32, 1e-12));
      expect(a.z, 1);
      expect(a.rhoReal, closeTo(5e5 * 0.0276 / (rGas * 273.15), 1e-9));
      // no k -> NaN k and NaN speed of sound, no crash
      expect(gasState(_biogas.copyWith(clearK: true).toRecord(), 290, 2e5).sonic.isNaN, isTrue);
    });

    test('save, list, update and delete through UserDb (invalid items are skipped)', () async {
      SharedPreferences.setMockInitialValues({});
      final db = UserDb.forTest();
      await db.load();
      final a = await saveUserGas(db, _biogas);
      expect(a.id, isNotEmpty);
      await db.addItem(userGasKind, {'name': 'broken', 'molarMass': 0});
      expect(userGasesOf(db).map((g) => g.name), ['Biogas 60/40']);
      final b = await saveUserGas(db, a.copyWith(viscosity: 1.3e-5));
      expect(b.id, a.id);
      expect(userGasById(db, a.id)!.viscosity, 1.3e-5);
      expect(db.itemCount(userGasKind), 2);
      expect(await deleteUserGas(db, a.id), isTrue);
      expect(userGasById(db, a.id), isNull);
    });
  });

  group('GasDoc payload', () {
    test('old per-project custom gas (no uid, no rs) loads exactly as before', () {
      final old = {
        'v': 1,
        'eq': 'general',
        'unk': 'outletPressure',
        'gas': 'custom',
        'cName': 'Biogas',
        'cM': 0.025,
        'cMu': 1.1e-5,
        'cK': 1.3,
      };
      final d = GasDoc.fromJson(old);
      expect(d.isCustom, isTrue);
      expect(d.userGasId, isNull);
      expect(d.customName, 'Biogas');
      expect(d.customM, 0.025);
      expect(d.rsOn, isFalse);
      expect(d.restriction, isNull);
      expect(d.toJson().containsKey('uid'), isFalse);
      final r = solveGasPipe(d.input('15C_101325', pStdAtm));
      expect(r.ok, isTrue);
    });

    test('a "My gases" choice keeps a copy plus its id; sync refreshes the copy; built-in clears the id', () {
      final g = _biogas.copyWith(id: 'u-7');
      final d = GasDoc()..useUserGas(g);
      final j = d.toJson();
      expect(j['gas'], 'custom');
      expect(j['uid'], 'u-7');
      expect(j['cM'], 0.0276);
      final e = GasDoc.fromJson(j);
      expect(e.toJson(), j);
      expect(e.syncUserGas(g), isFalse); // same values
      expect(e.syncUserGas(g.copyWith(viscosity: 2e-5)), isTrue);
      expect(e.customMu, 2e-5);
      expect(e.syncUserGas(null), isFalse); // deleted: the project keeps its copy
      expect(e.syncUserGas(g.copyWith(id: 'other', viscosity: 3e-5)), isFalse);
      // uid is only meaningful for a custom gas
      expect(GasDoc.fromJson({...j, 'gas': 'air'}).userGasId, isNull);
    });

    test('restriction payload round trip', () {
      final d = GasDoc()
        ..rsOn = true
        ..rsD = 0.015
        ..rsCd = 0.8
        ..rsPos = RestrictionPosition.inlet;
      final e = GasDoc.fromJson(d.toJson());
      expect(e.rsOn, isTrue);
      expect(e.rsD, 0.015);
      expect(e.rsCd, 0.8);
      expect(e.rsPos, RestrictionPosition.inlet);
      expect(e.input('15C_101325', pStdAtm).restriction!.cd, 0.8);
    });
  });

  group('screens', () {
    testWidgets('gas line: define + save a custom gas, reuse it in another project, sync, delete', (tester) async {
      await _size(tester, 1200, 1500);
      final store = await _store(tester);
      final p1 = store.create('Line A', module: 'gas');
      await tester.pumpWidget(_app(store, GasPage(projectId: p1.id)));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.bubble_chart_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Define a custom gas'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Landfill gas');
      await tester.enterText(find.widgetWithText(TextField, 'Molar mass'), '28');
      await tester.pumpAndSettle();
      expect(find.text('Save to My gases'), findsOneWidget);
      await tester.tap(find.text('Save and use'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final saved = userGasesOf(UserDb.instance);
      expect(saved.map((g) => g.name), ['Landfill gas']);
      final d1 = GasDoc.fromJson(p1.ext['gas']);
      expect(d1.isCustom, isTrue);
      expect(d1.userGasId, saved.single.id);
      expect(d1.customM, closeTo(0.028, 1e-12));

      // a second project sees it under "My gases"
      final p2 = store.create('Line B', module: 'gas');
      await tester.pumpWidget(_app(store, GasPage(projectId: p2.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.bubble_chart_outlined));
      await tester.pumpAndSettle();
      expect(find.text('My gases'), findsOneWidget);
      await tester.tap(find.text('Landfill gas'));
      await tester.pumpAndSettle();
      expect(GasDoc.fromJson(p2.ext['gas']).userGasId, saved.single.id);

      // editing the stored gas updates the open project's copy
      await _save(tester, saved.single.copyWith(viscosity: 1.5e-5));
      await tester.pumpAndSettle();
      expect(GasDoc.fromJson(p2.ext['gas']).customMu, 1.5e-5);

      // delete from the picker; the project keeps its copy
      await tester.tap(find.byIcon(Icons.bubble_chart_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete: Landfill gas'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(userGasesOf(UserDb.instance), isEmpty);
      expect(find.byTooltip('Delete: Landfill gas'), findsNothing); // gone from the picker list
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      final d2 = GasDoc.fromJson(p2.ext['gas']);
      expect(d2.customName, 'Landfill gas');
      expect(d2.customMu, 1.5e-5);
      expect(tester.takeException(), isNull);
    });

    testWidgets('gas line picker: edit a stored gas from the list', (tester) async {
      await _size(tester, 1200, 1500);
      final store = await _store(tester);
      final g = await _save(tester, _biogas);
      final p = store.create('Line C', module: 'gas');
      await tester.pumpWidget(_app(store, GasPage(projectId: p.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.bubble_chart_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit: Biogas 60/40'));
      await tester.pumpAndSettle();
      expect(find.text('Edit gas'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Biogas B');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(userGasById(UserDb.instance, g.id)!.name, 'Biogas B');
      expect(find.text('Biogas B'), findsOneWidget); // back in the list
      expect(tester.takeException(), isNull);
    });

    testWidgets('gas properties tool lists "My gases" and creates a line project with it', (tester) async {
      await _size(tester, 1200, 1700);
      final store = await _store(tester);
      final g = await _save(tester, _biogas);
      await tester.pumpWidget(_app(store, const GasPropsPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.bubble_chart_outlined));
      await tester.pumpAndSettle();
      expect(find.text('My gases'), findsOneWidget);
      await tester.tap(find.text('Biogas 60/40'));
      await tester.pumpAndSettle();
      expect(find.textContaining('My gases ·'), findsOneWidget);
      expect(find.textContaining('Biogas 60/40 ·'), findsOneWidget); // result header of the copied area

      await tester.ensureVisible(find.text('All gases table'));
      await tester.tap(find.text('All gases table'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(DataTable), matching: find.text('Biogas 60/40')), findsOneWidget);

      await tester.ensureVisible(find.text('Use in a gas line calculation'));
      await tester.tap(find.text('Use in a gas line calculation'));
      await tester.pumpAndSettle();
      final created = store.visibleProjects.firstWhere((Project x) => x.module == 'gas');
      final d = GasDoc.fromJson(created.ext['gas']);
      expect(d.isCustom, isTrue);
      expect(d.userGasId, g.id);
      expect(d.customM, 0.0276);
      expect(tester.takeException(), isNull);
    });
  });
}
