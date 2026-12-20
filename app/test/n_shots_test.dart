// Lane N — şebeke ekranlarının inceleme görüntüleri. Yalnız N_SHOTS=<klasör> tanımlıysa
// çalışır (aksi halde hiçbir şey yapmaz). Motor sahte değildir: Epanet.debugOverride ile
// sabit sonuç verilir; görüntüler düzen ve görsel incelemesi içindir.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/store.dart';
import 'package:walc/engine/epanet.dart';
import 'package:walc/modules/network/net_samples.dart';
import 'package:walc/modules/network/network_page.dart';
import 'package:walc/ui/common.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

class _Fake implements Epanet {
  @override
  Future<EpanetResult> run(String inp, {bool quality = false}) async {
    final nodes = <Map<String, Object?>>[];
    final links = <Map<String, Object?>>[];
    var sec = '';
    for (final raw in const LineSplitter().convert(inp)) {
      final line = raw.split(';').first.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('[')) {
        sec = line.toUpperCase();
        continue;
      }
      final tk = line.split(RegExp(r'\s+'));
      if (sec == '[JUNCTIONS]' || sec == '[RESERVOIRS]' || sec == '[TANKS]') {
        nodes.add({
          'id': tk[0],
          'type': sec == '[JUNCTIONS]' ? 'junction' : (sec == '[TANKS]' ? 'tank' : 'reservoir'),
          'elev': sec == '[RESERVOIRS]' ? 0.0 : double.parse(tk[1]),
        });
      } else if (sec == '[PIPES]' || sec == '[PUMPS]' || sec == '[VALVES]') {
        links.add({'id': tk[0], 'type': sec == '[PIPES]' ? 'pipe' : (sec == '[PUMPS]' ? 'pump' : tk[4].toLowerCase()), 'from': tk[1], 'to': tk[2]});
      }
    }
    return Epanet.parse(jsonEncode({
      'ok': true,
      'version': 20305,
      'flowUnits': 'LPS',
      'headloss': 'D-W',
      'pressureUnits': 'm',
      'times': [0],
      'nodes': [
        for (var i = 0; i < nodes.length; i++)
          {
            ...nodes[i],
            'head': [70.0 - i * 2.5],
            'pressure': [70.0 - i * 2.5 - (nodes[i]['elev'] as double)],
            'demand': [nodes[i]['type'] == 'junction' ? 2.0 : -5.0],
          }
      ],
      'links': [
        for (var i = 0; i < links.length; i++)
          {
            ...links[i],
            'flow': [i.isEven ? 4.0 + i : -(2.0 + i)],
            'velocity': [0.3 + i * 0.12],
            'status': [1],
            'frictionFactor': [0.021],
          }
      ],
      'balance': {'iterations': 4},
    }));
  }

  @override
  Future<int> version() async => 20305;
}

void main() {
  final dir = Platform.environment['N_SHOTS'];
  testWidgets('N-SHOT ekran görüntüleri', (tester) async {
    if (dir == null) return;
    Epanet.debugOverride = _Fake();
    addTearDown(() => Epanet.debugOverride = null);
    final fr = Platform.environment['FLUTTER_ROOT'] ?? 'C:/flutter';
    await tester.runAsync(() async {
      await _font('Roboto', ['assets/fonts/Roboto-Regular.ttf', 'assets/fonts/Roboto-Bold.ttf']);
      await _font('MaterialIcons', ['$fr/bin/cache/artifacts/material_fonts/materialicons-regular.otf']);
    });
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    await tester.runAsync(s.load);
    final grid = s.create('Mahalle şebekesi', module: 'network');
    netSamples.firstWhere((x) => x.id == 'net-grid').build().writeExt(grid.ext);
    final empty = s.create('Yeni şebeke', module: 'network');
    final pumped = s.create('Terfi hattı', module: 'network');
    netSamples.firstWhere((x) => x.id == 'net-pumped').build().writeExt(pumped.ext);

    Future<void> shot(String name, double w, double h, Brightness b, String id, Future<void> Function()? act,
        {String lang = 'tr'}) async {
      tester.view.physicalSize = Size(w, h);
      tester.view.devicePixelRatio = 1;
      final key = GlobalKey();
      final theme = buildTheme(b);
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: StoreScope(
          store: s,
          child: MaterialApp(
            locale: Locale(lang),
            supportedLocales: const [Locale('tr'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            themeAnimationDuration: Duration.zero,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: 'Roboto')),
            home: NetworkPage(key: UniqueKey(), projectId: id),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      if (act != null) await act();
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final ro = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await ro.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    Future<void> run() async {
      await tester.tap(find.byIcon(Icons.play_arrow).first);
      await tester.pumpAndSettle();
    }

    await shot('n_phone_empty', 390, 844, Brightness.light, empty.id, null);
    await shot('n_phone_run', 390, 844, Brightness.light, grid.id, run);
    await shot('n_phone_props_dark', 390, 844, Brightness.dark, pumped.id, () async {
      await tester.tap(find.byTooltip('Paneli aç'));
      await tester.pumpAndSettle();
    });
    await shot('n_wide_table', 1280, 860, Brightness.light, grid.id, () async {
      await run();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Borular'));
    });
    await shot('n_wide_charts_dark', 1280, 860, Brightness.dark, pumped.id, () async {
      await run();
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Charts'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Charts'));
    }, lang: 'en');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    tester.view.reset();
  });
}
