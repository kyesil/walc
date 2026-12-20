// Lane gaz (v4) — screens: control valve and orifice options of the gas line, the custom-gas form with
// critical data, the mixture builder and the "Z is ideal for lack of data" notes.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/db/user_db.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/gas/gas_core.dart';
import 'package:walc/modules/gas/gas_page.dart';
import 'package:walc/modules/gas/gas_props_page.dart';
import 'package:walc/modules/gas/gas_state.dart';
import 'package:walc/modules/gas/gas_user.dart';
import 'package:walc/ui/common.dart';

/// UserDb.instance is process-wide: loaded once in setUpAll and changed only through runAsync.
Future<Store> _store(WidgetTester tester) async {
  final s = Store();
  await s.load();
  await tester.runAsync(() => UserDb.instance.clearItems(userGasKind));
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

Future<void> _size(WidgetTester tester, double w, double h) async {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Brings [f] on screen: the input list builds its rows lazily, so it is scrolled from the top until found.
Future<void> _show(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    final list = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    for (var y = 0.0; f.evaluate().isEmpty; y += 300) {
      if (y > list.maxScrollExtent + 300) fail('not found in the list: $f');
      list.jumpTo(y.clamp(0, list.maxScrollExtent));
      await tester.pumpAndSettle();
    }
  }
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await _show(tester, f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, Key key, String text) async {
  await _show(tester, find.byKey(key));
  final f = find.descendant(of: find.byKey(key), matching: find.byType(TextField), matchRoot: true);
  await tester.enterText(f, text);
  await tester.pumpAndSettle();
}

/// Scrolls the list that holds [inside] to its end and back, so every row is laid out once (an overflow in
/// any of them throws).
Future<void> _sweep(WidgetTester tester, Finder inside) async {
  final pos = tester.state<ScrollableState>(find.ancestor(of: inside, matching: find.byType(Scrollable)).first).position;
  for (var y = 0.0; y < pos.maxScrollExtent + 300; y += 300) {
    pos.jumpTo(y.clamp(0, pos.maxScrollExtent));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }
  pos.jumpTo(0);
  await tester.pumpAndSettle();
}

Future<void> _openCustomForm(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.bubble_chart_outlined));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining(RegExp('Define a custom gas|Özel gaz tanımla')));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await UserDb.instance.load();
  });

  testWidgets('valve as the unknown (1200 px): required Kv, then flow from a given Kv; state saved', (tester) async {
    await _size(tester, 1200, 1600);
    final store = await _store(tester);
    final p = store.create('Line', module: 'gas');
    await tester.pumpWidget(_app(store, GasPage(projectId: p.id)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('gas-unknown-restrictionSize')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Required valve coefficient'), findsWidgets);
    await _show(tester, find.byKey(const ValueKey('rsXt')));
    expect(find.byKey(const ValueKey('rsKv')), findsNothing); // it is the result
    await _show(tester, find.textContaining('IEC 60534-2-1'));
    var d = GasDoc.fromJson(p.ext['gas']);
    expect(d.unknown, GasUnknown.restrictionSize);
    expect(d.rsOn && d.rsValve, isTrue);

    // the other direction: flow from Kv
    await _tap(tester, find.byKey(const ValueKey('gas-unknown-flow')));
    await _type(tester, const ValueKey('rsKv'), '25');
    await _type(tester, const ValueKey('rsXt'), '0.6');
    d = GasDoc.fromJson(p.ext['gas']);
    expect(d.unknown, GasUnknown.flow);
    expect(d.rsKv, closeTo(25, 1e-9));
    expect(d.rsXt, 0.6);
    expect(find.text('x = Δp/P1'), findsOneWidget);

    // invalid xT: waiting state; hidden again when the orifice is chosen
    await _type(tester, const ValueKey('rsXt'), '0');
    expect(find.text('Waiting for valid inputs'), findsOneWidget);
    await _tap(tester, find.text('Orifice / nozzle'));
    expect(find.text('Waiting for valid inputs'), findsNothing);
    expect(find.byKey(const ValueKey('rsXt')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('orifice: approach velocity switch is on by default and shows beta', (tester) async {
    await _size(tester, 1200, 1600);
    final store = await _store(tester);
    final p = store.create('Line', module: 'gas');
    await tester.pumpWidget(_app(store, GasPage(projectId: p.id)));
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const ValueKey('gas-unknown-flow')));
    await _tap(tester, find.byKey(const ValueKey('gas-rs-switch')));
    expect(GasDoc.fromJson(p.ext['gas']).restriction!.approach, isTrue);
    expect(find.text('Diameter ratio β = d/D'), findsOneWidget);
    await _show(tester, find.textContaining('velocity of approach is included'));
    await _tap(tester, find.byKey(const ValueKey('gas-rs-approach')));
    expect(GasDoc.fromJson(p.ext['gas']).restriction!.approach, isFalse);
    expect(find.text('Diameter ratio β = d/D'), findsNothing);
    await _show(tester, find.textContaining('velocity of approach is neglected'));
    // solving for the bore, then switching the restriction off falls back to the outlet pressure
    await _tap(tester, find.byKey(const ValueKey('gas-unknown-restrictionSize')));
    expect(find.textContaining('Required orifice bore'), findsWidgets);
    await _tap(tester, find.byKey(const ValueKey('gas-rs-switch')));
    expect(GasDoc.fromJson(p.ext['gas']).unknown, GasUnknown.outletPressure);
    expect(tester.takeException(), isNull);
  });

  for (final lang in ['tr', 'en']) {
    testWidgets('valve and mixture builder at 390 px ($lang, dark): no overflow', (tester) async {
      await _size(tester, 390, 844);
      final store = await _store(tester);
      final p = store.create('Line', module: 'gas');
      await tester.pumpWidget(_app(store, GasPage(projectId: p.id), lang: lang, b: Brightness.dark));
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const ValueKey('gas-unknown-restrictionSize')));
      expect(tester.takeException(), isNull);
      await _show(tester, find.byKey(const ValueKey('rsXt')));
      expect(tester.takeException(), isNull);
      await _show(tester, find.byIcon(Icons.bubble_chart_outlined));
      await _openCustomForm(tester);
      expect(tester.takeException(), isNull);
      await _sweep(tester, find.byKey(const ValueKey('gas-mix-open')));
      await _tap(tester, find.byKey(const ValueKey('gas-mix-open')));
      expect(tester.takeException(), isNull);
      await _sweep(tester, find.byKey(const ValueKey('mix-pct-methane')));
      expect(find.byKey(const ValueKey('mix-pct-methane')), findsOneWidget);
      final apply = tester.getRect(find.byKey(const ValueKey('gas-mix-apply')));
      expect(apply.height, greaterThanOrEqualTo(48));
      expect(apply.bottom, lessThanOrEqualTo(844));
    });
  }

  testWidgets('mixture builder: total check, scale, apply, save; project uses the pseudo-critical Z', (tester) async {
    await _size(tester, 1200, 1600);
    final store = await _store(tester);
    final p = store.create('Line', module: 'gas');
    await tester.pumpWidget(_app(store, GasPage(projectId: p.id)));
    await tester.pumpAndSettle();
    await _openCustomForm(tester);
    await _tap(tester, find.byKey(const ValueKey('gas-mix-open')));
    expect(find.textContaining('Kay’s rule'), findsOneWidget);
    expect(find.textContaining('Wilke'), findsOneWidget);

    FilledButton apply() => tester.widget<FilledButton>(find.byKey(const ValueKey('gas-mix-apply')));
    expect(apply().onPressed, isNotNull); // 60/40 start
    await _type(tester, const ValueKey('mix-pct-methane'), '40');
    expect(apply().onPressed, isNull);
    expect(find.text('Total: 80 %'), findsOneWidget);
    await _tap(tester, find.text('Scale to 100 %'));
    expect(find.text('Total: 100 %'), findsOneWidget);
    expect(apply().onPressed, isNotNull); // 50/50
    await _type(tester, const ValueKey('mix-pct-methane'), '60');
    await _type(tester, const ValueKey('mix-pct-co2'), '40');
    await tester.tap(find.byKey(const ValueKey('gas-mix-apply')));
    await tester.pumpAndSettle();

    expect(find.text('Methane 60 % + Carbon dioxide 40 %'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Biogas');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save and use'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final g = userGasesOf(UserDb.instance).single;
    expect(g.name, 'Biogas');
    expect(g.mix, [(id: 'methane', y: 0.6), (id: 'co2', y: 0.4)]);
    expect(g.molarMass * 1000, closeTo(27.2295, 1e-3));
    expect(g.tcK, closeTo(235.99, 0.01));
    final d = GasDoc.fromJson(p.ext['gas']);
    expect(d.zMethod, ZMethod.pengRobinson);
    expect(d.zIdealForMissingData, isFalse);
    expect(find.byKey(const ValueKey('gas-z-missing')), findsNothing);
  });

  testWidgets('form: critical data must be complete; a gas without it gets the ideal-Z note', (tester) async {
    await _size(tester, 1200, 2200);
    final store = await _store(tester);
    final p = store.create('Line', module: 'gas');
    await tester.pumpWidget(_app(store, GasPage(projectId: p.id)));
    await tester.pumpAndSettle();
    await _openCustomForm(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Heavy');
    await tester.enterText(find.widgetWithText(TextField, 'Molar mass'), '60');
    await tester.pumpAndSettle();
    bool enabled() =>
        tester.widget<ButtonStyleButton>(find.ancestor(of: find.text('Save and use'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton))).onPressed != null;
    expect(enabled(), isTrue);
    await _type(tester, const ValueKey('gas-tc'), '150');
    expect(enabled(), isFalse);
    expect(find.textContaining('Enter Tc and Pc together'), findsOneWidget);
    await _type(tester, const ValueKey('gas-tc'), '');
    expect(enabled(), isTrue);
    await _type(tester, const ValueKey('gas-suth'), '200');
    expect(enabled(), isFalse);
    await _type(tester, const ValueKey('gas-suth'), '');
    await tester.tap(find.text('Save and use'));
    await tester.pumpAndSettle();

    final d = GasDoc.fromJson(p.ext['gas']);
    expect(d.zMethod, ZMethod.ideal);
    expect(find.byKey(const ValueKey('gas-z-missing')), findsOneWidget);
    expect(find.text('ideal gas: no critical data'), findsOneWidget);

    // the same note in the properties tool
    await tester.pumpWidget(_app(store, const GasPropsPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.bubble_chart_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Heavy'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('gas-z-missing')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a project saved by an older version with an active orifice opens unchanged', (tester) async {
    await _size(tester, 1200, 1600);
    final store = await _store(tester);
    final p = store.create('Old', module: 'gas');
    p.ext['gas'] = {
      'v': 1,
      'unk': 'flow',
      'gas': 'air',
      'rs': {'on': true, 'd': 0.03, 'cd': 0.61, 'pos': 'out'},
    };
    await tester.pumpWidget(_app(store, GasPage(projectId: p.id)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _show(tester, find.textContaining('velocity of approach is neglected'));
    expect(find.text('Diameter ratio β = d/D'), findsNothing);
  });
}
