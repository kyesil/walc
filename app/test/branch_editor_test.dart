// Düzenleyicide kollu hat: te'nin boş ağzından devam etme, kol başlığı, ikinci dokunuş,
// kolu olan te'yi silme ve geri alma.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/data/store.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/editor_page.dart';
import 'package:walc/ui/iso_view.dart';
import 'package:walc/ui/report_page.dart';

Future<(Store, Project)> _open(WidgetTester tester, List<El> els, {Size size = const Size(1280, 1000)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await tester.runAsync(s.load);
  final p = s.create('Hat')
    ..flow = 30
    ..els = els;
  s.touch(p);
  await tester.pumpWidget(_app(s, EditorPage(p.id)));
  await tester.pumpAndSettle();
  return (s, p);
}

Widget _app(Store s, Widget child) => StoreScope(
      store: s,
      child: MaterialApp(
        locale: const Locale('tr'),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(Brightness.light),
        home: child,
      ),
    );

Offset _at(WidgetTester tester, Project p, Offset Function(IsoLayout) f) {
  final box = tester.getRect(find.byType(IsoView));
  return box.topLeft + f(layoutIso(calculate(p), box.size, const T(true)));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('boş ağza dokun, boru ekle, debi gir; kol başlığı ve hesap', (tester) async {
    final (_, p) = await _open(tester, [
      El('pipe', len: 10),
      El('tee', kind: 'run', to: '+y'),
      El('pipe', len: 10),
    ]);
    await tester.tapAt(_at(tester, p, (l) => l.segs[1].stub!));
    await tester.pumpAndSettle();
    expect(find.textContaining('diğer çıkışına (kola) eklenir'), findsOneWidget);
    await tester.tap(find.text('Boru').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '7');
    await tester.tap(find.text('Ekle'));
    await tester.pumpAndSettle();
    expect(p.els, hasLength(3));
    expect(p.els[1].side.single.len, 7);
    expect(find.text('Uç debisi girilmedi'), findsOneWidget);
    // başlık te'yi açar
    await tester.tap(find.text('Uç debisi girilmedi'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Debi (boş = akış yok)'), '10');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(calculate(p).lines[1].qOut * 3600, closeTo(10, 1e-9));
    expect(find.text('Uç debisi girilmedi'), findsNothing);
    expect(tester.takeException(), isNull);
    // sonraki eleman seçili kol elemanından sonra
    await tester.tapAt(_at(tester, p, (l) => l.segs[3].mid));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    // ikinci dokunuş düzenleme penceresini açar
    await tester.tapAt(_at(tester, p, (l) => l.segs[3].mid));
    await tester.pumpAndSettle();
    expect(find.text('Kaydet'), findsOneWidget);
  });

  testWidgets('kolu olan te silinirken sorulur, geri alınır', (tester) async {
    final (_, p) = await _open(tester, [
      El('pipe', len: 10),
      El('tee', kind: 'run', to: '+y', draw: 0.002, side: [El('pipe', len: 5)]),
    ]);
    Future<void> delete() async {
      await tester.tap(find.text('Te (düz geçiş)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.delete_outline).last);
      await tester.pumpAndSettle();
    }

    await delete();
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(p.els, hasLength(2));
    await delete();
    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();
    expect(p.els, hasLength(1));
    await tester.tap(find.byIcon(Icons.undo));
    await tester.pumpAndSettle();
    expect(p.els[1].side.single.len, 5);
  });

  testWidgets('sürükleme kollar arasında taşır, te kendi koluna giremez', (tester) async {
    final (_, p) = await _open(tester, [
      El('pipe', len: 11),
      El('tee', kind: 'run', to: '+y', draw: 0.002, side: [El('pipe', len: 5)]),
      El('pipe', len: 12),
    ]);
    // satırlar: başlık, 11, te, 12, başlık(kol), 5
    final list = tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    list.onReorderItem!(2, 5); // te kolun sonuna: reddedilir
    expect(p.els, hasLength(3));
    list.onReorderItem!(3, 4); // 12 m kol başlığının altına
    await tester.pumpAndSettle();
    expect(p.els, hasLength(2));
    expect(p.els[1].side.map((e) => e.len), [12, 5]);
  });

  for (final size in const [Size(390, 844), Size(820, 1180), Size(1280, 900)]) {
    testWidgets('kollu hat ve rapor ${size.width.toInt()} genişlikte taşmaz', (tester) async {
      final (s, p) = await _open(
          tester,
          [
            El('pipe', len: 10),
            El('tee', kind: 'branch', to: '+z', draw: 0.002, side: [
              El('elbow', kind: 'std', to: '+y'),
              El('pipe', len: 5),
              El('tee', kind: 'run', to: '-z', draw: 0.001, side: [El('pipe', len: 2)]),
            ]),
            El('pipe', len: 12),
          ],
          size: size);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Ana hat'), findsWidgets);
      await tester.pumpWidget(_app(s, ReportPage(p.id)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2)); // kayıt zamanlayıcısı
    });
  }
}
