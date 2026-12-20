import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/data/store.dart';
import 'package:walc/modules/convert/expr.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/export.dart';
import 'package:walc/ui/pdf_kit.dart';
import 'package:walc/ui/unit_field.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Project.ext', () {
    test('old saved data without ext loads with empty ext and friction module', () {
      final old = {
        'id': '11111111-2222-4333-8444-555555555555',
        'workspaceId': 'local',
        'name': 'Eski hat',
        'updatedAt': 1000,
        'data': {'flow': 12, 'flowUnit': 'L/s', 'els': [{'type': 'pipe', 'len': 3}]},
      };
      final p = Project.fromJson(old);
      expect(p.module, 'friction');
      expect(p.ext, isEmpty);
      expect(p.flow, 12);
      expect(p.els.single.len, 3);
    });

    test('ext round-trips through JSON and is a deep copy', () {
      final p = Project(name: 'Şebeke', module: 'network', ext: {
        'nodes': [
          {'id': 'J1', 'z': 12.5}
        ],
        'opt': {'hl': 'H-W'}
      });
      final j = jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>;
      expect(j['data']['ext']['opt']['hl'], 'H-W');
      final q = Project.fromJson(j);
      expect(q.module, 'network');
      expect(q.ext['nodes'][0]['z'], 12.5);
      final c = Project.fromJson(p.toJson());
      (c.ext['nodes'] as List).add({'id': 'J2'});
      (c.ext['opt'] as Map)['hl'] = 'D-W';
      expect((p.ext['nodes'] as List).length, 1, reason: 'copy must not alias original');
      expect(p.ext['opt']['hl'], 'H-W');
    });

    test('deepCopyJson ignores non-maps', () {
      expect(deepCopyJson(null), isEmpty);
      expect(deepCopyJson([1, 2]), isEmpty);
      expect(deepCopyJson({'a': 1}), {'a': 1});
    });
  });

  group('Store', () {
    test('create(module, ext), duplicate deep-copies, settings persist, old data loads', () async {
      SharedPreferences.setMockInitialValues({
        'projects': jsonEncode([
          {'id': 'a', 'name': 'Eski', 'data': {'flow': 5}},
          {'id': 'b', 'name': 'Bozuk', 'data': 'not-a-map'},
        ]),
      });
      final s = Store();
      await s.load();
      expect(s.byId('a')?.module, 'friction', reason: 'old record still loads');
      expect(s.byId('b'), isNull, reason: 'a broken record is skipped, not fatal');

      final src = {
        'q': [1, 2]
      };
      final p = s.create('Pompa 1', module: 'pump', ext: src);
      src['q']!.add(3);
      expect(p.module, 'pump');
      expect(p.ext['q'], [1, 2], reason: 'create deep-copies ext');
      final d = s.duplicate(p, '(kopya)');
      (d.ext['q'] as List).add(9);
      expect(p.ext['q'], [1, 2]);
      expect(d.module, 'pump');
      expect(s.create('Hat').module, 'friction');

      s.updateSettings((x) => x
        ..setSystem('imperial')
        ..units['flow'] = 'L/s'
        ..decimals['pressure'] = 1);
      s.rememberModule('convert');
      s.setPref('tool.x', {'a': 1});
      await s.persist();

      final s2 = Store();
      await s2.load();
      expect(s2.settings.system, 'imperial');
      expect(s2.settings.unitFor('flow'), 'L/s');
      expect(s2.settings.unitFor('pressure'), 'psi');
      expect(s2.settings.digitsFor('pressure'), 1);
      expect(s2.recentModules.first, 'convert');
      expect(s2.getPref('tool.x'), {'a': 1});
      expect(s2.byId(p.id)?.ext['q'], [1, 2]);
      expect(s2.byId(p.id)?.module, 'pump');
    });
  });

  group('AppSettings', () {
    test('defaults and JSON round trip', () {
      final s = AppSettings();
      expect(s.unitFor('flow'), 'm3/h');
      expect(s.unitFor('pressure'), 'bar');
      expect(s.unitFor('nope'), '');
      expect(s.gaugePressure, isTrue);
      expect(s.vMin, 0.5);
      expect(s.vMax, 3.0);
      expect(s.stdCondition, '15C_101325');
      s
        ..units['flow'] = 'm³/s' // symbol accepted, stored id returned
        ..globalDecimals = 4
        ..report.company = 'Ölçü Müh.'
        ..report.hidden = ['pump.curve'];
      final r = AppSettings.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
      expect(r.unitFor('flow'), 'm3/s');
      expect(r.digitsFor('velocity'), 4);
      expect(r.report.company, 'Ölçü Müh.');
      expect(r.report.shows('pump.curve'), isFalse);
      r.setSystem('imperial');
      expect(r.units, isEmpty);
      expect(r.unitFor('flow'), 'gpm');
      expect(AppSettings.fromJson({'units': {'flow': 'bogus'}}).unitFor('flow'), 'm3/h');
    });
  });

  group('expression evaluator (BC-012)', () {
    test('arithmetic, precedence, comma decimals, errors', () {
      expect(evalExpr('3*25.4'), closeTo(76.2, 1e-12));
      expect(evalExpr('3*25,4'), closeTo(76.2, 1e-12));
      expect(evalExpr('2+3*4'), 14);
      expect(evalExpr('(2+3)*4'), 20);
      expect(evalExpr('2^3^2'), 512);
      expect(evalExpr('-2^2'), -4);
      expect(evalExpr('10 ÷ 4'), 2.5);
      expect(evalExpr('6×7'), 42);
      expect(evalExpr('1,5e3'), 1500);
      expect(evalExpr('2*pi'), closeTo(6.283185307, 1e-9));
      expect(evalExpr(''), isNull);
      expect(evalExpr('2+'), isNull);
      expect(evalExpr('(1'), isNull);
      expect(evalExpr('abc'), isNull);
    });
  });

  group('export helpers', () {
    test('CSV quoting and file names', () {
      expect(toCsv([
        ['a', 'b;c'],
        ['1,5', 'x"y']
      ], sep: ';'), 'a;"b;c"\r\n1,5;"x""y"');
      expect(toCsv([
        ['1,5', 2]
      ]), '"1,5",2');
      expect(csvSeparator(const T(true)), ';');
      expect(safeFileName('Şantiye Ğüç hattı #2'), 'Santiye_Guc_hatti_2');
      expect(safeFileName('   '), 'walc');
    });

    test('fmtNum keeps small values readable', () {
      const t = T(false);
      expect(fmtNum(t, 1234.5678, 2), '1,234.57');
      expect(fmtNum(t, 0.000123, 2), '0.000123');
      expect(fmtNum(t, double.nan, 2), '–');
      expect(fmtNum(t, 0, 2), '0.00');
      expect(fmtNum(t, 1e-12, 2), contains('e-12'));
      expect(fmtNum(const T(true), 1.5, 1), '1,5');
      expect(fmtSi(t, AppSettings(), 'flow', 1 / 360), '10.000 m³/h');
      expect(fmtSi(t, AppSettings(), 'pressure', 2e5, unit: 'kPa', digits: 0), '200 kPa');
    });
  });

  group('pdf kit (AG-164, TB-075/076)', () {
    test('pdfSafe replaces glyphs missing from Roboto', () {
      expect(pdfSafe('A → B'), 'A › B');
      expect(pdfSafe('mH₂O · m³/h'), 'mH2O · m³/h');
      expect(pdfSafe('plain'), 'plain');
    });

    test('builds a multi-section report with selectable sections', () async {
      final settings = AppSettings()
        ..report.company = 'Örnek Mühendislik'
        ..report.author = 'Ç. Şahin';
      for (final tr in [true, false]) {
        final kit = await PdfKit.load(T(tr), settings: settings);
        final sections = [
          ReportSection(id: 'test.inputs', title: 'Girdiler', build: (k) => [k.kvTable([('Debi', '20 m³/h')])]),
          ReportSection(
              id: 'test.table',
              title: 'Tablo',
              build: (k) => [
                    k.dataTable(headers: ['#', 'Ad', 'Q → m³/h'], rows: [
                      for (var i = 0; i < 80; i++) ['$i', 'Düğüm $i', '${i * 1.5}']
                    ], numeric: {0, 2})
                  ]),
          ReportSection(id: 'test.warn', title: 'Uyarı', build: (k) => [k.warningBox(['Hız > 3 m/s'])]),
          ReportSection(id: 'test.off', title: 'Kapalı', defaultOn: false, build: (k) => [pw.Text('x')]),
        ];
        expect(defaultSectionIds(sections, settings), {'test.inputs', 'test.table', 'test.warn'});
        final bytes = await kit.build(
          title: 'Deneme raporu',
          project: 'Şantiye ağı',
          workspace: 'Ekip',
          sections: sections,
          summary: [kit.summaryBand([('Hm', '23,4 m'), ('Q', '20 m³/h')])],
        );
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        // font is subset to the glyphs used, so size is modest; embedded fonts still push it past 10 kB
        expect(bytes.length, greaterThan(10000));
      }
    });
  });
}
