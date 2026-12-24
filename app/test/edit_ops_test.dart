// Eklenmiş elemanı değiştirme: boru çapı, ekipman cinsi, eleman türü ve düzenleme penceresi.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/edit_ops.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/data/store.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/editor_page.dart';

PipeSpec _dn(String s) => PipeSpec('steel_sch40', s);
Project _p(List<El> els) => Project(flow: 20, startSpec: _dn('DN50'), els: els);
List<String> _types(List<El> l) => [for (final e in l) e.type];

/// Her elemanın girişindeki boru ölçüsü.
List<String> _sizes(Project p) => [for (final r in calculate(p).rows) r.spec.size];

Future<Project> _open(WidgetTester tester, List<El> els, {Size size = const Size(1280, 1000)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final s = Store();
  await tester.runAsync(s.load);
  final p = s.create('Hat')
    ..flow = 20
    ..startSpec = _dn('DN50')
    ..els = els;
  s.touch(p);
  await tester.pumpWidget(StoreScope(
    store: s,
    child: MaterialApp(
      locale: const Locale('tr'),
      supportedLocales: const [Locale('tr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildTheme(Brightness.light),
      home: EditorPage(p.id),
    ),
  ));
  await tester.pumpAndSettle();
  return p;
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('setPipeSpec', () {
    test('ortadaki boru: iki uca redüksiyon, komşular kendi çapında, kayıp sayılır', () {
      final p = _p([El('pipe', len: 5), El('pipe', len: 10), El('fit', fit: 'gate')]);
      final before = calculate(p);
      expect(setPipeSpec(p, p.els[1].id, _dn('DN80')), 2);
      expect(_types(p.els), ['pipe', 'reducer', 'pipe', 'reducer', 'fit']);
      expect(_sizes(p), ['DN50', 'DN50', 'DN80', 'DN80', 'DN50']);
      final r = calculate(p);
      expect(r.rows[1].hf, greaterThan(0));
      expect(r.rows[3].hf, greaterThan(0));
      expect(r.rows[0].hf, before.rows[0].hf);
      expect(r.rows[4].hf, before.rows[2].hf);
      expect(r.hLoss, lessThan(before.hLoss));
      // eski çapa dönünce redüksiyonlar kalkar
      expect(setPipeSpec(p, p.els[2].id, _dn('DN50')), -2);
      expect(_types(p.els), ['pipe', 'pipe', 'fit']);
      expect(calculate(p).hLoss, closeTo(before.hLoss, 1e-12));
    });

    test('hattın ilk borusu hat başını değiştirir, son borudan sonra redüksiyon gerekmez', () {
      final p = _p([El('pipe', len: 5), El('elbow', kind: 'lr')]);
      expect(setPipeSpec(p, p.els[0].id, _dn('DN80')), 1);
      expect(p.startSpec.size, 'DN80');
      expect(_types(p.els), ['pipe', 'reducer', 'elbow']);
      final q = _p([El('fit', fit: 'gate'), El('pipe', len: 5)]);
      expect(setPipeSpec(q, q.els[1].id, _dn('DN80')), 1);
      expect(_types(q.els), ['fit', 'reducer', 'pipe']);
      expect(q.startSpec.size, 'DN50');
    });

    test('komşu redüksiyon yeniden kullanılır', () {
      final p = _p([
        El('pipe', len: 5),
        El('reducer', spec: _dn('DN80')),
        El('pipe', len: 5),
        El('reducer', spec: _dn('DN100')),
        El('pipe', len: 5),
      ]);
      expect(setPipeSpec(p, p.els[2].id, _dn('DN65')), 0);
      expect(_sizes(p), ['DN50', 'DN50', 'DN65', 'DN65', 'DN100']);
      expect(setPipeSpec(p, p.els[2].id, _dn('DN100')), -1);
      expect(_types(p.els), ['pipe', 'reducer', 'pipe', 'pipe']);
      expect(_sizes(p), ['DN50', 'DN50', 'DN100', 'DN100']);
      // art arda iki boru aynı çapa getirilince arada redüksiyon kalmaz
      final q = _p([El('pipe', len: 5), El('pipe', len: 5)]);
      setPipeSpec(q, q.els[0].id, _dn('DN80'));
      setPipeSpec(q, q.els[2].id, _dn('DN80'));
      expect(_types(q.els), ['pipe', 'pipe']);
      expect(q.startSpec.size, 'DN80');
    });

    test('kolun ilk borusu: te değişmez, redüksiyon kolun içine girer', () {
      final p = _p([
        El('pipe', len: 5),
        El('tee', kind: 'run', to: '+z', draw: 0.001, side: [El('pipe', len: 3), El('pipe', len: 4)]),
        El('pipe', len: 5),
      ]);
      setPipeSpec(p, p.els[1].side[0].id, _dn('DN25'));
      expect(_types(p.els), ['pipe', 'tee', 'pipe']);
      expect(_types(p.els[1].side), ['reducer', 'pipe', 'reducer', 'pipe']);
      expect(p.startSpec.size, 'DN50');
      expect(calculate(p).lines[1].endSpec.size, 'DN50');
    });

    test('aynı DN, başka malzeme: geçiş parçası girer; değişmeyen boruya dokunulmaz', () {
      final p = _p([El('pipe', len: 5), El('pipe', len: 5)]);
      expect(setPipeSpec(p, p.els[1].id, _dn('DN50')), 0);
      expect(setPipeSpec(p, p.els[1].id, PipeSpec('custom', '', customId: 60)), 1);
      expect(calculate(p).rows.last.dMm, 60);
    });
  });

  test('swapFit uyan ayarları korur', () {
    final e = El('fit', fit: 'gate', variant: 'OS&Y', pn: 'PN16', open: 50);
    swapFit(e, 'butterfly');
    expect((e.type, e.fit, e.open, e.pn, e.variant), ('fit', 'butterfly', 50, 'PN16', ''));
    swapFit(e, 'chk_swing');
    expect((e.open, e.pn), (100, 'PN16'));
    swapFit(e, 'exit');
    expect(e.pn, '');
  });

  test('tür değişince yön korunur, sonraki çap aynı kalır, geçersiz yön bulunur', () {
    final p = _p([
      El('pipe', len: 5),
      El('elbow', kind: 'lr', to: '+z'),
      El('pipe', len: 5),
      El('elbow', kind: 'lr', to: '+x'),
    ]);
    final e = p.els[1];
    convertEl(e, 'tee', series: 'steel_sch40', dir: const Vec3(1, 0, 0));
    expect((e.type, e.kind, e.to), ('tee', 'branch', '+z'));
    expect(lostTurns(calculate(p)), isEmpty);
    swapFit(e, 'gate');
    expect(lostTurns(calculate(p)), [p.els[3]]);
    // düz elemandan te: hat düz devam eder
    convertEl(e, 'tee', series: 'steel_sch40', dir: const Vec3(1, 0, 0));
    expect(e.kind, 'run');

    final q = _p([El('tee', kind: 'branch', to: '+z', spec: _dn('DN25')), El('pipe', len: 5)]);
    final out = calculate(q).rows[0].specOut;
    convertEl(q.els[0], 'elbow', series: 'steel_sch40', dir: const Vec3(1, 0, 0));
    expect(keepSizeAfter(q, q.els[0].id, out), isTrue);
    expect(_types(q.els), ['elbow', 'reducer', 'pipe']);
    expect(_sizes(q).last, 'DN25');
  });

  testWidgets('pencereden boru çapı değişir, geri alınır', (tester) async {
    final p = await _open(tester, [El('pipe', len: 5), El('pipe', len: 7), El('fit', fit: 'gate')]);
    await _tap(tester, find.textContaining('Boru · 7'));
    await _tap(tester, find.widgetWithText(ChoiceChip, 'DN80'));
    await _tap(tester, find.text('Kaydet'));
    expect(_types(p.els), ['pipe', 'reducer', 'pipe', 'reducer', 'fit']);
    expect(find.textContaining('2 redüksiyon eklendi'), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Geri al'));
    await tester.pumpAndSettle();
    expect(_types(p.els), ['pipe', 'pipe', 'fit']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('vana cinsi yerinde değişir, açıklık kalır (telefon)', (tester) async {
    final p = await _open(tester, [El('pipe', len: 5), El('fit', fit: 'gate', open: 50, pn: 'PN16'), El('pipe', len: 7)],
        size: const Size(390, 844));
    final id = p.els[1].id;
    await _tap(tester, find.text('Sürgülü vana'));
    await _tap(tester, find.byKey(const ValueKey('swap-kind')));
    expect(find.text('Dokun ve değiştir'), findsOneWidget);
    await _tap(tester, find.text('Kelebek vana').last);
    await _tap(tester, find.text('Kaydet'));
    expect((p.els[1].id, p.els[1].fit, p.els[1].open, p.els[1].pn), (id, 'butterfly', 50, 'PN16'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('dirsek vana olunca yönü bozulan dirsek için uyarır; kolu olan te sorar', (tester) async {
    final p = await _open(tester, [
      El('elbow', kind: 'lr', to: '+z'),
      El('pipe', len: 5),
      El('elbow', kind: 'lr', to: '+x', angle: 45),
      El('tee', kind: 'run', to: '+y', side: [El('pipe', len: 2)]),
    ]);
    await _tap(tester, find.text('90° dirsek'));
    await _tap(tester, find.byKey(const ValueKey('swap-type')));
    await _tap(tester, find.byKey(const ValueKey('swap-valve')));
    await _tap(tester, find.text('Küresel vana').last);
    await _tap(tester, find.text('Kaydet'));
    expect(p.els[0].fit, 'ball');
    expect(find.textContaining('artık hattı döndürmüyor'), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Yön seç'));
    await tester.pumpAndSettle();
    expect(find.text('Dönüş yönü'.toUpperCase()), findsOneWidget);
    await _tap(tester, find.text('Kaydet'));

    await _tap(tester, find.text('Te (düz geçiş)'));
    await _tap(tester, find.byKey(const ValueKey('swap-type')));
    await _tap(tester, find.byKey(const ValueKey('swap-elbow')));
    await _tap(tester, find.text('Kaydet'));
    expect(find.text('Te\'nin kolu silinsin mi?'), findsOneWidget);
    await _tap(tester, find.text('Vazgeç'));
    expect(p.els.last.side, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
