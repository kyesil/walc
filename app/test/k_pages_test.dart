import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/channel/channel_page.dart';
import 'package:walc/modules/channel/channel_state.dart';
import 'package:walc/modules/tank/tank_page.dart';
import 'package:walc/modules/tank/tank_state.dart';
import 'package:walc/ui/common.dart';

Future<Store> _store() async {
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await s.load();
  return s;
}

Widget _app(Store store, Widget child, {String lang = 'tr', Brightness b = Brightness.light}) =>
    StoreScope(
      store: store,
      child: MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(b),
        home: child,
      ),
    );

Future<void> _size(WidgetTester tester, Size s) async {
  tester.view.physicalSize = s;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('ChannelPage', () {
    for (final lang in ['tr', 'en']) {
      for (final size in const [Size(390, 844), Size(1280, 900)]) {
        testWidgets('açılır, sekmeler ve bilinmeyenler çalışır ($lang, ${size.width.toInt()})',
            (tester) async {
          await _size(tester, size);
          final store = await _store();
          final p = store.create('Kanal deneme', module: 'channel');
          await tester.pumpWidget(_app(store, ChannelPage(projectId: p.id), lang: lang,
              b: size.width > 1000 ? Brightness.dark : Brightness.light));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(CustomPaint), findsWidgets);

          // Bilinmeyen: derinlik
          await tester.tap(find.text(lang == 'tr' ? 'Su derinliği' : 'Water depth').first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Trapez kesit
          await tester.tap(find.text(lang == 'tr' ? 'Trapez' : 'Trapezoidal').first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Boru sekmesi, boyut çözümü
          await tester.tap(find.text(lang == 'tr' ? 'Kısmi dolu boru' : 'Part-full pipe').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text(lang == 'tr' ? 'Boyut' : 'Size').first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Savak sekmesi
          await tester.tap(find.text(lang == 'tr' ? 'Savak' : 'Weir').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text(lang == 'tr' ? 'Üçgen (V-çentik)' : 'Triangular (V-notch)').first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // kayıt (500 ms gecikmeli)
          await tester.pump(const Duration(seconds: 1));
          final st = ChannelState.fromJson(p.ext['channel']);
          expect(st.tab, 'weir');
          expect(st.weir.kind, 'vn');
          expect(st.pipe.solve, 'size');
          expect(st.ch.sec, 'trap');
          expect(channelSummary(T(lang == 'tr'), p), isNotEmpty);
        });
      }
    }
  });

  group('TankPage', () {
    for (final lang in ['tr', 'en']) {
      for (final size in const [Size(390, 844), Size(1280, 900)]) {
        testWidgets('açılır, şekil, boşalma ve genleşme ($lang, ${size.width.toInt()})',
            (tester) async {
          await _size(tester, size);
          final store = await _store();
          final p = store.create('Tank deneme', module: 'tank');
          await tester.pumpWidget(_app(store, TankPage(projectId: p.id), lang: lang,
              b: size.width > 1000 ? Brightness.dark : Brightness.light));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(find.text(lang == 'tr' ? 'Küre' : 'Sphere').first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(find.text(lang == 'tr' ? 'Boşalma' : 'Draining').last);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(find.text(lang == 'tr' ? 'Isıl genleşme' : 'Thermal').last);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.pump(const Duration(seconds: 1));
          final st = TankState.fromJson(p.ext['tank']);
          expect(st.shape, 'sphere');
          expect(st.tab, 'thermal');
          expect(tankSummary(T(lang == 'tr'), p), isNotEmpty);
        });
      }
    }
  });
}
