import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/db/db.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/db_page.dart';
import 'package:walc/ui/db_pickers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('built-in data', () {
    test('fluid count is non-trivial and every record is sane', () {
      final f = Db.fluids();
      expect(f.length, greaterThanOrEqualTo(30));
      for (final x in f) {
        expect(x.rho, greaterThan(0), reason: x.id);
        expect(x.mu, greaterThan(0), reason: x.id);
        expect(x.tr.trim(), isNotEmpty);
        expect(x.en.trim(), isNotEmpty);
        expect(x.points, isNotEmpty);
        expect(x.points.map((p) => p.tempC).toList(),
            orderedEquals([...x.points.map((p) => p.tempC)]..sort()),
            reason: '${x.id} points sorted');
      }
      expect({for (final x in f) x.id}.length, f.length, reason: 'unique ids');
    });

    test('water at 20 C uses catalog formulas (998.2 kg/m3, 1.002 mPa.s)', () {
      final w = Db.water;
      expect(w.tempC, 20);
      expect(w.rho, closeTo(998.2, 0.2));
      expect(w.mu, closeTo(1.002e-3, 0.01e-3));
      expect(w.nu, closeTo(1.004e-6, 0.01e-6));
      expect(w.pvPa, closeTo(2339, 5));
      final hot = w.at(60);
      expect(hot.rho, closeTo(983.2, 0.5));
      expect(hot.pvPa, closeTo(19946, 600));
    });

    test('fluid at(t) interpolates inside range and clamps outside', () {
      final b = Db.fluidById('benzene')!;
      final a = b.at(25);
      expect(a.rho, inInclusiveRange(868.4, 879.0));
      expect(a.mu, lessThan(b.at(20).mu));
      expect(b.at(-100).tempC, b.tMinC);
      expect(b.at(500).tempC, b.tMaxC);
      final g = Db.fluidById('ethylene-glycol-water-30-wt')!;
      expect(g.hasSeries, isTrue);
    });

    test('materials: steel Sch 40 has 2" ~ 52.5 mm id (ASME B36.10M)', () {
      final m = Db.materialById('steel-ansi-sch-40')!;
      expect(m.roughMm, closeTo(0.046, 0.001));
      final s = Db.sizeByNominal(m.id, '2"')!;
      expect(s.idMm, closeTo(52.5, 0.1));
      expect(s.odMm, closeTo(60.325, 0.01));
      expect(s.wallMm, closeTo(3.912, 0.01));
      expect(s.dnMm, 50);
      expect(Db.sizeByNominal(m.id, '4"')!.idMm, closeTo(102.26, 0.01));
      // seen mm-labelled rows merged into inch rows (no duplicate 4")
      expect(Db.sizes(m.id).where((x) => x.nominal == '4"').length, 1);
    });

    test('every size has idMm > 0 and od - 2*wall ~ id where both exist', () {
      var total = 0;
      for (final m in Db.materials()) {
        for (final s in Db.sizes(m.id)) {
          total++;
          expect(s.idMm, greaterThan(0), reason: '${m.id} ${s.nominal}');
          if (s.odMm != null && s.wallMm != null) {
            expect(s.odMm! - 2 * s.wallMm!, closeTo(s.idMm, 0.15),
                reason: '${m.id} ${s.nominal}');
          }
        }
      }
      expect(total, greaterThan(1500));
    });

    test('materials list merges catalog series without duplicating built-ins', () {
      final all = Db.materials();
      expect(all.length, greaterThan(100));
      expect(all.any((m) => m.id == 'cat-ppr_pn20'), isTrue);
      expect(all.any((m) => m.id == 'cat-steel_sch40'), isFalse);
      expect(all.any((m) => m.id == 'steel-ansi-sch-40'), isTrue);
      expect({for (final m in all) m.id}.length, all.length);
      // catalog names lose digit-free parenthesised notes (manufacturer tags)
      expect(Db.materialById('cat-pvc_pn10')!.tr, 'PVC-U PN10');
    });

    test('nearestSize / nextSizeUp / nextSizeDown', () {
      final n = Db.nearestSize('steel-ansi-sch-40', 53)!;
      expect(n.nominal, '2"');
      final up = Db.nextSizeUp('steel-ansi-sch-40', n)!;
      expect(up.nominal, '2 1/2"');
      final dn = Db.nextSizeDown('steel-ansi-sch-40', n)!;
      expect(dn.nominal, '1 1/2"');
      expect(Db.nextSizeUp('steel-ansi-sch-40', Db.sizes('steel-ansi-sch-40').last), isNull);
    });

    test('search is Turkish-diacritic insensitive', () {
      expect(Db.fluids(query: 'Aycicek').any((f) => f.id == 'sunflower-oil'), isTrue);
      expect(Db.fluids(query: 'ayçiçek').any((f) => f.id == 'sunflower-oil'), isTrue);
      expect(Db.fittings(query: 'cekvalf').isNotEmpty, isTrue);
      expect(Db.materials(query: 'galvanizli sch 40').isNotEmpty, isTrue);
    });

    test('roughness reference table', () {
      final r = Db.roughness();
      expect(r.length, greaterThan(8));
      expect(r.every((x) => x.minMm > 0 && x.maxMm >= x.minMm), isTrue);
    });
  });

  group('fittings', () {
    FittingRec fit(String id) => Db.fittingById(id)!;

    test('Hooper 2K worked example (F04-4, E04): 90deg threaded elbow D=2in', () {
      final f = fit('h2k-e90-ts');
      expect(Db.fittingK(f, dMm: 50.8, re: 1e5), closeTo(0.608, 0.608 * 0.01));
      expect(Db.fittingK(f, dMm: 50.8, re: 500), closeTo(2.2, 2.2 * 0.01));
    });

    test('Darby 3K worked example (F04-5, E04): 90deg threaded elbow D=2in', () {
      final f = fit('d3k-e90-ts');
      expect(Db.fittingK(f, dMm: 50.8, re: 1e5), closeTo(0.602861, 0.602861 * 0.01));
      expect(Db.fittingK(f, dMm: 50.8, re: 500), closeTo(2.19486, 2.19486 * 0.01));
    });

    test('2K entrance has no diameter term; re null = fully turbulent', () {
      final f = fit('h2k-entsharp');
      expect(Db.fittingK(f, dMm: 100, re: 1e5), closeTo(160 / 1e5 + 0.5, 1e-9));
      expect(Db.fittingK(f, dMm: 100), closeTo(0.5, 1e-9));
    });

    test('interpolated standard K (F04-3, E04): 0.54 at 50 mm -> 40 mm = 0.5703', () {
      expect(Db.interpK(0.54, 50, 40), closeTo(0.570252, 0.570252 * 0.01));
    });

    test('sudden expansion F04-6 (E04): 50->100 mm, Re 1e5, f1 0.021832 -> 0.5723', () {
      final k = Db.expansionK(d1Mm: 50, d2Mm: 100, re: 1e5, f1: 0.021832);
      expect(k, closeTo(0.5723, 0.5723 * 0.01));
    });

    test('gradual expansion F04-7 (E04): 30 deg -> 0.3851', () {
      final k = Db.expansionK(d1Mm: 50, d2Mm: 100, thetaDeg: 30, re: 1e5, f1: 0.021832);
      expect(k, closeTo(0.3851, 0.3851 * 0.01));
    });

    test('sudden / gradual contraction F04-8/9 (E04): 7.316 and 3.030 (large-pipe velocity)', () {
      final k = Db.contractionK(d1Mm: 100, d2Mm: 50, re: 1e5, f1: 0.020120);
      expect(k, closeTo(7.316, 7.316 * 0.01));
      expect(k * math4(50 / 100), closeTo(0.4572, 0.4572 * 0.01));
      final g = Db.contractionK(d1Mm: 100, d2Mm: 50, thetaDeg: 30, re: 1e5, f1: 0.020120);
      expect(g, closeTo(3.030, 3.030 * 0.01));
    });

    test('exp/con fittings need d2 (NaN otherwise) and use it when given', () {
      final e = fit('exp-030');
      expect(e.needsD2, isTrue);
      expect(Db.fittingK(e, dMm: 50, re: 1e5).isNaN, isTrue);
      expect(Db.fittingK(e, dMm: 50, d2Mm: 100, re: 1e5, f1: 0.021832),
          closeTo(0.3851, 0.004));
    });

    test('standard K tables reproduce seen values exactly at tabulated sizes', () {
      // seen: gate valve K=0.14 at 4", butterfly 1.10 at 1", swing check 2.0 at 4"
      expect(Db.fittingK(fit('std-gate'), dMm: 102.26), closeTo(0.14, 1e-6));
      expect(Db.fittingK(fit('std-bfly'), dMm: 26.645), closeTo(1.10, 1e-6));
      expect(Db.fittingK(fit('std-swch'), dMm: 102.26), closeTo(2.0, 1e-6));
      // no size -> reference K
      expect(Db.fittingK(fit('std-sb')), closeTo(0.51, 1e-9));
      // K = n * fT: standard elbow n=30 at 2" Sch 40 (fT 0.019)
      expect(Db.fittingK(fit('std-sb'), dMm: 52.502), closeTo(30 * 0.019, 1e-6));
      // between sizes: monotonic and bracketed
      final a = Db.fittingK(fit('std-sb'), dMm: 52.502);
      final b = Db.fittingK(fit('std-sb'), dMm: 57);
      final c = Db.fittingK(fit('std-sb'), dMm: 62.713);
      expect(b, inInclusiveRange(c, a));
    });

    test('K(d) decreases with size for elbows; constants stay constant', () {
      final sb = fit('std-sb');
      expect(Db.fittingK(sb, dMm: 15.8), greaterThan(Db.fittingK(sb, dMm: 300)));
      expect(Db.fittingK(fit('std-open'), dMm: 15), 1.0);
      expect(Db.fittingK(fit('std-entproj'), dMm: 400), closeTo(0.78, 1e-9));
    });

    test('fT table: monotonic non-increasing with diameter', () {
      var prev = double.infinity;
      for (var d = 15.0; d <= 600; d += 5) {
        final v = Db.fT(d);
        expect(v, lessThanOrEqualTo(prev + 1e-12));
        prev = v;
      }
      expect(Db.fT(102.26), closeTo(0.017, 1e-9));
    });

    test('groups are populated; every fitting has bilingual names', () {
      for (final g in Db.fittingGroups) {
        expect(Db.fittings(group: g), isNotEmpty, reason: g);
      }
      for (final f in Db.fittings()) {
        expect(f.tr.trim(), isNotEmpty);
        expect(f.en.trim(), isNotEmpty);
        expect(f.id, isNotEmpty);
        expect(Db.fittingK(f, dMm: 100, re: 1e5, d2Mm: 60).isNaN, isFalse, reason: f.id);
      }
    });

    test('orifice equivalent K (F04-22 table): beta^2 = 0.24 -> K ~ 32', () {
      expect(Db.orificeKPipe(0.4899), closeTo(32.0, 0.6));
      expect(Db.orificeKPipe(1.0), 0);
      expect(Db.orificeKPipe(0.1), greaterThan(7000));
    });
  });

  group('valves', () {
    test('Cv/Kv interpolation and conversions', () {
      expect(Db.valveTypes().length, 6);
      final v = Db.valveCv('gate', 102.26)!;
      expect(v.cv, closeTo(1314.16, 1.0));
      expect(v.kv / v.cv, closeTo(0.865, 0.001));
      final mid = Db.valveCv('gate', 90)!;
      expect(mid.cv, inInclusiveRange(741.653, 1314.16));
      expect(Db.kvFromCv(10), closeTo(8.6498, 1e-3));
      expect(Db.cvFromKv(8.6497767), closeTo(10, 1e-6));
    });

    test('F04-14 (E04): Kv=10, D=50 mm -> K = 99.93', () {
      expect(Db.kFromKv(10, 50), closeTo(99.93, 0.1));
    });
  });

  group('user records', () {
    test('JSON round trip of fluid, material (+sizes) and fitting', () async {
      final u = UserDb.forTest();
      await u.load();
      await u.load(); // idempotent
      expect(u.isEmpty, isTrue);

      final fid = u.newId();
      await u.upsertFluid(FluidRec(
        id: fid,
        tr: 'Test akışkanı',
        en: 'Test fluid',
        group: 'user',
        tempC: 20,
        rho: 1100,
        mu: 0.0035,
        pvPa: 2000,
        user: true,
        points: const [FluidPoint(10, 1110, 0.005, 1500), FluidPoint(20, 1100, 0.0035, 2000)],
      ));
      final mid = u.newId();
      await u.upsertMaterial(
        PipeMaterial(
            id: mid, tr: 'Özel boru', en: 'Custom pipe', group: 'plastic', roughMm: 0.02,
            schedule: 'PN10', standard: 'XYZ'),
        [
          PipeSize(materialId: mid, nominal: '63 mm', idMm: 55.4, odMm: 63, wallMm: 3.8),
          PipeSize(materialId: mid, nominal: '50 mm', idMm: 44.0),
        ],
      );
      final tid = u.newId();
      await u.upsertFitting(FittingRec(
          id: tid, tr: 'Özel vana', en: 'Custom valve', group: 'valve', k: 3.2, user: true));
      final gid = u.newId();
      await u.upsertFitting(FittingRec(
          id: gid,
          tr: 'Özel 2K',
          en: 'Custom 2K',
          group: 'valve',
          k: 0,
          method: '2K',
          params: const {'k1': 500, 'kinf': 0.3, 'dia': true},
          user: true));
      expect(u.count, 4);

      final text = u.exportJson();
      expect(jsonDecode(text), isA<Map>());

      final v = UserDb.forTest();
      final r = await v.importJson(text);
      expect(r.fluids, 1);
      expect(r.materials, 1);
      expect(r.fittings, 2);
      expect(r.skipped, 0);
      final f = v.fluids.single;
      expect(f.id, fid);
      expect(f.user, isTrue);
      expect(f.points.length, 2);
      expect(f.at(15).rho, closeTo(1105, 1e-9));
      expect(v.materials.single.roughMm, 0.02);
      final sizes = v.sizesOf(mid);
      expect(sizes.map((s) => s.nominal), ['50 mm', '63 mm']); // sorted by id
      expect(sizes.last.odMm, 63);
      expect(v.fittings.firstWhere((x) => x.id == gid).params['k1'], 500);
      expect(v.exportJson(), text);
    });

    test('persists to shared_preferences and reloads', () async {
      final u = UserDb.forTest();
      await u.load();
      await u.upsertFitting(FittingRec(
          id: 'u-a', tr: 'A', en: 'A', group: 'other', k: 1.5, user: true));
      await u.pushRecent('fitting', 'u-a');
      final w = UserDb.forTest();
      await w.load();
      expect(w.fittings.single.k, 1.5);
      expect(w.recents('fitting'), ['u-a']);
      await w.deleteFitting('u-a');
      expect(w.fittings, isEmpty);
      expect(w.recents('fitting'), isEmpty);
    });

    test('invalid import: bad JSON throws; bad records are skipped', () async {
      final u = UserDb.forTest();
      expect(() => u.importJson('not json'), throwsFormatException);
      final r = await u.importJson(jsonEncode({
        'v': 1,
        'fluids': [
          {'id': 'x'}, // missing names/points
          {'id': 'u-1', 'tr': 'Ok', 'points': [{'t': 20, 'rho': 900, 'mu': 0.01}]},
        ],
        'materials': [
          {'id': 'u-m', 'tr': 'M', 'roughMm': -1},
        ],
        'fittings': [
          {'id': 'u-f', 'tr': 'F', 'method': '2K'}, // params missing
        ],
      }));
      expect(r.fluids, 1);
      expect(r.skipped, 3);
    });

    test('Db merges user records (flagged) with built-ins', () async {
      final u = UserDb.instance;
      await u.load();
      final id = u.newId();
      await u.upsertFluid(FluidRec(
          id: id, tr: 'Benim sıvım', en: 'My fluid', group: 'user', tempC: 20, rho: 950,
          mu: 0.02, user: true));
      final mid = u.newId();
      await u.upsertMaterial(
          PipeMaterial(id: mid, tr: 'Benim boru', en: 'My pipe', group: 'other', roughMm: 0.1),
          [PipeSize(materialId: mid, nominal: '100 mm', idMm: 96)]);
      expect(Db.fluids(query: 'benim').single.user, isTrue);
      expect(Db.fluidById(id)!.rho, 950);
      expect(Db.materials(query: 'benim boru').single.user, isTrue);
      expect(Db.sizes(mid).single.idMm, 96);
      expect(Db.nearestSize(mid, 90)!.nominal, '100 mm');
      await u.clear();
      expect(Db.fluids(query: 'benim'), isEmpty);
    });
  });

  group('UI', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await UserDb.instance.load();
    });

    Future<void> pumpPage(WidgetTester tester, Size size, Brightness b, String lang) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(b),
        locale: Locale(lang),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const DbPage(),
      ));
      await tester.pump(const Duration(milliseconds: 100));
    }

    for (final (size, b, lang) in [
      (const Size(390, 800), Brightness.light, 'tr'),
      (const Size(800, 900), Brightness.dark, 'en'),
      (const Size(1280, 900), Brightness.light, 'tr'),
    ]) {
      testWidgets('DbPage renders all tabs at ${size.width.toInt()} px ($lang)', (tester) async {
        await pumpPage(tester, size, b, lang);
        expect(find.byType(DbPage), findsOneWidget);
        for (var i = 0; i < 4; i++) {
          await tester.tap(find.byType(Tab).at(i));
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull, reason: 'tab $i');
        }
      });
    }

    testWidgets('fluids tab: search filters, empty state shows, detail opens', (tester) async {
      await pumpPage(tester, const Size(390, 800), Brightness.light, 'en');
      await tester.enterText(find.byType(TextField).first, 'zzzzqq');
      await tester.pump();
      expect(find.text('No results.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'ethanol');
      await tester.pump();
      await tester.tap(find.textContaining('Ethanol').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Density'), findsWidgets);
    });

    testWidgets('fluid picker returns the tapped record', (tester) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      FluidRec? picked;
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.dark),
        locale: const Locale('tr'),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
            builder: (ctx) => Scaffold(
                body: Center(
                    child: FilledButton(
                        onPressed: () async => picked = await showFluidPicker(ctx),
                        child: const Text('open'))))),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Akışkan seç'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'gliserol');
      await tester.pump();
      final glycerol = Db.fluids(query: 'gliserol').first;
      await tester.tap(find.text(glycerol.tr).first);
      await tester.pumpAndSettle();
      // series fluids ask for a temperature first; single-point fluids return directly
      if (picked == null) {
        await tester.tap(find.text('Seç'));
        await tester.pumpAndSettle();
      }
      expect(picked?.id, glycerol.id);
    });

    testWidgets('pipe picker: material then size', (tester) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      ({PipeMaterial material, PipeSize size})? picked;
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        locale: const Locale('en'),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
            builder: (ctx) => Scaffold(
                body: Center(
                    child: FilledButton(
                        onPressed: () async => picked = await showPipePicker(ctx),
                        child: const Text('open'))))),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final m = Db.materialById('steel-ansi-sch-40')!;
      await tester.enterText(find.byType(TextField).first, 'sch 40');
      await tester.pump();
      await tester.tap(find.text(m.en).first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('2" · DN50').first);
      await tester.pumpAndSettle();
      expect(picked?.material.id, m.id);
      expect(picked?.size.nominal, '2"');
    });

    testWidgets('fitting list editor sums K and returns the list', (tester) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      List<({FittingRec fitting, int qty})>? out;
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        locale: const Locale('en'),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
            builder: (ctx) => Scaffold(
                body: Center(
                    child: FilledButton(
                        onPressed: () async => out = await showFittingListEditor(ctx,
                            current: const [(id: 'std-open', qty: 2), (id: 'gone-id', qty: 1)]),
                        child: const Text('open'))))),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('not found'), findsOneWidget);
      expect(find.textContaining('ΣK = 2'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(out!.single.fitting.id, 'std-open');
      expect(out!.single.qty, 2);
    });
  });
}

double math4(double r) => r * r * r * r;
