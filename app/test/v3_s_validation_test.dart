// Lane tekboru (v3) — daha önce "girdileri kurulamadı" diye atlanan doğrulama vakalarının yeniden kurulması.
// Kaynak: yayımlanmış vakaların iç listesi (depoda yok)
// (mobil sıvı uygulamalarının sonuç ekranı açıklamaları: girdi + ara sonuçlar, bölüm 2.2 SBK ve 2.3 SDB).
//
// KURALLAR (düzeltme turunda sıkılaştırıldı):
//  * "Geçti" yalnız iki ölçütten biriyle söylenir:
//      - [roundsTo]: sonuç, referansın yazıldığı son basamağın yarım birimi içinde (yuvarlama bandı);
//      - [expectInEnvelope]: referans, yazılı girdilerin kendi yuvarlama belirsizliği taranarak elde edilen
//        sonuç zarfının (± referansın yuvarlama bandı) içinde.
//    Tolerans hiçbir yerde vakayı geçirmek için seçilmez.
//  * Bu bantların dışında kalan her karşılaştırma [knownDeviation] ile BİLİNEN SAPMA olarak kaydedilir:
//    test, değerin bandın DIŞINDA olduğunu ve ölçülen işaretli sapmayı (%, 0,0005 puan hassasiyetle) kilitler.
//    Çözücü değişip sapma kaybolursa ya da büyürse test kırılır ve kayıt yeniden değerlendirilir; bilinen sapma
//    hiçbir zaman "geçti" diye raporlanmaz.
//  (yazılım = karşılaştırılan ürünün doğrulama belgesindeki/ekranındaki değer, yayımlanan = kaynak kitap değeri)
//
// KURULAMAYANLAR (testte `skip` olarak görünür, nedeni yazılı):
//   tb-sivi-basinc-03 (ag-sivi-18) Δp — debi, ρ ve μ kayıtta yok; yalnız çıktılar (Re, f, Δp) var, bir serbestlik
//                                      derecesi açık kalıyor. Yalnız f(Re) kısmı karşılaştırılır.
//   tb-sivi-debi-02  (ag-sivi-25) — tanklar arası seviye farkı (itici yük) kayıtta yok.
//   tb-sivi-debi-04               — dirsek ve glob vana K değerleri kayıtta yok (yazılım toplam K'sı ≈ 27 geri
//                                      çıkarılabilir ama bu sonuçtan girdi türetmek testi döngüsel yapar).
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/hydraulics.dart' show frictionFactor, gravity;
import 'package:walc/data/db/db.dart';
import 'package:walc/modules/single/single_core.dart';

const ft = 0.3048;
const inch = 0.0254;
const gpm = 3.785411784e-3 / 60; // US gal/min → m³/s
const psi = 6894.757293168;
const bbl = 0.158987294928; // varil, m³
const lbft3 = 16.01846337; // lb/ft³ → kg/m³

/// Yuvarlama bandı: [ref] son basamağına kadar yazılmış bir değerse doğru değer `ref ± halfUnit` aralığındadır
/// (ör. 2,63 → halfUnit 0,005). Kayan nokta için 1e-9 bağıl pay.
Matcher roundsTo(double ref, double halfUnit) => predicate<double>(
    (v) => (v - ref).abs() <= halfUnit * (1 + 1e-9),
    'rounds to $ref (±$halfUnit, yuvarlama bandı)');

/// Zarf ölçütü: [values] yazılı girdilerin yuvarlama belirsizliği taranarak elde edilen sonuçlar. Referans,
/// bu sonuçların [min, max] aralığının kendi yuvarlama bandı ([halfUnit]) kadar genişletilmiş hâlinde olmalı.
void expectInEnvelope(String label, List<double> values, double ref, double halfUnit) {
  final lo = values.reduce(math.min) - halfUnit, hi = values.reduce(math.max) + halfUnit;
  expect(ref >= lo && ref <= hi, isTrue, reason: '$label: referans $ref, zarf [$lo; $hi] dışında');
}

