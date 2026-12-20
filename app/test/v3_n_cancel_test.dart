// Ağ hesabının gerçekten iptali (entegrasyon): gerçek motorla (flutter test → Node
// çalıştırıcı, n_* / e_* testleriyle aynı). İptal edilen hesap "iptal" sonucuyla biter,
// Node süreci hesap süresinden çok önce kapanır ve sonraki hesap normal çalışır.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/engine/epanet.dart';
import 'package:walc/engine/epanet_node.dart';
import 'package:walc/modules/network/inp_reader.dart';
import 'package:walc/modules/network/net_editor.dart';
import 'package:walc/modules/network/net_run.dart';
import 'package:walc/modules/network/net_samples.dart';

import 'n_util.dart';

const long = Timeout(Duration(minutes: 3));

/// 12×12 ızgara, 1200 saatlik dakika adımlı EPS: iptal edilmezse birkaç saniye sürer.
String longInp({int hours = 1200}) {
  const n = 12;
  final b = StringBuffer()
    ..writeln('[TITLE]\ncancel test\n[OPTIONS]\n UNITS LPS\n HEADLOSS D-W')
    ..writeln('[TIMES]\n DURATION $hours:00\n HYDRAULIC TIMESTEP 0:01\n REPORT TIMESTEP 1:00\n PATTERN TIMESTEP 0:01')
    ..writeln('[JUNCTIONS]');
  for (var i = 0; i < n; i++) {
    for (var j = 0; j < n; j++) {
      b.writeln(' J${i}_$j 0 0.1 PAT');
    }
  }
  b.writeln('[RESERVOIRS]\n R1 50\n[PIPES]\n P0 R1 J0_0 50 300 0.1');
  var k = 1;
  for (var i = 0; i < n; i++) {
    for (var j = 0; j < n; j++) {
      if (i + 1 < n) b.writeln(' P${k++} J${i}_$j J${i + 1}_$j 50 100 0.1');
      if (j + 1 < n) b.writeln(' P${k++} J${i}_$j J${i}_${j + 1} 50 100 0.1');
    }
  }
  b.writeln('[PATTERNS]');
  final v = [for (var t = 0; t < 97; t++) 1 + 0.5 * math.sin(2 * math.pi * t / 97)];
  for (var s = 0; s < v.length; s += 8) {
    b.writeln(' PAT ${v.sublist(s, math.min(s + 8, v.length)).map((x) => x.toStringAsFixed(4)).join(' ')}');
  }
  b.writeln('[END]');
  return b.toString();
}

/// [cond] sağlanana dek bekler; geçen süreyi döner (zaman aşımında hata).
Future<Duration> waitFor(bool Function() cond, {Duration max = const Duration(seconds: 20)}) async {
  final sw = Stopwatch()..start();
  while (!cond()) {
    if (sw.elapsed > max) throw TimeoutException('condition not met', max);
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return sw.elapsed;
}

class _SlowFake implements Epanet {
  @override
  Future<EpanetResult> run(String inp, {bool quality = false}) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return Epanet.parse('{"ok":true,"version":20305,"times":[0],"nodes":[],"links":[]}');
  }

  @override
  Future<int> version() async => 20305;
}

