// Screenshots for the landing page (walc/site). Runs only when SITE_SHOTS=<dir> is set;
// otherwise it is a no-op. Real pages, real sample projects and, for the network, the REAL
// EPANET engine through the Node runner (no fake results).
//
// The one command (renders, converts to WebP, writes site/assets/screens):
//   node walc/site/tools/shots.mjs
// It starts this file with `flutter run -d flutter-tester`, not `flutter test`: the latter forces
// the engine's test fonts, which draw every label without a font family as blocks.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/friction_limits.dart';
import 'package:walc/core/model.dart';
import 'package:walc/data/store.dart';
import 'package:walc/engine/epanet.dart';
import 'package:walc/modules/pump/pump_data.dart';
import 'package:walc/modules/pump/pump_doc.dart';
import 'package:walc/modules/registry.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/home_page.dart';
import 'package:walc/ui/report_page.dart';

/// Runs every INP once with the real engine and remembers the answer, so the page gets its
/// result without real I/O inside the widget test's fake clock.
class _Recorded implements Epanet {
  _Recorded(this.real);
  final Epanet real;
  final Map<String, EpanetResult> done = {};
  final Set<String> wanted = {};

  @override
  Future<EpanetResult> run(String inp, {bool quality = false}) async {
    final r = done[inp];
    if (r != null) return r;
    wanted.add(inp);
    throw const EpanetUnavailable('recording');
  }

  @override
  Future<int> version() async => 20305;

