import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/db/db.dart';
import 'package:walc/data/db/user_csv.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/db_page.dart';
import 'package:walc/ui/db_pickers.dart';

Widget _app(Widget home, {String lang = 'en'}) => MaterialApp(
      theme: buildTheme(Brightness.light),
      locale: Locale(lang),
      supportedLocales: const [Locale('tr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: home,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await UserDb.instance.load();
    await UserDb.instance.clear();
  });

  group('fitting picker "Mine" group', () {
    Future<void> openPicker(WidgetTester tester, void Function(FittingRec?) onResult,
        {String? group, String lang = 'en'}) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(
          Builder(
              builder: (ctx) => Scaffold(
                  body: Center(
                      child: FilledButton(
                          onPressed: () async => onResult(await showFittingPicker(ctx, group: group)),
                          child: const Text('open'))))),
          lang: lang));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('user fittings are listed first under Mine and are selectable', (tester) async {
      await UserDb.instance.upsertFitting(const FittingRec(
          id: 'u-mine1', tr: 'Benim özel vanam', en: 'My special valve', group: 'valve', k: 4.2, user: true));
      FittingRec? picked;
      await openPicker(tester, (r) => picked = r);
      expect(find.text('MINE (AVAILABLE IN ALL PROJECTS)'), findsOneWidget);
      expect(find.text('ALL FITTINGS'), findsOneWidget);
      expect(find.text('My special valve'), findsOneWidget);
      // the "Mine" row appears before the first built-in row
      final mineY = tester.getTopLeft(find.text('My special valve')).dy;
      final allY = tester.getTopLeft(find.text('ALL FITTINGS')).dy;
      expect(mineY, lessThan(allY));
      await tester.tap(find.text('My special valve'));
      await tester.pumpAndSettle();
      expect(picked?.id, 'u-mine1');
    });

    testWidgets('Mine chip filters to user fittings only; group filter keeps matching Mine items',
        (tester) async {
      await UserDb.instance.upsertFitting(const FittingRec(
          id: 'u-mine2', tr: 'Özel dirsek', en: 'My elbow', group: 'elbow', k: 0.5, user: true));
      FittingRec? picked;
      await openPicker(tester, (r) => picked = r);
      final chip = find.widgetWithText(ChoiceChip, 'Mine').first;
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.text('My elbow'), findsOneWidget);
      expect(find.text('ALL FITTINGS'), findsNothing);
      expect(find.text('Standard elbow 90°'), findsNothing);
      expect(picked, isNull);
    });

    testWidgets('without user fittings no Mine header is shown', (tester) async {
      await openPicker(tester, (_) {});
      expect(find.text('MINE (AVAILABLE IN ALL PROJECTS)'), findsNothing);
    });

    testWidgets('Turkish labels', (tester) async {
      await UserDb.instance.upsertFitting(const FittingRec(
          id: 'u-mine3', tr: 'Özel te', en: 'My tee', group: 'tee', k: 1, user: true));
      await openPicker(tester, (_) {}, lang: 'tr');
      expect(find.text('BENİM ELEMANLARIM (TÜM PROJELERDE)'), findsOneWidget);
      expect(find.text('Özel te'), findsOneWidget);
    });
  });

  group('CSV import review', () {
    Future<({Future<bool> done})> openReview(WidgetTester tester, CsvKind kind, String text,
        {String lang = 'en'}) async {
      tester.view.physicalSize = const Size(700, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext ctx;
      await tester.pumpWidget(_app(
          Builder(builder: (c) {
            ctx = c;
            return const Scaffold(body: SizedBox());
          }),
          lang: lang));
      final f = showCsvImportReview(ctx, kind, text);
      await tester.pumpAndSettle();
      return (done: f);
    }

    const mixed = 'name_tr;temp_c;density_kg_m3;viscosity_mpa_s\n'
        'İyi yağ;20;870;45,5\n'
        'Kötü;20;abc;10\n'
        'Gram;20;0,9;1\n';

    testWidgets('shows counts, line numbers and reasons; Import writes only valid records',
        (tester) async {
      final r = await openReview(tester, CsvKind.fluids, mixed);
      expect(find.text('3 row(s) read · 1 record(s) can be imported · 2 rejected · 0 warning(s)'),
          findsOneWidget);
      expect(find.textContaining('Line 3 · density_kg_m3'), findsOneWidget);
      expect(find.textContaining('Line 4 · density_kg_m3'), findsOneWidget);
      expect(find.textContaining('Rejected: Kötü, Gram'), findsOneWidget);
      await tester.tap(find.text('Import the 1 valid'));
      await tester.pumpAndSettle();
      expect(await r.done, isTrue);
      expect(UserDb.instance.fluids.single.tr, 'İyi yağ');
      expect(UserDb.instance.fluids.single.mu, closeTo(0.0455, 1e-12));
    });

    testWidgets('Cancel writes nothing', (tester) async {
      final r = await openReview(tester, CsvKind.fluids, mixed);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await r.done, isFalse);
      expect(UserDb.instance.fluids, isEmpty);
    });

    testWidgets('nothing valid: import button is disabled', (tester) async {
      final r = await openReview(
          tester, CsvKind.fittings, 'name_tr,method,k\nA,exp,1\nB,K,-1\n', lang: 'tr');
      expect(find.text('Alınabilecek geçerli kayıt yok.'), findsOneWidget);
      final b = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'İçe aktar'));
      expect(b.onPressed, isNull);
      await tester.tap(find.text('İptal'));
      await tester.pumpAndSettle();
      expect(await r.done, isFalse);
    });

    testWidgets('pipes and fittings import end to end', (tester) async {
      var r = await openReview(
          tester,
          CsvKind.pipes,
          'material_tr,roughness_mm,nominal,id_mm\nBoru X,0.05,A,20\nBoru X,0.05,B,30\n');
      await tester.tap(find.text('Import 1 record(s)'));
      await tester.pumpAndSettle();
      expect(await r.done, isTrue);
      expect(UserDb.instance.materials.single.sizeCount, 2);

      r = await openReview(tester, CsvKind.fittings, 'name_tr,k\nÖzel,2\n');
      await tester.tap(find.text('Import 1 record(s)'));
      await tester.pumpAndSettle();
      expect(await r.done, isTrue);
      expect(UserDb.instance.fittings.single.k, 2);
      expect(Db.fittings(query: 'Özel').any((f) => f.user), isTrue);
    });
  });

  group('DbPage CSV menu', () {
    testWidgets('import dialog documents the columns; menu is disabled on the valves tab',
        (tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(const DbPage()));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('Export CSV: Fluids'), findsOneWidget);
      await tester.tap(find.text('Import CSV…'));
      await tester.pumpAndSettle();
      expect(find.text('Import CSV: Fluids'), findsOneWidget);
      expect(find.textContaining('density_kg_m3'), findsOneWidget);
      expect(find.text('Choose file…'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Valves & roughness'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      final item = tester.widget<PopupMenuItem<String>>(
          find.widgetWithText(PopupMenuItem<String>, 'Import CSV…'));
      expect(item.enabled, isFalse);
    });
  });
}
