// Lane N — şebeke sayfası arayüz testleri (Epanet.debugOverride ile sahte motor).
// Gerçek EPANET 2.3 doğrulaması n_sim_test.dart'tadır; burada akış (çiz → hesapla →
// sonuç/tablo/grafik → kayıt) ve düzen (telefon / geniş, açık / koyu) sınanır.

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/store.dart';
import 'package:walc/engine/epanet.dart';
import 'package:walc/modules/network/net_canvas.dart';
import 'package:walc/modules/network/net_editor.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_results.dart';
import 'package:walc/modules/network/net_results_view.dart';
import 'package:walc/modules/network/net_run.dart';
import 'package:walc/modules/network/net_samples.dart';
import 'package:walc/modules/network/network_page.dart';
import 'package:walc/ui/common.dart';

Future<Store> _store() async {
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await s.load();
  return s;
}

Widget _app(Store store, Widget child, {String lang = 'tr', Brightness b = Brightness.light}) => StoreScope(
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

/// INP metnini okuyup her düğüm/bağlantı için düzenli sonuç üreten sahte motor.
/// Yükler düğüm sırasıyla azalır (renk ölçeği aralığı oluşsun), debi 1 L/s.
class _FakeEpanet implements Epanet {
  int runs = 0;
  String lastInp = '';

  @override
  Future<EpanetResult> run(String inp, {bool quality = false}) async {
    runs++;
    lastInp = inp;
    final nodes = <Map<String, Object?>>[];
    final links = <Map<String, Object?>>[];
    var sec = '';
    var periods = 1;
    for (final raw in const LineSplitter().convert(inp)) {
      final line = raw.split(';').first.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('[')) {
        sec = line.toUpperCase();
        continue;
      }
      final tk = line.split(RegExp(r'\s+'));
      switch (sec) {
        case '[JUNCTIONS]' || '[RESERVOIRS]' || '[TANKS]':
          final type = sec == '[JUNCTIONS]' ? 'junction' : (sec == '[TANKS]' ? 'tank' : 'reservoir');
          nodes.add({'id': tk[0], 'type': type, 'elev': type == 'reservoir' ? 0.0 : double.tryParse(tk[1]) ?? 0});
        case '[PIPES]' || '[PUMPS]' || '[VALVES]':
          final type = sec == '[PIPES]' ? 'pipe' : (sec == '[PUMPS]' ? 'pump' : tk[4].toLowerCase());
          links.add({'id': tk[0], 'type': type, 'from': tk[1], 'to': tk[2]});
        case '[TIMES]':
          if (tk.length >= 2 && tk[0].toUpperCase() == 'DURATION') {
            final h = int.tryParse(tk[1].split(':').first) ?? 0;
            if (h > 0) periods = h + 1;
          }
      }
    }
    List<double> s(double v) => List.filled(periods, v);
    final out = {
      'ok': true,
      'version': 20305,
      'errorCode': 0,
      'errors': [],
      'warnings': [],
      'flowUnits': 'LPS',
      'headloss': 'D-W',
      'pressureUnits': 'm',
      'times': [for (var i = 0; i < periods; i++) i * 3600],
      'nodes': [
        for (var i = 0; i < nodes.length; i++)
          {
            ...nodes[i],
            'head': [for (var k = 0; k < periods; k++) 60.0 - i - k * 0.1],
            'pressure': [for (var k = 0; k < periods; k++) 60.0 - i - k * 0.1 - (nodes[i]['elev'] as double)],
            'demand': s(nodes[i]['type'] == 'junction' ? 1.0 : -1.0),
            'deficit': s(0),
            'tankLevel': s(2),
            'tankVolume': s(10),
            'emitterFlow': s(0),
          },
      ],
      'links': [
        for (final l in links)
          {
            ...l,
            'length': 100,
            'diameter': 100,
            'flow': s(1),
            'velocity': s(0.13),
            'headloss': s(0.1),
            'status': s(1),
            'setting': s(0),
            'frictionFactor': s(0.02),
            'energy': s(0),
            'pumpEfficiency': s(75),
            'pumpState': s(3),
          },
      ],
      'balance': {'iterations': 3, 'ratio': 0.0, 'totalInflow': 1.0, 'totalOutflow': 1.0},
    };
    return Epanet.parse(jsonEncode(out));
  }

  @override
  Future<int> version() async => 20305;
}

