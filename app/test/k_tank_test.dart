import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/tank/tank_core.dart';
import 'package:walc/modules/tank/tank_data.dart';
import 'package:walc/modules/tank/thermal_core.dart';

double rel(double a, double b) => ((a - b) / b).abs();

const hopper = TankGeometry(TankShape.hopper,
    length: 1, width: 1, bottomLength: 0.4, bottomWidth: 0.4, height: 2);

List<TankGeometry> allShapes() => const [
      TankGeometry(TankShape.rectangular, length: 2, width: 1.5, height: 1.2),
      TankGeometry(TankShape.verticalCylinder, diameter: 1.2, height: 2),
      TankGeometry(TankShape.horizontalCylinder, diameter: 1, length: 5),
      TankGeometry(TankShape.sphere, diameter: 2),
      TankGeometry(TankShape.frustum, diameter: 1, bottomDiameter: 0.4, height: 2),
      TankGeometry(TankShape.cone, diameter: 1, height: 1.5),
      hopper,
      TankGeometry(TankShape.pyramid, length: 1.2, width: 0.8, height: 1),
    ];

void main() {
  group('F10-10 hacim ve ağırlık', () {
    test('E10 yatay silindir (silindir-tank-hacim-agirlik-01 ekranı) birebir', () {
      const g = TankGeometry(TankShape.horizontalCylinder, diameter: 1, length: 5);
      final r = tankVolume(g,
          level: 0.6, wallThickness: 0.012, materialDensity: 7850, liquidDensity: 998);
      expect(r.capacity, closeTo(3.926991, 1e-6));
      expect(r.liquidVolume, closeTo(2.460142, 1e-6));
      expect(r.liquidUkGallons, closeTo(541.155, 0.001));
      expect(r.liquidUsGallons, closeTo(649.901, 0.001));
      expect(r.liquidMass, closeTo(2455.2215, 0.001));
      expect(r.shellVolume, closeTo(0.210523, 1e-6));
      expect(r.shellMass, closeTo(1652.603178, 0.001));
      expect(r.totalMass, closeTo(4107.824679, 0.002));
    });

    test('E10 kesik koni (konik-tank-hacim-agirlik-01 ekranı)', () {
      const g = TankGeometry(TankShape.frustum, diameter: 1, bottomDiameter: 0.4, height: 2);
      final r = tankVolume(g,
          level: 1.6, wallThickness: 0.012, materialDensity: 7850, liquidDensity: 998);
      expect(r.capacity, closeTo(0.816814, 1e-6));
      expect(r.liquidVolume, closeTo(0.538846, 1e-6));
      expect(r.liquidUkGallons, closeTo(118.529, 0.001));
      expect(r.liquidUsGallons, closeTo(142.348, 0.001));
      expect(r.liquidMass, closeTo(537.76828, 0.001));
      // Malzeme hacmi: ürün 0.055364 m³. Ürünün kesin kabuk yöntemi bilinmiyor (13-C madde 8);
      // en yakın varsayım (yatay kalınlıklı yanal kabuk + taban (r₂+t)) 0.0553779 → %0.03 fark.
      // Tolerans bu yüzden %0.1.
      expect(r.shellVolume, closeTo(0.0553779, 1e-6));
      expect(rel(r.shellVolume, 0.055364), lessThan(0.001));
      expect(rel(r.totalMass, 972.37206), lessThan(0.001));
    });

    test('E10 hazne h=1.6 → 0.68608 m³, tam 1.04 m³', () {
      expect(hopper.volumeAt(1.6), closeTo(0.68608, 1e-9));
      expect(hopper.capacity, closeTo(1.04, 1e-12));
    });

    test('küre yarı seviyede hacim = kapasitenin yarısı; kapasite πD³/6', () {
      const g = TankGeometry(TankShape.sphere, diameter: 2);
      expect(g.capacity, closeTo(math.pi * 8 / 6, 1e-12));
      expect(g.volumeAt(1), closeTo(g.capacity / 2, 1e-12));
      // yatay silindir de simetrik
      const c = TankGeometry(TankShape.horizontalCylinder, diameter: 1, length: 5);
      expect(c.volumeAt(0.5), closeTo(c.capacity / 2, 1e-12));
    });

    test('kapalı biçim kapasiteler: koni πD²H/12, piramit LWH/3', () {
      expect(const TankGeometry(TankShape.cone, diameter: 1, height: 1.5).capacity,
          closeTo(math.pi * 1.5 / 12, 1e-12));
      expect(const TankGeometry(TankShape.pyramid, length: 1.2, width: 0.8, height: 1).capacity,
          closeTo(1.2 * 0.8 / 3, 1e-12));
    });

    test('her şekil: V(h) monoton, dV/dh = A_s(h), ters çözüm, kalibrasyon tablosu', () {
      for (final g in allShapes()) {
        expect(g.isValid, isTrue);
        final top = g.totalHeight;
        var prev = -1.0;
        for (var i = 0; i <= 50; i++) {
          final h = top * i / 50;
          final v = g.volumeAt(h);
          expect(v, greaterThanOrEqualTo(prev), reason: '${g.shape}');
          prev = v;
          if (i > 0 && i < 50) {
            const dh = 1e-6;
            final num = (g.volumeAt(h + dh) - g.volumeAt(h - dh)) / (2 * dh);
            expect(num, closeTo(g.surfaceAreaAt(h), 1e-5 * math.max(1, g.surfaceAreaAt(h))),
                reason: '${g.shape} h=$h');
            expect(g.levelForVolume(v), closeTo(h, 1e-9), reason: '${g.shape}');
          }
        }
        final st = strappingTable(g);
        expect(st.length, 11);
        expect(st.last.volume, closeTo(g.capacity, 1e-12));
        expect(st.first.volume, 0);
      }
    });

    test('kabuk hacmi: ince cidarda ≈ t × iç yüzey; kapalı biçimler', () {
      for (final g in allShapes()) {
        const t = 1e-5;
        // Eğik yanlı şekillerde kalınlık yatay ölçülür (ürün örneğine en yakın yöntem, E10);
        // yüzey normali boyunca kalınlıktan eğim oranı (s/H) kadar küçük çıkar → eğik şekillerde
        // %10, düşey/küresel şekillerde %2 pay.
        const sloped = {TankShape.frustum, TankShape.cone, TankShape.hopper, TankShape.pyramid};
        expect(rel(g.shellVolume(t, roof: true), t * g.innerSurfaceArea(roof: true)),
            lessThan(sloped.contains(g.shape) ? 0.10 : 0.02),
            reason: '${g.shape}');
      }
      const sp = TankGeometry(TankShape.sphere, diameter: 2);
      expect(sp.shellVolume(0.01), closeTo(4 / 3 * math.pi * (math.pow(1.01, 3) - 1), 1e-12));
      const rc = TankGeometry(TankShape.rectangular, length: 2, width: 1, height: 1);
      // açık üst: yanlar (2.02·1.02 − 2)·1 + taban 2.02·1.02·0.01
      expect(rc.shellVolume(0.01), closeTo((2.02 * 1.02 - 2) + 2.02 * 1.02 * 0.01, 1e-12));
    });
  });

  group('F10-8 / F10-9 boşalma', () {
    const spec = DrainSpec(
        tank: hopper,
        outletShape: OutletShape.circular,
        outletSize: 0.05,
        cd: 0.80,
        startLevel: 1.6);

    test('E10 çıkış debisi 50 mm kare kenar H=1.6 → 0.0087994 (ekran 0.008799)', () {
      expect(outletFlow(spec, 1.6), closeTo(0.00879944, 1e-8));
    });

    test('E10 hazne boşalma adımları ve toplam 121.5 s (dikdortgen-hunisi-bosalma-01)', () {
      final r = drainTime(spec);
      const expT = [13.7, 26.5, 38.7, 50.1, 60.9, 71.2, 81.1, 91.0, 101.6, 121.5];
      const expV = [0.117, 0.222, 0.314, 0.395, 0.466, 0.526, 0.578, 0.621, 0.657, 0.686];
      expect(r.steps.length, 10);
      for (var i = 0; i < 10; i++) {
        expect(r.steps[i].time!, closeTo(expT[i], 0.06), reason: 'adım $i');
        // Ürün tablosu geometrik hacimden 0.0007'ye kadar sapıyor (0.52666 → 0.526, 0.22176 → 0.222);
        // muhtemelen hacmi debi × zaman adımlarından biriktiriyor. Geometrik hacim (F10-10) bizimki,
        // tolerans 0.001 m³.
        expect(r.steps[i].discharged, closeTo(expV[i], 0.001), reason: 'adım $i');
        expect(r.steps[i].level, closeTo(1.6 - 0.16 * (i + 1), 1e-12));
      }
      expect(r.totalTime!, closeTo(121.5, 0.06));
      expect(r.initialFlow, closeTo(0.0087994, 1e-7));
      expect(r.warnings, contains(DrainWarning.lowLevelVortex));
      // eğri artan zaman, azalan seviye
      for (var i = 1; i < r.curve.length; i++) {
        expect(r.curve[i].time, greaterThan(r.curve[i - 1].time));
        expect(r.curve[i].level, lessThan(r.curve[i - 1].level));
      }
      expect(r.curve.last.time, closeTo(r.totalTime!, 0.2));
    });

    test('E10 dik silindir D=1, 1→0 m, 25 mm keskin: kapalı biçim 1184.53 s', () {
      const g = TankGeometry(TankShape.verticalCylinder, diameter: 1, height: 1.2);
      const s = DrainSpec(
          tank: g, outletShape: OutletShape.circular, outletSize: 0.025, cd: 0.61, startLevel: 1);
      final closed = drainTimePrismatic(
          surfaceArea: math.pi / 4, outletArea: s.area, cd: 0.61, h1: 1, h2: 0);
      expect(closed, closeTo(1184.53, 0.01));
      expect(drainTime(s).totalTime!, closeTo(closed, 0.01));
      // ara seviye için de kapalı biçim
      const s2 = DrainSpec(
          tank: g,
          outletShape: OutletShape.circular,
          outletSize: 0.025,
          cd: 0.61,
          startLevel: 1,
          endLevel: 0.3);
      expect(
          drainTime(s2).totalTime!,
          closeTo(
              drainTimePrismatic(
                  surfaceArea: math.pi / 4, outletArea: s.area, cd: 0.61, h1: 1, h2: 0.3),
              0.01));
    });

    test('sabit giriş debisi: denge seviyesi ve ulaşılamayan son seviye', () {
      const g = TankGeometry(TankShape.verticalCylinder, diameter: 1, height: 2);
      const base = DrainSpec(
          tank: g, outletShape: OutletShape.circular, outletSize: 0.025, cd: 0.61, startLevel: 1.5);
      final qAt05 = outletFlow(base, 0.5);
      final s = DrainSpec(
          tank: g,
          outletShape: OutletShape.circular,
          outletSize: 0.025,
          cd: 0.61,
          startLevel: 1.5,
          inflow: qAt05);
      final r = drainTime(s);
      expect(r.equilibriumLevel!, closeTo(0.5, 1e-9));
      expect(r.warnings, contains(DrainWarning.cannotReachEnd));
      expect(r.totalTime, isNull);
      expect(r.steps.first.time, isNotNull); // 1.35 m > denge
      // Girişli boşalma girişsizden yavaştır
      const fast = DrainSpec(
          tank: g,
          outletShape: OutletShape.circular,
          outletSize: 0.025,
          cd: 0.61,
          startLevel: 1.5,
          endLevel: 0.8);
      final slow = DrainSpec(
          tank: g,
          outletShape: OutletShape.circular,
          outletSize: 0.025,
          cd: 0.61,
          startLevel: 1.5,
          endLevel: 0.8,
          inflow: qAt05);
      expect(drainTime(slow).totalTime!, greaterThan(drainTime(fast).totalTime!));
      final none = DrainSpec(
          tank: g,
          outletShape: OutletShape.circular,
          outletSize: 0.025,
          cd: 0.61,
          startLevel: 1.5,
          inflow: outletFlow(base, 1.5) * 1.1);
      expect(drainTime(none).warnings, contains(DrainWarning.noDrain));
    });

    test('doldurma: kapalı çıkışta t = ΔV / Q_giriş; açık çıkışta daha uzun / denge', () {
      const g = TankGeometry(TankShape.sphere, diameter: 2);
      const closed = DrainSpec(
          tank: g,
          outletShape: OutletShape.circular,
          outletSize: 0,
          cd: 0.61,
          startLevel: 0.2,
          endLevel: 1.8,
          inflow: 0.01);
      final r = fillTime(closed);
      expect(r.totalTime!, closeTo((g.volumeAt(1.8) - g.volumeAt(0.2)) / 0.01, 1e-3));
      expect(r.steps.last.discharged, closeTo(g.volumeAt(1.8) - g.volumeAt(0.2), 1e-12));
      const open = DrainSpec(
          tank: g,
          outletShape: OutletShape.circular,
          outletSize: 0.02,
          cd: 0.61,
          startLevel: 0.2,
          endLevel: 1.8,
          inflow: 0.01);
      expect(fillTime(open).totalTime!, greaterThan(r.totalTime!));
      const big = DrainSpec(
          tank: g,
          outletShape: OutletShape.circular,
          outletSize: 0.08,
          cd: 0.61,
          startLevel: 0.2,
          endLevel: 1.8,
          inflow: 0.01);
      final rb = fillTime(big);
      expect(rb.warnings, contains(DrainWarning.cannotReachEnd));
      expect(outletFlow(big, rb.equilibriumLevel!), closeTo(0.01, 1e-9));
    });

    test('çıkış borusu: düşey düşü hızlandırır, yatay boru sürtünmesi yavaşlatır', () {
      final base = drainTime(spec).totalTime!;
      const drop = DrainSpec(
          tank: hopper,
          outletShape: OutletShape.circular,
          outletSize: 0.05,
          cd: 0.80,
          startLevel: 1.6,
          pipeDrop: 1);
      const pipe = DrainSpec(
          tank: hopper,
          outletShape: OutletShape.circular,
          outletSize: 0.05,
          cd: 0.80,
          startLevel: 1.6,
          pipeLength: 4);
      expect(drainTime(drop).totalTime!, lessThan(base));
      expect(drainTime(pipe).totalTime!, greaterThan(base));
      // Borulu debi: H = (1/Cd² + fL/D)v²/2g sağlanır
      final q = outletFlow(pipe, 1.6);
      expect(q, lessThan(outletFlow(spec, 1.6)));
    });

    test('her şekil sayısal integral ile hacim dengesi: Σ Q·dt ≈ boşalan hacim', () {
      for (final g in allShapes()) {
        final s = DrainSpec(
            tank: g,
            outletShape: OutletShape.square,
            outletSize: 0.04,
            cd: 0.61,
            startLevel: g.totalHeight * 0.9,
            endLevel: g.totalHeight * 0.1);
        final r = drainTime(s, curvePoints: 400);
        var vol = 0.0;
        for (var i = 1; i < r.curve.length; i++) {
          final a = r.curve[i - 1], b = r.curve[i];
          vol += 0.5 * (outletFlow(s, a.level) + outletFlow(s, b.level)) * (b.time - a.time);
        }
        final expected = g.volumeAt(s.startLevel) - g.volumeAt(s.endLevel);
        expect(rel(vol, expected), lessThan(0.002), reason: '${g.shape}');
      }
    });
  });

  group('KT-019 / KT-026 ısıl genleşme', () {
    test('Kell su yoğunluğu (E09): 20 °C 998.20, 60 °C 983.20', () {
      expect(waterDensityKell(20), closeTo(998.20, 0.01));
      expect(waterDensityKell(60), closeTo(983.20, 0.01));
    });

    test('su genleşmesi 10→80 °C ve net genleşme hacmi', () {
      final dv = waterVolumeExpansion(1, 10, 80);
      expect(dv, closeTo(waterDensityKell(10) / waterDensityKell(80) - 1, 1e-12));
      expect(dv, closeTo(0.0283, 0.0005)); // tipik ~%2.8
      final net = netExpansionVolume(
          liquidExpansion: dv, alphaShell: 12e-6, tankVolume: 1, deltaT: 70);
      expect(net, closeTo(dv - 3 * 12e-6 * 70, 1e-12));
      expect(linearExpansion(12e-6, 2, 50), closeTo(1.2e-3, 1e-12));
    });
  });

  test('veri tabloları: çıkış Cd değerleri ve malzemeler', () {
    expect(outletTypes.map((o) => o.cd).toList(), [0.98, 0.80, 0.61, 0.51]);
    expect(shellMaterialById('steel').density, 7850);
    expect(outletTypeById('yok').cd, 0.80);
    for (final m in shellMaterials) {
      expect(m.density > 0 && m.alpha > 0, isTrue);
    }
  });
}
