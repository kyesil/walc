import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/advisor.dart';
import 'package:walc/core/friction_limits.dart';
import 'package:walc/core/pressure_ref.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/ui/xlsx_kit.dart';

Map<String, String> _unzip(List<int> bytes) {
  final a = ZipDecoder().decodeBytes(bytes);
  return {for (final f in a.files) if (f.isFile) f.name: utf8.decode(f.content)};
}

void main() {
  group('v3 ortak xlsx', () {
    test('zip holds a valid OOXML package; numbers as numbers, strings inline, header bold', () {
      final bytes = buildXlsx([
        const XlsxSheet('Noktalar', rows: [
          ['Q (m³/h)', 'H (m)', 'Not'],
          [10, 32.5, 'ilk'],
          [20.0, 1e-7, ' baş <&> "son" '],
          [double.nan, null, true],
        ]),
        const XlsxSheet('Özet', rows: [
          ['a'],
          [1]
        ], header: false),
      ]);
      expect(bytes.sublist(0, 2), [0x50, 0x4B]); // PK
      final files = _unzip(bytes);
      expect(files.keys, containsAll([
        '[Content_Types].xml',
        '_rels/.rels',
        'xl/workbook.xml',
        'xl/_rels/workbook.xml.rels',
        'xl/styles.xml',
        'xl/worksheets/sheet1.xml',
        'xl/worksheets/sheet2.xml',
      ]));
      expect(files['[Content_Types].xml'], contains('/xl/worksheets/sheet2.xml'));
      expect(files['xl/workbook.xml'], contains('<sheet name="Noktalar" sheetId="1" r:id="rId1"/>'));
      expect(files['xl/workbook.xml'], contains('<sheet name="Özet" sheetId="2" r:id="rId2"/>'));
      expect(files['xl/_rels/workbook.xml.rels'], contains('Target="styles.xml"'));
      expect(files['xl/styles.xml'], contains('<b/>'));

      final s1 = files['xl/worksheets/sheet1.xml']!;
      // başlık: kalın stil (s="1") ve metin hücresi
      expect(s1, contains('<c r="A1" s="1" t="inlineStr"><is><t>Q (m³/h)</t></is></c>'));
      expect(s1, contains('state="frozen"'));
      // sayılar sayı hücresi (t yok)
      expect(s1, contains('<c r="A2"><v>10</v></c>'));
      expect(s1, contains('<c r="B2"><v>32.5</v></c>'));
      expect(s1, contains('<c r="A3"><v>20</v></c>'));
      expect(s1, contains('<c r="B3"><v>1e-7</v></c>'));
      // metin kaçışları ve boşluk koruma
      expect(s1, contains('<t xml:space="preserve"> baş &lt;&amp;&gt; &quot;son&quot; </t>'));
      // NaN ve null boş; bool mantıksal
      expect(s1, isNot(contains('r="A4"')));
      expect(s1, isNot(contains('r="B4"')));
      expect(s1, contains('<c r="C4" t="b"><v>1</v></c>'));

      final s2 = files['xl/worksheets/sheet2.xml']!;
      expect(s2, isNot(contains('s="1"')));
      expect(s2, isNot(contains('frozen')));
      expect(s2, contains('<c r="A2"><v>1</v></c>'));
    });

    test('sheet names are sanitised, truncated to 31 and unique; column letters', () {
      expect(xlsxSheetNames(const [
        XlsxSheet('a/b:c', rows: []),
        XlsxSheet('A B C', rows: []),
        XlsxSheet('', rows: []),
        XlsxSheet('0123456789012345678901234567890123', rows: []),
        XlsxSheet('0123456789012345678901234567890123', rows: []),
      ]), [
        'a b c',
        'A B C (2)',
        'Sheet3',
        '0123456789012345678901234567890',
        '012345678901234567890123456 (2)',
      ]);
      expect(xlsxColumn(0), 'A');
      expect(xlsxColumn(25), 'Z');
      expect(xlsxColumn(26), 'AA');
      expect(xlsxColumn(701), 'ZZ');
      expect(xlsxColumn(702), 'AAA');
    });

    test('empty workbook still has one sheet', () {
      final files = _unzip(buildXlsx(const []));
      expect(files['xl/workbook.xml'], contains('name="Sheet1"'));
      expect(files.containsKey('xl/worksheets/sheet1.xml'), isTrue);
    });
  });

  group('v3 ortak pressure reference', () {
    test('gauge mode subtracts the local atmosphere, absolute mode is identity', () {
      final g = AppSettings();
      expect(g.gaugePressure, isTrue);
      expect(g.atmPa, 101325);
      expect(toDisplayPa(301325, g), 200000);
      expect(toAbsPa(200000, g), 301325);
      expect(pressureRefSuffix(g), '(g)');
      expect(pressureUnitLabel('bar', g), 'bar(g)');
      expect(pressureUnitLabel('psi', g), 'psig');
      expect(pressureRefWord(g, isTr: true), 'gösterge');
      expect(pressureRefWord(g, isTr: false), 'gauge');

      final hi = AppSettings()..atmPa = 85000; // yüksek rakım
      expect(toDisplayPa(185000, hi), 100000);
      expect(toAbsPa(toDisplayPa(123456, hi), hi), closeTo(123456, 1e-9));

      final a = AppSettings()..gaugePressure = false;
      expect(toDisplayPa(301325, a), 301325);
      expect(toAbsPa(5, a), 5);
      expect(pressureUnitLabel('kPa', a), 'kPa(a)');
      expect(pressureUnitLabel('psi', a), 'psia');
      expect(pressureRefWord(a, isTr: true), 'mutlak');
      expect(pressureRefNote(a, isTr: false), contains('101.325 kPa'));
      expect(pressureRefNote(g, isTr: true), contains('101,325 kPa'));
    });
  });

  group('v3 ortak friction limits from settings', () {
    test('defaults equal the old constants (waterBands, AdvisorLimits)', () {
      final s = AppSettings();
      for (final r in LineRole.values) {
        final b = waterBandFor(r, s);
        expect(b.min, waterBands[r]!.min, reason: r.name);
        expect(b.max, waterBands[r]!.max, reason: r.name);
        final v1 = velocityBandFor(r, 20e-6, s), v2 = velocityBand(r, 20e-6);
        expect(v1.min, closeTo(v2.min, 1e-12));
        expect(v1.max, closeTo(v2.max, 1e-12));
      }
      const d = AdvisorLimits();
      final l = advisorLimitsFor(s);
      expect([l.unitWarn, l.unitStrong, l.fittingShare, l.minorShare, l.hmShare, l.maxAdvice, l.band],
          [d.unitWarn, d.unitStrong, d.fittingShare, d.minorShare, d.hmShare, d.maxAdvice, d.band]);
      expect(s.friction.isDefault, isTrue);
    });

    test('user bands and thresholds flow through; viscous factor still applies', () {
      final s = AppSettings();
      s.friction.setBand('suction', 0.4, 1.2);
      s.friction.setBand('gravity', 2, 1); // geçersiz: yok sayılır
      s.friction.unitWarn = 3;
      s.friction.hmShare = 0.4;
      expect(s.friction.isDefault, isFalse);
      final b = waterBandFor(LineRole.suction, s);
      expect((b.min, b.max), (0.4, 1.2));
      expect(waterBandFor(LineRole.gravity, s).max, 2.0);
      final f = viscousFactor(10e-6); // 10 cSt
      final v = velocityBandFor(LineRole.suction, 10e-6, s);
      expect(v.min, closeTo(0.4 * f, 1e-12));
      expect(v.max, closeTo(1.2 * f, 1e-12));
      final l = advisorLimitsFor(s, band: v);
      expect(l.unitWarn, 3);
      expect(l.hmShare, 0.4);
      expect(l.band, same(v));
    });
  });

  group('v3 ortak settings JSON + reset', () {
    test('friction prefs round-trip; old JSON without them loads defaults; bad values fall back', () {
      final s = AppSettings();
      s.friction
        ..setBand('discharge', 0.8, 2.5)
        ..unitStrong = 12
        ..fittingShare = 0.2;
      final r = AppSettings.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
      expect(r.friction.band('discharge'), (0.8, 2.5));
      expect(r.friction.unitStrong, 12);
      expect(r.friction.fittingShare, 0.2);

      final old = AppSettings.fromJson({'system': 'imperial', 'gauge': false});
      expect(old.system, 'imperial');
      expect(old.friction.isDefault, isTrue);

      final bad = AppSettings.fromJson({
        'friction': {'sMin': 2, 'sMax': 1, 'dMin': -1, 'dMax': 3, 'unitWarn': 20, 'unitStrong': 5, 'hmShare': 7}
      });
      expect(bad.friction.band('suction'), FrictionPrefs.dSuction);
      expect(bad.friction.band('discharge'), FrictionPrefs.dDischarge);
      expect(bad.friction.unitWarn, FrictionPrefs.dUnitWarn);
      expect(bad.friction.unitStrong, FrictionPrefs.dUnitStrong);
      expect(bad.friction.hmShare, FrictionPrefs.dHmShare);
    });

    test('resetToDefaults restores everything, optionally keeping report identity', () {
      AppSettings dirty() => AppSettings()
        ..setSystem('imperial')
        ..units['flow'] = 'L/s'
        ..globalDecimals = 4
        ..decimals['pressure'] = 1
        ..gaugePressure = false
        ..atmPa = 90000
        ..vMin = 0.2
        ..vMax = 5
        ..resultScale = 1.4
        ..stdCondition = '0C_101325'
        ..report.company = 'Firma'
        ..report.author = 'Ad'
        ..report.logoB64 = 'AAAA'
        ..report.paper = 'Letter'
        ..report.fontScale = 1.2
        ..report.hidden = ['x']
        ..friction.unitWarn = 2;

      final def = jsonEncode(AppSettings().toJson());
      final a = dirty()..resetToDefaults(keepReportIdentity: false);
      expect(jsonEncode(a.toJson()), def);

      final b = dirty()..resetToDefaults();
      expect(b.report.company, 'Firma');
      expect(b.report.author, 'Ad');
      expect(b.report.logoB64, 'AAAA');
      expect(b.report.paper, 'A4');
      expect(b.report.fontScale, 1.0);
      expect(b.report.hidden, isEmpty);
      expect(b.system, 'metric');
      expect(b.unitFor('flow'), 'm3/h');
      expect(b.gaugePressure, isTrue);
      expect(b.atmPa, AppSettings.defaultAtmPa);
      expect(b.friction.isDefault, isTrue);
    });
  });
}
