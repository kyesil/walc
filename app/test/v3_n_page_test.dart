// v3 ağ sayfası arayüzü: İngilizce arayüzde örnek metinleri, girdi tablosunda hücre
// düzenleme ve aynı geri alma yığını (telefon genişliği, taşma yok).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/network/net_canvas.dart';
import 'package:walc/modules/network/net_editor.dart';
import 'package:walc/modules/network/net_input_tables.dart';
import 'package:walc/modules/network/net_samples.dart';
import 'package:walc/modules/network/network_page.dart';
import 'package:walc/ui/common.dart';

Future<Store> _store() async {
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await s.load();
  return s;
}

Widget _app(Store store, Widget child, {String lang = 'en'}) => StoreScope(
      store: store,
      child: MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(Brightness.light),
        home: child,
      ),
    );

Future<void> _size(WidgetTester tester, Size s) async {
  tester.view.physicalSize = s;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

NetEditor _ed(WidgetTester tester) => (tester.widget(find.byType(NetCanvas)) as NetCanvas).ed;

final _len2000 = find.byWidgetPredicate(
    (w) => w is Text && w.data != null && RegExp(r'^2\D?000([.,]0+)?$').hasMatch(w.data!));

void main() {
  testWidgets('V3-N-PAGE-01 English UI: legacy Turkish sample texts show in English; table cell edit + undo (phone)',
      (tester) async {
    await _size(tester, const Size(390, 844));
    final store = await _store();
    final p = store.create('Three', module: 'network');
    // eski kayıt gibi: Türkçe başlık ve akışkan adı yazılı
    netSamples.firstWhere((s) => s.id == 'net-three-res').build().writeExt(p.ext);
    await tester.pumpWidget(_app(store, NetworkPage(projectId: p.id)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final ed = _ed(tester);
    expect(ed.net.title, 'Three reservoirs');
    expect(ed.net.fluid.name, 'Water 10 °C');

    // ağ ayarları: akışkan düğmesi İngilizce
    await tester.tap(find.text('Properties'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Su 10'), findsNothing);
    expect(tester.takeException(), isNull);

    // girdi tabloları
    await tester.tap(find.text('Tables'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(NetInputTables), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Pipes (3)'), findsOneWidget);
    expect(_len2000, findsOneWidget); // P1 = 2000 m
    await tester.tap(_len2000);
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(NetInputTables), matching: find.byType(TextField)).last, '2500');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(ed.net.link('P1')!.length, 2500);
    expect(ed.canUndo, isTrue);

    // aynı geri alma yığını
    ed.undo();
    await tester.pumpAndSettle();
    expect(ed.net.link('P1')!.length, 2000);
    expect(_len2000, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
  testWidgets('V3-N-PAGE-02 table cell: 1000+ values show ungrouped, untouched edit adds no undo step', (tester) async {
    await _size(tester, const Size(390, 844));
    final store = await _store();
    final p = store.create('Three', module: 'network');
    netSamples.firstWhere((s) => s.id == 'net-three-res').build().writeExt(p.ext);
    await tester.pumpWidget(_app(store, NetworkPage(projectId: p.id)));
    await tester.pumpAndSettle();
    final ed = _ed(tester);
    await tester.tap(find.text('Tables'));
    await tester.pumpAndSettle();
    final field = find.descendant(of: find.byType(NetInputTables), matching: find.byType(TextField)).last;

    // dokun, yazmadan onayla: adım yok
    await tester.tap(_len2000);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '2000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(ed.canUndo, isFalse);
    expect(ed.net.link('P1')!.length, 2000);

    // metne ekle (gruplu yazım da kabul): 2000 → 2600.5
    await tester.tap(_len2000);
    await tester.pumpAndSettle();
    await tester.enterText(field, '2,600.5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(ed.net.link('P1')!.length, 2600.5);
    expect(ed.canUndo, isTrue);
    await tester.pump(const Duration(seconds: 1));
  });
}
