// Lane S — tek boru (sıvı) çekirdek testleri.
// Doğrulama vakaları: yayımlanmış vakaların iç listesi, depoda yok (`tb-sivi-*` ve eşlendikleri
// `ag-sivi-*`), TB-021 video örneği. Her testte vaka kimliği ve tolerans gerekçesi yazılıdır.
// "Yazılım" = karşılaştırılan ürünün doğrulama belgesindeki sonuç; "yayımlanan" = kaynak kitap değeri.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/hydraulics.dart' show gravity;
import 'package:walc/modules/single/single_core.dart';

// Birim dönüşümleri (11-birim-donusumleri; tanımlı değerler).
const ft = 0.3048;
const inch = 0.0254;
const gpm = 3.785411784e-3 / 60; // US gal/min → m³/s
const psi = 6894.757293168;
const bbl = 0.158987294928; // varil, m³
const lbft3 = 16.01846337; // lb/ft³ → kg/m³

/// Bağıl fark.
double rel(double a, double b) => (a - b).abs() / b.abs();

Matcher within(double expected, double relTol) =>
    predicate<double>((v) => rel(v, expected) <= relTol,
        'within ${(relTol * 100).toStringAsFixed(2)} % of $expected');

void main() {
  group('Basınç kaybı bul (tb-sivi-basinc-*)', () {
    test('tb-sivi-basinc-09a: dökme demir, su, 12 in, 1000 ft, 5 ft/s', () {
      // ν = 1.217e-5 ft²/s; yalnız yük kaybı istendiğinden ρ = 1000 alınır (sonucu etkilemez).
      const d = 12 * inch;
      final nu = 1.217e-5 * ft * ft;
      final pipe = SinglePipe(rho: 1000, mu: 1000 * nu, diameter: d, roughness: 0.0008 * d, length: 1000 * ft);
      final r = solvePressureDrop(pipe, flow: flowFromVelocity(5 * ft, d));
      expect(r.ok, isTrue);
      // Yazılım 7.552 ft, Re 410868, f 0.019438; yayımlanan 7.5 ft.
      // %0.2: ν yuvarlanmış verilmiş (Re farkı %0.005), f farkı %0.07.
      expect(r.hTotal / ft, within(7.552, 0.002));
      expect(r.re, within(410868, 0.001));
      expect(r.f, within(0.019438, 0.002));
      expect(r.regime, FlowRegime.turbulent);
      expect(r.hTotal / ft, within(7.5, 0.01)); // yayımlanan (2 anlamlı basamak)
    });

    test('tb-sivi-basinc-09b: aynı boru, orta akaryakıt (ν = 4.75e-5 ft²/s)', () {
      // CSV'de "0.858 ft²/s" yazıyor; 0.858 özgül ağırlıktır. Yazılımın Re'si (105267) ile tutarlı ν,
      // kaynak kitabın orta akaryakıt (60 °F) değeri 4.75e-5 ft²/s'dir.
      const d = 12 * inch;
      final nu = 4.75e-5 * ft * ft;
      final pipe = SinglePipe(rho: 858, mu: 858 * nu, diameter: d, roughness: 0.0008 * d, length: 1000 * ft);
      final r = solvePressureDrop(pipe, flow: flowFromVelocity(5 * ft, d));
      expect(r.hTotal / ft, within(8.297, 0.002));
      expect(r.re, within(105267, 0.001));
      expect(r.f, within(0.021356, 0.002));
    });

    test('tb-sivi-basinc-10: 16 in (et 0.375 in), su 1.004008 cSt, 3000 gpm, 1000 ft', () {
      // İç çap 15.25 in (yazılım Re'si bununla tutuyor); 20 °C su ρ = 998.2 kg/m³.
      const d = 15.25 * inch;
      const pipe = SinglePipe(rho: 998.2, mu: 998.2 * 1.004008e-6, diameter: d, roughness: 0.002 * inch, length: 1000 * ft);
      final r = solvePressureDrop(pipe, flow: 3000 * gpm);
      // Yazılım 2.122 psi, Re 619659, f 0.014442; yayımlanan 2.12 psi. %0.1: ρ yuvarlaması.
      expect(r.dpFriction / psi, within(2.122, 0.001));
      expect(r.re, within(619659, 0.001));
      expect(r.f, within(0.014442, 0.001));
    });

    test('tb-sivi-basinc-11: laminer yağ, 4 in (0.1016 m), 150 gpm, 1000 ft', () {
      // μ = 0.0718 Pa·s, ρ = 876; pürüzlülük 0.001811 in (laminerde etkisiz).
      const pipe = SinglePipe(rho: 876, mu: 0.0718, diameter: 0.1016, roughness: 0.001811 * inch, length: 304.8);
      final r = solvePressureDrop(pipe, flow: 150 * gpm);
      // Yazılım 30.244 ft, Re 1447; yayımlanan 30.2 ft, 1450.
      expect(r.regime, FlowRegime.laminar);
      expect(r.f, closeTo(64 / r.re, 1e-12));
      expect(r.hTotal / ft, within(30.244, 0.001));
      expect(r.re, within(1447, 0.001));
    });

    test('tb-sivi-basinc-12: laminer yağ, dökme demir 300 mm, 3000 m, 0.0444 m³/s', () {
      // μ = 0.101 Pa·s, özgül ağırlık 0.850 → ρ = 850.
      const pipe = SinglePipe(rho: 850, mu: 0.101, diameter: 0.3, roughness: 0.26e-3, length: 3000);
      final r = solvePressureDrop(pipe, flow: 0.0444);
      // Yazılım 8.118 m, Re 1586, f 0.040356; yayımlanan 8.14 m.
      expect(r.hTotal, within(8.118, 0.0005));
      expect(r.re, within(1586, 0.001));
      expect(r.f, within(0.040356, 0.0005));
      expect(r.hTotal, within(8.14, 0.005));
    });

    test('tb-sivi-basinc-01 (ag-sivi-01): petrol, NPS16 et 0.25 in, 1 mil, 4000 varil/h', () {
      // SG 0.85, ν = 10 cSt. Pürüzlülük girdide yok → ticari çelik 0.046 mm varsayıldı;
      // tolerans %0.5 bu varsayım yüzünden (0.045–0.05 mm aralığı ±%0.2 değiştirir).
      const d = 15.5 * inch;
      const pipe = SinglePipe(rho: 850, mu: 850 * 10e-6, diameter: d, roughness: 0.046e-3, length: 1609.344);
      final r = solvePressureDrop(pipe, flow: 4000 * bbl / 3600);
      expect(r.hTotal / ft, within(29.930, 0.005)); // yazılım
      expect(r.hTotal / ft, within(29.908, 0.005)); // yayımlanan
      expect(r.re, within(57130, 0.0005));
      expect(r.velocity / ft, within(4.761, 0.001));
      expect(r.f, within(0.02078, 0.005));
    });

    test('tb-sivi-basinc-02 (ag-sivi-02): benzin 15 km, +200 m, teslim 4 kPa, 990 m³/h → pompa basıncı', () {
      // DN500 dış çap 500 mm, et 10 mm → iç çap 480 mm (yazılım hızı 1.520 m/s ile tutuyor).
      // SG 0.736 → ρ = 736; ν = 0.6 cSt; tek boru belgesinde pürüzlülük 0.05 mm girdi.
      // Çıkış basıncı 4 kPa iken gereken giriş basıncı = 4 kPa + Δp.
      const pipe = SinglePipe(rho: 736, mu: 736 * 0.6e-6, diameter: 0.48, roughness: 0.05e-3, length: 15000, dz: 200);
      final r = solvePressureDrop(pipe, flow: 990 / 3600);
      final pump = (4000 + r.dpTotal) / 1000;
      // Tek boru yazılımı 1796.49 kPa (ağ yazılımı 1800.493); %0.3 ρ yorumu (736 / 0.736·ρsu).
      expect(pump, within(1796.49, 0.003));
      // Yayımlanan 1792 kPa (Moody'den f = 0.013 okunmuş): %0.6.
      expect(pump, within(1792, 0.006));
      expect(r.re, within(1215768, 0.0005));
      expect(r.f, within(0.01329, 0.002));
      expect(r.hElevation, 200);
    });

    test('tb-sivi-basinc-04 (ag-sivi-26): asbestli çimento DN200, 400 m, 360 m³/h, 10 °C su', () {
      // ν(10 °C) = 1.306e-6. Ürünün asbestli çimento pürüzlülüğü belgede yok; 0.05 mm
      // (tipik 0.025–0.1 mm aralığı) yazılımın toplam kaybını verir → tolerans %0.5.
      const pipe = SinglePipe(rho: 999.7, mu: 999.7 * 1.306e-6, diameter: 0.2, roughness: 0.05e-3, length: 400);
      final r = solvePressureDrop(pipe, flow: 0.1);
      expect(r.hTotal, within(16.425, 0.005)); // yazılım
      expect(r.hTotal, within(16.4, 0.005)); // yayımlanan
      expect(r.velocity, within(3.183, 0.001));
      expect(r.re, within(487458, 0.001));
    });

    test('tb-sivi-basinc-06 (ag-sivi-28): SAE 10 yağ, 3 in Sch 40, 115 gpm → 100 ft başına Δp', () {
      // μ = 95 cP, ρ = 54.64 lb/ft³; iç çap 3.068 in.
      const pipe = SinglePipe(rho: 54.64 * lbft3, mu: 0.095, diameter: 3.068 * inch, roughness: 0.0018 * inch, length: 100 * ft);
      final r = solvePressureDrop(pipe, flow: 115 * gpm);
      expect(r.regime, FlowRegime.laminar);
      expect(r.dpTotal / psi, within(3.3665, 0.001)); // yazılım
      expect(r.velocity / ft, within(4.991, 0.001));
      expect(r.re, within(1092, 0.002));
      // Yayımlanan 3.40 psi (hız 5.0 ft/s yuvarlanmış): %1.
      expect(r.dpTotal / psi, within(3.40, 0.012));
    });

    test('TB-021 (video): su 20 °C, 52.5 mm, 10 m, 0.003 m³/s, pürüzlülük 0.045999 mm', () {
      const pipe = SinglePipe(rho: 998, mu: 1.002e-3, diameter: 0.0525, roughness: 0.045999e-3, length: 10);
      final r = solvePressureDrop(pipe, flow: 0.003);
      expect(r.re, within(72464, 0.0005));
      expect(r.f, within(0.022538, 0.001));
      expect(r.hFriction, within(0.420292, 0.001));
      expect(r.velocity, within(1.39, 0.005));
    });
  });

  group('Debi bul (tb-sivi-debi-*)', () {
    test('tb-sivi-debi-03: iki rezervuar, 4 in PVC, 6000 ft, 150 ft seviye farkı', () {
      // 20 °C su ν = 1.004e-6; iç çap 4.000 in (yazılım Re'si ile tutuyor); PVC pürüzlülüğü 0.005 mm
      // (CSV'de yok; ürünün PVC değeri — 13 §B madde 12). Yerel kayıp yok, seviye farkının tamamı sürtünme.
      const pipe = SinglePipe(rho: 998.2, mu: 998.2 * 1.004e-6, diameter: 4 * inch, roughness: 0.005e-3, length: 6000 * ft);
      // Δp = ρ·g·150 ft (seviye farkı basınç olarak), kot farkı 0.
      final r = solveFlow(pipe, pressureDrop: 998.2 * gravity * 150 * ft);
      expect(r.ok, isTrue);
      expect(r.converged, isTrue);
      expect(r.flow, within(0.014130, 0.001)); // yazılım
      expect(r.flow, within(0.0141, 0.003)); // yayımlanan
      expect(r.f, within(0.016401, 0.001));
      expect(r.re, within(176365, 0.001));
    });

    test('tb-sivi-debi-03 aynı vaka kot farkıyla: rezervuar seviyeleri dz = −150 ft, Δp = 0', () {
      // Aynı problemi kot farkı olarak vermek aynı debiyi vermeli (F05-1).
      const pipe = SinglePipe(rho: 998.2, mu: 998.2 * 1.004e-6, diameter: 4 * inch, roughness: 0.005e-3, length: 6000 * ft, dz: -150 * ft);
      final r = solveFlow(pipe, pressureDrop: 0);
      expect(r.flow, within(0.014130, 0.001));
    });

    test('tb-sivi-debi-01 (ag-sivi-17): 96 in yeni dökme demir, 1000 ft\'te 1.5 ft kayıp', () {
      // ν = 1.21e-5 ft²/s; dökme demir pürüzlülüğü 0.00085 ft (0.26 mm, ders kitabı değeri).
      const d = 96 * inch;
      final nu = 1.21e-5 * ft * ft;
      final pipe = SinglePipe(rho: 1000, mu: 1000 * nu, diameter: d, roughness: 0.00085 * ft, length: 1000 * ft);
      final r = solveFlow(pipe, pressureDrop: 1000 * gravity * 1.5 * ft);
      // Yazılım 395.58 ft³/s, f 0.01247; yayımlanan 397 ft³/s. %0.4 tolerans pürüzlülük varsayımından.
      expect(r.flow / (ft * ft * ft), within(395.58, 0.004));
      expect(r.flow / (ft * ft * ft), within(397, 0.004));
      expect(r.f, within(0.01247, 0.004));
    });
  });

  group('Çap bul (tb-sivi-cap-*)', () {
    const nu15 = 1.139e-6; // 15 °C su
    const rho15 = 999.1;
    const base = SinglePipe(rho: rho15, mu: rho15 * nu15, diameter: 0, roughness: 0.03e-3, length: 20000);
    final dp160 = rho15 * gravity * 160; // 160 m seviye farkı

    test('tb-sivi-cap-01: yerel kayıp yok, 191.1 L/s → 350 mm', () {
      final r = solveDiameter(base, flow: 0.1911, pressureDrop: dp160);
      expect(r.converged, isTrue);
      expect(r.diameter * 1000, within(350.05, 0.0005)); // yazılım
      expect(r.diameter * 1000, within(350, 0.0005)); // yayımlanan
    });

    test('tb-sivi-cap-01: yerel kayıp yok, 271.5 L/s → 400 mm', () {
      final r = solveDiameter(base, flow: 0.2715, pressureDrop: dp160);
      expect(r.diameter * 1000, within(400.01, 0.0005));
    });

    test('tb-sivi-cap-01: yerel kayıp 10V²/2g, 269.4 L/s → 400 mm', () {
      final r = solveDiameter(base.copyWith(fittings: const [PipeFitting(k: 10)]), flow: 0.2694, pressureDrop: dp160);
      expect(r.diameter * 1000, within(400.02, 0.0005));
    });

    test('tb-sivi-cap-01: yerel kayıp 10V²/2g, 250 L/s → 388.78 mm (Re, f, v)', () {
      final r = solveDiameter(base.copyWith(kEntrance: 0.5, kExit: 1, fittings: const [PipeFitting(k: 8.5)]),
          flow: 0.25, pressureDrop: dp160);
      expect(r.diameter * 1000, within(388.78, 0.0005));
      expect(r.re, within(718744, 0.001));
      expect(r.f, within(0.013560, 0.001));
      expect(r.velocity, within(2.11, 0.003));
      // Toplam kayıp tam olarak izin verilen değere eşit.
      expect(r.dpTotal, within(dp160, 1e-9));
    });

    test('tb-sivi-cap-03: galvanizli çelik, 180 m, 85 L/s, 9 m kayıp', () {
      // ν = 1.14 mm²/s; galvanizli çelik pürüzlülüğü 0.15 mm (ders kitabı değeri, CSV'de yok).
      const pipe = SinglePipe(rho: 999.1, mu: 999.1 * 1.14e-6, diameter: 0, roughness: 0.15e-3, length: 180);
      final r = solveDiameter(pipe, flow: 0.085, pressureDrop: 999.1 * gravity * 9);
      expect(r.diameter, within(0.187287, 0.001)); // yazılım
      expect(r.diameter, within(0.1867, 0.005)); // yayımlanan
      // Yayımlanan değer Fanning: Darcy/4.
      expect(r.f / 4, within(0.00482325, 0.002));
      expect(r.re, within(506386, 0.002));
    });

    test('tb-sivi-cap-04: ağır akaryakıt, laminer, 300 m, 0.0222 m³/s, 6.7 m kayıp', () {
      // ν = 2.05e-4 m²/s, SG 0.912. Laminerde kayıp çapın dördüncü kuvvetiyle; kapalı çözüm 0.17058 m.
      const pipe = SinglePipe(rho: 912, mu: 912 * 2.05e-4, diameter: 0, roughness: 0.045e-3, length: 300);
      final r = solveDiameter(pipe, flow: 0.0222, pressureDrop: 912 * gravity * 6.7);
      expect(r.regime, FlowRegime.laminar);
      final exact = math.pow(128 * 2.05e-4 * 300 * 0.0222 / (math.pi * gravity * 6.7), 0.25).toDouble();
      expect(r.diameter, within(exact, 1e-9));
      expect(r.diameter, within(0.171, 0.003)); // yazılım (3 basamak gösterim)
      expect(r.diameter, within(0.170, 0.004)); // yayımlanan
      expect(r.re, within(808, 0.002));
    });
  });

  group('Uzunluk bul (tb-sivi-uzunluk-*)', () {
    // 60 °F su: ρ = 999.0 kg/m³, μ = 1.12 cP (genel-bilgi tablo değeri); Sch 40 çelik 0.0018 in.
    test('tb-sivi-uzunluk-01: 4 in Sch 40, 1.1140 ft³/s, 5.65 psi → 100 ft', () {
      const pipe = SinglePipe(rho: 999.0, mu: 1.12e-3, diameter: 4.026 * inch, roughness: 0.0018 * inch, length: 0);
      final r = solveLength(pipe, flow: 1.1140 * ft * ft * ft, pressureDrop: 5.65 * psi);
      expect(r.ok, isTrue);
      // Yazılım 100.132 ft, yayımlanan 100 ft. %0.3: 60 °F su özelliği varsayımı.
      expect(r.length / ft, within(100.132, 0.003));
      expect(r.velocity / ft, within(12.6, 0.001));
    });

    test('tb-sivi-uzunluk-02: 14 in Sch 40, 2.005 ft³/s, 0.047 psi → 100 ft', () {
      const pipe = SinglePipe(rho: 999.0, mu: 1.12e-3, diameter: 13.124 * inch, roughness: 0.0018 * inch, length: 0);
      final r = solveLength(pipe, flow: 2.005 * ft * ft * ft, pressureDrop: 0.047 * psi);
      expect(r.length / ft, within(99.99, 0.003));
      expect(r.velocity / ft, within(2.13, 0.003));
    });

    test('tb-sivi-uzunluk-03: iki rezervuar, 200 mm, 48.41 L/s, 50 m, K = 0.5 + 10 + 1', () {
      const pipe = SinglePipe(
        rho: 999.1,
        mu: 999.1 * 1.139e-6,
        diameter: 0.2,
        roughness: 0.03e-3,
        length: 0,
        kEntrance: 0.5,
        kExit: exitK,
        fittings: [PipeFitting(k: 10, label: 'vana')],
      );
      final r = solveLength(pipe, flow: 0.04841, pressureDrop: 999.1 * gravity * 50);
      expect(r.length, within(4996.5, 0.0005)); // yazılım
      expect(r.length, within(5000, 0.001)); // yayımlanan (debi 2 ondalığa yuvarlanmış)
    });
  });

  group('Gidiş-dönüş (round trip)', () {
    final cases = <(String, SinglePipe, double)>[
      ('türbülans su', const SinglePipe(rho: 998.2, mu: 1.002e-3, diameter: 0.1023, roughness: 0.046e-3, length: 250, dz: 12, fittings: [PipeFitting(k: 0.75, qty: 6), PipeFitting(k: 6, atOutlet: true)], kEntrance: 0.5, kExit: 1), 0.02),
      ('laminer yağ', const SinglePipe(rho: 880, mu: 0.25, diameter: 0.08, roughness: 0.045e-3, length: 120, dz: -3, fittings: [PipeFitting(k: 2.0, qty: 2)]), 0.004),
      ('geçiş bölgesi', const SinglePipe(rho: 998.2, mu: 1.002e-3, diameter: 0.02, roughness: 0.0015e-3, length: 15, dz: 1), 0.00005),
      ('düz yatay, bağlantısız', const SinglePipe(rho: 1000, mu: 1e-3, diameter: 0.3, roughness: 0.1e-3, length: 2000), 0.15),
    ];
    for (final (name, pipe, q) in cases) {
      test('$name: ΔP → Q, D, L geri bulunur', () {
        final pr = solvePressureDrop(pipe, flow: q);
        expect(pr.ok, isTrue);
        final dp = pr.dpTotal;
        final fq = solveFlow(pipe, pressureDrop: dp);
        expect(fq.flow, within(q, 1e-9), reason: 'debi');
        final fd = solveDiameter(pipe, flow: q, pressureDrop: dp);
        expect(fd.diameter, within(pipe.diameter, 1e-9), reason: 'çap');
        final fl = solveLength(pipe, flow: q, pressureDrop: dp);
        expect(fl.length, within(pipe.length, 1e-9), reason: 'uzunluk');
        if (name == 'geçiş bölgesi') expect(pr.regime, FlowRegime.transition);
        if (name == 'laminer yağ') expect(pr.regime, FlowRegime.laminar);
      });
    }

    test('Hazen-Williams yöntemiyle de gidiş-dönüş', () {
      const pipe = SinglePipe(rho: 998.2, mu: 1.002e-3, diameter: 0.15, length: 800, dz: 5, method: FrictionMethod.hazenWilliams, hwC: 130, fittings: [PipeFitting(k: 3)]);
      final dp = solvePressureDrop(pipe, flow: 0.03).dpTotal;
      expect(solveFlow(pipe, pressureDrop: dp).flow, within(0.03, 1e-9));
      expect(solveDiameter(pipe, flow: 0.03, pressureDrop: dp).diameter, within(0.15, 1e-9));
      expect(solveLength(pipe, flow: 0.03, pressureDrop: dp).length, within(800, 1e-9));
    });
  });

  group('Hazen-Williams ↔ Darcy-Weisbach', () {
    test('F03-3 örneği: L = 1000 ft, C = 120, 500 gpm, d = 6.065 in → SI biçimi 22.59 ft', () {
      final h = hazenWilliamsHead(q: 500 * gpm, d: 6.065 * inch, length: 1000 * ft, c: 120);
      expect(h / ft, within(22.59, 0.002));
    });

    test('F03-3 örneği: aynı boru D-W (e = 0.045 mm, ν = 1.13 cSt) → 16.48 ft', () {
      const pipe = SinglePipe(rho: 999, mu: 999 * 1.13e-6, diameter: 6.065 * inch, roughness: 0.045e-3, length: 1000 * ft);
      final s = solveSingle(pipe, SingleUnknown.pressureDrop, flow: 500 * gpm);
      expect(s.main.hFriction / ft, within(16.48, 0.002));
      expect(s.alt!.method, FrictionMethod.hazenWilliams);
      // H-W C = 140 (varsayılan) ile yeni boruda D-W'ye yakın, C=120 daha yüksek kayıp verir.
      final s120 = solveSingle(pipe.copyWith(hwC: 120), SingleUnknown.pressureDrop, flow: 500 * gpm);
      expect(s120.alt!.hFriction / ft, within(22.59, 0.002));
      expect(s120.altDiffPercent!, within(37.1, 0.02));
    });

    test('Temiz su, büyük çap: C = 140 ile D-W arasında fark %10 içinde', () {
      const pipe = SinglePipe(rho: 998.2, mu: 1.002e-3, diameter: 0.2, roughness: 0.0015e-3, length: 1000);
      final s = solveSingle(pipe, SingleUnknown.flow, pressureDrop: 50000);
      expect(s.main.ok && s.alt!.ok, isTrue);
      expect(s.altDiffPercent!.abs(), lessThan(10));
      expect(s.alt!.warnings, isNot(contains(SingleWarning.hwFluidNotWater)));
    });

    test('H-W yağ ve küçük çapta uyarı verir', () {
      const pipe = SinglePipe(rho: 880, mu: 0.05, diameter: 0.025, length: 10, method: FrictionMethod.hazenWilliams);
      final r = solvePressureDrop(pipe, flow: 0.0005);
      expect(r.warnings, containsAll([SingleWarning.hwFluidNotWater, SingleWarning.hwSmallDiameter, SingleWarning.hwNotTurbulent]));
    });
  });

  group('Hata ve uyarılar (NaN yerine neden)', () {
    const pipe = SinglePipe(rho: 998.2, mu: 1.002e-3, diameter: 0.05, roughness: 0.046e-3, length: 50, dz: 20);

    test('Kot farkı mevcut basınç farkını aşıyor → akış yok', () {
      final r = solveFlow(pipe, pressureDrop: 998.2 * gravity * 15);
      expect(r.ok, isFalse);
      expect(r.failure, SingleFailure.elevationExceedsDrop);
      expect(solveDiameter(pipe, flow: 0.001, pressureDrop: 998.2 * gravity * 15).failure, SingleFailure.elevationExceedsDrop);
      expect(solveLength(pipe, flow: 0.001, pressureDrop: 998.2 * gravity * 15).failure, SingleFailure.elevationExceedsDrop);
    });

    test('Bağlantı elemanları + kot izin verilen kaybı aşıyor → uzunluk için pay yok', () {
      final r = solveLength(pipe.copyWith(fittings: const [PipeFitting(k: 1000)]), flow: 0.003, pressureDrop: 998.2 * gravity * 21);
      expect(r.failure, SingleFailure.fixedLossesExceedDrop);
    });

    test('Geçersiz girdi', () {
      expect(solvePressureDrop(pipe.copyWith(rho: 0), flow: 0.001).failure, SingleFailure.invalidInput);
      expect(solvePressureDrop(pipe.copyWith(diameter: -1), flow: 0.001).failure, SingleFailure.invalidInput);
      expect(solvePressureDrop(pipe, flow: double.nan).failure, SingleFailure.invalidInput);
      expect(solveDiameter(pipe, flow: 0, pressureDrop: 1e6).failure, SingleFailure.invalidInput);
    });

    test('Sıfır debide yalnız kot basıncı, NaN yok', () {
      final r = solvePressureDrop(pipe, flow: 0);
      expect(r.ok, isTrue);
      expect(r.regime, FlowRegime.none);
      expect(r.dpTotal, within(998.2 * gravity * 20, 1e-12));
      expect(r.gradient, 0);
    });

    test('Hız uyarıları ve negatif çıkış basıncı', () {
      final fast = solvePressureDrop(pipe.copyWith(inletPressure: 1e5), flow: 0.01);
      expect(fast.warnings, contains(SingleWarning.highVelocity));
      expect(fast.warnings, contains(SingleWarning.negativeOutletPressure));
      expect(fast.outletPressure!, lessThan(0));
      final slow = solvePressureDrop(pipe, flow: 0.0001);
      expect(slow.warnings, contains(SingleWarning.lowVelocity));
    });
  });

  group('Türetilen çıktılar', () {
    test('Hacim, kütle, eğim, kütlesel debi, çıkış basıncı, eşdeğer uzunluk', () {
      const pipe = SinglePipe(rho: 998.2, mu: 1.002e-3, diameter: 0.1, roughness: 0.045e-3, length: 100, dz: 3, fittings: [PipeFitting(k: 0.75, qty: 4)], inletPressure: 4e5);
      final r = solvePressureDrop(pipe, flow: flowFromVelocity(2, 0.1));
      expect(r.velocity, closeTo(2, 1e-12));
      expect(r.velocityHead, closeTo(4 / (2 * gravity), 1e-12));
      expect(r.volume, closeTo(math.pi * 0.01 / 4 * 100, 1e-12));
      expect(r.fluidMass, closeTo(r.volume * 998.2, 1e-9));
      expect(r.massFlow, closeTo(r.flow * 998.2, 1e-12));
      expect(r.gradient, closeTo(r.hFriction, 1e-12)); // L = 100 m
      expect(r.hFittings, closeTo(3 * r.velocityHead, 1e-12));
      expect(r.outletPressure, closeTo(4e5 - r.dpTotal, 1e-6));
      expect(r.dpTotal, closeTo(r.dpFriction + r.dpFittings + r.dpElevation, 1e-6));
      expect(r.equivalentLength, closeTo(3 * 0.1 / r.f, 1e-9));
      // E02 örneği: Re ≈ 199 203 (ν = 1.004e-6), f ≈ 0.018567 (Colebrook, e/D = 4.5e-4).
      expect(r.re, within(199243, 0.001));
      expect(r.f, within(0.018567, 0.001));
      expect(r.relRoughness, closeTo(4.5e-4, 1e-15));
    });

    test('Eğim çizgisi: giriş HGL = p1/ρg, çıkış HGL − z2 = p2/ρg', () {
      const pipe = SinglePipe(rho: 1000, mu: 1e-3, diameter: 0.1, roughness: 0.045e-3, length: 100, dz: 5, fittings: [PipeFitting(k: 2), PipeFitting(k: 1, atOutlet: true)], inletPressure: 3e5);
      final r = solvePressureDrop(pipe, flow: 0.01);
      final g = gradeLine(r);
      expect(g.first.hgl, closeTo(3e5 / (1000 * gravity), 1e-9));
      expect(g.last.hgl - g.last.z, closeTo(r.outletPressure! / (1000 * gravity), 1e-9));
      expect(g.first.egl - g.first.hgl, closeTo(r.velocityHead, 1e-12));
    });
  });

  group('Yardımcılar', () {
    test('Hız ↔ debi ↔ kütlesel debi (TB-037)', () {
      expect(flowFromVelocity(2, 0.1), closeTo(0.015707963, 1e-9));
      expect(velocityFromFlow(flowFromVelocity(1.7, 0.08), 0.08), closeTo(1.7, 1e-12));
      expect(flowFromMass(massFromFlow(0.01, 850), 850), closeTo(0.01, 1e-15));
    });

    test('F04-2: K = 0.75, D = 0.1, f = 0.02 → L_e = 3.75 m ve tersi', () {
      expect(equivalentLengthFromK(0.75, 0.1, 0.02), closeTo(3.75, 1e-12));
      expect(kFromEquivalentLength(3.75, 0.1, 0.02), closeTo(0.75, 1e-12));
    });

    test('F02-7: f_T(50 mm, 0.046 mm) = 0.019243', () {
      expect(fullyTurbulentF(0.05, 0.046e-3), within(0.019243, 0.0002));
    });

    test('F04-10 el kitabı: ani daralma/genişleme (küçük boru hızına göre), β = 0.5', () {
      expect(contractionK(dLarge: 2, dSmall: 1), closeTo(0.375, 1e-12));
      expect(expansionK(dSmall: 1, dLarge: 2), closeTo(0.5625, 1e-12));
      // Büyük boru hızına çevirme: 0.375·(2/1)⁴ = 6.0 (13 §B madde 11).
      expect(rebaseK(0.375, dFrom: 1, dTo: 2), closeTo(6.0, 1e-12));
      // Konik genişleme 30°: 2.6·sin15°·(1−0.25)².
      expect(expansionK(dSmall: 1, dLarge: 2, theta: 30), closeTo(2.6 * math.sin(15 * math.pi / 180) * 0.5625, 1e-12));
    });

    test('F04-6/7/8/9 (Re\'ye bağlı) örnekleri', () {
      expect(expansionKHooper(d1: 0.05, d2: 0.1, re1: 1e5, f1: 0.021832), within(0.5723, 0.0005));
      expect(expansionKHooper(d1: 0.05, d2: 0.1, re1: 1e5, f1: 0.021832, theta: 30), within(0.3851, 0.0005));
      expect(contractionKHooper(d1: 0.1, d2: 0.05, re1: 1e5, f1: 0.020120), within(7.316, 0.0005));
      expect(contractionKHooper(d1: 0.1, d2: 0.05, re1: 1e5, f1: 0.020120, theta: 30), within(3.030, 0.0005));
    });

    test('Giriş/çıkış K', () {
      expect(entranceK(), 0.5);
      expect(entranceK(projecting: true), 0.78);
      expect(entranceK(rOverD: 0.2), 0.04);
      expect(entranceK(rOverD: 0.08), closeTo(0.12, 1e-12));
      expect(exitK, 1.0);
    });

    test('Çap önerisi (öneri #25): hız bandı ve eğim', () {
      final d = diameterForVelocity(0.01, 2);
      expect(velocityFromFlow(0.01, d), closeTo(2, 1e-12));
      const pipe = SinglePipe(rho: 998.2, mu: 1.002e-3, diameter: 0.1, roughness: 0.046e-3, length: 100, fittings: [PipeFitting(k: 50)]);
      final dg = diameterForGradient(pipe, 0.01, 2.0)!; // 2 m / 100 m
      final r = solvePressureDrop(pipe.copyWith(diameter: dg), flow: 0.01);
      expect(r.gradient, closeTo(2.0, 1e-9)); // bağlantılar eğime girmez
      expect(nextSizeUp([0.1023, 0.0779, 0.1282, 0.0627], 0.0801), 0.1023);
      expect(nextSizeUp([0.1023, 0.0779], 0.2), isNull);
      expect(nextSizeUp([0.1023], 0.1023), 0.1023);
    });

    test('Su darbesi tahmini (öneri #32): Joukowsky ve dalga hızı', () {
      // Rijit boru: a = √(K/ρ) = √(2.2e9/1000) ≈ 1483 m/s.
      expect(waveSpeed(bulkModulus: 2.2e9, rho: 1000, d: 0, wall: 0, youngModulus: 0), closeTo(1483.24, 0.01));
      // Çelik DN100 (E = 200 GPa, e = 6 mm): a ≈ 1350 m/s mertebesi.
      final a = waveSpeed(bulkModulus: 2.2e9, rho: 1000, d: 0.1023, wall: 0.006, youngModulus: 2e11);
      expect(a, inInclusiveRange(1300, 1420));
      final wh = joukowsky(rho: 1000, deltaV: 2, a: 1200, length: 600);
      expect(wh.dp, closeTo(2.4e6, 1e-6));
      expect(wh.dh, closeTo(2400 / gravity, 1e-9));
      expect(wh.tCritical, closeTo(1.0, 1e-12));
      expect(typicalWaveSpeed['pvc'], lessThan(typicalWaveSpeed['steel']!));
    });

    test('solveSingle dört mod + karşılaştırma', () {
      const pipe = SinglePipe(rho: 998.2, mu: 1.002e-3, diameter: 0.08, roughness: 0.046e-3, length: 300, dz: 4);
      for (final u in SingleUnknown.values) {
        final s = solveSingle(pipe, u, flow: 0.008, pressureDrop: 2e5);
        expect(s.main.ok, isTrue, reason: '$u');
        expect(s.main.unknown, u);
        expect(s.alt, isNotNull);
        expect(s.altDiffPercent, isNotNull);
        expect(solvedValue(s.main).isFinite, isTrue);
      }
    });
  });
}
