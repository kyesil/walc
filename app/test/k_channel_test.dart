import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/channel/channel_core.dart';
import 'package:walc/modules/channel/channel_data.dart';
import 'package:walc/modules/tank/thermal_core.dart';

double rel(double a, double b) => ((a - b) / b).abs();

void main() {
  group('F10-2 kısmi dolu boru', () {
    test('E10 yarı dolu D=0.3: A, P, R, Q, v', () {
      const s = ChannelSection.circular(0.3);
      final r = analyzeChannel(s, 0.15, 0.013, 0.001);
      expect(r.geometry.area, closeTo(0.0353429, 1e-7));
      expect(r.geometry.wettedPerimeter, closeTo(0.471239, 1e-6));
      expect(r.geometry.hydraulicRadius, closeTo(0.075, 1e-9));
      expect(r.flow, closeTo(0.0152897, 1e-7));
      expect(r.velocity, closeTo(0.432611, 1e-6));
    });

    test('ekran örneği (kismi-dolu-boru-01): D=100 mm, y=76 mm, n=0.012, S=0.5/100', () {
      const s = ChannelSection.circular(0.1);
      final slope = slopeFromDrop(0.5, 100);
      final r = analyzeChannel(s, 0.076, 0.012, slope);
      expect(r.geometry.area, closeTo(0.006405, 1e-6));
      expect(r.velocity, closeTo(0.572, 0.0006));
      expect(r.geometry.wettedPerimeter * 1000, closeTo(211.765, 0.001));
      expect(r.geometry.topWidth * 1000, closeTo(85.417, 0.001));
      expect(r.geometry.hydraulicRadius * 1000, closeTo(30.244, 0.001));
      expect(r.froude, closeTo(0.667, 0.0006));
      expect(r.regime, FlowRegime.subcritical);
      // Ürün 219.853 L/min; bizim 219.802 (%0.023). Hız ve geometri 3 basamak birebir; fark ürünün
      // iç sabit/yuvarlamasından (aynı oran dikdörtgen kanal örneğinde de var). Tolerans %0.05.
      expect(rel(r.flow * 60000, 219.853), lessThan(5e-4));
      expect(slopeAngleDeg(slope), closeTo(0.286, 0.0005));
    });

    test('E10 azami debi y/D=0.9382, Qmax/Qdolu=1.07571 (KT-016)', () {
      const s = ChannelSection.circular(0.3);
      final m = circularMaxFlow(s, 0.013, 0.001);
      expect(m.depth / 0.3, closeTo(0.9382, 0.0002));
      expect(m.maxFlow / m.fullFlow, closeTo(1.07571, 1e-5));
      expect(m.maxVelocityDepth / 0.3, closeTo(0.813, 0.002));
    });

    test('kapalı biçim: tam dolu Manning = (1/n)(πD²/4)(D/4)^(2/3)√S', () {
      const d = 0.4, n = 0.013, sl = 0.002;
      const s = ChannelSection.circular(d);
      final qFull = manningFlow(s.full, n, sl);
      final closed = 1 / n * math.pi * d * d / 4 * math.pow(d / 4, 2 / 3) * math.sqrt(sl);
      expect(qFull, closeTo(closed, 1e-12));
      // y → D sınırında kısmi dolu geometri tam doluya yakınsar
      expect(rel(manningFlowAt(s, d * (1 - 1e-9), n, sl), qFull), lessThan(1e-4));
    });

    test('normal derinlik ters çözümü ve Qdolu<Q<Qmaks iki kök', () {
      const s = ChannelSection.circular(0.3);
      final y = normalDepth(s, 0.0152897, 0.013, 0.001)!;
      expect(y.depth, closeTo(0.15, 1e-6));
      expect(y.secondDepth, isNull);
      final m = circularMaxFlow(s, 0.013, 0.001);
      final q = (m.fullFlow + m.maxFlow) / 2;
      final two = normalDepth(s, q, 0.013, 0.001)!;
      expect(two.secondDepth, isNotNull);
      expect(two.depth, lessThan(m.depth));
      expect(two.secondDepth!, greaterThan(m.depth));
      expect(manningFlowAt(s, two.secondDepth!, 0.013, 0.001), closeTo(q, 1e-9));
      expect(normalDepth(s, m.maxFlow * 1.01, 0.013, 0.001), isNull);
    });

    test('gereken çap: tam dolu kapalı biçim D = (4^(5/3)·Qn/(π√S))^(3/8)', () {
      const n = 0.013, sl = 0.001, q = 0.05;
      final r = requiredSize(const ChannelSection.circular(0.3), 0.3, q, n, sl)!;
      final closed = math.pow(math.pow(4, 5 / 3) * q * n / (math.pi * math.sqrt(sl)), 3 / 8);
      expect(r.section.diameter, closeTo(closed, 1e-9));
      expect(manningFlow(r.section.full, n, sl), closeTo(q, 1e-12));
    });
  });

  group('F10-3…F10-5 açık kesitler', () {
    test('E10 dikdörtgen b=1, y=0.5 → Q=0.295795', () {
      expect(manningFlowAt(const ChannelSection.rectangular(1), 0.5, 0.015, 0.0005),
          closeTo(0.295795, 1e-6));
    });

    test('ekran örneği (dikdortgen-kanal-01): b=200 mm, y=76 mm', () {
      const s = ChannelSection.rectangular(0.2, height: 0.1);
      final r = analyzeChannel(s, 0.076, 0.012, 0.005);
      expect(r.geometry.area, closeTo(0.0152, 1e-9));
      expect(r.geometry.wettedPerimeter * 1000, closeTo(352.0, 1e-6));
      expect(r.geometry.hydraulicRadius * 1000, closeTo(43.182, 0.001));
      expect(r.velocity, closeTo(0.725, 0.0006));
      expect(r.froude, closeTo(0.840, 0.0006));
      // Ürün 661.592; bizim 661.453 (%0.021) — yukarıdaki boru örneğiyle aynı sistematik oran.
      expect(rel(r.flow * 60000, 661.592), lessThan(5e-4));
      expect(r.fillRatio, closeTo(0.76, 1e-12));
    });

    test('E10 trapez b=1, z=1.5, y=0.5 → A=0.875, P=2.80278, Q=0.600272', () {
      const s = ChannelSection.trapezoidal(1, 1.5, 1.5);
      final g = s.at(0.5);
      expect(g.area, closeTo(0.875, 1e-12));
      expect(g.wettedPerimeter, closeTo(2.80278, 1e-5));
      expect(g.topWidth, closeTo(2.5, 1e-12));
      expect(manningFlow(g, 0.015, 0.0005), closeTo(0.600272, 1e-6));
    });

    test('E10 V kanal z=1, y=0.4 → A=0.16, P=1.13137, Q=0.0647426', () {
      const s = ChannelSection.triangular(1, 1);
      final g = s.at(0.4);
      expect(g.area, closeTo(0.16, 1e-12));
      expect(g.wettedPerimeter, closeTo(1.13137, 1e-5));
      expect(manningFlow(g, 0.015, 0.0005), closeTo(0.0647426, 1e-7));
    });

    test('E10 normal derinlik dikdörtgen Q=0.5 → y=0.748775 (F10-6)', () {
      final y = normalDepth(const ChannelSection.rectangular(1), 0.5, 0.015, 0.0005)!;
      expect(y.depth, closeTo(0.748775, 1e-6));
    });

    test('kritik derinlik dikdörtgen kapalı biçim yc = (q²/g)^(1/3), Fr(yc)=1', () {
      const s = ChannelSection.rectangular(2);
      const q = 3.0;
      final yc = criticalDepth(s, q)!;
      expect(yc, closeTo(math.pow(math.pow(q / 2, 2) / gStd, 1 / 3), 1e-9));
      final g = s.at(yc);
      expect(froudeNumber(q / g.area, g.hydraulicDepth), closeTo(1, 1e-6));
      // Kritik derinlikte özgül enerji en küçüktür: E = 1.5·yc
      expect(specificEnergy(s, yc, q), closeTo(1.5 * yc, 1e-9));
      expect(specificEnergy(s, yc * 1.1, q), greaterThan(1.5 * yc));
      expect(specificEnergy(s, yc * 0.9, q), greaterThan(1.5 * yc));
    });

    test('kritik derinlik V kanal kapalı biçim yc = (2Q²/(g z²))^(1/5)', () {
      const s = ChannelSection.triangular(1.5, 1.5);
      const q = 0.4;
      expect(criticalDepth(s, q)!,
          closeTo(math.pow(2 * q * q / (gStd * 1.5 * 1.5), 1 / 5), 1e-9));
    });

    test('rejimler ve kritik eğim tutarlılığı (KT-014)', () {
      const s = ChannelSection.rectangular(1);
      final sc = criticalSlope(s, 0.5, 0.015);
      final yc = criticalDepth(s, 0.5)!;
      expect(normalDepth(s, 0.5, 0.015, sc)!.depth, closeTo(yc, 1e-7));
      expect(analyzeChannel(s, normalDepth(s, 0.5, 0.015, sc * 0.5)!.depth, 0.015, sc * 0.5).regime,
          FlowRegime.subcritical);
      expect(analyzeChannel(s, normalDepth(s, 0.5, 0.015, sc * 2)!.depth, 0.015, sc * 2).regime,
          FlowRegime.supercritical);
      expect(regimeOf(1.01), FlowRegime.critical);
      expect(isUnstableFroude(0.9), isTrue);
      expect(isUnstableFroude(0.8), isFalse);
    });

    test('gereken eğim ve gereken genişlik ters çözümleri', () {
      const s = ChannelSection.trapezoidal(1, 1.5, 1.5);
      final sl = requiredSlope(s, 0.5, 0.600272, 0.015);
      expect(sl, closeTo(0.0005, 1e-8));
      final b = requiredWidth(s, 0.5, 0.600272, 0.015, 0.0005)!;
      expect(b, closeTo(1.0, 1e-6));
      // Açık kanal ölçek benzerliği: k^(8/3)
      final q0 = manningFlowAt(s, 0.5, 0.015, 0.0005);
      final r = requiredSize(s, 0.5, q0 * 2, 0.015, 0.0005)!;
      expect(manningFlowAt(r.section, r.depth, 0.015, 0.0005), closeTo(q0 * 2, 1e-12));
      expect(r.section.width, closeTo(math.pow(2, 3 / 8), 1e-9));
    });

    test('dikdörtgen tüp: tam dolu P = 2(b+h), kısmi debi derinlikle monoton', () {
      const s = ChannelSection.rectTube(0.4, 0.3);
      expect(s.full.wettedPerimeter, closeTo(1.4, 1e-12));
      expect(s.full.pressurized, isTrue);
      var prev = 0.0;
      for (var i = 1; i < 30; i++) {
        final q = manningFlowAt(s, 0.3 * i / 30, 0.013, 0.001);
        expect(q, greaterThan(prev));
        prev = q;
      }
      final r = analyzeChannel(s, 0.3, 0.013, 0.001);
      expect(r.regime, FlowRegime.pressurized);
      expect(normalDepth(s, prev * 1.5, 0.013, 0.001), isNull);
    });

    test('anahtar eğrisi açık kanalda monoton artan', () {
      final c = ratingCurve(const ChannelSection.trapezoidal(1, 2, 1, height: 1.2), 0.02, 0.001);
      expect(c.length, 41);
      expect(c.first.flow, 0);
      for (var i = 1; i < c.length; i++) {
        expect(c[i].flow, greaterThan(c[i - 1].flow));
      }
    });

    test('Manning n geri hesabı (Manning hesaplayıcı)', () {
      const s = ChannelSection.rectangular(1);
      final g = s.at(0.5);
      expect(
          manningNFromFlow(
              flow: 0.295795, area: g.area, wettedPerimeter: g.wettedPerimeter, slope: 0.0005),
          closeTo(0.015, 1e-7));
    });
  });

  group('KT-018 hacim-ağırlık ve KT-019 uzama', () {
    test('boru hacmi ve cidar kütlesi kapalı biçim', () {
      const s = ChannelSection.circular(0.1);
      final v = channelVolume(s,
          length: 100,
          depth: 0.05,
          wallThickness: 0.005,
          materialDensity: 7850,
          fluidDensity: 998);
      expect(v.internalVolume, closeTo(math.pi * 0.01 / 4 * 100, 1e-12));
      expect(v.fluidVolume, closeTo(v.internalVolume / 2, 1e-12));
      expect(v.materialVolume, closeTo(math.pi / 4 * (0.11 * 0.11 - 0.01) * 100, 1e-12));
      expect(v.totalMass, closeTo(v.materialMass + v.fluidMass, 1e-9));
    });

    test('E10 genleşme: çelik α=12e-6, L=100 m, ΔT=40 K → 48 mm', () {
      expect(linearExpansion(12e-6, 100, 40) * 1000, closeTo(48, 1e-9));
    });
  });

  group('F10-7 savaklar', () {
    test('E10 Francis L=1.6, H=0.2 → 0.25652 m³/s = 15391.2 L/min (ekran)', () {
      final q = weirFlow(WeirKind.rectangularContracted, crestLength: 1.6, head: 0.2);
      expect(q, closeTo(0.25652, 1e-5));
      expect(q * 60000, closeTo(15391.2, 0.1));
    });

    test('E10 daralmasız 0.263097, Cipolletti 0.266021', () {
      expect(weirFlow(WeirKind.rectangularSuppressed, crestLength: 1.6, head: 0.2),
          closeTo(0.263097, 1e-6));
      expect(weirFlow(WeirKind.cipolletti, crestLength: 1.6, head: 0.2), closeTo(0.266021, 1e-6));
    });

    test('E10 90° V-çentik H=0.2: Cd=0.58 → 0.0245063 (2.48 sabitiyle 0.0244926)', () {
      final q = weirFlow(WeirKind.vNotch, head: 0.2);
      expect(q, closeTo(0.0245063, 1e-6));
      expect(rel(q, 0.0244926), lessThan(0.001));
    });

    test('savak yükü ters çözümü', () {
      for (final k in WeirKind.values) {
        final q = weirFlow(k, crestLength: 1.6, head: 0.2);
        expect(weirHead(k, flow: q, crestLength: 1.6)!, closeTo(0.2, 1e-8), reason: '$k');
      }
    });

    test('KT-021 uyarıları', () {
      expect(
          weirChecks(WeirKind.rectangularContracted,
              head: 0.2, crestLength: 1.6, sideContraction: 0.5, measureDistance: 1.5),
          containsAll([WeirWarning.sideContractionShort, WeirWarning.measurementTooClose]));
      expect(weirChecks(WeirKind.rectangularContracted, head: 0.2, crestLength: 0.7),
          contains(WeirWarning.crestTooShort));
      expect(weirChecks(WeirKind.rectangularContracted, head: 0.2, crestLength: 1.2),
          contains(WeirWarning.crestBelowPreferred));
      expect(
          weirChecks(WeirKind.rectangularContracted,
              head: 0.2, crestLength: 1.6, sideContraction: 0.6, measureDistance: 2),
          isEmpty);
      expect(weirChecks(WeirKind.vNotch, head: 0.7, notchAngleDeg: 120),
          containsAll([WeirWarning.vNotchHeadRange, WeirWarning.vNotchAngleRange]));
    });
  });

  test('Manning listesi: ekranda görülen kayıtlar ve geçerli aralıklar', () {
    expect(manningById('steel')!.n, 0.012);
    expect(manningById('aluminium')!.n, 0.011);
    final ids = <String>{};
    for (final m in manningMaterials) {
      expect(ids.add(m.id), isTrue, reason: 'yinelenen ${m.id}');
      expect(m.nMin <= m.n && m.n <= m.nMax, isTrue, reason: m.id);
      expect(m.tr.isNotEmpty && m.en.isNotEmpty, isTrue);
    }
  });
}
