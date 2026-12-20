import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_samples.dart';
import 'package:walc/modules/registry.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/home_page.dart';

// Not: registry tüm modül sayfalarını içe aktarır; başka kulvarların yarım kalmış dosyaları
// derlenmiyorsa bu dosya geçici olarak yüklenemez (lane F kodundan bağımsız).
void main() {
  group('registry', () {
    test('module ids unique, all briefed ids present, unknown falls back to friction', () {
      final ids = modules.map((m) => m.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final id in ['friction', 'single', 'gas', 'network', 'pump', 'channel', 'tank', 'convert', 'gasprops', 'db']) {
        expect(ids, contains(id));
      }
      expect(moduleById('xyz').id, 'friction');
      expect(projectModules.every((m) => m.hasProject), isTrue);
      expect(toolModules.map((m) => m.id), containsAll(['convert', 'gasprops', 'db']));
    });

    test('summaries do not throw on a fresh project', () {
      for (final m in projectModules) {
        final p = Project(module: m.id);
        expect(() => m.summary?.call(const T(true), p, AppSettings()), returnsNormally, reason: m.id);
      }
    });

    test('friction sample builds a valid line', () {
      final s = samples.firstWhere((s) => s.module == 'friction');
      final p = Project();
      s.apply(p);
      final r = calculate(p);
      expect(p.els, isNotEmpty);
      expect(r.hTotal.isFinite, isTrue);
      expect(r.hTotal, greaterThan(12)); // 12 m rise + p2 2 bar + losses
      expect(frictionSummary(const T(true), p), startsWith('Hm '));
    });

    test('sample ids unique, every sample targets a project module and has TR+EN texts', () {
      final ids = samples.map((s) => s.id).toList();
      expect(ids.toSet().length, ids.length);
      final projectIds = projectModules.map((m) => m.id).toSet();
      for (final s in samples) {
        expect(projectIds, contains(s.module), reason: s.id);
        expect(s.tr.trim(), isNotEmpty, reason: s.id);
        expect(s.en.trim(), isNotEmpty, reason: s.id);
        expect(s.descTr.trim(), isNotEmpty, reason: s.id);
        expect(s.descEn.trim(), isNotEmpty, reason: s.id);
      }
    });

    test('every network sample is registered and creates a non-empty network project', () {
      final reg = samples.where((s) => s.module == 'network').toList();
      expect(reg.map((s) => s.id).toList(), netSamples.map((s) => s.id).toList());
      expect(reg, isNotEmpty);
      for (final s in reg) {
        final p = Project();
        s.apply(p);
        expect(p.module, 'network', reason: s.id);
        expect(p.ext['network'], isA<Map>(), reason: s.id);
        expect((p.ext['network'] as Map), isNotEmpty, reason: s.id);
        final n = Network.fromExt(p.ext);
        expect(n.nodes, isNotEmpty, reason: s.id);
        expect(n.links, isNotEmpty, reason: s.id);
        // ext JSON-güvenli olmalı (kalıcılık + senkron)
        expect(() => jsonEncode(p.ext), returnsNormally, reason: s.id);
        final sum = moduleById(p.module).summary!(const T(true), p, AppSettings());
        expect(sum, isNotEmpty, reason: s.id);
        expect(sum, contains(' '), reason: s.id);
      }
    });

    test('network sample project survives a Project JSON round trip', () {
      final s = samples.firstWhere((s) => s.module == 'network');
      final p = Project(name: s.tr);
      s.apply(p);
      final q = Project.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
      expect(q.module, 'network');
      expect(Network.fromExt(q.ext).nodes.length, Network.fromExt(p.ext).nodes.length);
    });
  });


  for (final (w, h) in [(390.0, 844.0), (900.0, 1200.0), (1400.0, 900.0)]) {
    testWidgets('home at ${w.toInt()} px: projects of all modules, filter, tools', (tester) async {
      SharedPreferences.setMockInitialValues({
        'projects': jsonEncode([
          Project(name: 'Hat A').toJson(),
          Project(name: 'Pompa B', module: 'pump').toJson(),
          Project(name: 'Bilinmeyen C', module: 'future_module').toJson(),
        ]),
      });
      final store = Store();
      await store.load();
      tester.view.physicalSize = Size(w, h);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(StoreScope(
        store: store,
        child: MaterialApp(
          locale: const Locale('tr'),
          supportedLocales: const [Locale('tr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: buildTheme(Brightness.light),
          home: const HomePage(),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Hat A'), findsOneWidget);
      expect(find.text('Pompa B'), findsOneWidget);
      expect(find.text('Bilinmeyen C'), findsOneWidget);
      // modül filtresi
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Pompa'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Pompa'));
      await tester.pumpAndSettle();
      expect(find.text('Hat A'), findsNothing);
      expect(find.text('Pompa B'), findsOneWidget);
      if (w < 1100) {
        await tester.tap(find.text('Araçlar').last);
        await tester.pumpAndSettle();
      }
      expect(find.text('Birim çevirici'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
}
