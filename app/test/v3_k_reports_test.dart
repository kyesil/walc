import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/core/units.dart' as units;
import 'package:walc/data/store.dart';
import 'package:walc/modules/channel/channel_page.dart';
import 'package:walc/modules/channel/channel_painters.dart';
import 'package:walc/modules/channel/channel_report.dart';
import 'package:walc/modules/channel/channel_state.dart';
import 'package:walc/modules/convert/convert_page.dart';
import 'package:walc/modules/tank/tank_page.dart';
import 'package:walc/modules/tank/tank_painters.dart';
import 'package:walc/modules/tank/tank_report.dart';
import 'package:walc/modules/tank/tank_state.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/image_copy.dart';
import 'package:walc/ui/unit_field.dart' show settingsOf;
import 'package:walc/ui/xlsx_kit.dart';

Future<Store> _store() async {
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await s.load();
  return s;
}

Widget _app(
  Store store,
  Widget child, {
  String lang = 'tr',
  Brightness b = Brightness.light,
}) => StoreScope(
  store: store,
  child: MaterialApp(
    locale: Locale(lang),
    supportedLocales: const [Locale('tr'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: buildTheme(b),
    home: child,
  ),
);

void _size(WidgetTester tester, Size s) {
  tester.view.physicalSize = s;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Map<String, String> _unzip(List<int> bytes) {
  final a = ZipDecoder().decodeBytes(bytes);
  return {
    for (final f in a.files)
      if (f.isFile) f.name: utf8.decode(f.content),
  };
}

/// Sayfadaki, çizimi saran RepaintBoundary'nin anahtarı ([painter] türünü içeren).
GlobalKey _boundaryKeyAround(WidgetTester tester, Type painter) {
  final cp = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter.runtimeType == painter,
  );
  expect(cp, findsOneWidget);
  final boundary = find
      .ancestor(of: cp, matching: find.byType(RepaintBoundary))
      .first;
  final key = tester.widget<RepaintBoundary>(boundary).key;
  expect(key, isA<GlobalKey>());
  return key! as GlobalKey;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3 kanal / savak xlsx', () {
    test('kanal raporu: sonuçlar sayı hücresi (gösterim biriminde) ve anahtar eğrisi sayfası', () {
      final c = SectionCase.defaultsChannel();
      final o = solveCase(c);
      final st = AppSettings();
      final r = caseReport(T(true), st, c, o, pipe: false);
      final sheets = r.toXlsxSheets(T(true), st);
      expect(xlsxSheetNames(sheets), ['Sonuçlar', 'Anahtar eğrisi']);

      final rows = sheets[0].rows;
      expect(rows.first, ['Parametre', 'Değer', 'Birim']);
      final q = rows.firstWhere((x) => x.isNotEmpty && x[0] == 'Debi Q');
      expect(q[1], isA<num>());
      expect(
        (q[1] as num).toDouble(),
        closeTo(o.result!.flow * 3600, 1e-9),
      ); // m³/h varsayılan
      expect(q[2], 'm³/h');
      final fr = rows.firstWhere(
        (x) => x.isNotEmpty && x[0] == 'Froude sayısı',
      );
      expect(fr[1], isA<num>());
      // rejim metni de kaybolmaz
      expect(
        rows.any(
          (x) => x.length > 1 && x[1] == regimeName(T(true), o.result!.regime),
        ),
        isTrue,
      );
      // hacim bölümü (kanal uzunluğu > 0)
      expect(rows.any((x) => x.isNotEmpty && x[0] == 'Toplam ağırlık'), isTrue);

      final curve = sheets[1].rows;
      expect(curve.first.length, 3);
      expect(curve.length, 22); // başlık + 21 nokta
      expect(curve[1], [0.0, 0.0, 0.0]);
      final last = r.rating.last;
      expect(
        (curve.last[1] as num).toDouble(),
        closeTo(last.flow * 3600, 1e-9),
      );

      // dosya gerçekten üretilir ve sayı hücresi taşır
      final files = _unzip(buildXlsx(sheets));
      expect(files['xl/worksheets/sheet1.xml'], contains('t="inlineStr"'));
      expect(files['xl/worksheets/sheet1.xml'], contains('<v>'));
      expect(files['xl/workbook.xml'], contains('Anahtar eğrisi'));
    });

    test('imperyal birim ayarında sayılar o birimde (gpm) yazılır', () {
      final st = AppSettings()..setSystem('imperial');
      final c = SectionCase.defaultsChannel();
      final o = solveCase(c);
      final r = caseReport(T(false), st, c, o, pipe: false);
      final rows = r.toXlsxSheets(T(false), st)[0].rows;
      final q = rows.firstWhere((x) => x.isNotEmpty && x[0] == 'Flow Q');
      expect(q[2], units.unitSymbol('flow', st.unitFor('flow')));
      expect(
        (q[1] as num).toDouble(),
        closeTo(units.fromSi('flow', st.unitFor('flow'), o.result!.flow), 1e-9),
      );
    });

    test(
      'hesaplanamayan kanalda da geçerli (boş sonuç + uyarı) xlsx üretilir',
      () {
        final c = SectionCase.defaultsChannel()..b = 0;
        final o = solveCase(c);
        expect(o.ok, isFalse);
        final r = caseReport(T(false), AppSettings(), c, o, pipe: false);
        final sheets = r.toXlsxSheets(T(false), AppSettings());
        expect(sheets.length, 1);
        expect(
          sheets[0].rows.any((x) => x.isNotEmpty && x[0] == 'Warning'),
          isTrue,
        );
        expect(buildXlsx(sheets).sublist(0, 2), [0x50, 0x4B]);
      },
    );

    test('savak raporu: debi ve yük sayı hücresi, eğri sayfası yok', () {
      final w = WeirCase(kind: 'rectC', len: 1.0, head: 0.2);
      final o = solveWeir(w);
      final st = AppSettings();
      final r = weirReport(T(true), st, w, o);
      final sheets = r.toXlsxSheets(T(true), st);
      expect(sheets.length, 1);
      final q = sheets[0].rows.firstWhere(
        (x) => x.isNotEmpty && x[0] == 'Debi Q',
      );
      expect((q[1] as num).toDouble(), closeTo(o.flow! * 3600, 1e-9));
      final h = sheets[0].rows.lastWhere(
        (x) => x.isNotEmpty && x[0] == 'Su yükü H',
      ); // girdi ve sonuç satırı
      expect(h[2], 'm');
      expect((h[1] as num).toDouble(), closeTo(0.2, 1e-12));
    });

    test('V-çentik: boyutsuz satırlar birim metniyle', () {
      final w = WeirCase(kind: 'vn', angle: 90, head: 0.15);
      final r = weirReport(T(false), AppSettings(), w, solveWeir(w));
      final rows = r.toXlsxSheets(T(false), AppSettings())[0].rows;
      final ang = rows.lastWhere((x) => x.isNotEmpty && x[0] == 'Notch angle');
      expect(ang[1], 90);
      expect(ang[2], '°');
    });
  });

  group('v3 tank xlsx', () {
    test('hacim sekmesi: sonuç sayıları ve kalibrasyon tablosu sayfası', () {
      final s = TankState();
      final st = AppSettings();
      final r = buildTankReport(T(true), st, s);
      final sheets = r.toXlsxSheets(T(true), st);
      expect(sheets.length, 2);
      final vol = sheets[0].rows.firstWhere(
        (x) => x.isNotEmpty && x[0] == 'Sıvı hacmi',
      );
      expect(vol[1], isA<num>());
      final vr = tankVolumeOf(s)!;
      expect(
        (vol[1] as num).toDouble(),
        closeTo(
          units.fromSi('volume', st.unitFor('volume'), vr.liquidVolume),
          1e-9,
        ),
      );
      final tab = sheets[1].rows;
      expect(tab.length, 12); // başlık + %0…%100
      expect(tab[1][0], 0.0);
      expect(tab.last[0], 100.0);
      expect((tab.last[3] as num).toDouble(), closeTo(100, 1e-9));
      expect(tab[0][0], 'Yükseklik %');
    });

    test('boşalma sekmesi: seviye adımları saniye cinsinden süreyle', () {
      final s = TankState()..tab = 'drain';
      final r = buildTankReport(T(false), AppSettings(), s);
      final sheets = r.toXlsxSheets(T(false), AppSettings());
      expect(sheets.length, 2);
      expect(sheets[1].rows.first.last, 'Elapsed time [s]');
      final lastRow = sheets[1].rows.last;
      expect(
        (lastRow.last as num).toDouble(),
        closeTo(tankDrainOf(s).result!.totalTime!, 1e-9),
      );
    });

    test('ısıl genleşme sekmesi: net genleşme sayı hücresi', () {
      final s = TankState()..tab = 'thermal';
      final st = AppSettings();
      final r = buildTankReport(T(true), st, s);
      final sheets = r.toXlsxSheets(T(true), st);
      expect(sheets.length, 1);
      final net = sheets[0].rows.firstWhere(
        (x) => x.isNotEmpty && x[0].toString().startsWith('Net genleşme'),
      );
      expect(
        (net[1] as num).toDouble(),
        closeTo(
          units.fromSi('volume', st.unitFor('volume'), tankThermalOf(s)!.net),
          1e-9,
        ),
      );
    });
  });

  group('v3 kanal / tank sayfaları', () {
    testWidgets(
      'kanal: kesit ve savak çizimi görüntü olarak alınır, xlsx menüsü var',
      (tester) async {
        _size(tester, const Size(1280, 900));
        final store = await _store();
        final p = store.create('Kanal deneme', module: 'channel');
        await tester.pumpWidget(_app(store, ChannelPage(projectId: p.id)));
        await tester.pumpAndSettle();
        expect(find.byType(CopyImageButton), findsOneWidget);

        final key = _boundaryKeyAround(tester, CrossSectionPainter);
        final png = await tester.runAsync(
          () => captureBoundaryPng(key, pixelRatio: 2),
        );
        expect(png, isNotNull);
        expect(png!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        expect(png.length, greaterThan(1000));

        // dışa aktar menüsünde xlsx
        await tester.tap(find.byTooltip('Dışa aktar'));
        await tester.pumpAndSettle();
        expect(find.text('Excel (xlsx)'), findsOneWidget);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();

        // savak sekmesi
        await tester.tap(find.text('Savak').last);
        await tester.pumpAndSettle();
        expect(find.byType(CopyImageButton), findsOneWidget);
        final wkey = _boundaryKeyAround(tester, WeirPainter);
        final png2 = await tester.runAsync(
          () => captureBoundaryPng(wkey, pixelRatio: 2),
        );
        expect(png2, isNotNull);
        expect(png2!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        expect(tester.takeException(), isNull);
      },
    );

    for (final lang in ['tr', 'en']) {
      testWidgets(
        'tank: çizim görüntüsü, xlsx menüsü ve ısıl genleşme → çevirici ($lang)',
        (tester) async {
          _size(tester, const Size(1280, 900));
          final store = await _store();
          final p = store.create('Tank deneme', module: 'tank');
          final ts = TankState()..tab = 'thermal';
          p.ext['tank'] = ts.toJson();
          await tester.pumpWidget(
            _app(store, TankPage(projectId: p.id), lang: lang),
          );
          await tester.pumpAndSettle();
          expect(find.byType(CopyImageButton), findsOneWidget);
          final key = _boundaryKeyAround(tester, TankViewPainter);
          final png = await tester.runAsync(
            () => captureBoundaryPng(key, pixelRatio: 2),
          );
          expect(png, isNotNull);
          expect(png!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);

          await tester.tap(
            find.byTooltip(lang == 'tr' ? 'Dışa aktar' : 'Export'),
          );
          await tester.pumpAndSettle();
          expect(find.text('Excel (xlsx)'), findsOneWidget);
          await tester.tapAt(const Offset(5, 5));
          await tester.pumpAndSettle();

          // bağlantı: menüden "Net genleşme" seç → çevirici hazır değerle açılır
          await tester.tap(find.byKey(const ValueKey('tank.convertMenu')));
          await tester.pumpAndSettle();
          final netLabel = lang == 'tr'
              ? 'Net genleşme (taşan hacim)'
              : 'Net expansion (displaced volume)';
          final item = find.widgetWithText(ListTile, netLabel);
          expect(item, findsOneWidget);
          await tester.tap(item);
          await tester.pumpAndSettle();
          expect(find.byType(ConvertPage), findsOneWidget);
          final field = tester.widget<TextField>(find.byType(TextField).first);
          final net = tankThermalOf(ts)!.net;
          final unit = settingsOf(tester.element(find.byType(ConvertPage)))
              .unitFor('volume');
          final shown = units.fromSi('volume', unit, net);
          // girilen metin, tank sonucunun gösterim birimindeki değeri (10 ondalık, sıfırsız)
          final parsed = parseNum(field.controller!.text)!;
          expect(parsed, closeTo(shown, shown.abs() * 1e-6 + 1e-9));
          expect(find.byKey(const ValueKey('convert.back')), findsOneWidget);
          expect(
            find.textContaining(lang == 'tr' ? 'Tanka dön' : 'Back to tank'),
            findsOneWidget,
          );

          // geri dön → tank sayfası ve bildirim
          await tester.tap(find.byKey(const ValueKey('convert.back')));
          await tester.pumpAndSettle();
          expect(find.byType(ConvertPage), findsNothing);
          expect(find.byType(TankPage), findsOneWidget);
          expect(find.byType(SnackBar), findsOneWidget);
          expect(find.textContaining(netLabel), findsWidgets);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
