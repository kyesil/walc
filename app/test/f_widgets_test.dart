import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/convert/convert_page.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/settings_page.dart';
import 'package:walc/ui/unit_field.dart';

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

void main() {
  testWidgets('UnitField: SI in/out, unit switch converts display only, validation', (tester) async {
    final store = await _store();
    double? si = 20 / 3600; // 20 m³/h
    String? unit;
    await tester.pumpWidget(_app(
        store,
        Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => UnitField(
              quantity: 'flow',
              si: si,
              label: 'Debi',
              unit: unit,
              min: 0,
              minExclusive: true,
              onUnitChanged: (u) => set(() => unit = u),
              onChanged: (v) => set(() => si = v),
            ),
          ),
        )));
    expect(find.text('20'), findsOneWidget);
    expect(find.text('m³/h'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '36,5');
    await tester.pump();
    expect(si, closeTo(36.5 / 3600, 1e-15));

    // birim değişimi: gösterilen sayı dönüşür, SI aynı kalır
    await tester.tap(find.text('m³/h'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('L/s').last);
    await tester.pumpAndSettle();
    expect(unit, 'L/s');
    expect(si, closeTo(36.5 / 3600, 1e-15));
    final shown = tester.widget<TextField>(find.byType(TextField)).controller!.text;
    expect(parseNum(shown), closeTo(36.5 / 3.6, 1e-3));

    await tester.enterText(find.byType(TextField), '1-2-');
    await tester.pump();
    expect(si, isNull);
    expect(find.text('Geçerli bir sayı girin'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '0');
    await tester.pump();
    expect(si, isNull);
    expect(find.textContaining('büyük olmalı'), findsOneWidget);
  });

  testWidgets('UnitField follows the settings system switch', (tester) async {
    final store = await _store();
    await tester.pumpWidget(_app(
        store,
        Scaffold(body: UnitField(quantity: 'pressure', si: 1e5, onChanged: (_) {})),
        lang: 'en'));
    expect(find.text('bar'), findsOneWidget);
    store.updateSettings((s) => s.setSystem('imperial'));
    await tester.pumpAndSettle();
    expect(find.text('psi'), findsOneWidget);
    final shown = tester.widget<TextField>(find.byType(TextField)).controller!.text;
    expect(double.parse(shown), closeTo(14.5038, 1e-3));
  });

  testWidgets('ResultTile shows value in settings unit, dash for invalid', (tester) async {
    final store = await _store();
    await tester.pumpWidget(_app(
        store,
        const Scaffold(
          body: Column(children: [
            ResultTile(label: 'Hız', quantity: 'velocity', si: 1.2345),
            ResultTile(label: 'Re', quantity: '', si: double.nan),
          ]),
        )));
    expect(find.text('1,23'), findsOneWidget);
    expect(find.text('m/s'), findsOneWidget);
    expect(find.text('–'), findsOneWidget);
  });

  testWidgets('Settings page renders and switches system', (tester) async {
    final store = await _store();
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(store, const SettingsPage()));
    expect(find.text('Ayarlar'), findsOneWidget);
    await tester.tap(find.text('İngiliz (US)'));
    await tester.pumpAndSettle();
    expect(store.settings.system, 'imperial');
    expect(tester.takeException(), isNull);
  });

  for (final (w, h) in [(390.0, 844.0), (900.0, 1200.0), (1400.0, 900.0)]) {
    testWidgets('Converter (BC-001..014) at ${w.toInt()} px: expression, swap, log', (tester) async {
      final store = await _store();
      tester.view.physicalSize = Size(w, h);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(store, const ConvertPage(), lang: 'en'));
      await tester.pumpAndSettle();
      // varsayılan: basınç, bar → psi
      final input = find.byType(TextField).first;
      await tester.enterText(input, '2*0.5');
      await tester.pump();
      expect(find.textContaining('14.503774'), findsWidgets);
      await tester.tap(find.text('Add to log'));
      await tester.pump();
      expect(store.getPref('tool.convert.log'), ['1.000000 bar = 14.503774 psi']);
      if (w >= 700) expect(find.textContaining('1.000000 bar = 14.503774 psi'), findsOneWidget);
      await tester.tap(find.byTooltip('Swap units'));
      await tester.pump();
      expect(double.parse(tester.widget<TextField>(input).controller!.text), closeTo(14.5037738, 1e-6));
      expect(tester.takeException(), isNull);
    });
  }
}
