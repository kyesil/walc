// v3 ağ modülü: dil (örnek metinleri), uç taşıma, baş/son K, kayıt uyumu, tutamaç geometrisi.
import 'dart:convert';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/network/net_canvas.dart';
import 'package:walc/modules/network/net_editor.dart';
import 'package:walc/modules/network/net_i18n.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_samples.dart';

Network tri() => Network(nodes: [
      NetNode(id: 'A', x: 0, y: 0),
      NetNode(id: 'B', x: 100, y: 0),
      NetNode(id: 'C', x: 100, y: 100),
      NetNode(id: 'D', x: 0, y: 300),
    ], links: [
      NetLink(id: 'P1', from: 'A', to: 'B', length: 100, diam: 0.1),
    ]);

final _trOnly = RegExp('[çğıöşüÇĞİÖŞÜ]');

void main() {
  group('V3-N-I18N sample and fluid texts follow the UI language', () {
    test('netText maps known texts both ways, legacy "TR / EN" too, leaves user text alone', () {
      expect(netText('Üç rezervuar', false), 'Three reservoirs');
      expect(netText('Three reservoirs', true), 'Üç rezervuar');
      expect(netText('Üç rezervuar / Three reservoirs', false), 'Three reservoirs');
      expect(netText('Serpantin A / Coil A', true), 'Serpantin A');
      expect(netText('Su 20 °C', false), 'Water 20 °C');
      expect(netText('Water 7 °C', true), 'Su 7 °C');
      expect(netText('Akışkan (SG 0.850)', false), 'Fluid (SG 0.850)');
      expect(netText('Benim hattım', false), 'Benim hattım');
      expect(netText('', false), '');
    });

    test('default fluid label is English in English UI', () {
      final f = NetFluid();
      expect(fluidLabel(f, false), 'Water 20 °C');
      expect(fluidLabel(f, true), 'Su 20 °C');
      // veritabanı adı verilirse kayıt adı + sıcaklık
      expect(fluidLabel(f, false, dbName: (ref, isTr) => ref == 'water' ? (isTr ? 'Su' : 'Water') : null), 'Water 20 °C');
    });

    test('every sample built for English has no Turkish-only text in title, notes, fluid and notes', () {
      for (final s in netSamples) {
        final n = s.buildFor(false);
        final texts = [
          n.title,
          n.notes,
          n.fluid.name,
          for (final x in n.nodes) x.note,
          for (final l in n.links) l.note,
          for (final p in n.patterns) p.note,
          for (final c in n.curves) c.note,
        ];
        for (final x in texts) {
          expect(_trOnly.hasMatch(x), isFalse, reason: '${s.id}: "$x"');
        }
        expect(n.title.contains(' / '), isFalse, reason: '${s.id}: mixed "${n.title}"');
        expect(n.title, s.en, reason: s.id);
      }
    });

    test('built for Turkish the title equals the Turkish sample title; build() keeps its signature', () {
      for (final s in netSamples) {
        expect(s.buildFor(true).title, s.tr, reason: s.id);
        expect(s.build().title, s.tr, reason: s.id);
      }
    });
  });

  group('V3-N-RECONNECT move a link end to another node', () {
    test('moves the end, updates a drawn length, keeps a typed length', () {
      final n = tri();
      expect(n.reconnectLink('P1', atStart: false, nodeId: 'C'), isTrue);
      expect(n.link('P1')!.to, 'C');
      expect(n.link('P1')!.length, closeTo(141.421, 1e-3)); // çizimden gelen uzunluk güncellenir
      final m = tri();
      m.link('P1')!.length = 250; // elle girilmiş
      expect(m.reconnectLink('P1', atStart: true, nodeId: 'D'), isTrue);
      expect(m.link('P1')!.from, 'D');
      expect(m.link('P1')!.length, 250);
    });

    test('rejects the other end, the same node and unknown ids', () {
      final n = tri();
      expect(n.reconnectLink('P1', atStart: true, nodeId: 'B'), isFalse);
      expect(n.reconnectLink('P1', atStart: true, nodeId: 'A'), isFalse);
      expect(n.reconnectLink('P1', atStart: true, nodeId: 'X'), isFalse);
      expect(n.reconnectLink('PX', atStart: true, nodeId: 'C'), isFalse);
      expect(n.link('P1')!.from, 'A');
      expect(n.link('P1')!.to, 'B');
    });

    test('one undo step restores the link', () {
      final ed = NetEditor(tri());
      ed.edit((m) => m.reconnectLink('P1', atStart: false, nodeId: 'C'));
      expect(ed.net.link('P1')!.to, 'C');
      ed.undo();
      expect(ed.net.link('P1')!.to, 'B');
      expect(ed.net.link('P1')!.length, 100);
      ed.dispose();
    });

    test('end handles sit on the link near each end and hit-test to the right end', () {
      final n = tri();
      const x = NetXform(50, 0, 2, Size(400, 300));
      final h = linkEndHandles(n, n.link('P1')!, x)!;
      final a = x.toScreen(0, 0), b = x.toScreen(100, 0);
      expect((h.$1 - a).distance, closeTo(28, 1e-9));
      expect((h.$2 - b).distance, closeTo(28, 1e-9));
      expect(hitLinkEnd(n, n.link('P1')!, x, h.$1 + const Offset(3, 2)), isTrue);
      expect(hitLinkEnd(n, n.link('P1')!, x, h.$2), isFalse);
      expect(hitLinkEnd(n, n.link('P1')!, x, (a + b) / 2), isNull);
    });
  });

  group('V3-N-K start and end minor losses', () {
    NetLink pipe() => NetLink(id: 'P', from: 'a', to: 'b', diam: 0.1, minorK: 1, minorKEnd: 2, fittings: [
          NetFitting(value: 0.5),
          NetFitting(value: 0.3, n: 2, pos: 'e'),
        ]);

    test('kStart/kEnd split by position; total K (sent to the solver) is their sum', () {
      final l = pipe();
      expect(l.kStart, closeTo(1.5, 1e-12));
      expect(l.kEnd, closeTo(2.6, 1e-12));
      expect(l.totalK, closeTo(4.1, 1e-12));
    });

    test('JSON keeps the end K and the material reference; old payloads load unchanged', () {
      final l = pipe()..matRef = 'steel-ansi-sch-40';
      final back = NetLink.fromJson(jsonDecode(jsonEncode(l.toJson())) as Map<String, dynamic>);
      expect(back.minorKEnd, 2);
      expect(back.matRef, 'steel-ansi-sch-40');
      expect(back.fittings.last.pos, 'e');
      final old = NetLink.fromJson({'id': 'Q', 'a': 'a', 'b': 'b', 'D': 0.1, 'K': 1.5});
      expect(old.minorK, 1.5);
      expect(old.minorKEnd, 0);
      expect(old.matRef, '');
      expect(old.totalK, 1.5);
      // sıfır son K ve boş referans kayda yazılmaz (eski biçim aynen)
      final j = NetLink(id: 'Z', from: 'a', to: 'b', minorK: 1).toJson();
      expect(j.containsKey('Ke'), isFalse);
      expect(j.containsKey('mref'), isFalse);
    });

    test('reversing a pipe swaps start and end losses (physical end unchanged)', () {
      final n = Network(nodes: [NetNode(id: 'a'), NetNode(id: 'b', x: 10)], links: [pipe()]);
      n.reverseLink('P');
      final l = n.link('P')!;
      expect(l.from, 'b');
      expect(l.minorK, 2);
      expect(l.minorKEnd, 1);
      expect(l.kStart, closeTo(2.6, 1e-12));
      expect(l.kEnd, closeTo(1.5, 1e-12));
      expect(l.totalK, closeTo(4.1, 1e-12));
    });

    test('splitting keeps start losses on the first piece and end losses on the second', () {
      final n = Network(nodes: [NetNode(id: 'a'), NetNode(id: 'b', x: 100)], links: [pipe()..length = 100]);
      final m = n.splitPipe('P', 40, 0)!;
      final first = n.links.firstWhere((l) => l.to == m.id), second = n.links.firstWhere((l) => l.from == m.id);
      expect(first.kStart, closeTo(1.5, 1e-12));
      expect(first.kEnd, 0);
      expect(second.kStart, 0);
      expect(second.kEnd, closeTo(2.6, 1e-12));
    });
  });
}
