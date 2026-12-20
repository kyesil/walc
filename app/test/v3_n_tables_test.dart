// v3 ağ modülü: girdi tabloları (sütunlar, yapıştırma, sıralama, birim), veritabanından
// türetilen boru verileri, xlsx sayfaları, orifis boyutlandırma (saf hesap).
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/data/db/db.dart';
import 'package:walc/modules/network/net_derived.dart';
import 'package:walc/modules/network/net_editor.dart';
import 'package:walc/modules/network/net_input.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_orifice.dart';
import 'package:walc/modules/network/net_report.dart';
import 'package:walc/modules/network/net_samples.dart';
import 'package:walc/modules/network/net_xlsx.dart';
import 'package:walc/ui/common.dart';

Network net3() => Network(nodes: [
      NetNode(id: 'R1', kind: NodeKind.reservoir, elev: 50, pSurf: 20000),
      NetNode(id: 'J1', x: 100, elev: 10, demands: [NetDemand(0.01)]),
      NetNode(id: 'J2', x: 200, elev: 12, demands: [NetDemand(0.002), NetDemand(0.006)]),
    ], links: [
      NetLink(id: 'P1', from: 'R1', to: 'J1', length: 100, diam: 0.052502, material: 'Steel (ANSI) Sch. 40', size: '2" · DN50'),
      NetLink(id: 'P10', from: 'J1', to: 'J2', length: 50, diam: 0.1, matRef: 'steel-ansi-sch-40'),
      NetLink(id: 'P2', from: 'J1', to: 'J2', length: 80, diam: 0.08, size: ''),
    ]);

InputColumn col(NetInputKind k, String key) => inputColumns(k).firstWhere((c) => c.key == key);