Network _grid(int n) {
  final net = Network();
  String id(int i, int j) => 'J${i}_$j';
  for (var i = 0; i < n; i++) {
    for (var j = 0; j < n; j++) {
      net.nodes.add(NetNode(id: id(i, j), kind: NodeKind.junction, x: i * 50.0, y: j * 50.0, elev: 0));
    }
  }
  net.nodes.add(NetNode(id: 'R1', kind: NodeKind.reservoir, x: -50, y: 0, elev: 30));
  net.links.add(NetLink(id: 'P0', from: 'R1', to: id(0, 0), length: 50, diam: 0.3, rough: 1e-4));
  var k = 1;
  for (var i = 0; i < n; i++) {
    for (var j = 0; j < n; j++) {
      if (i + 1 < n) net.links.add(NetLink(id: 'P${k++}', from: id(i, j), to: id(i + 1, j), length: 50, diam: 0.1, rough: 1e-4));
      if (j + 1 < n) net.links.add(NetLink(id: 'P${k++}', from: id(i, j), to: id(i, j + 1), length: 50, diam: 0.1, rough: 1e-4));
    }
  }
  fitView(net);
  return net;
}

void main() {
  late _FakeEpanet fake;
  setUp(() {
    fake = _FakeEpanet();
    Epanet.debugOverride = fake;
  });
  tearDown(() => Epanet.debugOverride = null);

  group('N-PAGE', () {
    for (final lang in ['tr', 'en']) {
      testWidgets('N-PAGE-01 boş şebeke açılır, boş durum ve araç çubuğu ($lang)', (tester) async {
        await _size(tester, const Size(390, 844));
        final store = await _store();
        final p = store.create('Şebeke', module: 'network');
        await tester.pumpWidget(_app(store, NetworkPage(projectId: p.id), lang: lang));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(lang == 'tr' ? 'Şebeke boş' : 'The network is empty'), findsOneWidget);
        expect(find.byType(NetCanvas), findsOneWidget);
        expect(find.byTooltip(lang == 'tr' ? 'Boru çiz' : 'Draw pipe'), findsOneWidget);
        // boş ağda Hesapla devre dışı
        final run = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.play_arrow));
        expect(run.onPressed, isNull);
        expect(find.byTooltip(lang == 'tr' ? 'Hesapla' : 'Run'), findsOneWidget);
        expect(networkSummary(T(lang == 'tr'), p), '');
        await tester.pump(const Duration(seconds: 1));
      });
    }

    testWidgets('N-PAGE-02 telefonda çiz → hesapla → sonuçlar → kayıt', (tester) async {
      await _size(tester, const Size(390, 844));
      final store = await _store();
      final p = store.create('Çizim', module: 'network');
      await tester.pumpWidget(_app(store, NetworkPage(projectId: p.id)));
      await tester.pumpAndSettle();

      // rezervuar
      await tester.tap(find.byTooltip('Rezervuar'));
      await tester.pumpAndSettle();
      var c = tester.getCenter(find.byType(NetCanvas));
      await tester.tapAt(c + const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // boru: rezervuardan boş alana (yeni birleşim)
      await tester.tap(find.byTooltip('Boru çiz'));
      await tester.pumpAndSettle();
      c = tester.getCenter(find.byType(NetCanvas));
      await tester.tapAt(c + const Offset(-120, 0));
      await tester.pump();
      await tester.tapAt(c + const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // kayıt (500 ms gecikmeli)
      await tester.pump(const Duration(seconds: 1));
      var net = Network.fromExt(p.ext);
      expect(net.nodes.map((n) => n.kind).toList(), [NodeKind.reservoir, NodeKind.junction]);
      expect(net.links, hasLength(1));
      expect(net.links.single.from, net.nodes.first.id);
      expect(net.links.single.length, closeTo(60, 1e-6), reason: 'çizim uzunluğu: 240 px / 4 px/m');

      // geri al → boru gider, yinele → geri gelir
      await tester.tap(find.byTooltip('Geri al'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(Network.fromExt(p.ext).links, isEmpty);
      await tester.tap(find.byTooltip('Yinele'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(Network.fromExt(p.ext).links, hasLength(1));

      // hesapla (sahte motor)
      await tester.tap(find.byTooltip('Hesapla'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(fake.runs, 1);
      expect(fake.lastInp, contains('[PIPES]'));
      expect(find.text('Toplam talep'), findsOneWidget, reason: 'hesap sonrası panel Sonuçlar\'a geçer');
      expect(find.text('En düşük basınç'), findsOneWidget);

      net = Network.fromExt(p.ext);
      expect(networkSummary(const T(true), p), '2 düğüm · 1 boru');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('N-PAGE-03 geniş ekran: örnek, tablolar, satır↔çizim, grafikler (koyu, EN)', (tester) async {
      await _size(tester, const Size(1280, 900));
      final store = await _store();
      final p = store.create('PRV', module: 'network');
      netSamples.firstWhere((s) => s.id == 'net-prv').build().writeExt(p.ext);
      await tester.pumpWidget(_app(store, NetworkPage(projectId: p.id), lang: 'en', b: Brightness.dark));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Network settings'), findsOneWidget, reason: 'yan panel ≥700 px');

      await tester.tap(find.widgetWithText(FilledButton, 'Run'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('EPANET 2.3.5'), findsOneWidget);

      // borular tablosu
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Pipes'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Pipes'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Velocity'), findsWidgets);
      // sırala (hız sütunu) ve süz — sütun yan panelin dışında kalabilir: önce yatayda görünür kıl
      await tester.ensureVisible(find.textContaining('Velocity [').first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Velocity [').first);
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(NetTable), matching: find.byIcon(Icons.arrow_downward)), findsOneWidget,
          reason: 'sayısal sütun ilk dokunuşta azalan sıralanır');
      await tester.enterText(find.byType(TextField).first, 'P1');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // satıra dokun → çizimde seçilir (kimlik sütununa geri kaydır)
      await tester.ensureVisible(find.text('P1').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('P1').last);
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(NetCanvas));
      final ed = (state.widget as NetCanvas).ed;
      expect(ed.selLinks, {'P1'});

      // vanalar ve grafikler
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Valves'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Valves'));
      await tester.pumpAndSettle();
      expect(find.text('PRV'), findsWidgets);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Charts'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Charts'));
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp('hydraulic grade line profile', caseSensitive: false)), findsOneWidget);
      expect(tester.takeException(), isNull);

      // özellikler sekmesi: seçili boru
      await tester.tap(find.text('Properties'));
      await tester.pumpAndSettle();
      expect(find.text('Inner diameter'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('N-PAGE-04 EPS örneği: zaman çubuğu ve zaman serisi', (tester) async {
      await _size(tester, const Size(1100, 800));
      final store = await _store();
      final p = store.create('EPS', module: 'network');
      netSamples.firstWhere((s) => s.id == 'net-tank-eps').build().writeExt(p.ext);
      await tester.pumpWidget(_app(store, NetworkPage(projectId: p.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Hesapla'));
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsOneWidget);
      await tester.tap(find.byTooltip('Sonraki adım'));
      await tester.pumpAndSettle();
      expect(find.text('1:00'), findsWidgets);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Grafikler'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Grafikler'));
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp('zaman ser', caseSensitive: false)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('N-PAGE-05 hesap öncesi hata: motor çağrılmaz, hata gösterilir', (tester) async {
      await _size(tester, const Size(390, 844));
      final store = await _store();
      final p = store.create('Hatalı', module: 'network');
      final net = Network();
      net.nodes.add(NetNode(id: 'J1', kind: NodeKind.junction, x: 0, y: 0));
      net.nodes.add(NetNode(id: 'J2', kind: NodeKind.junction, x: 50, y: 0));
      net.links.add(NetLink(id: 'P1', from: 'J1', to: 'J2', length: 50, diam: 0.1, rough: 1e-4));
      net.writeExt(p.ext);
      await tester.pumpWidget(_app(store, NetworkPage(projectId: p.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hesapla'));
      await tester.pumpAndSettle();
      expect(fake.runs, 0, reason: 'kaynaksız ağ motorla çözülmez');
      expect(find.textContaining('Hesap yapılmadı'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('N-PAGE-06 salt okunur proje: düzenleme araçları gizli, hesap yapılabilir', (tester) async {
      await _size(tester, const Size(390, 844));
      final store = await _store();
      final p = store.create('RO', module: 'network');
      netSamples.first.build().writeExt(p.ext);
      p.workspaceId = 'baskasinin-alani'; // üyesi olunmayan alan → Store.canEdit false
      final before = jsonEncode(p.ext);
      await tester.pumpWidget(_app(store, NetworkPage(projectId: p.id)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Boru çiz'), findsNothing);
      expect(find.byTooltip('Geri al'), findsNothing);
      await tester.tap(find.byTooltip('Hesapla'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(fake.runs, 1);
      expect(jsonEncode(p.ext), before, reason: 'salt okunur projede kayıt yapılmaz');
    });

    test('N-PAGE-07 500+ borulu ağ: çizim süresi', () async {
      final net = _grid(17); // 289 düğüm, 545 boru
      expect(net.pipeCount, greaterThanOrEqualTo(500));
      final ed = NetEditor(net);
      await ed.solve();
      expect(ed.hasResults, isTrue, reason: 'renk ölçeği ve oklar da çizilsin');
      final cs = ColorScheme.fromSeed(seedColor: Colors.blue);
      final sw = Stopwatch()..start();
      const frames = 10;
      for (var i = 0; i < frames; i++) {
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec);
        NetPainter(ed, cs, interacting: i.isOdd).paint(canvas, const Size(1200, 800));
        rec.endRecording().dispose();
      }
      sw.stop();
      final perFrame = sw.elapsedMicroseconds / frames / 1000;
      // ignore: avoid_print
      print('N-PAGE-07 545 boru, ortalama çizim kaydı: ${perFrame.toStringAsFixed(2)} ms/kare');
      // Test makinesinde kayıt (rasterleştirme hariç) için cömert sınır; 60 fps bütçesi 16 ms.
      expect(perFrame, lessThan(50));
      ed.dispose();
    });

    test('N-PAGE-08 networkSummary sayıları', () async {
      final store = await _store();
      final p = store.create('S', module: 'network');
      netSamples.firstWhere((s) => s.id == 'net-pumped').build().writeExt(p.ext);
      final s = networkSummary(const T(false), p);
      expect(s, contains('nodes'));
      expect(s, contains('pump'));
    });

    test('N-PAGE-09 editör: kopyala/yapıştır, kutu seçimi, yol, iptal', () async {
      final ed = NetEditor(netSamples.firstWhere((s) => s.id == 'net-grid').build());
      final n0 = ed.net.nodes.length, l0 = ed.net.links.length;
      ed.selectRect(const Rect.fromLTRB(-1e6, -1e6, 1e6, 1e6));
      expect(ed.selNodes.length, n0);
      ed.copySelection();
      ed.paste(500, 0);
      expect(ed.net.nodes.length, 2 * n0);
      expect(ed.net.links.length, l0 + ed.selLinks.length);
      ed.undo();
      expect(ed.net.nodes.length, n0);
      final a = ed.net.nodes.first.id, b = ed.net.nodes.last.id;
      final path = ed.path(a, b);
      expect(path, isNotNull);
      expect(path!.$1.first, a);
      expect(path.$1.last, b);
      expect(path.$2.length, path.$1.length - 1);
      // iptal: sonuç yok sayılır
      final f = ed.solve(runner: (n) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return NetRun(n.copy(), const [], null, const [], null, '');
      });
      ed.cancelRun();
      await f;
      expect(ed.run, isNull);
      expect(ed.running, isFalse);
      ed.dispose();
    });

    test('N-PAGE-10 sahte sonuç NetResults ile okunur (tablolar boş değil)', () async {
      final net = netSamples.firstWhere((s) => s.id == 'net-pumped').build();
      final ed = NetEditor(net);
      await ed.solve();
      expect(ed.hasResults, isTrue);
      final r = ed.run!.results!;
      expect(r, isA<NetResults>());
      expect(r.pipeRows(0), isNotEmpty);
      expect(r.pumpRows(0), isNotEmpty);
      expect(ed.range(true), isNotNull);
      ed.dispose();
    });
  });
}
