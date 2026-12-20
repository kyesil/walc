// Lane S — tek boru sayfası widget testleri (S-UI-01 … S-UI-05).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/single/single_model.dart';
import 'package:walc/modules/single/single_page.dart';
import 'package:walc/modules/single/single_results.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/unit_field.dart';

const _t = T(false);

/// Sayfadaki büyük sonuç metni → sayı.
double _hero(WidgetTester tester) {
  final w = tester.widget<Text>(find.byKey(const ValueKey('single.result')));
  return double.parse(w.data!.replaceAll(',', ''));
}

String _fmt(String q, double si) => fmtSi(_t, AppSettings(), q, si, withUnit: false);

Finder _input(String key) =>
    find.descendant(of: find.byKey(ValueKey('single.$key')), matching: find.byType(TextField));

Future<(Store, Project)> _pump(WidgetTester tester, Size size,
    {Locale locale = const Locale('en'), Brightness brightness = Brightness.light}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final store = Store();
  await tester.runAsync(store.load);
  final p = store.create('S test', module: 'single');
  await tester.pumpWidget(StoreScope(
    store: store,
    child: MaterialApp(
      theme: buildTheme(brightness),
      locale: locale,
      supportedLocales: const [Locale('tr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: SinglePage(projectId: p.id),
    ),
  ));
  await tester.pump();
  return (store, p);
}

/// Kayıt zamanlayıcısının bitmesini bekle (bekleyen Timer kalmasın).
Future<void> _settle(WidgetTester tester) => tester.pump(const Duration(seconds: 1));

void main() {
  testWidgets('S-UI-01 default case: pressure drop shown and matches the core', (tester) async {
    await _pump(tester, const Size(1000, 2600));
    final o = computeSingle(SingleState());
    expect(o.ok, isTrue);
    final txt = tester.widget<Text>(find.byKey(const ValueKey('single.result'))).data;
    expect(txt, _fmt('dp', o.main!.dpTotal));
    await _settle(tester);
  });

  testWidgets('S-UI-02 entering a length recalculates live and persists the payload', (tester) async {
    final (_, p) = await _pump(tester, const Size(1000, 2600));
    await tester.enterText(_input('L'), '200');
    await tester.pump();
    final st = SingleState()..length = 200;
    final o = computeSingle(st);
    expect(tester.widget<Text>(find.byKey(const ValueKey('single.result'))).data, _fmt('dp', o.main!.dpTotal));
    expect((p.ext['single'] as Map)['L'], 200);
    await _settle(tester);
  });

  testWidgets('S-UI-03 switching the unknown keeps inputs; last result becomes the input', (tester) async {
    final (_, p) = await _pump(tester, const Size(1000, 2600));
    final dp0 = computeSingle(SingleState()).main!.dpTotal;

    // Debi modu: eski bilinmeyen (Δp) artık girdi; çözülen debi 10 m³/h'e dönmeli.
    await tester.tap(find.text('Flow').first);
    await tester.pump();
    expect((p.ext['single'] as Map)['mode'], 'q');
    expect(((p.ext['single'] as Map)['dp'] as num).toDouble(), closeTo(dp0, 1e-9 * dp0));
    expect(_hero(tester), closeTo(10.0, 1e-3)); // m³/h

    // Çap modu: 2" Sch 40 iç çapı (52,502 mm) geri bulunmalı.
    await tester.tap(find.text('Diameter').first);
    await tester.pump();
    expect((p.ext['single'] as Map)['mode'], 'd');
    expect(_hero(tester), closeTo(52.502, 0.01)); // mm

    // Uzunluk modu: 100 m.
    await tester.tap(find.text('Length').first);
    await tester.pump();
    expect(_hero(tester), closeTo(100, 0.01));
    await _settle(tester);
  });

  testWidgets('S-UI-04 custom K fitting: count, ΣK and result update; invalid input shows a message',
      (tester) async {
    await _pump(tester, const Size(1000, 2600));
    await tester.tap(find.byKey(const ValueKey('single.addCustomK')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('single.customK')), '2.5');
    await tester.tap(find.byKey(const ValueKey('single.customOk')));
    await tester.pumpAndSettle();
    expect(find.text('1 item · ΣK = 2.50'), findsOneWidget);
    final st = SingleState()..fittings = [FitEntry(k: 2.5)];
    expect(tester.widget<Text>(find.byKey(const ValueKey('single.result'))).data,
        _fmt('dp', computeSingle(st).main!.dpTotal));

    // Boş debi → NaN yerine açıklama.
    await tester.enterText(_input('q'), '');
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const ValueKey('single.result'))).data, '–');
    expect(find.byKey(const ValueKey('single.message')), findsOneWidget);
    expect(find.textContaining('flow rate'), findsWidgets);
    await _settle(tester);
  });

  testWidgets('S-UI-05 layouts: phone has the sticky result bar, wide has the schematic column', (tester) async {
    await _pump(tester, const Size(390, 844));
    expect(find.byType(ResultBar), findsOneWidget);
    final o = computeSingle(SingleState());
    expect(find.descendant(of: find.byType(ResultBar), matching: find.text(fmtSi(_t, AppSettings(), 'dp', o.main!.dpTotal))),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('single.bar')));
    await tester.pump();
    expect(find.text('All results'), findsOneWidget);
    await _settle(tester);

    await _pump(tester, const Size(1400, 1000));
    expect(find.byType(ResultBar), findsNothing);
    expect(find.byType(SingleVisuals), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('S-UI-06 Turkish, dark theme, narrow phone: every mode renders without overflow', (tester) async {
    await _pump(tester, const Size(360, 1800), locale: const Locale('tr'), brightness: Brightness.dark);
    for (final m in ['Debi', 'İç çap', 'Uzunluk', 'Basınç kaybı']) {
      await tester.tap(find.text(m).first);
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    expect(find.byType(ResultBar), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('S-UI-07 temperature is shown in °C (SI kelvin at the edge) and drives water properties',
      (tester) async {
    final (_, p) = await _pump(tester, const Size(1000, 2600));
    final tf = tester.widget<TextField>(_input('tempC'));
    expect(tf.controller!.text, '20');
    expect(find.textContaining('20.0 °C'), findsWidgets); // akışkan kartı
    expect(find.textContaining('-253'), findsNothing);
    expect(find.textContaining('Data range 0 °C – 100 °C'), findsOneWidget);

    await tester.enterText(_input('tempC'), '60');
    await tester.pump();
    final fl = (p.ext['single'] as Map)['fluid'] as Map;
    expect((fl['t'] as num).toDouble(), closeTo(60, 1e-9)); // yükte °C
    expect((fl['rho'] as num).toDouble(), closeTo(983.2, 0.5));
    final rhoTxt = tester.widget<TextField>(_input('rho')).controller!.text;
    expect(double.parse(rhoTxt.replaceAll(',', '')), closeTo(983.2, 0.5));
    await _settle(tester);
  });
}
