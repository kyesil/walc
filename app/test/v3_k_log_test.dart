import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/core/units.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/convert/convert_log.dart';
import 'package:walc/modules/convert/convert_log_pdf.dart';
import 'package:walc/modules/convert/convert_page.dart';
import 'package:walc/ui/common.dart';

Future<Store> _store([Map<String, Object> initial = const {}]) async {
  SharedPreferences.setMockInitialValues(initial);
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

void _size(WidgetTester tester, Size s) {
  tester.view.physicalSize = s;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3 çevirici günlüğü (saf)', () {
    test(
      'eski metin satırı ve yeni kayıt biçimi okunur; bozuk satırlar atlanır',
      () {
        final log = parseConvertLog([
          '1 bar = 14,5038 psi',
          {'l': '2 m = 6,56 ft', 'n': 'boru boyu'},
          {'l': ''},
          {'x': 1},
          42,
          '',
        ]);
        expect(log.length, 2);
        expect(log[0].text, '1 bar = 14,5038 psi');
        expect(log[0].note, '');
        expect(log[1].note, 'boru boyu');
        expect(parseConvertLog(null), isEmpty);
        expect(parseConvertLog('x'), isEmpty);
      },
    );

    test('kodlama-çözme gidiş dönüş; notsuz kayıt eski biçimle aynı düz metin kalır', () {
      final e1 = ConvertLogEntry('a = b');
      final e2 = ConvertLogEntry('c = d', note: 'not');
      final enc = encodeConvertLog([e1, e2]);
      expect(enc[0], 'a = b'); // eski sürümlerin yazdığı biçim
      expect(enc[1], {'l': 'c = d', 'n': 'not'});
      final back = parseConvertLog(enc);
      expect(back.map((e) => e.toLine()), ['a = b', 'c = d  — not']);
    });

    test('en çok 100 kayıt okunur; not temizliği satır sonlarını ve uzunluğu keser', () {
      expect(
        parseConvertLog([for (var i = 0; i < 150; i++) 'x$i']).length,
        convertLogMax,
      );
      expect(cleanConvertNote('  iki\nsatır \r\n not  '), 'iki satır not');
      expect(cleanConvertNote('a' * 500).length, convertNoteMax);
    });

    test('metin çıktısı eskiden yeniye ve notlu', () {
      final log = [
        ConvertLogEntry('yeni', note: 'n1'),
        ConvertLogEntry('eski'),
      ];
      expect(convertLogText(log), 'eski\nyeni  — n1');
      expect(convertLogText(log, eol: '\r\n'), 'eski\r\nyeni  — n1');
    });
  });

  group('v3 çevirici günlüğü PDF (PdfKit)', () {
    for (final tr in [true, false]) {
      test(
        'notlu günlük PDF üretir (${tr ? 'TR' : 'EN'}), boş günlük de',
        () async {
          final log = [
            ConvertLogEntry('1 bar = 14,5038 psi', note: 'Şantiye çıkış hattı'),
            ConvertLogEntry('3 in = 76,2 mm'),
          ];
          final bytes = await buildConvertLogPdf(T(tr), AppSettings(), log);
          expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
          expect(bytes.length, greaterThan(5000)); // font alt kümesi gömülür
          final empty = await buildConvertLogPdf(T(tr), AppSettings(), []);
          expect(String.fromCharCodes(empty.take(5)), '%PDF-');
        },
      );
    }
  });

  group('v3 ConvertPage', () {
    testWidgets('×3 ×4 ×5 kısayolları değeri çarpar', (tester) async {
      _size(tester, const Size(1280, 900));
      final store = await _store();
      await tester.pumpWidget(_app(store, const ConvertPage()));
      await tester.pumpAndSettle();
      final field = find.byType(TextField).first;
      await tester.enterText(field, '2');
      await tester.pump();
      for (final (label, expected) in [
        ('×3', '6'),
        ('×4', '24'),
        ('×5', '120'),
      ]) {
        await tester.tap(find.widgetWithText(OutlinedButton, label));
        await tester.pump();
        expect(tester.widget<TextField>(field).controller!.text, expected);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('günlüğe ekle, not yaz, kaydedilir ve eski biçim okunur', (
      tester,
    ) async {
      _size(tester, const Size(1280, 900));
      final store = await _store();
      // eski (yalnız metin) biçimli günlük
      store.setPref('tool.convert.log', ['eski satır = 1 m']);
      await tester.pumpWidget(_app(store, const ConvertPage()));
      await tester.pumpAndSettle();
      expect(find.text('eski satır = 1 m'), findsOneWidget);

      await tester.tap(find.text('Günlüğe ekle'));
      await tester.pumpAndSettle();
      final saved = parseConvertLog(store.getPref('tool.convert.log'));
      expect(saved.length, 2);
      expect(store.getPref('tool.convert.log'), [
        isA<String>(),
        'eski satır = 1 m',
      ]);

      // en yeni kayıtta not ekle
      await tester.tap(find.byKey(const ValueKey('convert.note.0')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('convert.noteField')),
        'kazan dairesi',
      );
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(find.text('kazan dairesi'), findsOneWidget);
      final after = parseConvertLog(store.getPref('tool.convert.log'));
      expect(after.first.note, 'kazan dairesi');
      expect(after.last.note, '');
      expect(after.last.text, 'eski satır = 1 m');
      expect(find.byKey(const ValueKey('convert.logPrint')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'hazır değerle açılır: kategori, birim, değer; geri dön sonucu taşır',
      (tester) async {
        _size(tester, const Size(1280, 900));
        final store = await _store();
        ConvertReturn? got;
        await tester.pumpWidget(
          _app(
            store,
            Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () async {
                      got = await Navigator.of(ctx).push<ConvertReturn>(
                        MaterialPageRoute(
                          builder: (_) => const ConvertPage(
                            prefill: ConvertPrefill(
                              category: 'volume',
                              siValue: 0.0125, // 12,5 L
                              unit: 'L',
                              source: 'Tank · Net genleşme',
                              backLabel: 'Tanka dön',
                            ),
                          ),
                        ),
                      );
                    },
                    child: const Text('aç'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('aç'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Tank · Net genleşme'), findsOneWidget);
        final field = tester.widget<TextField>(find.byType(TextField).first);
        expect(field.controller!.text, '12,5');
        expect(
          find.text('Hacim / kapasite'),
          findsWidgets,
        ); // kategori başlığı (volume)

        await tester.tap(find.byKey(const ValueKey('convert.back')));
        await tester.pumpAndSettle();
        expect(got, isNotNull);
        expect(got!.category, 'volume');
        expect(got!.unitId, isNot('L'));
        // hedef birimdeki değer, geri SI'ya çevrilince 12,5 L (0,0125 m³) olmalı
        expect(
          quantity('volume').unit(got!.unitId).toSi(got!.value),
          closeTo(0.0125, 1e-9),
        );
        expect(got!.text, contains(got!.unitSymbol));
      },
    );
  });
}