void main() {
  group('V3-N-INPUT editable input tables', () {
    test('every kind lists its rows; number cells read SI values', () {
      final n = net3();
      expect(inputIds(n, NetInputKind.nodes), ['R1', 'J1', 'J2']);
      expect(inputIds(n, NetInputKind.pipes), ['P1', 'P10', 'P2']);
      expect(inputIds(n, NetInputKind.pumps), isEmpty);
      expect(col(NetInputKind.pipes, 'L').get(n, 'P10'), 50);
      expect(col(NetInputKind.nodes, 'demand').get(n, 'J2'), closeTo(0.008, 1e-15));
      expect(col(NetInputKind.nodes, 'demand').get(n, 'R1'), isNull); // uygulanmaz
      expect(col(NetInputKind.nodes, 'pSurf').get(n, 'R1'), 20000);
    });

    test('setters validate: out-of-range and not-applicable cells are refused', () {
      final n = net3();
      expect(col(NetInputKind.pipes, 'D').set!(n, 'P1', 0.0), isFalse); // çap > 0
      expect(col(NetInputKind.pipes, 'D').set!(n, 'P1', 0.06), isTrue);
      expect(n.link('P1')!.size, ''); // çap elle değişince ölçü etiketi düşer
      expect(col(NetInputKind.nodes, 'demand').set!(n, 'R1', 1.0), isFalse);
      expect(col(NetInputKind.pipes, 'status').set!(n, 'P1', 'nonsense'), isFalse);
      expect(col(NetInputKind.pipes, 'status').set!(n, 'P1', PipeStatus.cv), isTrue);
      expect(col(NetInputKind.pipes, 'wall').editable, isFalse);
      // çok kalemli talep oranlar korunarak ölçeklenir
      expect(col(NetInputKind.nodes, 'demand').set!(n, 'J2', 0.016), isTrue);
      expect(n.node('J2')!.demands.map((d) => d.q), [closeTo(0.004, 1e-15), closeTo(0.012, 1e-15)]);
      // kimlik sütunu yeniden adlandırır, bağlantılar izler
      expect(col(NetInputKind.nodes, 'id').set!(n, 'J1', 'N1'), isTrue);
      expect(n.link('P1')!.to, 'N1');
    });

    test('pasted text: one number per line, comma decimals, blanks skipped, junk is null', () {
      expect(parseNumberList('1,5\n2.25\r\n\n abc \n1.234,5\n1,234.5\t7'), [1.5, 2.25, null, 1234.5, 1234.5, 7]);
    });

    test('column paste writes in visible order as one undo step; invalid values are skipped', () {
      final ed = NetEditor(net3());
      final c = col(NetInputKind.pipes, 'L');
      final ids = sortIds(ed.net, inputIds(ed.net, NetInputKind.pipes), c, asc: false); // 100, 80, 50
      expect(ids, ['P1', 'P2', 'P10']);
      ed.edit((m) => applyColumn(m, c, ids, [10.0, -5.0, 30.0, 99.0]));
      expect(ed.net.link('P1')!.length, 10);
      expect(ed.net.link('P2')!.length, 80); // negatif reddedildi
      expect(ed.net.link('P10')!.length, 30);
      ed.undo();
      expect(ed.net.link('P1')!.length, 100);
      expect(ed.net.link('P10')!.length, 50);
      ed.dispose();
    });

    test('sort is natural for ids and numeric for numbers; filter matches id and text cells', () {
      final n = net3();
      final idc = col(NetInputKind.pipes, 'id');
      int nat(String a, String b) {
        final ra = RegExp(r'\d+').firstMatch(a), rb = RegExp(r'\d+').firstMatch(b);
        return int.parse(ra!.group(0)!).compareTo(int.parse(rb!.group(0)!));
      }

      expect(sortIds(n, inputIds(n, NetInputKind.pipes), idc, textCmp: nat), ['P1', 'P2', 'P10']);
      final cols = inputColumns(NetInputKind.pipes);
      expect(filterIds(n, inputIds(n, NetInputKind.pipes), cols, 'p1'), ['P1', 'P10']);
      expect(filterIds(n, inputIds(n, NetInputKind.pipes), cols, 'dn50'), ['P1']);
    });

    test('pressure cells follow the gauge/absolute setting and the local atmosphere', () {
      final g = AppSettings(), a = AppSettings(gaugePressure: false, atmPa: 90000);
      // model 20 kPa manometrik
      // gösterge referansında model değeri olduğu gibi (birim dönüşümüyle) gösterilir
      expect(toDisplay(g, 'pressure', true, 20000), closeTo(toDisplay(g, 'pressure', false, 20000), 1e-9));
      final abs = toDisplay(a, 'pressure', true, 20000);
      expect(abs, closeTo(toDisplay(a, 'pressure', false, 110000), 1e-9));
      expect(fromDisplay(a, 'pressure', true, abs), closeTo(20000, 1e-6));
      expect(fromDisplay(g, 'pressure', true, toDisplay(g, 'pressure', true, -3000)), closeTo(-3000, 1e-6));
      expect(unitLabel(a, 'pressure', true), contains('(a)'));
      expect(unitLabel(g, 'pressure', true), contains('(g)'));
      expect(unitLabel(g, 'pressure', false), isNot(contains('(g)')));
      // basınç farkı (PBV) referanssız, PRV referanslı
      expect(valveSettingQty(ValveType.prv), ('pressure', true));
      expect(valveSettingQty(ValveType.pbv), ('pressure', false));
    });
  });

  group('V3-N-DERIVED pipe data from the database', () {
    test('catalogue pipe: wall, OD and unit weight from the size table; volume and weights', () {
      final n = net3();
      final d = pipeDerived(n.link('P1')!, n.fluid); // eski kayıt: ad + etiket ile eşleşir
      expect(d.material?.id, 'steel-ansi-sch-40');
      expect(d.size?.nominal, '2"');
      expect(d.wall, closeTo(3.912e-3, 1e-12));
      expect(d.od, closeTo(60.325e-3, 1e-12));
      expect(d.kgPerM, 5.442);
      expect(d.estimated, isFalse);
      final vol = math.pi / 4 * 0.052502 * 0.052502 * 100;
      expect(d.volume, closeTo(vol, 1e-12));
      expect(d.empty, closeTo(544.2, 1e-9));
      expect(d.filled, closeTo(544.2 + vol * n.fluid.rho, 1e-9));
    });

    test('material reference without a size label matches the size by inner diameter (1 %)', () {
      final n = net3();
      final d = pipeDerived(n.link('P10')!, n.fluid); // D = 100 mm, 4" Sch 40 = 102.26 mm
      expect(d.material?.id, 'steel-ansi-sch-40');
      expect(d.size, isNull); // %2.2 fark: eşleşmez
      expect(d.empty, isNull);
      n.link('P10')!.diam = 0.10226;
      expect(pipeDerived(n.link('P10')!, n.fluid).size?.nominal, '4"');
    });

    test('unit weight missing from the table is estimated from the ring area and density', () {
      const m = PipeMaterial(id: 'pvc-test', tr: 'PVC deneme', en: 'PVC test', group: 'plastic', roughMm: 0.0015);
      const s = PipeSize(materialId: 'pvc-test', nominal: '110 mm', idMm: 100, odMm: 110);
      final l = NetLink(id: 'X', from: 'a', to: 'b', length: 10, diam: 0.1);
      final d = pipeDerived(l, NetFluid(), match: (material: m, size: s));
      expect(d.estimated, isTrue);
      expect(d.wall, closeTo(0.005, 1e-12));
      expect(d.kgPerM, closeTo(math.pi / 4 * (0.11 * 0.11 - 0.1 * 0.1) * 1400, 1e-9));
      expect(materialDensity(Db.materialById('steel-ansi-sch-40')!), 7850);
      expect(materialDensity(Db.materialById('stainless-steel-ansi-sch-40s')!), 7930);
      expect(materialDensity(Db.materialById('pvc-iron-pipe-size-sdr-17-250-psi')!), 1400); // grubu 'iron' ama PVC
    });

    test('totals skip unknown weights and count them; the report table ends with a total row', () {
      final n = net3();
      final tot = pipeDerivedAll(n);
      expect(tot.length, 230);
      expect(tot.unknownWeight, 2);
      expect(tot.empty, closeTo(544.2, 1e-9));
      final tb = pipeDataTable(T(false), AppSettings(), n);
      expect(tb.rows, hasLength(4));
      expect(tb.rows.last.first, 'Total');
      expect(tb.rows.first[1], 'Steel (ANSI) Sch. 40');
      expect(pipeDataTable(T(true), AppSettings(), n).rows.first[1], 'Çelik (ANSI) Sch. 40');
      expect(materialLabel(n.link('P1')!, true), 'Çelik (ANSI) Sch. 40');
    });
  });

  group('V3-N-XLSX all tables as sheets', () {
    test('without results: one sheet per non-empty input table, numbers stay numbers', () {
      final n = threeReservoirs();
      final sheets = networkXlsxSheets(T(false), AppSettings(), n, null, 0);
      expect(sheets.map((s) => s.name), ['Input - Nodes', 'Input - Pipes']);
      final pipes = sheets[1];
      final li = pipes.rows.first.indexWhere((h) => '$h'.startsWith('Length'));
      expect(li, greaterThan(0));
      expect(pipes.rows[1][li], isA<num>());
      expect(pipes.rows, hasLength(1 + n.links.length));
    });
  });

  group('V3-N-ORIFICE sizing (pure part)', () {
    test('the sized orifice reproduces the required K; F04-18 k0 at the orifice velocity', () {
      const d = 0.1, q = 0.01, rho = 998.0, dp = 50000.0;
      final s = sizeOrifice(diam: d, q: q, dp: dp, rho: rho)!;
      final v = q / (math.pi * d * d / 4);
      expect(s.v, closeTo(v, 1e-12));
      expect(s.kReq, closeTo(2 * dp / (rho * v * v), 1e-9));
      expect(orificeSharpK(s.d0, d), closeTo(s.kReq, s.kReq * 1e-9));
      expect(s.beta, inInclusiveRange(orificeBetaMin, orificeBetaMax));
      // ters işaretli debi aynı sonucu verir
      expect(sizeOrifice(diam: d, q: -q, dp: dp, rho: rho)!.d0, closeTo(s.d0, 1e-12));
    });

    test('unreachable targets and bad input return null', () {
      expect(sizeOrifice(diam: 0.1, q: 0.01, dp: 1, rho: 998), isNull); // çok küçük kayıp: β > 0.95
      expect(sizeOrifice(diam: 0.1, q: 0.01, dp: 1e12, rho: 998), isNull); // β < 0.05
      expect(sizeOrifice(diam: 0.1, q: 0, dp: 1e4, rho: 998), isNull);
      expect(sizeOrifice(diam: 0, q: 0.01, dp: 1e4, rho: 998), isNull);
    });
  });
  group('V3-N-FIX cell edit text and diameter/size consistency', () {
    test('edit text has no grouping and parses back (1000+ in both languages)', () {
      for (final tr in [false, true]) {
        for (final v in [1500.0, 1234567.25, 0.052502, 2e-10, 123.456789012]) {
          final txt = cellEditText(v, tr: tr);
          expect(txt.contains(tr ? '.' : ','), isFalse, reason: txt);
          expect(parseCellNum(txt), closeTo(v, v.abs() * 1e-11), reason: txt);
        }
      }
      expect(cellEditText(1500, tr: false), '1500');
      expect(cellEditText(1500.5, tr: true), '1500,5');
      // kullanıcı gruplu yazarsa da okunur
      expect(parseCellNum('1,600.5'), 1600.5);
      expect(parseCellNum('1.600,5'), 1600.5);
      expect(parseCellNum('1 600'), 1600);
      expect(parseCellNum(''), isNull);
      expect(parseCellNum('abc'), isNull);
      expect(parseNumberList('1.234,5\nx\n2'), [1234.5, null, 2]);
    });

    test('inch diameter: an untouched edit round-trips to the same SI value', () {
      final s = AppSettings(units: {'diameter': 'in'});
      const si = 0.10226;
      final shown = toDisplay(s, 'diameter', false, si);
      final back = fromDisplay(s, 'diameter', false, parseCellNum(cellEditText(shown, tr: false))!);
      expect(sameCellValue(si, back), isTrue);
      // eski 6 ondalıklı metin bunu sağlamıyordu
      final old6 = fromDisplay(s, 'diameter', false, double.parse(shown.toStringAsFixed(6)));
      expect(sameCellValue(si, old6), isFalse);
      expect(sameCellValue('a', 'a'), isTrue);
      expect(sameCellValue('a', 'b'), isFalse);
    });

    test('setPipeDiam clears the catalogue size only when the diameter really changes', () {
      final l = NetLink(id: 'X', from: 'a', to: 'b', length: 10, diam: 0.10226, size: '4"', matRef: 'steel-ansi-sch-40');
      setPipeDiam(l, 0.10226 * (1 + 1e-12));
      expect(l.size, '4"');
      expect(l.diam, 0.10226);
      setPipeDiam(l, 0.15);
      expect(l.diam, 0.15);
      expect(l.size, '');
      expect(l.matRef, 'steel-ansi-sch-40');
    });

    test('bulk / table diameter edit: derived wall and weight follow the new diameter', () {
      final n = Network(nodes: [
        NetNode(id: 'a', kind: NodeKind.reservoir, elev: 10),
        NetNode(id: 'b', x: 10),
        NetNode(id: 'c', x: 20),
      ], links: [
        NetLink(id: 'P1', from: 'a', to: 'b', length: 10, diam: 0.10226, size: '4"', matRef: 'steel-ansi-sch-40'),
        NetLink(id: 'P2', from: 'b', to: 'c', length: 10, diam: 0.10226, size: '4"', matRef: 'steel-ansi-sch-40'),
      ]);
      expect(pipeDerived(n.link('P1')!, n.fluid).size?.nominal, '4"');
      // toplu düzenleme ile aynı yol (NetEditor.set + setPipeDiam)
      final ed = NetEditor(n);
      ed.set('bulk.D', (m) {
        for (final id in ['P1', 'P2']) {
          setPipeDiam(m.link(id)!, 0.15);
        }
      });
      for (final id in ['P1', 'P2']) {
        final l = ed.net.link(id)!;
        expect(l.size, '');
        final d = pipeDerived(l, ed.net.fluid);
        expect(d.size?.nominal == '4"', isFalse); // eski ölçünün et kalınlığı kullanılmaz
      }
      // tablo hücresi aynı kuralı uygular
      final c = col(NetInputKind.pipes, 'D');
      final m2 = ed.net.copy();
      m2.link('P1')!.size = '6"';
      expect(c.set!(m2, 'P1', 0.15), isTrue); // değişmeyen çap: etiket kalır
      expect(m2.link('P1')!.size, '6"');
      expect(c.set!(m2, 'P1', 0.2), isTrue);
      expect(m2.link('P1')!.size, '');
    });
  });
}