  Future<bool> fill() async {
    final todo = wanted.difference(done.keys.toSet());
    for (final inp in todo) {
      done[inp] = await real.run(inp);
      if (!done[inp]!.ok) throw StateError('EPANET did not solve a site screenshot network');
    }
    return todo.isNotEmpty;
  }
}

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  final dir = Platform.environment['SITE_SHOTS'];
  // SITE_SHOTS_ONLY=friction-phone-en-light,report: only names that start with one of these
  // STORE_SHOTS=1: store screenshot sizes instead (iPhone 6.3 inch, iPad 13 inch, Android phone)
  final store = Platform.environment['STORE_SHOTS'] != null;
  final only = Platform.environment['SITE_SHOTS_ONLY']?.split(',');
  testWidgets('SITE-SHOT landing page screenshots', (tester) async {
    if (dir == null) return;
    Directory(dir).createSync(recursive: true);
    debugDisableShadows = false; // gerçek gölge; testin siyah çerçevesi değil
    late _Recorded engine;
    await tester.runAsync(() async {
      engine = _Recorded(await Epanet.instance());
      final fr = Platform.environment['FLUTTER_ROOT'] ?? 'C:/flutter';
      const roboto = ['assets/fonts/Roboto-Regular.ttf', 'assets/fonts/Roboto-Bold.ttf'];
      await _font('Roboto', roboto);
      // a style without a family asks for the platform's default one, which the test engine draws as
      // blocks: give it the app's font under every platform's default name
      for (final f in ['Segoe UI', 'Arial', '.AppleSystemUIFont', 'Helvetica', 'Ubuntu', 'Cantarell', 'DejaVu Sans', 'sans-serif']) {
        await _font(f, roboto);
      }
      // arrows and superscripts that Roboto lacks: a system font, when there is one
      final symbols = [
        'C:/Windows/Fonts/segoeui.ttf',
        '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
        '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
      ].where((f) => File(f).existsSync()).take(1).toList();
      if (symbols.isNotEmpty) await _font('SiteSymbols', symbols);
      await _font('MaterialIcons', ['$fr/bin/cache/artifacts/material_fonts/materialicons-regular.otf']);
    });
    Epanet.debugOverride = engine;
    addTearDown(() => Epanet.debugOverride = null);

    for (final lang in const ['tr', 'en']) {
      final tr = lang == 'tr';
      SharedPreferences.setMockInitialValues({});
      final s = Store();
      await tester.runAsync(s.load);

      Project sample(String id) {
        final d = samples.firstWhere((x) => x.id == id);
        final p = s.create(tr ? d.tr : d.en, module: d.module);
        d.apply(p, isTr: tr);
        return p;
      }

      final friction = sample('friction_booster');
      const FrictionView(show: 'v', stations: false, step: 10).store(friction);
      // the technical isometric: a riser with a tee branch
      final drawing = s.create(tr ? 'Kazan dairesi besleme' : 'Boiler room feed')
        ..flow = 32
        ..startSpec = PipeSpec('steel_sch40', 'DN80')
        ..els = [
          El('pipe', len: 6),
          El('fit', fit: 'gate', pn: 'PN16'),
          El('fit', fit: 'chk_swing', pn: 'PN16'),
          El('pipe', len: 4),
          El('elbow', kind: 'lr', to: '+z'),
          El('pipe', len: 5),
          El('tee', kind: 'run', to: '+y', spec: PipeSpec('steel_sch40', 'DN50'), draw: 9 / 3600, side: [
            El('pipe', len: 7.5),
            El('fit', fit: 'ball', pn: 'PN16'),
            El('pipe', len: 2),
          ]),
          El('pipe', len: 3.2),
          El('elbow', kind: 'lr', to: '+x'),
          El('pipe', len: 12),
        ];
      const FrictionView(style: 'technical').store(drawing);
      final net = sample('net-grid');
      final pump = s.create(tr ? 'Soğutma suyu pompası' : 'Cooling water pump', module: 'pump', ext: {
        'pump': (PumpDoc()
              ..sysMode = 'design'
              ..hs = 20
              ..sysQ = 1650 / 60000
              ..sysH = 46
              ..loadPump(builtinPumpById('cw2450')!))
            .toJson()
      });
      final single = s.create(tr ? 'Besleme borusu' : 'Feed pipe', module: 'single');
      final gas = s.create(tr ? 'Gaz kolonu' : 'Gas riser', module: 'gas');
      final channel = s.create(tr ? 'Drenaj kanalı' : 'Drainage channel', module: 'channel');
      final tank = s.create(tr ? 'Depo boşaltma' : 'Tank draining', module: 'tank');

      Widget page(String module, [String? id]) => moduleById(module).page(id);

      Future<void> shot(String name, Size size, double dpr, Brightness b, Widget Function() home,
          {Future<void> Function()? act, bool sheet = false}) async {
        if (only != null && !only.any(name.startsWith)) return;
        tester.view.physicalSize = size * dpr;
        tester.view.devicePixelRatio = dpr;
        final key = GlobalKey();
        final theme = buildTheme(b);
        Widget app() => RepaintBoundary(
              key: key,
              child: StoreScope(
                store: s,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  locale: Locale(lang),
                  supportedLocales: const [Locale('tr'), Locale('en')],
                  localizationsDelegates: GlobalMaterialLocalizations.delegates,
                  themeAnimationDuration: Duration.zero,
                  theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: 'Roboto', fontFamilyFallback: const ['SiteSymbols'])),
                  home: KeyedSubtree(key: UniqueKey(), child: home()),
                ),
              ),
            );
        await tester.pumpWidget(app());
        await tester.pumpAndSettle();
        if (act != null) {
          await act();
          await tester.pumpAndSettle();
          // a network run that was not recorded yet: solve it for real, then press Run again
          if (await tester.runAsync(engine.fill) ?? false) {
            await tester.pumpWidget(const SizedBox());
            await tester.pumpAndSettle();
            await tester.pumpWidget(app());
            await tester.pumpAndSettle();
            await act();
            await tester.pumpAndSettle();
          }
        }
        await tester.runAsync(() async {
          // sheet: only the drawing sheet of the report (drawing, material list, title block)
          final ro = sheet
              ? tester.renderObject<RenderRepaintBoundary>(find
                  .ancestor(
                      of: find.byWidgetPredicate((w) => '${w.runtimeType}' == '_DrawingSheet'),
                      matching: find.byType(RepaintBoundary))
                  .first)
              : key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await ro.toImage(pixelRatio: dpr);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
          img.dispose();
        });
      }

      Future<void> runNet() async {
        await tester.tap(find.byIcon(Icons.play_arrow).first);
      }

      // the results column scrolled to the advice list (the phone keeps its own layout)
      Future<void> showAdvice() async {
        final f = find.text(tr ? 'Öneriler' : 'Suggestions');
        if (f.evaluate().isEmpty) return;
        await Scrollable.ensureVisible(f.evaluate().first, alignment: 0.42);
      }

      final pages = <(String, Widget Function(), Future<void> Function()?)>[
        ('friction', () => page('friction', friction.id), showAdvice),
        ('network', () => page('network', net.id), runNet),
        ('pump', () => page('pump', pump.id), null),
        ('single', () => page('single', single.id), null),
        ('gas', () => page('gas', gas.id), null),
        ('channel', () => page('channel', channel.id), null),
        ('tank', () => page('tank', tank.id), null),
        ('convert', () => page('convert'), null),
        ('db', () => page('db'), null),
        ('report', () => ReportPage(friction.id), null),
      ];
      if (store) {
        const keep = {'friction', 'network', 'pump', 'gas', 'tank', 'report'};
        for (final (name, home, act) in [('home', () => const HomePage(), null), ...pages.where((p) => keep.contains(p.$1))]) {
          for (final (dev, size, dpr) in const [
            ('iphone', Size(402, 874), 3.0),
            ('ipad', Size(1032, 1376), 2.0),
            ('android', Size(432, 768), 2.5),
            ('tab7', Size(612, 1088), 2.0),
            ('tab10', Size(1280, 720), 2.0),
          ]) {
            await shot('$name-$dev-$lang', size, dpr, Brightness.light, home, act: act);
          }
        }
        continue;
      }
      // paper is white in both themes
      await shot('drawing-desk-$lang-light', const Size(1180, 1100), 2, Brightness.light, () => ReportPage(drawing.id), sheet: true);
      await shot('drawing-phone-$lang-light', const Size(390, 1400), 2, Brightness.light, () => ReportPage(drawing.id), sheet: true);
      for (final b in const [Brightness.light, Brightness.dark]) {
        final th = b == Brightness.dark ? 'dark' : 'light';
        for (final (name, home, act) in pages) {
          await shot('$name-desk-$lang-$th', const Size(1280, 800), 1.5, b, home, act: act);
          await shot('$name-phone-$lang-$th', const Size(390, 720), 2, b, home, act: act);
        }
      }
    }
    debugDisableShadows = true;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    tester.view.reset();
  }, timeout: const Timeout(Duration(minutes: 8)));
}
