// Friction lane (v4): fitting snapshots, symbols, friction units, per-mode units.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/fitting_snapshot.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/core/units.dart';
import 'package:walc/data/db/db.dart';
import 'package:walc/data/db/fitting_library.dart';
import 'package:walc/modules/single/single_core.dart';
import 'package:walc/modules/single/single_model.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/friction_units.dart';
import 'package:walc/ui/friction_widgets.dart';
import 'package:walc/ui/report_page.dart';

const _k = FittingRec(id: 'u-k', tr: 'Vanam', en: 'My valve', group: 'valve', k: 4.2, user: true);
const _k2 = FittingRec(
    id: 'u-2k', tr: 'İki K', en: 'Two K', group: 'elbow', method: '2K', k: 0,
    params: {'k1': 800, 'kinf': 0.25, 'dia': true}, user: true);
const _k3 = FittingRec(
    id: 'u-3k', tr: 'Üç K', en: 'Three K', group: 'tee', method: '3K', k: 0,
    params: {'k1': 500, 'ki': 0.3, 'kd': 4.0}, user: true);

Project _line(List<El> els) => Project(id: 'p', name: 'Hat')
  ..flow = 30
  ..els = els;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await UserDb.instance.load();
    await UserDb.instance.clear();
  });

  group('snapshot', () {
    test('snapshot K equals the library K for K / 2K / 3K', () {
      for (final f in [_k, _k2, _k3]) {
        for (final (d, re) in [(52.5, 12000.0), (154.1, 4e5), (26.6, null)]) {
          expect(snapshotK(snapshotOf(f)!, dMm: d, re: re), Db.fittingK(f, dMm: d, re: re),
              reason: '${f.id} $d $re');
        }
      }
      // Hooper 2K by hand: 800/12000 + 0.25·(1 + 25.4/52.5)
      expect(snapshotK(snapshotOf(_k2)!, dMm: 52.5, re: 12000),
          closeTo(800 / 12000 + 0.25 * (1 + 25.4 / 52.5), 1e-12));
    });

    test('built-in fittings get no snapshot; broken snapshots are rejected', () {
      expect(snapshotOf(Db.fittings().firstWhere((f) => !f.user)), isNull);
      for (final bad in [
        null,
        'x',
        {'id': 'a'},
        {'id': 'a', 'tr': 'A', 'k': -1},
        {'id': 'a', 'tr': 'A', 'k': double.nan},
        {'id': 'a', 'tr': 'A', 'k': 1, 'method': 'zzz'},
        {'id': 'a', 'tr': 'A', 'k': 1, 'method': '2K', 'params': {'k1': 1}},
      ]) {
        expect(cleanSnapshot(bad), isNull, reason: '$bad');
      }
    });

    test('state: same / changed / missing; editing only the symbol counts as changed', () async {
      await UserDb.instance.upsertFitting(_k);
      final s = snapshotOf(_k)!;
      expect(snapshotState(s), SnapState.same);
      expect(snapshotState(null), SnapState.none);
      await UserDb.instance.upsertFitting(FittingRec(
          id: 'u-k', tr: 'Vanam', en: 'My valve', group: 'valve', k: 4.2, symbol: 'ball', user: true));
      expect(snapshotState(s), SnapState.changed);
      await UserDb.instance.deleteFitting('u-k');
      expect(snapshotState(s), SnapState.missing);
    });

    test('friction: result does not move when the library entry is edited or deleted', () async {
      await UserDb.instance.upsertFitting(_k2);
      final p = _line([
        El('pipe', len: 40),
        El('custom', name: 'İki K', k: 1, rec: snapshotOf(_k2)),
        El('pipe', len: 10),
      ]);
      final hm = calculate(p).hTotal;
      final row = calculate(p).rows[1];
      expect(row.k, closeTo(Db.fittingK(_k2, dMm: row.dMm, re: row.re), 1e-9));
      await UserDb.instance.upsertFitting(const FittingRec(
          id: 'u-2k', tr: 'İki K', en: 'Two K', group: 'elbow', k: 99, user: true));
      final back = Project.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
      expect(calculate(back).hTotal, hm);
      await UserDb.instance.deleteFitting('u-2k');
      expect(calculate(back).hTotal, hm);
    });

    test('friction: old free loss without a snapshot is unchanged', () {
      final j = _line([El('pipe', len: 10), El('custom', name: 'x', k: 3)]).toJson();
      expect(jsonEncode(j), isNot(contains('"rec"')));
      final p = Project.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
      expect(calculate(p).rows[1].k, 3);
      // a damaged snapshot falls back to the stored K
      final bad = jsonDecode(jsonEncode(j)) as Map<String, dynamic>;
      ((bad['data'] as Map)['els'] as List)[1]['rec'] = {'id': 'q'};
      expect(calculate(Project.fromJson(bad)).rows[1].k, 3);
    });

    test('single: result does not move when the library entry is edited or deleted', () async {
      await UserDb.instance.upsertFitting(_k);
      final s = SingleState()..fittings = [FitEntry(id: 'u-k', name: 'My valve', k: 4.2, qty: 2)];
      expect(s.captureSnapshots(), isTrue);
      expect(s.captureSnapshots(), isFalse);
      final dp = computeSingle(s).main!.dpTotal;
      await UserDb.instance.upsertFitting(const FittingRec(
          id: 'u-k', tr: 'Vanam', en: 'My valve', group: 'valve', k: 50, user: true));
      final back = SingleState.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back.fittings.single.snap, isNotNull);
      expect(computeSingle(back).main!.dpTotal, dp);
      await UserDb.instance.deleteFitting('u-k');
      expect(computeSingle(back).main!.dpTotal, dp);
      expect(back.fittings.single.label(true), 'Vanam');
      // taking over the library definition does change it
      await UserDb.instance.upsertFitting(const FittingRec(
          id: 'u-k', tr: 'Vanam', en: 'My valve', group: 'valve', k: 50, user: true));
      back.fittings.single.setSnapshot(librarySnapshot('u-k')!, dM: back.d);
      expect(computeSingle(back).fittingK.single, 50);
    });
  });

  group('symbol', () {
    test('symbol survives JSON; unknown and missing ids fall back to the type', () {
      const f = FittingRec(
          id: 'u-s', tr: 'S', en: 'S', group: 'valve', k: 1, symbol: 'ball', user: true);
      expect(FittingRec.fromJson(jsonDecode(jsonEncode(f.toJson())) as Map<String, dynamic>)!.symbol, 'ball');
      expect(snapshotOf(f)!['sym'], 'ball');
      expect(fittingGlyphId('ball', 'other'), 'ball');
      expect(fittingGlyphId('nope', 'valve'), 'gate');
      expect(fittingGlyphId(null, 'check'), 'chk_swing');
      expect(fittingGlyphId(null, 'other'), isNull);
      expect(fittingGlyphId(genericSymbol, 'valve'), isNull);
    });
  });

  group('friction units', () {
    const t = T(false);
    AppSettings with_(Map<String, String> u) => AppSettings()..units.addAll(u);

    test('default settings show the stored values untouched', () {
      final p = _line([El('pipe', len: 12.5)])
        ..flow = 8.33
        ..flowUnit = 'l/s';
      final u = FrictionUnits.of(AppSettings(), p);
      expect(u.flowFromSettings, isFalse);
      expect(u.flowText(t, p.flow), '8.33 l/s');
      for (final q in ['length', 'head', 'elevation', 'diameter', 'velocity', 'pressure', 'power']) {
        expect(u.v(q, 12.345), 12.345);
        expect(u.back(q, 12.345), 12.345);
      }
      expect(u.pressureSym, 'bar(g)');
      expect(u.unitLoss, 'm/100 m');
    });

    test('known conversions', () {
      final kpa = FrictionUnits(with_({'pressure': 'kPa'}));
      expect(kpa.pressure(2.5), closeTo(250, 1e-9));
      expect(kpa.pressureSym, 'kPa(g)');
      final abs = FrictionUnits(with_({'pressure': 'kPa'})..gaugePressure = false);
      expect(abs.pressure(0), closeTo(101.325, 1e-9));
      expect(abs.pressureBack(101.325), closeTo(0, 1e-12));
      final us = FrictionUnits(AppSettings()..setSystem('imperial'));
      expect(us.v('length', 0.3048), closeTo(1, 1e-12));
      expect(us.v('head', 3.048), closeTo(10, 1e-12));
      expect(us.v('pressure', 1), closeTo(14.5037738, 1e-6));
      expect(us.unitLoss, 'ft/100 ft');
    });

    test('display → stored round trip for every unit on offer', () {
      for (final q in [
        'length', 'head', 'elevation', 'diameter', 'roughness', 'velocity', 'pressure', 'power',
        'temperature', 'density', 'kinvisc'
      ]) {
        for (final unit in quantities[q]!.units) {
          final u = FrictionUnits(with_({q: unit.id}));
          for (final x in [0.046, 1.0, 37.5, 998.2]) {
            expect(u.back(q, u.v(q, x)), closeTo(x, 1e-9 * x), reason: '$q ${unit.id}');
          }
        }
      }
      for (final unit in quantities['flow']!.units) {
        for (final own in flowUnits) {
          final p = _line([])..flowUnit = own;
          final u = FrictionUnits.of(with_({'flow': unit.id}), p);
          expect(u.flowFromSettings, isTrue);
          expect(u.flowBack(u.flow(30)), closeTo(30, 1e-9), reason: '$own → ${unit.id}');
        }
      }
    });

    test('settings units change the display only, never the stored project or the result', () {
      final p = _line([El('pipe', len: 40), El('custom', name: 'x', k: 2, dh: 1.5)])
        ..p1Bar = 1
        ..p2Bar = 3;
      final before = jsonEncode(p.toJson());
      final hm = calculate(p).hTotal;
      for (final s in [AppSettings(), with_({'pressure': 'psi', 'head': 'ft'}), AppSettings()..setSystem('imperial')]) {
        buildReportSheets(t, s, p, calculate(p), const []);
        stationHeader(t, settings: s);
      }
      expect(jsonEncode(p.toJson()), before);
      expect(calculate(p).hTotal, hm);
    });

    test('table headers: module defaults and imperial', () {
      expect(stationHeader(t, settings: AppSettings()).first, 'Position (m)');
      expect(stationHeader(t, settings: AppSettings()), contains('Pressure bar(g)'));
      final us = AppSettings()..setSystem('imperial');
      expect(stationHeader(t, settings: us).first, 'Position (ft)');
    });

    test('Excel summary: value and unit column agree', () {
      final p = _line([El('pipe', len: 40)]);
      final r = calculate(p);
      List<Object?> hm(AppSettings s) => buildReportSheets(t, s, p, r, const [])
          .expand((x) => x.rows)
          .firstWhere((row) => row.isNotEmpty && row.first == 'Required pump head (Hm)');
      expect(hm(AppSettings()).sublist(1), [r.hTotal, 'm']);
      final ft = hm(AppSettings()..setSystem('imperial'));
      expect(ft[1] as double, closeTo(r.hTotal / 0.3048, 1e-9));
      expect(ft[2], 'ft');
    });
  });

  group('single: per-mode units', () {
    test('each mode remembers its own; a first visit inherits the current ones', () {
      final s = SingleState()..units = {'L': 'ft'};
      s.switchMode(SingleUnknown.flow);
      expect(s.units, {'L': 'ft'}); // inherited
      s.units['L'] = 'km';
      s.units['dp'] = 'kPa';
      s.switchMode(SingleUnknown.pressureDrop);
      expect(s.units, {'L': 'ft'});
      final back = SingleState.fromJson(jsonDecode(jsonEncode(s.toJson())));
      back.switchMode(SingleUnknown.flow);
      expect(back.units, {'L': 'km', 'dp': 'kPa'});
      back.switchMode(SingleUnknown.diameter);
      expect(back.units, {'L': 'km', 'dp': 'kPa'});
      back.units['L'] = 'm';
      back.switchMode(SingleUnknown.flow);
      expect(back.units['L'], 'km');
    });

    test('old project without per-mode units loads as before', () {
      final j = (SingleState()..units = {'L': 'ft'}).toJson();
      expect(j.containsKey('um'), isFalse);
      final s = SingleState.fromJson(j);
      expect(s.units, {'L': 'ft'});
      expect(s.modeUnits, isEmpty);
      for (final bad in [3, 'x', {'q': 5}, {'zz': {'L': 'ft'}}]) {
        expect(SingleState.fromJson({...j, 'um': bad}).modeUnits, isEmpty);
      }
    });
  });

  test('single: velocity warning follows the limits from Settings', () {
    final s = SingleState();
    final v = computeSingle(s).main!.velocity;
    bool has(SingleWarning w, double lo, double hi) =>
        computeSingle(s, vMin: lo, vMax: hi).main!.warnings.contains(w);
    expect(has(SingleWarning.highVelocity, 0.1, v * 0.9), isTrue);
    expect(has(SingleWarning.highVelocity, 0.1, v * 1.1), isFalse);
    expect(has(SingleWarning.lowVelocity, v * 1.1, v * 2), isTrue);
    expect(has(SingleWarning.lowVelocity, v * 0.9, v * 2), isFalse);
  });

  test('old settings JSON with vMin / vMax still loads', () {
    final s = AppSettings.fromJson({'vMin': 0.3, 'vMax': 2.2});
    expect((s.vMin, s.vMax), (0.3, 2.2));
  });
}
