// Integration fixes: friction report -> "Choose pump" action, and warnings() velocity limits.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/pump/pump_page.dart';
import 'package:walc/ui/common.dart';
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

/// Lets the store's delayed persist timer fire before the test ends.
Future<void> _flush(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

Project _line(Store s) {
  final p = s.create('Hat A')
    ..flow = 30
    ..els = [
      El('fit', fit: 'entrance'),
      El('pipe', len: 40),
      El('fit', fit: 'exit'),
    ];
  s.touch(p);
  return p;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('I-FIX-1 rapor: "Pompa seç" bağlı pompa projesi oluşturur ve açar', (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await _store();
    final p = _line(s);
    await tester.pumpWidget(_app(s, ReportPage(p.id)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    final btn = find.byKey(const ValueKey('choose-pump'));
    expect(btn, findsOneWidget);
    expect(find.text('Pompa seç'), findsOneWidget);
    await tester.ensureVisible(btn);
    await tester.tap(btn);
    await tester.pumpAndSettle();
    final pumps = s.visibleProjects.where((x) => x.module == 'pump').toList();
    expect(pumps, hasLength(1));
    expect(pumps.single.name, 'Hat A – pompa');
    final sys = (pumps.single.ext['pump'] as Map)['sys'] as Map;
    expect(sys['mode'], 'project');
    expect(sys['pid'], p.id);
    expect(find.byType(PumpPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _flush(tester);
  });

  testWidgets('I-FIX-2 rapor (EN): düğme etiketi, oluşturma yetkisi yoksa gizli', (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await _store();
    final p = _line(s);
    await tester.pumpWidget(_app(s, ReportPage(p.id), lang: 'en'));
    await tester.pump();
    expect(find.text('Choose pump'), findsOneWidget);
    await _flush(tester);

    // çalışma alanı yok / yetki yok -> canCreate false
    s.currentWs = 'yok';
    expect(s.canCreate, isFalse);
    await tester.pumpWidget(_app(s, ReportPage(p.id), lang: 'en'));
    await tester.pump();
    expect(find.byKey(const ValueKey('choose-pump')), findsNothing);
    await _flush(tester);
  });

  test('I-FIX-3 warnings(): varsayılan 0.5/3.0, özel sınırlar kullanılır', () {
    final s = Store();
    final p = Project(name: 'x', workspaceId: s.currentWs)
      ..flow = 30
      ..els = [El('pipe', len: 40)];
    final r = calculate(p);
    final t = T(true);
    final def = warnings(t, p, r);
    // sınırları pratik olarak sonsuz/sıfır yapınca hız uyarısı olmaz
    final loose = warnings(t, p, r, vMin: 0, vMax: 1000);
    expect(loose.where((w) => w.startsWith('Hız')), isEmpty);
    // çok sıkı üst sınır uyarı üretir
    final tight = warnings(t, p, r, vMin: 0, vMax: 0.001);
    expect(tight.any((w) => w.startsWith('Hız yüksek')), isTrue);
    expect(def.length, greaterThanOrEqualTo(loose.length));
  });
}
