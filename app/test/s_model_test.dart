// Lane S — proje yükü (p.ext['single']), mod geçişi, bağlantı K'ları ve dışa aktarma metinleri.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/modules/single/single_core.dart';
import 'package:walc/modules/single/single_model.dart';
import 'package:walc/modules/single/single_report.dart';
import 'package:walc/ui/common.dart';

void main() {
  test('S-M-01 payload survives a JSON round trip', () {
    final s = SingleState()
      ..mode = SingleUnknown.diameter
      ..method = FrictionMethod.hazenWilliams
      ..hwC = 130
      ..fittings = [FitEntry(id: 'std-sb', name: 'x', k: 0.3, qty: 3), FitEntry(name: 'süzgeç', k: 2.5, outlet: true)]
      ..entrance = 'rounded'
      ..exitLoss = true
      ..flowKind = 'mass'
      ..pMode = 'p12'
      ..p1Abs = 400000
      ..p2Abs = 150000
      ..units = {'L': 'ft'}
      ..last = {'dp': 12345};
    final back = SingleState.fromJson(jsonDecode(jsonEncode(s.toJson())));
    expect(jsonEncode(back.toJson()), jsonEncode(s.toJson()));
    expect(back.effectiveDp, 250000);
    expect(back.fittings[1].outlet, isTrue);
  });

  test('S-M-02 missing/garbage payload falls back to defaults', () {
    final s = SingleState.fromJson(null);
    expect(s.mode, SingleUnknown.pressureDrop);
    expect(computeSingle(s).ok, isTrue);
    final g = SingleState.fromJson({'mode': 'zzz', 'L': 'abc', 'fit': [7]});
    expect(g.mode, SingleUnknown.pressureDrop);
    expect(g.length, isNull);
    final o = computeSingle(g);
    expect(o.ok, isFalse);
    expect(o.missing, contains(SingleField.length));
  });

  test('S-M-03 switchMode keeps inputs and seeds the former unknown from its last result', () {
    final s = SingleState();
    final o = computeSingle(s);
    s.last['dp'] = o.main!.dpTotal;
    s.switchMode(SingleUnknown.flow);
    expect(s.dp, closeTo(o.main!.dpTotal, 1e-9));
    expect(s.q, 10 / 3600);
    final o2 = computeSingle(s);
    expect(o2.main!.flow, closeTo(10 / 3600, 1e-9));
  });

  test('S-M-04 database fitting K is resolved at the pipe bore (fT method)', () {
    final s = SingleState()..fittings = [FitEntry(id: 'std-sb', qty: 2)];
    final o = computeSingle(s);
    expect(o.ok, isTrue);
    expect(o.fittingK.single, greaterThan(0));
    expect(o.pipe!.sumK, closeTo(2 * o.fittingK.single, 1e-12));
  });

  test('S-M-05 diameter mode suggests the next catalogue size and its drop', () {
    final s = SingleState()
      ..mode = SingleUnknown.diameter
      ..dp = 50000;
    final o = computeSingle(s);
    expect(o.ok, isTrue);
    expect(o.suggested, isNotNull);
    expect(o.suggested!.idMm / 1000, greaterThanOrEqualTo(o.main!.diameter * (1 - 1e-9)));
    expect(o.suggestedResult!.dpTotal, lessThanOrEqualTo(50000 * (1 + 1e-9)));
  });

  test('S-M-06 text exports build in both languages without NaN', () {
    final p = Project(name: 'Hat 1', workspaceId: 'local', module: 'single');
    for (final t in const [T(true), T(false)]) {
      final s = SingleState()..p1Abs = 300000;
      final o = computeSingle(s);
      final txt = plainSummary(t, AppSettings(), p, s, o);
      expect(txt, isNot(contains('NaN')));
      expect(csvOf(t, AppSettings(), p, s, o).split('\n').length, greaterThan(20));
      final bad = SingleState()..q = null;
      expect(plainSummary(t, AppSettings(), p, bad, computeSingle(bad)), contains(t('debi', 'flow rate')));
    }
  });

  test('S-M-07 report/CSV/clipboard temperature line is in °C, not kelvin-shifted', () {
    final p = Project(name: 'Hat 1', workspaceId: 'local', module: 'single');
    final s = SingleState();
    final o = computeSingle(s);
    final en = inputRows(const T(false), AppSettings(), s).firstWhere((r) => r.$1 == 'Fluid').$2;
    expect(en, contains('20.0 °C'));
    final tr = inputRows(const T(true), AppSettings(), s).firstWhere((r) => r.$1 == 'Akışkan').$2;
    expect(tr, contains('20,0 °C'));
    for (final t in const [T(true), T(false)]) {
      final csv = csvOf(t, AppSettings(), p, s, o);
      final txt = plainSummary(t, AppSettings(), p, s, o);
      expect(csv, contains(t('20,0 °C', '20.0 °C')));
      expect(txt, contains(t('20,0 °C', '20.0 °C')));
      expect(csv, isNot(contains('-253')));
      expect(txt, isNot(contains('-253')));
    }
  });

  test('S-M-08 celsius/kelvin edge helpers', () {
    expect(celsiusToK(20), closeTo(293.15, 1e-12));
    expect(kToCelsius(celsiusToK(-40)), closeTo(-40, 1e-12));
  });
}