void main() {
  setUp(() => Epanet.debugOverride = null);

  test('V3-N-CANCEL-01 engine: cancelled run ends as cancelled, process is killed, next run works', () async {
    final engine = await Epanet.instance();
    expect(engine, isA<EpanetCancellable>(), reason: 'desktop test backend = Node runner');
    expect(EpanetNodeRunner.debugLiveProcesses, 0);
    final inp = longInp();

    final token = EpanetCancelToken();
    final f = engine.runWithCancel(inp, cancel: token);
    // süreç gerçekten hesaptayken iptal et
    await waitFor(() => EpanetNodeRunner.debugLiveProcesses == 1);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final sw = Stopwatch()..start();
    token.cancel();
    await expectLater(f, throwsA(isA<EpanetCancelled>()));
    expect(sw.elapsedMilliseconds, lessThan(200), reason: 'iptal hemen döner');
    final killed = await waitFor(() => EpanetNodeRunner.debugLiveProcesses == 0);

    // sonraki hesap (aynı girdi, iptalsiz) çalışır ve süreç kendiliğinden biter
    final sw2 = Stopwatch()..start();
    final r = await engine.runWithCancel(inp, cancel: EpanetCancelToken());
    sw2.stop();
    expect(r.ok, isTrue, reason: r.errors.join('; '));
    expect(r.periods, 1201);
    expect(EpanetNodeRunner.debugLiveProcesses, 0);
    // kanıt: iptal edilen süreç, hesabın doğal süresinden çok önce kapandı
    expect(killed * 3, lessThan(sw2.elapsed),
        reason: 'süreç kapanışı ${killed.inMilliseconds} ms, tam hesap ${sw2.elapsedMilliseconds} ms');

    // iptal edilmiş belirteçle başlatılan hesap hiç süreç açmaz
    final pre = EpanetCancelToken()..cancel();
    await expectLater(engine.runWithCancel(inp, cancel: pre), throwsA(isA<EpanetCancelled>()));
    expect(EpanetNodeRunner.debugLiveProcesses, 0);
  }, timeout: long);

  test('V3-N-CANCEL-02 runNetwork / NetEditor.cancelRun: cancelled outcome, previous result kept, next run works',
      () async {
    final net = readInp(longInp(hours: 600)).net;

    // runNetwork: iptal sonucu
    final token = EpanetCancelToken();
    final f = runNetwork(net, cancel: token);
    await waitFor(() => EpanetNodeRunner.debugLiveProcesses == 1);
    token.cancel();
    final cancelled = await f;
    expect(cancelled.cancelled, isTrue);
    expect(cancelled.results, isNull);
    expect(cancelled.unavailable, isNull);
    await waitFor(() => EpanetNodeRunner.debugLiveProcesses == 0, max: const Duration(seconds: 3));

    // düzenleyici: önce kısa bir örnek çözülür, sonra uzun hesap iptal edilir
    final ed = NetEditor(netSamples.firstWhere((s) => s.id == 'net-grid').build());
    await ed.solve();
    final first = ed.run;
    expect(first?.results?.ok, isTrue);
    ed.net = net;
    final g = ed.solve();
    expect(ed.running, isTrue);
    await waitFor(() => EpanetNodeRunner.debugLiveProcesses == 1);
    ed.cancelRun();
    expect(ed.running, isFalse);
    expect(ed.runCancelled, isTrue);
    await g;
    expect(identical(ed.run, first), isTrue, reason: 'iptal önceki sonucu silmez');
    await waitFor(() => EpanetNodeRunner.debugLiveProcesses == 0, max: const Duration(seconds: 3));

    // sonraki hesap çalışır
    ed.net = netSamples.firstWhere((s) => s.id == 'net-pumped').build();
    await ed.solve();
    expect(ed.runCancelled, isFalse);
    final r = await mustRun(ed.run!);
    expect(r.results!.ok, isTrue);
    expect(r.results!.links.keys, contains(ed.net.links.first.id));
    ed.dispose();
  }, timeout: long);

  test('V3-N-CANCEL-03 engines without a real abort (test fakes) still honour the token', () async {
    final fake = _SlowFake();
    Epanet.debugOverride = fake;
    addTearDown(() => Epanet.debugOverride = null);
    final e = await Epanet.instance();
    final token = EpanetCancelToken();
    final f = e.runWithCancel('[END]', cancel: token);
    token.cancel();
    await expectLater(f, throwsA(isA<EpanetCancelled>()));
    final r = await e.runWithCancel('[END]', cancel: EpanetCancelToken());
    expect(r.ok, isTrue);
    expect((await e.runWithCancel('[END]')).ok, isTrue, reason: 'belirteçsiz çağrı = run');
  });
}
