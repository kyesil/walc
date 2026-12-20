import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/db/db.dart';
import 'package:walc/data/db/user_csv.dart';

int _n = 0;
String _id() => 'u-t${_n++}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _n = 0;
  });

  group('number parsing', () {
    test('accepts dot, decimal comma and mixed thousands forms', () {
      expect(parseLooseNumber('1.5'), 1.5);
      expect(parseLooseNumber('1,5'), 1.5);
      expect(parseLooseNumber(' 1 234,5 '), 1234.5);
      expect(parseLooseNumber('1.234,5'), 1234.5);
      expect(parseLooseNumber('1,234.5'), 1234.5);
      expect(parseLooseNumber('1,234,567.5'), 1234567.5);
      expect(parseLooseNumber('1.234.567,5'), 1234567.5);
      expect(parseLooseNumber('1e-3'), 0.001);
      expect(parseLooseNumber('-0,25'), -0.25);
      expect(parseLooseNumber(''), isNull);
      expect(parseLooseNumber('  '), isNull);
    });
    test('rejects ambiguous or non numeric text', () {
      for (final bad in ['1,234,567', '1.2.3', 'abc', '1,2,3.4', 'NaN', 'Infinity', '12 kg', '--1', '0x10', '12,34.5', '1.234,56,7']) {
        expect(() => parseLooseNumber(bad), throwsFormatException, reason: bad);
      }
    });
  });

  group('csv rows', () {
    test('detects ; , and TAB separators', () {
      expect(parseCsvRows('a;b;c\n1;2;3').sep, ';');
      expect(parseCsvRows('a,b,c\n1,2,3').sep, ',');
      expect(parseCsvRows('a\tb\tc\n1\t2\t3').sep, '\t');
    });
    test('quotes, doubled quotes, multi-line cells and line numbers', () {
      final r = parseCsvRows('﻿a;b\r\n"x;y";"he said ""hi"""\r\n\r\n"multi\nline";z\r\nlast;1');
      expect(r.closed, isTrue);
      expect(r.rows.length, 4);
      expect(r.rows[1].cells, ['x;y', 'he said "hi"']);
      expect(r.rows[2].line, 4);
      expect(r.rows[2].cells, ['multi\nline', 'z']);
      expect(r.rows[3].line, 6);
    });
    test('unclosed quote is reported', () {
      expect(parseCsvRows('a;b\n"oops;1').closed, isFalse);
      final p = parseFluidsCsv('name_tr;temp_c;density_kg_m3;viscosity_mpa_s\n"oops;1;2;3', newId: _id);
      expect(p.records, isEmpty);
      expect(p.errors.single.line, 0);
    });
    test('Windows-1254 bytes decode to Turkish letters, UTF-8 BOM is dropped', () {
      // "Şişe ığğ" in cp1254
      final b = [0xDE, 0x69, 0xFE, 0x65, 0x20, 0xFD, 0xF0, 0xF0];
      expect(decodeCsvBytes(b), 'Şişe ığğ');
      expect(decodeCsvBytes([0xEF, 0xBB, 0xBF, 0x41, 0xC5, 0x9E]), 'AŞ');
    });
  });

  group('fluids csv', () {
    const head = 'name_tr;name_en;group;temp_c;density_kg_m3;viscosity_mpa_s;vapour_pressure_kpa';

    test('semicolon + decimal comma file; mPa.s and kPa are converted to SI', () {
      final p = parseFluidsCsv('$head\nHidrolik yağ;Hydraulic oil;oil;20;870;45,5;0,001\n', newId: _id);
      expect(p.issues, isEmpty);
      final f = p.records.single;
      expect(f.tr, 'Hidrolik yağ');
      expect(f.en, 'Hydraulic oil');
      expect(f.group, 'oil');
      expect(f.mu, closeTo(0.0455, 1e-12));
      expect(f.pvPa, closeTo(1.0, 1e-9));
      expect(f.user, isTrue);
      expect(f.id, 'u-t0');
    });

    test('rows of one fluid (same name, then same id) become a temperature series', () {
      final p = parseFluidsCsv(
          'id,name_tr,temp_c,density_kg_m3,viscosity_mpa_s\n'
          'my-oil,Yağ,40,858,21.2\n'
          'my-oil,,20,870,45.5\n'
          ',Su-glikol,20,1030,2.5\n'
          ',su-GLİKOL,60,1010,0.9\n',
          newId: _id);
      expect(p.issues, isEmpty);
      expect(p.records.length, 2);
      final oil = p.records.first;
      expect(oil.id, 'my-oil');
      expect(oil.points.map((e) => e.tempC), [20, 40]);
      expect(oil.hasSeries, isTrue);
      expect(oil.at(30).mu, inInclusiveRange(0.0212, 0.0455));
      expect(p.records.last.points.length, 2);
    });

    test('bad cells reject the whole fluid with line + column; others still import', () {
      final p = parseFluidsCsv(
          '$head\n'
          'Good;;;20;900;10;\n'
          'Bad;;;20;900;10;\n'
          'Bad;;;40;abc;8;\n'
          'Gram;;;20;0,9;1;\n'
          'Pa;;;20;900;0,0001;\n',
          newId: _id);
      expect(p.records.map((e) => e.tr), ['Good']);
      expect(p.rejected, ['Bad', 'Gram', 'Pa']);
      final e = p.errors.toList();
      expect(e.length, 3);
      expect(e[0].line, 4);
      expect(e[0].column, 'density_kg_m3');
      expect(e[0].en, contains('not a number'));
      expect(e[1].line, 5);
      expect(e[1].en, contains('g/cm'));
      expect(e[2].line, 6);
      expect(e[2].en, contains('Pa'));
      expect(e[2].describe(true), startsWith('Satır 6 · viscosity_mpa_s'));
    });

    test('missing required column is a file level error', () {
      final p = parseFluidsCsv('name_tr;temp_c;density_kg_m3\nA;20;900\n', newId: _id);
      expect(p.records, isEmpty);
      expect(p.errors.single.column, 'viscosity_mpa_s');
      expect(p.errors.single.line, 1);
    });

    test('unknown columns warn, aliases and Turkish headers work', () {
      final p = parseFluidsCsv('Ad;Sıcaklık;Yoğunluk;Viskozite;Renk\nTest;20;1000;1;mavi\n', newId: _id);
      expect(p.records.single.rho, 1000);
      expect(p.errors, isEmpty);
      expect(p.warnings.single.column, 'Renk');
    });

    test('comma separated file with unquoted decimal comma is caught, not misread', () {
      final p = parseFluidsCsv('name_tr,temp_c,density_kg_m3,viscosity_mpa_s\nA,20,900,1,5\n', newId: _id);
      expect(p.records, isEmpty);
      expect(p.errors.single.line, 2);
      expect(p.errors.single.en, contains('cells'));
      final q = parseFluidsCsv('name_tr,temp_c,density_kg_m3,viscosity_mpa_s\nA,20,900,"1,5"\n', newId: _id);
      expect(q.records.single.mu, closeTo(0.0015, 1e-12));
    });

    test('decimal comma shifting into empty optional columns is caught (comma file)', () {
      final full = csvHeaders(CsvKind.fluids).join(',');
      // the user meant viscosity 45,5; the overflow cell is empty
      final p = parseFluidsCsv('$full\n,Oil,,oil,20,870,45,5,,\n', newId: _id);
      expect(p.records, isEmpty);
      expect(p.errors.single.line, 2);
      expect(p.errors.single.en, contains('decimal comma'));
      // a short row in a comma file is also refused (a shift could hide in it)
      final s = parseFluidsCsv('$full\n,Oil,,oil,20,870,45\n', newId: _id);
      expect(s.records, isEmpty);
      expect(s.errors.single.line, 2);
      // the same rows with the shift quoted, and full width, import correctly
      final ok = parseFluidsCsv('$full\n,Oil,,oil,20,870,"45,5",,\n', newId: _id);
      expect(ok.issues, isEmpty);
      expect(ok.records.single.mu, closeTo(0.0455, 1e-12));
      expect(ok.records.single.pvPa, isNull);
      // ";" files may still have short rows and trailing empty extra cells
      final semi = csvHeaders(CsvKind.fluids).join(';');
      final t = parseFluidsCsv('$semi\n;Oil;;oil;20;870;45,5\n;Su;;water;20;998;1;;;;\n', newId: _id);
      expect(t.issues, isEmpty);
      expect(t.records.first.mu, closeTo(0.0455, 1e-12));
      expect(t.records.length, 2);
    });

    test('duplicate temperature, built-in id, bad id, blank name', () {
      final p = parseFluidsCsv(
          'id,name_tr,temp_c,density_kg_m3,viscosity_mpa_s\n'
          'a,Dup,20,900,1\n'
          'a,,20,901,1\n'
          'water,Mine,20,900,1\n'
          'bad id!,X,20,900,1\n'
          ',,20,900,1\n',
          newId: _id);
      expect(p.records, isEmpty);
      expect(p.errors.map((e) => e.line).toSet(), {3, 4, 5, 6});
      expect(p.errors.firstWhere((e) => e.line == 4).en, contains('built-in'));
    });

    test('blank id re-uses the id of an existing user fluid with the same name', () {
      const old = FluidRec(
          id: 'u-old', tr: 'Yağ', en: 'Oil', group: 'oil', tempC: 20, rho: 900, mu: 0.01, user: true);
      final p = parseFluidsCsv(
          'name_tr,temp_c,density_kg_m3,viscosity_mpa_s\nyağ,20,880,12\n',
          existing: [old], newId: _id);
      expect(p.records.single.id, 'u-old');
      expect(p.records.single.rho, 880);
    });

    test('export then import is lossless (both dialects)', () {
      final src = [
        const FluidRec(
            id: 'u-a',
            tr: 'Özel yağ',
            en: 'Special "oil"',
            group: 'oil',
            tempC: 20,
            rho: 870.5,
            mu: 0.0455,
            pvPa: 12.5,
            user: true,
            formula: 'test; note',
            points: [FluidPoint(20, 870.5, 0.0455, 12.5), FluidPoint(60, 845.2, 0.0123456, null)]),
        const FluidRec(
            id: 'u-b', tr: 'Tek', en: 'Tek', group: 'user', tempC: 25, rho: 1000, mu: 0.001, user: true),
      ];
      for (final d in [(',', false), (';', true)]) {
        final text = fluidsToCsv(src, sep: d.$1, decimalComma: d.$2);
        final p = parseFluidsCsv(text, newId: _id);
        expect(p.issues, isEmpty, reason: text);
        expect(p.records.length, 2);
        final a = p.records.first;
        expect(a.id, 'u-a');
        expect(a.en, 'Special "oil"');
        expect(a.formula, 'test; note');
        expect(a.points.length, 2);
        expect(a.points[1].mu, closeTo(0.0123456, 1e-12));
        expect(a.points[0].pvPa, closeTo(12.5, 1e-9));
        expect(a.points[1].pvPa, isNull);
        expect(p.records.last.tempC, 25);
      }
    });

    test('template imports cleanly', () {
      for (final d in [(',', false), (';', true)]) {
        final p = parseFluidsCsv(csvTemplate(CsvKind.fluids, sep: d.$1, decimalComma: d.$2), newId: _id);
        expect(p.issues, isEmpty);
        expect(p.records.single.points.length, 2);
      }
    });
  });

  group('pipes csv', () {
    const head =
        'material_tr;group;schedule;roughness_mm;nominal;dn_mm;id_mm;od_mm;wall_mm;weight_kg_m';

    test('materials with size rows; od + wall give the inner diameter', () {
      final p = parsePipesCsv(
          '$head\n'
          'PE100;plastic;SDR17;0,007;63 mm;;;63;3,8;\n'
          'PE100;plastic;SDR17;0,007;75 mm;;;75;4,5;1,2\n'
          'Çelik özel;steel;;0,05;2";50;52,5;60,3;3,9;\n',
          newId: _id);
      expect(p.issues, isEmpty);
      expect(p.records.length, 2);
      final pe = p.records.first;
      expect(pe.material.roughMm, 0.007);
      expect(pe.material.sizeCount, 2);
      expect(pe.sizes.map((s) => s.idMm), [closeTo(55.4, 1e-9), closeTo(66, 1e-9)]);
      expect(pe.sizes.every((s) => s.materialId == pe.material.id), isTrue);
      expect(p.records.last.sizes.single.dnMm, 50);
    });

    test('later rows may omit the material fields; conflicts are errors', () {
      final ok = parsePipesCsv(
          'material_id,material_tr,roughness_mm,nominal,id_mm\n'
          'm1,Boru,0.01,A,10\nm1,,,B,20\n',
          newId: _id);
      expect(ok.issues, isEmpty);
      expect(ok.records.single.sizes.length, 2);
      final bad = parsePipesCsv(
          'material_id,material_tr,roughness_mm,nominal,id_mm\n'
          'm1,Boru,0.01,A,10\nm1,,0.02,B,20\n',
          newId: _id);
      expect(bad.records, isEmpty);
      expect(bad.errors.single.line, 3);
      expect(bad.errors.single.column, 'roughness_mm');
    });

    test('later row without id and with blank schedule joins the one material of that name', () {
      final p = parsePipesCsv(
          'material_tr;schedule;roughness_mm;nominal;id_mm\n'
          'PE;PN10;0,007;63;51,4\n'
          'PE;;0,007;75;61,4\n'
          'PE;;;90;73,6\n',
          newId: _id);
      expect(p.errors, isEmpty);
      expect(p.records.length, 1);
      final r = p.records.single;
      expect(r.material.schedule, 'PN10');
      expect(r.material.roughMm, 0.007);
      expect(r.sizes.map((e) => e.nominal), ['63', '75', '90']);
      // one warning per material says where the schedule came from
      expect(p.warnings.single.line, 3);
      expect(p.warnings.single.column, 'schedule');
      // an existing user material with the same name and schedule is updated
      final old = PipeMaterial.fromJson({'id': 'u-pe', 'tr': 'PE', 'schedule': 'PN10', 'roughMm': 0.01})!;
      final q = parsePipesCsv('material_tr;schedule;roughness_mm;nominal;id_mm\n'
          'PE;PN10;0,007;63;51,4\nPE;;;75;61,4\n',
          existing: [old], newId: _id);
      expect(q.records.single.material.id, 'u-pe');
      expect(q.records.single.sizes.length, 2);
    });

    test('blank schedule with several same-named materials is ambiguous and rejects them', () {
      final p = parsePipesCsv(
          'material_tr;schedule;roughness_mm;nominal;id_mm\n'
          'PE;PN10;0,007;63;51,4\n'
          'PE;PN16;0,007;63;48,8\n'
          'PE;;0,007;75;61,4\n'
          'PP;;0,007;20;16\n',
          newId: _id);
      expect(p.records.map((e) => e.material.tr), ['PP']);
      expect(p.errors.single.line, 4);
      expect(p.errors.single.column, 'schedule');
      expect(p.rejected, ['PE', 'PE']);
      // a schedule-less material first, then a scheduled one: still two materials
      final q = parsePipesCsv(
          'material_tr;schedule;roughness_mm;nominal;id_mm\n'
          'PE;;0,007;63;51,4\n'
          'PE;PN10;0,007;75;61,4\n',
          newId: _id);
      expect(q.issues, isEmpty);
      expect(q.records.map((e) => e.material.schedule), ['', 'PN10']);
    });

    test('invalid size row rejects the whole material and says why', () {
      final p = parsePipesCsv(
          '$head\n'
          'Ok;steel;;0.05;A;;10;;;\n'
          'Zayıf;steel;;0.05;A;;10;;;\n'
          'Zayıf;steel;;0.05;B;;;20;12;\n'
          'Zayıf;steel;;0.05;A;;30;;;\n'
          'Zayıf;steel;;0.05;;;40;;;\n',
          newId: _id);
      expect(p.records.map((e) => e.material.tr), ['Ok']);
      expect(p.rejected, ['Zayıf']);
      final lines = p.errors.map((e) => e.line).toList();
      expect(lines, [4, 5, 6]);
      expect(p.errors.toList()[0].en, contains('half'));
      expect(p.errors.toList()[1].en, contains('twice'));
      expect(p.errors.toList()[2].column, 'nominal');
    });

    test('negative roughness, odd DN, inner >= outer, missing inner diameter', () {
      final p = parsePipesCsv(
          '$head\n'
          'N1;steel;;-1;A;;10;;;\n'
          'N2;steel;;0.1;A;5,5;10;;;\n'
          'N3;steel;;0.1;A;;10;9;;\n'
          'N4;steel;;0.1;A;;;;;\n',
          newId: _id);
      expect(p.records, isEmpty);
      expect(p.errors.length, 4);
      expect(p.errors.map((e) => e.column), ['roughness_mm', 'dn_mm', 'od_mm', 'id_mm']);
    });

    test('inconsistent id/od/wall warns but imports with id_mm', () {
      final p = parsePipesCsv('$head\nW;steel;;0.1;A;;50;60;2;\n', newId: _id);
      expect(p.records.single.sizes.single.idMm, 50);
      expect(p.warnings.single.column, 'id_mm');
    });

    test('material without sizes is allowed (nominal columns may be absent)', () {
      final p = parsePipesCsv('material_tr,roughness_mm\nBoş,0.2\n', newId: _id);
      expect(p.issues, isEmpty);
      expect(p.records.single.sizes, isEmpty);
      final q = parsePipesCsv('material_tr,roughness_mm,nominal\nBoş,0.2,A\n', newId: _id);
      expect(q.records, isEmpty);
      expect(q.errors.single.line, 1);
    });

    test('built-in id and same name+schedule update path', () {
      final bi = parsePipesCsv(
          'material_id,material_tr,roughness_mm\nsteel-ansi-sch-40,X,0.05\n',
          newId: _id);
      expect(bi.records, isEmpty);
      expect(bi.errors.single.en, contains('built-in'));
      final old = PipeMaterial.fromJson({
        'id': 'u-pe', 'tr': 'PE100', 'roughMm': 0.01, 'schedule': 'SDR17',
      })!;
      final p = parsePipesCsv('material_tr;schedule;roughness_mm\npe100;sdr17;0,02\n',
          existing: [old], newId: _id);
      expect(p.records.single.material.id, 'u-pe');
      expect(p.records.single.material.roughMm, 0.02);
    });

    test('export then import round trip; template imports cleanly', () {
      final m = PipeMaterial.fromJson({
        'id': 'u-m', 'tr': 'Boru "A"', 'en': 'Pipe A', 'group': 'plastic',
        'schedule': 'PN10', 'roughMm': 0.0071, 'standard': 'EN 1234',
      })!;
      final sizes = [
        const PipeSize(materialId: 'u-m', nominal: '63 mm', dnMm: 50, idMm: 51.4, odMm: 63, wallMm: 5.8, weightKgM: 1.1),
        const PipeSize(materialId: 'u-m', nominal: '75 mm', idMm: 61.4),
      ];
      final empty = PipeMaterial.fromJson({'id': 'u-e', 'tr': 'Ölçüsüz', 'roughMm': 0.5})!;
      for (final d in [(',', false), (';', true)]) {
        final text = pipesToCsv([m, empty], (id) => id == 'u-m' ? sizes : [],
            sep: d.$1, decimalComma: d.$2);
        final p = parsePipesCsv(text, newId: _id);
        expect(p.issues, isEmpty, reason: text);
        expect(p.records.length, 2);
        final r = p.records.first;
        expect(r.material.id, 'u-m');
        expect(r.material.tr, 'Boru "A"');
        expect(r.material.standard, 'EN 1234');
        expect(r.material.roughMm, 0.0071);
        expect(r.sizes.length, 2);
        expect(r.sizes.first.dnMm, 50);
        expect(r.sizes.first.weightKgM, 1.1);
        expect(p.records.last.sizes, isEmpty);
        final t = parsePipesCsv(csvTemplate(CsvKind.pipes, sep: d.$1, decimalComma: d.$2), newId: _id);
        expect(t.issues, isEmpty);
        expect(t.records.single.sizes.length, 2);
        expect(t.records.single.sizes.first.idMm, closeTo(51.4, 1e-9));
        expect(t.records.single.sizes.last.idMm, closeTo(61.4, 1e-9));
      }
    });
  });

  group('fittings csv', () {
    const head = 'name_tr;name_en;group;method;k;k1;kinf;dia;ki;kd';

    test('K, 2K and 3K rows', () {
      final p = parseFittingsCsv(
          '$head\n'
          'Özel vana;My valve;valve;;2,5;;;;;\n'
          'Dirsek 2K;;elbow;2K;;800;0,25;;;\n'
          'Dirsek 2K b;;elbow;2k;;800;0,25;hayır;;\n'
          'Te 3K;;tee;3K;;100;;;0,3;4\n',
          newId: _id);
      expect(p.issues, isEmpty, reason: p.issues.join('\n'));
      expect(p.records.length, 4);
      final v = p.records[0];
      expect(v.method, 'K');
      expect(v.k, 2.5);
      expect(v.group, 'valve');
      final a = p.records[1];
      expect(a.method, '2K');
      expect(a.k, closeTo(0.25 * (1 + 1 / 4.026), 1e-12));
      expect(a.params['dia'], isTrue);
      expect(p.records[2].params['dia'], isFalse);
      expect(p.records[2].k, 0.25);
      expect(p.records[3].method, '3K');
      expect(Db.fittingK(p.records[3], dMm: 102.26), greaterThan(0));
    });

    test('invalid rows are rejected with reasons', () {
      final p = parseFittingsCsv(
          '$head\n'
          'A;;valve;exp;1;;;;;\n'
          'B;;valve;K;-2;;;;;\n'
          'C;;valve;K;;;;;;\n'
          'D;;valve;2K;;5;;;;\n'
          'E;;valve;K;x;;;;;\n'
          ';;valve;K;1;;;;;\n'
          'F;;valve;2K;;1;1;maybe;;\n'
          'G;;weird;K;1;;;;;\n',
          newId: _id);
      expect(p.records.map((e) => e.tr), ['G']);
      expect(p.warnings.single.column, 'group');
      expect(p.records.single.group, 'other');
      expect(p.errors.map((e) => e.line), [2, 3, 4, 5, 6, 7, 8]);
      expect(p.rejected.length, 7);
    });

    test('decimal comma K in a comma file is caught, not read as K = 0', () {
      final full = csvHeaders(CsvKind.fittings).join(',');
      final p = parseFittingsCsv('$full\n,Valve,,valve,K,0,5,,,,,,\n', newId: _id);
      expect(p.records, isEmpty);
      expect(p.errors.single.line, 2);
      final q = parseFittingsCsv('$full\n,Valve,,valve,K,"0,5",,,,,,\n', newId: _id);
      expect(q.issues, isEmpty);
      expect(q.records.single.k, 0.5);
      expect(q.records.single.sizeLabel, isNull);
    });

    test('built-in id collision and duplicate ids are errors', () {
      final builtin = Db.fittings().first.id;
      final p = parseFittingsCsv(
          'id,name_tr,k\n$builtin,Çakışan,1\nz1,Bir,1\nz1,İki,2\n',
          newId: _id);
      expect(p.records.map((e) => e.id), ['z1']);
      expect(p.errors.map((e) => e.line), [2, 4]);
    });

    test('export then import round trip; template imports cleanly', () {
      const src = [
        FittingRec(id: 'u-1', tr: 'Vana', en: 'Valve', group: 'valve', k: 3.25, user: true, sizeLabel: '2"'),
        FittingRec(
            id: 'u-2',
            tr: 'D2',
            en: 'D2',
            group: 'elbow',
            k: 0.3,
            method: '2K',
            params: {'k1': 800.0, 'kinf': 0.25, 'dia': false},
            user: true),
        FittingRec(
            id: 'u-3',
            tr: 'D3',
            en: 'D3',
            group: 'tee',
            k: 0.3,
            method: '3K',
            params: {'k1': 100.0, 'ki': 0.2, 'kd': 4.0},
            user: true),
      ];
      for (final d in [(',', false), (';', true)]) {
        final text = fittingsToCsv(src, sep: d.$1, decimalComma: d.$2);
        final p = parseFittingsCsv(text, newId: _id);
        expect(p.issues, isEmpty, reason: text);
        expect(p.records.length, 3);
        expect(p.records[0].k, 3.25);
        expect(p.records[0].sizeLabel, '2"');
        expect(p.records[1].params, {'k1': 800.0, 'kinf': 0.25, 'dia': false});
        expect(p.records[2].params, {'k1': 100.0, 'ki': 0.2, 'kd': 4.0});
        final t = parseFittingsCsv(csvTemplate(CsvKind.fittings, sep: d.$1, decimalComma: d.$2), newId: _id);
        expect(t.issues, isEmpty);
        expect(t.records.length, 2);
      }
    });
  });

  group('applying parsed records to UserDb', () {
    test('batch upserts persist once and survive reload', () async {
      final u = UserDb.forTest();
      final f = parseFluidsCsv('name_tr,temp_c,density_kg_m3,viscosity_mpa_s\nA,20,900,10\n', newId: u.newId);
      final pp = parsePipesCsv('material_tr,roughness_mm,nominal,id_mm\nB,0.1,N,20\n', newId: u.newId);
      final ft = parseFittingsCsv('name_tr,k\nC,1.5\n', newId: u.newId);
      await u.upsertFluids(f.records);
      await u.upsertMaterials(pp.records);
      await u.upsertFittings(ft.records);
      expect(u.fluids.single.tr, 'A');
      expect(u.sizesOf(u.materials.single.id).single.idMm, 20);
      expect(u.materials.single.sizeCount, 1);
      final v = UserDb.forTest();
      await v.load();
      expect(v.fluids.single.mu, closeTo(0.01, 1e-12));
      expect(v.materials.single.user, isTrue);
      expect(v.fittings.single.k, 1.5);

      // re-import by name updates, not duplicates
      final f2 = parseFluidsCsv('name_tr,temp_c,density_kg_m3,viscosity_mpa_s\na,20,910,12\n',
          existing: v.fluids, newId: v.newId);
      await v.upsertFluids(f2.records);
      expect(v.fluids.length, 1);
      expect(v.fluids.single.rho, 910);
    });
  });
}