/// BİLİNEN SAPMA kaydı: [v], referans [ref]'in yuvarlama bandının ([halfUnit]) dışında. Ölçülen işaretli sapma
/// [measuredPct] (%) kilitlenir (±0,0005 puan). [why] sapmanın bilinen/olası nedenidir; geçti sayılmaz.
void knownDeviation(String label, double v, double ref, double halfUnit, double measuredPct,
    {required String why}) {
  expect((v - ref).abs(), greaterThan(halfUnit),
      reason: '$label artık yuvarlama bandında ($v ~ $ref): bilinen sapma kaydını "geçti"ye çevir');
  expect((v - ref) / ref * 100, closeTo(measuredPct, 0.0005),
      reason: '$label: ölçülen sapma değişti (değer $v, referans $ref). Neden: $why');
}

void main() {
  group('Basınç kaybı (yeniden kurulan vakalar)', () {
    test('tb-sivi-basinc-08 (ag-sivi-33): SAE 70 yağı 100 °F, 8 in Sch 40, 200 ft, 600 varil/h, globe vana', () {
      // Girdiler mobil sonuç ekranı kaydından (SBK telefon-01/02): ρ = 56,1 lb/ft³, μ = 470 cP, iç çap 7,981 in,
      // pürüzlülük 0,001811 in, debi 600,000071 varil/h, tek vana K = 4,80 (8 in globe).
      const pipe = SinglePipe(
          rho: 56.1 * lbft3,
          mu: 0.47,
          diameter: 7.981 * inch,
          roughness: 0.001811 * inch,
          length: 200 * ft,
          fittings: [PipeFitting(k: 4.8)]);
      final r = solvePressureDrop(pipe, flow: 600.000071 * bbl / 3600);
      expect(r.regime, FlowRegime.laminar);
      // GEÇTİ (6 ondalık ekran değerleri, yuvarlama bandı ±5e-7).
      expect(r.f, roundsTo(0.201124, 5e-7));
      expect(r.hFriction / ft, roundsTo(6.819157, 5e-7));
      expect(r.hFittings / ft, roundsTo(0.541195, 5e-7));
      expect(r.hTotal / ft, roundsTo(7.360352, 5e-7));
      // GEÇTİ: ekran hızı 2,69 ft/s, Re 318.
      expect(r.velocity / ft, roundsTo(2.69, 0.005));
      expect(r.re, roundsTo(318, 0.5));
      // GEÇTİ: doğrulama belgesi 2,8675 psi.
      expect(r.dpTotal / psi, roundsTo(2.8675, 0.00005));
      // GEÇTİ: yayımlanan f = 0,20 (2 basamak).
      expect(r.f, roundsTo(0.20, 0.005));
      // BİLİNEN SAPMA: yayımlanan 2,85 psi (±0,005) — ölçülen %+0,613. Yazılımın kendi değeri (2,8675) ile birebir
      // tutarlıyız; fark yayımlanan çözümün yuvarlanmış ara değerlerinden (f = 0,20 kullanımı) gelir.
      knownDeviation('basinc-08 Δp yayımlanan', r.dpTotal / psi, 2.85, 0.005, 0.6130,
          why: 'yayımlanan çözüm ara değerleri yuvarlıyor (f = 0,20)');
    });

    test('tb-sivi-basinc-05 (ag-sivi-27): yağlama yağı ρ 897, 450 cP, 6 in Sch 40, 100 m → 1,63 bar', () {
      // Debi kayıtta yok; Re = 825 (yayımlanan) ve 824 (yazılım) ile 0,05 m³/s (= 180 m³/h) tutarlı. Bu çıkarım
      // iki bağımsız çıktıyla sınanır: Re (aşağıda) ve Δp (laminer: Δp = 128·μ·L·Q / (π·D⁴), Q ile doğrusal).
      // Girdi bu nedenle "çıkarılmış" (yuvarlak değer + iki çıktıyla doğrulanmış); kesin kayıt değil.
      const pipe = SinglePipe(rho: 897, mu: 0.45, diameter: 6.065 * inch, roughness: 0.046e-3, length: 100);
      final r = solvePressureDrop(pipe, flow: 0.05);
      expect(r.regime, FlowRegime.laminar);
      // GEÇTİ: yazılım 1,6277 bar ve Re 824; yayımlanan 1,63 bar.
      expect(r.dpTotal / 1e5, roundsTo(1.6277, 0.00005));
      expect(r.re, roundsTo(824, 0.5));
      expect(r.dpTotal / 1e5, roundsTo(1.63, 0.005));
      // BİLİNEN SAPMA: yayımlanan Re 825 — ölçülen %-0,152. Yazılımın kendisi de 824 veriyor (yayımlanandan %-0,12);
      // fark yayımlanan çözümün ν/D yuvarlamasından.
      knownDeviation('basinc-05 Re yayımlanan', r.re, 825, 0.5, -0.1515,
          why: 'yayımlanan çözümün ara değer yuvarlaması; yazılım da 824');
      // Laminer kapalı çözümle de aynı (sürtünme katsayısı 64/Re).
      expect(r.f, closeTo(64 / r.re, 1e-12));
    });

    test('tb-sivi-basinc-07 (ag-sivi-30): su 80 °F, pürüzsüz plastik, 2 in, 70 ft, 50 gpm → Re ve f', () {
      // Girdiler kayıtta tam (su 80 °F, 2 in, 70 ft, 50 gpm); ρ ve μ kayıtta yok → uygulamanın kendi su verisi
      // (80 °F = 26,67 °C). "Pürüzsüz plastik" pürüzlülüğü kayıtta yok; kaynak tabloda iki değerle geçer:
      // 0,0015 mm (PVC/cam/çekme boru) ve 0,005 mm (laminer-türbülans belgesi).
      final w = Db.water.at((80 - 32) / 1.8);
      final nu = w.mu / w.rho;
      SingleResult at(double e) => solvePressureDrop(
          SinglePipe(rho: w.rho, mu: w.mu, diameter: 2 * inch, roughness: e, length: 70 * ft),
          flow: 50 * gpm);
      final lo = at(0.0015e-3), hi = at(0.005e-3);
      expect(lo.regime, FlowRegime.turbulent);
      // BİLİNEN SAPMA (akışkan verisi): yazılımın Re'sinden geri çıkan ν ile uygulamanın 26,67 °C su ν'sü %-2,38
      // farklı. Re yalnız ρ, μ, Q, D'ye bağlı olduğundan Re farkı çözücüden değil bu ν farkından gelir.
      final nuSw = 4 * 50 * gpm / (math.pi * 2 * inch * 89702);
      knownDeviation('basinc-07 ν', nu, nuSw, nuSw * 0.5 / 89702, -2.3770,
          why: 'su viskozite verisi farklı (yazılımın ima ettiği ν ≈ 0,88e-6 m²/s)');
      knownDeviation('basinc-07 Re yazılım', lo.re, 89702, 0.5, 2.4350, why: 'ν farkı (yukarıda)');
      knownDeviation('basinc-07 Re yayımlanan', lo.re, 89600, 50, 2.5516, why: 'ν farkı (yukarıda)');
      // Yazılımın kendi Re'siyle (89702) f — ν farkı devre dışı, yalnız sürtünme bağıntısı + ε karşılaştırılır.
      final fLo = frictionFactor(89702, 0.0015e-3 / (2 * inch));
      final fHi = frictionFactor(89702, 0.005e-3 / (2 * inch));
      // GEÇTİ (ε = 0,005 mm VARSAYIMIYLA): yazılım f = 0,0189. ε kayıtta olmadığından bu, iki aday değerden birinin
      // yazılımla tutarlı olduğunu gösterir; ε'nin kendisi doğrulanmış değildir.
      expect(fHi, roundsTo(0.0189, 0.00005));
      knownDeviation('basinc-07 f(89702) ε=0,0015 mm', fLo, 0.0189, 0.00005, -1.8343,
          why: 'ε aday değeri yazılımınkiyle uyuşmuyor');
      // Kendi akışkan verimizle f: ν farkı + ε belirsizliği birlikte.
      knownDeviation('basinc-07 f ε=0,0015 mm', lo.f, 0.0189, 0.00005, -2.3153, why: 'ν farkı + ε');
      knownDeviation('basinc-07 f ε=0,005 mm', hi.f, 0.0189, 0.00005, -0.5094, why: 'ν farkı (Re %+2,4)');
      // Yayımlanan f = 0,0182 (60 °F su için grafikten okunmuş; kayıt notu) — farklı sıcaklık, karşılaştırma bilgi
      // amaçlı bilinen sapma.
      knownDeviation('basinc-07 f yayımlanan ε=0,0015 mm', lo.f, 0.0182, 0.00005, 1.4418,
          why: 'yayımlanan değer 60 °F su için grafikten okunmuş');
      knownDeviation('basinc-07 f yayımlanan ε=0,005 mm', hi.f, 0.0182, 0.00005, 3.3172,
          why: 'yayımlanan değer 60 °F su için grafikten okunmuş');
    });

    test('tb-sivi-basinc-03 (ag-sivi-18): SAE 10 yağı, 6 in dövme demir — yalnız f(Re = 5047) kısmı', () {
      // Re ve f çıktıları kayıtta var. ε ve iç çap kayıtta YOK, varsayıldı: ε = 0,046 mm (kaynak pürüzlülük
      // tablosunda dövme demir), D = 6,065 in (6 in Sch 40). Re 4000'in üstünde → Colebrook.
      final f = frictionFactor(5047, 0.046e-3 / (6.065 * inch));
      // GEÇTİ: yayımlanan f = 0,038 (2 anlamlı basamak, grafikten; bant ±0,0005).
      expect(f, roundsTo(0.038, 0.0005));
      // BİLİNEN SAPMA: yazılım f = 0,03766 (4 anlamlı basamak → bant ±0,000005 = ±%0,013). Ölçülen %-0,089
      // (bandın ~7 katı). Bu değer varsayılan ε = 0,046 mm ile Colebrook'tan çıkar; bandın içine düşmek için
      // ε ≈ 0,0499–0,0513 mm gerekirdi (kayıtta yok, ayarlanarak seçilmedi).
      knownDeviation('basinc-03 f yazılım', f, 0.03766, 0.000005, -0.0891,
          why: 'ε varsayımı (0,046 mm); yazılımın ε değeri bilinmiyor');
    });

    test('tb-sivi-basinc-03 (ag-sivi-18) Δp', () {},
        skip: 'Kurulamadı: debi, ρ ve μ kayıtta yok; Re, f ve Δp çıktılarından üçü de çıkarılamaz (bir serbestlik derecesi açık).');
  });

  group('Debi (yeniden kurulan vakalar)', () {
    // Ortak hat (SDB telefon-01/02): 3,068 in iç çap, ε = 0,001811 in, L = 200 ft, itici yük 22 ft akışkan.
    // Bağlantı kaybı: giriş toplam K 4,26 (3,18 + 0,58 + 0,50) + çıkış 1,00 = 5,26. Kayıtla kapanış kontrolü:
    // 16,353875 + 5,646125 = 22,000 ft.
    const d = 3.068 * inch;
    const dFt = 3.068 / 12;
    const kTot = 5.26;
    final head = 22 * ft;

    test('tb-sivi-debi-05 (ag-sivi-31): su 60 °F, 3 in Sch 40, 200 ft, 22 ft yük, 6 dirsek + bilyalı vana', () {
      // ρ ve μ bu kayıtta YOK: 999,1 kg/m³ ve 1,12 cP (60 °F su, uzunluk-01 vakasında kullanılan değer) varsayıldı.
      const pipe = SinglePipe(
          rho: 999.1,
          mu: 1.12e-3,
          diameter: d,
          roughness: 0.001811 * inch,
          length: 200 * ft,
          fittings: [PipeFitting(k: kTot)]);
      final r = solveFlow(pipe, pressureDrop: 999.1 * gravity * head);
      expect(r.converged, isTrue);
      // Mobil sonuç ekranı: 191,5011 gpm, 8,31 ft/s, Re 175978, f 0,019476, sürtünme 16,353875 ft, bağlantı 5,646125 ft.
      // GEÇTİ: hız 8,31 ft/s.
      expect(r.velocity / ft, roundsTo(8.31, 0.005));
      // BİLİNEN SAPMA: ekran değerleri çok basamaklı; farklar varsayılan μ'den (Re %+0,055 → μ yazılımda ≈ 1,1206 cP).
      const why = 'ρ, μ bu kayıtta yok (varsayılan 1,12 cP; yazılımın Re\'si μ ≈ %0,05 daha yüksek ima ediyor)';
      knownDeviation('debi-05 debi ekran', r.flow / gpm, 191.5011, 0.00005, -0.0110, why: why);
      knownDeviation('debi-05 f ekran', r.f, 0.019476, 5e-7, 0.0297, why: why);
      knownDeviation('debi-05 Re ekran', r.re, 175978, 0.5, 0.0550, why: why);
      knownDeviation('debi-05 sürtünme ekran', r.hFriction / ft, 16.353875, 5e-7, 0.0076, why: why);
      knownDeviation('debi-05 bağlantı ekran', r.hFittings / ft, 5.646125, 5e-7, -0.0220, why: why);
      // Doğrulama belgesindeki değerler (CSV): 191,40 gpm, 8,306 ft/s, f 0,0195, Re 173200.
      expect(r.f, roundsTo(0.0195, 0.00005)); // GEÇTİ
      knownDeviation('debi-05 debi belge', r.flow / gpm, 191.40, 0.005, 0.0418, why: why);
      knownDeviation('debi-05 hız belge', r.velocity / ft, 8.306, 0.0005, 0.0485, why: why);
      knownDeviation('debi-05 Re belge', r.re, 173200, 50, 1.6598,
          why: 'belgedeki Re mobil ekrandakiyle (175978) de %1,6 farklı → farklı akışkan verisi');
      // Yayımlanan: 196 gpm, 8,5 ft/s, f = 0,018 (3 in çelik için VARSAYILMIŞ).
      // Yayımlanan cebir (çözücüden bağımsız): aynı enerji denklemi sabit f = 0,018 ile çözülür.
      const fPub = 0.018;
      final v = math.sqrt(head / ft / (fPub * 200 / dFt + kTot) * 2 * gravity / ft); // ft/s
      final q = v * ft * math.pi / 4 * d * d / gpm;
      knownDeviation('debi-05 yayımlanan cebir hız', v, 8.5, 0.05, 0.6517,
          why: 'yayımlanan çözüm ara değerleri yuvarlıyor; cebir f = 0,018 ile 8,555 ft/s, 197,1 gpm veriyor');
      knownDeviation('debi-05 yayımlanan cebir debi', q, 196, 0.5, 0.5788,
          why: 'yayımlanan çözüm ara değerleri yuvarlıyor');
      knownDeviation('debi-05 debi yayımlanan', r.flow / gpm, 196, 0.5, -2.3061,
          why: 'yayımlanan çözüm f\'i sabit 0,018 varsayıyor (Colebrook 0,0195)');
    });

    test('tb-sivi-debi-06 (ag-sivi-32): SAE 10 yağı 60 °F, aynı hat — ν yazılımın Re/hızından geri türetildi', () {
      // UYARI: yağın ν'sü kayıtta yok; yazılımın Re = 1096 ve v = 5,271 ft/s çıktılarından ν = v·D/Re alındı.
      // Bu iki yazılı değerin yuvarlama bandı ν'yü ±u ile belirsiz bırakır (u = 0,5/1096 + 0,0005/5,271, en kötü
      // durum toplamı). Karşılaştırma bu nedenle zarf ölçütüyle yapılır: ν·(1 ± u) ile çözülür, referans sonuç
      // aralığında (± kendi yuvarlama bandı) olmalı.
      final nu = 5.271 * ft * d / 1096; // m²/s
      const u = 0.5 / 1096 + 0.0005 / 5.271;
      const rho = 880.0; // ρ debiyi etkilemez (yük cinsinden çözüm); yalnız μ = ρ·ν
      SingleResult solveAt(double factor) => solveFlow(
          SinglePipe(
              rho: rho,
              mu: rho * nu * factor,
              diameter: d,
              roughness: 0.001811 * inch,
              length: 200 * ft,
              fittings: const [PipeFitting(k: kTot)]),
          pressureDrop: rho * gravity * head);
      final r = solveAt(1);
      final env = [solveAt(1 - u), r, solveAt(1 + u)];
      expect(r.regime, FlowRegime.laminar);
      // GEÇTİ (zarf): yazılım hız 5,271 ft/s, 121,46 gpm, Re 1096. Nominal ölçülen: hız %+0,024, debi %+0,019,
      // Re %+0,024.
      expectInEnvelope('debi-06 hız', [for (final x in env) x.velocity / ft], 5.271, 0.0005);
      expectInEnvelope('debi-06 debi', [for (final x in env) x.flow / gpm], 121.46, 0.005);
      expectInEnvelope('debi-06 Re', [for (final x in env) x.re], 1096, 0.5);
      // GEÇTİ (doğrudan bant): f 0,0584 (ölçülen %-0,034).
      expect(r.f, roundsTo(0.0584, 0.00005));
      expect(r.f, closeTo(64 / r.re, 1e-12));
      // Enerji kapanışı (ν'den bağımsız sınama): kayıtlı hız ve f, kendi yuvarlama bantlarının köşelerinde
      // değerlendirilir; 22 ft bu aralıkta olmalı (22 ft girdi, kesin).
      double closure(double fv, double vFt) =>
          (fv * 200 * ft / d + kTot) * (vFt * ft) * (vFt * ft) / (2 * gravity) / ft;
      expectInEnvelope('debi-06 kapanış', [
        for (final fv in [0.0584 - 0.00005, 0.0584 + 0.00005])
          for (final vv in [5.271 - 0.0005, 5.271 + 0.0005]) closure(fv, vv)
      ], 22, 0);
      // Yayımlanan: 5,13 ft/s, 118 gpm, Re 1040, f = 0,062 (ilk iterasyon). Yayımlanan cebir (çözücüden bağımsız):
      // f = 0,062 sabit alınıp aynı denklem çözülür → GEÇTİ (hız ve debi kendi bantlarında).
      const fPub = 0.062;
      final v = math.sqrt(head / ft / (fPub * 200 / dFt + kTot) * 2 * gravity / ft);
      final q = v * ft * math.pi / 4 * d * d / gpm;
      expect(v, roundsTo(5.13, 0.005));
      expect(q, roundsTo(118, 0.5));
      // BİLİNEN SAPMA: tam çözüm ile yayımlanan arasındaki fark ilk iterasyon kullanımından gelir.
      knownDeviation('debi-06 hız yayımlanan', r.velocity / ft, 5.13, 0.005, 2.7730,
          why: 'yayımlanan çözüm ilk iterasyonda (f = 0,062) duruyor');
      knownDeviation('debi-06 debi yayımlanan', r.flow / gpm, 118, 0.5, 2.9522,
          why: 'yayımlanan çözüm ilk iterasyonda (f = 0,062) duruyor');
    });

    test('tb-sivi-debi-02 (ag-sivi-25) etanol laminer', () {},
        skip: 'Kurulamadı: iki tank arasındaki seviye farkı (itici yük) kayıtta yok; yalnız boru uzunluğu ve daldırma payı var.');

    test('tb-sivi-debi-04 glob vana + dirsek, 25 m / 10 m', () {},
        skip: 'Kurulamadı: 90° dirsek ve tam açık glob vananın K değerleri kayıtta yok (yazılımın toplam K ≈ 27 değeri '
            'yalnız çıktıdan geri çıkarılabilir; girdi olarak kullanmak testi döngüsel yapar).');
  });

  group('Çap (yeniden kurulan vaka)', () {
    test('tb-sivi-cap-02: pompa-depolamalı santral, 2000 m, ε 0,6 mm, 110 MW, η 0,8, Q 56,42 m³/s, minör 3 m', () {
      // Yorum (kayıttan): minimum brüt yük 310 m'de türbin başına 110 MW verecek en küçük çap.
      // Net yük H = P / (η·ρ·g·Q) = 110e6 / (0,8·1000·g·56,42) = 248,5 m → izin verilen toplam kayıp = 310 − H,
      // bunun 3,0 m'si minör kayıp (sabit, yük cinsinden verilmiş), kalanı boru sürtünmesi.
      // ρ, μ ve g kayıtta yok: ρ = 1000, μ = 1,14 cP, g = 9,80665 varsayıldı.
      const rho = 1000.0;
      const q = 56.42; // m³/s (kitabın hesabı = 3,25e6 m³ / (4 h · 3600 s) / 4 ünite; kayıtta girdi olarak var)
      // [g] tutarlı uygulanır: hem net yükte hem yükün basınca çevrilmesinde (çözücü Δp üzerinden g'den bağımsız).
      double diameterFor({double mu = 1.14e-3, double r = rho, double g = gravity}) {
        final hNet = 110e6 / (0.8 * r * g * q);
        final lossHead = 310 - hNet; // m akışkan
        final pipe = SinglePipe(rho: r, mu: mu, diameter: 0, roughness: 0.6e-3, length: 2000);
        final res = solveDiameter(pipe, flow: q, pressureDrop: r * g * (lossHead - 3.0));
        expect(res.converged, isTrue);
        return res.diameter;
      }

      final dm = diameterFor();
      // BİLİNEN SAPMA: yazılım 2,63 m (bant 2,625–2,635), ölçülen D = 2,6358 m → %+0,220 (bandın dışında).
      knownDeviation('cap-02 yazılım', dm, 2.63, 0.005, 0.2204,
          why: 'g sözleşmesi olası (aşağıda): g = 9,81 ile bandın içine düşüyor; yazılımın g değeri bilinmiyor');
      // BİLİNEN SAPMA: yayımlanan 2,65 m (bant 2,645–2,655), ölçülen %-0,536. Araştırma notu: kitap Colebrook-White
      // denkleminin hafif farklı bir biçimini kullanıyor (biçim kayıtta yok, yeniden üretilmedi).
      knownDeviation('cap-02 yayımlanan', dm, 2.65, 0.005, -0.5359,
          why: 'kitap Colebrook-White\'ın farklı bir biçimini kullanıyor (kaynak notu)');
      // Girdi varsayımlarının duyarlılığı (bilgi amaçlı; hiçbiri sapmayı "kapatmak" için kullanılmaz):
      final dMu = diameterFor(mu: 1.0e-3), dRho = diameterFor(r: 999.1), dG = diameterFor(g: 9.81);
      for (final v in [dMu, dRho, dG]) {
        expect(rel(v, dm), lessThan(0.001));
      }
      // OLASI NEDEN (hipotez, geçti sayılmaz): g = 9,81 tutarlı alınırsa D = 2,6349 m, 2,63'ün bandında. Yazılımın
      // g sözleşmesi kayıtta olmadığından bu yalnız sapmanın büyüklüğünü açıklayan bir gözlemdir.
      expect(dG, roundsTo(2.63, 0.005));
      // Tutarlılık: bu çapla güç gerçekten 110 MW (geri sürüş).
      final pipe = SinglePipe(rho: rho, mu: 1.14e-3, diameter: dm, roughness: 0.6e-3, length: 2000);
      final fw = solvePressureDrop(pipe.copyWith(fittings: const []), flow: q);
      final hLoss = fw.hFriction + 3.0;
      final power = 0.8 * rho * gravity * q * (310 - hLoss);
      expect((power - 110e6).abs() / 110e6, lessThan(1e-6));
    });
  });

  group('Yardımcı ölçütler (kendi kendini sınama)', () {
    test('v3_s roundsTo: bant sınırları yarım birimdir', () {
      expect(2.6349, roundsTo(2.63, 0.005));
      expect(2.6358, isNot(roundsTo(2.63, 0.005)));
      expect(0.037626, isNot(roundsTo(0.03766, 0.000005)));
      expect(0.037657, roundsTo(0.03766, 0.000005));
    });

    test('v3_s knownDeviation: bant içindeki değer bilinen sapma olarak kaydedilemez', () {
      // Bant içindeki bir değeri bilinen sapma diye kaydetmek başarısız olmalı (ölçüt kendi kendini sınar).
      expect(() => knownDeviation('örnek', 2.6349, 2.63, 0.005, 0.1863, why: 'sınama'),
          throwsA(isA<TestFailure>()));
      // Bant dışı + doğru ölçülen sapma: geçer.
      knownDeviation('örnek', 2.6358, 2.63, 0.005, 0.2205, why: 'sınama');
    });
  });
}

/// Bağıl fark (a, b'ye göre).
double rel(double a, double b) => (a - b).abs() / b.abs();
