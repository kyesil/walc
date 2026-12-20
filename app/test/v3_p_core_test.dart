// Lane pompa (v3) — saf hesap testleri: kütlesel debi, ağız basınçları, çark
// zarfı, eş-verim çizgileri, logaritmik eksen, pompa dosyası, kullanıcı kütüphanesi,
// xlsx sayfaları ve eski yük uyumluluğu.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/pressure_ref.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/data/db/user_db.dart';
import 'package:walc/modules/pump/pump_chart.dart';
import 'package:walc/modules/pump/pump_core.dart';
import 'package:walc/modules/pump/pump_data.dart';
import 'package:walc/modules/pump/pump_digitiser.dart';
import 'package:walc/modules/pump/pump_doc.dart';
import 'package:walc/modules/pump/pump_extras.dart';
import 'package:walc/modules/pump/pump_report.dart';
import 'package:walc/modules/pump/pump_store.dart';
import 'package:walc/modules/pump/pump_view.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/xlsx_kit.dart';

const _rho = 998.2;

/// Soğutulmuş su pompası (2450 rpm, Ø233 mm, çark 152,4–254 mm) + tasarım noktası.
PumpDoc _cwDoc() {
  final d = PumpDoc()
    ..sysMode = 'design'
    ..hs = 20
    ..sysQ = 1650 / 60000
    ..sysH = 46;
  d.loadPump(builtinPumpById('cw2450')!);
  return d;
}

void main() {
  group('V3-P-MASS kütlesel debi', () {
    test('V3-P-MASS-1 Q = ṁ/ρ ve tersi', () {
      expect(volumeFlowFromMass(10, _rho), closeTo(10 / _rho, 1e-15));
      expect(massFlowFromVolume(0.01, _rho), closeTo(9.982, 1e-12));
      expect(volumeFlowFromMass(1, 0).isNaN, isTrue);
      expect(volumeFlowFromMass(massFlowFromVolume(0.0234, 850), 850), closeTo(0.0234, 1e-15));
    });

    test('V3-P-MASS-2 sabit debili pompa kütlesel tabanda yoğunlukla çevrilir', () {
      final d = PumpDoc()
        ..kind = 'flow'
        ..fixBasis = 'mass'
        ..fixM = 12
        ..rho = 850
        ..fixEta = 0.7;
      final c = PumpCalc.run(d);
      expect(c.duty!.ok, isTrue);
      expect(c.duty!.q, closeTo(12 / 850, 1e-12));
      // güç ρ·g·Q·H/η = ṁ·g·H/η
      expect(c.duty!.shaftPowerW, closeTo(12 * g0 * c.duty!.h / 0.7, 1e-6));
      // hacimsel tabana dönüşte eski değer kullanılır
      d.fixBasis = 'vol';
      expect(PumpCalc.run(d).duty!.q, d.fixQ);
    });

    test('V3-P-MASS-3 yük gidiş-dönüş ve eski yük (fb yok → hacimsel)', () {
      final d = PumpDoc()
        ..kind = 'flow'
        ..fixBasis = 'mass'
        ..fixM = 3.5;
      final r = PumpDoc.fromJson(jsonDecode(jsonEncode(d.toJson())));
      expect(r.fixBasis, 'mass');
      expect(r.fixM, 3.5);
      final old = PumpDoc.fromJson({
        'v': 1,
        'pump': {'kind': 'flow', 'fq': 0.02}
      });
      expect(old.fixBasis, 'vol');
      expect(old.fixFlowQ, 0.02);
    });
  });

  group('V3-P-PORT emme/basma basıncı', () {
    test('V3-P-PORT-1 enerji dengesi: p_s = p_yüzey + ρg(z − h_f) − ρv²/2, p_d = p_s + ρgH', () {
      final r = portPressures(
          surfaceAbsPa: 101325, suctionStaticM: 2, suctionLossM: 0.5, headM: 40, rho: _rho, inletVelocity: 1)!;
      final ps = 101325 + _rho * g0 * 1.5 - _rho * 0.5;
      expect(r.suctionAbsPa, closeTo(ps, 1e-9));
      expect(r.dischargeAbsPa, closeTo(ps + _rho * g0 * 40, 1e-9));
      expect(r.risePa, closeTo(_rho * g0 * 40, 1e-9));
      // gösterge basıncı: atmosfer düşülür (≈ 0,142 bar(g) emme, ≈ 4,06 bar(g) basma)
      final s = AppSettings();
      expect(toDisplayPa(r.suctionAbsPa, s) / 1e5, closeTo(0.1418, 5e-4));
      expect(toDisplayPa(r.dischargeAbsPa, s) / 1e5, closeTo(4.0574, 5e-4));
      expect(r.suctionBelowVapour, isFalse);
    });

    test('V3-P-PORT-2 derin emme: emme basıncı buhar basıncının altına düşer', () {
      final r = portPressures(
          surfaceAbsPa: 101325, suctionStaticM: -9.5, suctionLossM: 1, headM: 20, rho: _rho, vapourPa: 2339)!;
      expect(r.suctionAbsPa, lessThan(2339));
      expect(r.suctionBelowVapour, isTrue);
      expect(portPressures(surfaceAbsPa: 1e5, suctionStaticM: 0, suctionLossM: 0, headM: 1, rho: 0), isNull);
      expect(portPressures(surfaceAbsPa: double.nan, suctionStaticM: 0, suctionLossM: 0, headM: 1, rho: 1000), isNull);
    });

    test('V3-P-PORT-3 hesap zinciri: basma − emme = ρ·g·H_çalışma; kapalı kap basıncı eklenir', () {
      final d = _cwDoc()
        ..npshMode = 'closed'
        ..pTank = 50000
        ..zS = 1
        ..hfS = 0.3
        ..vIn = 1.2;
      final c = PumpCalc.run(d);
      final ports = c.ports!;
      expect(ports.risePa, closeTo(d.rho * g0 * c.duty!.h, 1e-6));
      expect(ports.suctionAbsPa,
          closeTo(c.surfacePa + d.rho * g0 * (1 - 0.3) - d.rho * 1.2 * 1.2 / 2, 1e-6));
      expect(c.surfacePa, closeTo(101325 + 50000, 1e-6));
      // çalışma noktası yoksa basınç yok
      expect(PumpCalc.run(PumpDoc()..sysQ = 0).ports, isNull);
    });

    test('V3-P-PORT-4 rakımda gösterge basıncı yerel atmosfere göre (kutu, PDF, xlsx aynı)', () {
      final d = _cwDoc()
        ..alt = 1000
        ..zS = 2
        ..hfS = 0.5
        ..vIn = 1;
      final c = PumpCalc.run(d);
      final atm = atmosphericPressureAtAltitude(1000);
      expect(atm, closeTo(89875, 100));
      expect(c.localAtmPa, closeTo(atm, 1e-9));
      final p = c.ports!;
      expect(p.localAtmPa, closeTo(atm, 1e-9));
      // gerçek emme gösterge basıncı ≈ ρg·1,5 − ρ/2 ≈ +0,142 bar(g), atmosferden bağımsız
      final gS = d.rho * g0 * 1.5 - d.rho * 0.5;
      expect(p.suctionGaugePa, closeTo(gS, 1e-6));
      expect(p.suctionGaugePa / 1e5, closeTo(0.1419, 5e-4));
      expect(p.dischargeGaugePa, closeTo(gS + d.rho * g0 * c.duty!.h, 1e-6));
      final s = AppSettings(); // gösterge, atmPa = 101 325
      // xlsx değeri
      expect(portShownPa(p, p.suctionAbsPa, s), closeTo(gS, 1e-6));
      final sheets = pumpXlsxSheets(const T(true), s, c);
      final k = unitFactor('pressure', s.unitFor('pressure'));
      final row = sheets.first.rows.firstWhere((r) => r.first == 'Emme basıncı');
      expect(row[1] as num, closeTo(gS * k, 1e-9));
      final rowD = sheets.first.rows.firstWhere((r) => r.first == 'Basma basıncı');
      expect(rowD[1] as num, closeTo(p.dischargeGaugePa * k, 1e-9));
      // kutu / PDF yolu (ayar atmosferini düşen gösterim) aynı sonucu verir
      expect(toDisplayPa(portSiForTile(p, p.suctionAbsPa, s), s), closeTo(gS, 1e-6));
      expect(toDisplayPa(portSiForTile(p, p.dischargeAbsPa, s), s), closeTo(p.dischargeGaugePa, 1e-6));
      final s2 = AppSettings(atmPa: 95000);
      expect(toDisplayPa(portSiForTile(p, p.suctionAbsPa, s2), s2), closeTo(gS, 1e-6));
      // mutlak modda değişmez
      final sa = AppSettings(gaugePressure: false);
      expect(portShownPa(p, p.suctionAbsPa, sa), p.suctionAbsPa);
      expect(toDisplayPa(portSiForTile(p, p.dischargeAbsPa, sa), sa), p.dischargeAbsPa);
      // not yerel atmosferi verir
      expect(portRefNote(const T(false), s, p), contains('89.8'));
      expect(portRefNote(const T(false), sa, p), contains('absolute'));
    });

    test('V3-P-PORT-5 kapalı kap 0,5 bar(g), 1000 m: yüzey gösterge basıncı 0,5 bar kalır', () {
      final d = _cwDoc()
        ..alt = 1000
        ..npshMode = 'closed'
        ..pTank = 50000
        ..zS = 0
        ..hfS = 0
        ..vIn = 0;
      final c = PumpCalc.run(d);
      final p = c.ports!;
      expect(p.suctionGaugePa, closeTo(50000, 1e-6));
      final s = AppSettings();
      expect(toDisplayPa(portSiForTile(p, p.suctionAbsPa, s), s), closeTo(50000, 1e-6));
      expect(portShownPa(p, p.suctionAbsPa, s), closeTo(50000, 1e-6));
    });
  });

  group('V3-P-DIG sayısallaştırılan eğri', () {
    const pts = [PumpPoint(0, 40), PumpPoint(0.01, 36, eta: 0.6), PumpPoint(0.02, 28, eta: 0.7)];

    test('V3-P-DIG-1 kütüphane pompasından sonra: zarf, ad, devir, çap silinir', () {
      final d = _cwDoc()..speedRatio = 0.9;
      expect(d.hasEnvelope, isTrue);
      d.loadDigitised(pts);
      expect(d.kind, 'curve');
      expect(d.pts.length, 3);
      expect(d.libId, isNull);
      expect(d.envLo, isNull);
      expect(d.envHi, isNull);
      expect(d.hasEnvelope, isFalse);
      expect(d.speedRatio, 1);
      expect(d.diaRatio, 1);
      expect(d.speed, 0);
      expect(d.dia, 0);
      expect(d.name, '');
      final c = PumpCalc.run(d);
      expect(c.envelope, isNull);
      expect(c.isoLines, isEmpty);
      final lp = d.asLibraryPump(id: '', nameTr: 'a', nameEn: 'a')!;
      expect(lp.minDiameterM, isNull);
      expect(lp.maxDiameterM, isNull);
      expect(lp.curve.diameterM, 0);
    });

    test('V3-P-DIG-2 elle girilmiş eğride devir/çap/ad korunur, zarf silinir', () {
      final d = PumpDoc()
        ..kind = 'curve'
        ..pts = [...pts]
        ..speed = 1450
        ..dia = 0.2
        ..name = 'P1'
        ..envLo = 0.8
        ..envHi = 1.0;
      d.loadDigitised(pts);
      expect(d.speed, 1450);
      expect(d.dia, 0.2);
      expect(d.name, 'P1');
      expect(d.hasEnvelope, isFalse);
    });
  });

  group('V3-P-ENV çark zarfı', () {
    final curve = builtinPumpById('cw2450')!.curve;
    test('V3-P-ENV-1 en büyük/en küçük çap eğrileri benzeşimle (H = r²H₀(Q/r))', () {
      final env = impellerEnvelope(curve, loRatio: 0.7, hiRatio: 1.05)!;
      expect(env.upper.first.$2, closeTo(1.05 * 1.05 * curve.shutoffHead, 1e-9));
      expect(env.lower.first.$2, closeTo(0.49 * curve.shutoffHead, 1e-9));
      expect(env.upper.last.$1, closeTo(1.05 * curve.qMax, 1e-12));
      expect(env.lower.last.$1, closeTo(0.7 * curve.qMax, 1e-12));
      final mid = env.upper[30];
      expect(mid.$2, closeTo(1.05 * 1.05 * curve.headAt(mid.$1 / 1.05), 1e-9));
      expect(env.polygon.length, env.upper.length + env.lower.length);
      // devir oranı da uygulanır
      final env2 = impellerEnvelope(curve, loRatio: 0.7, hiRatio: 1.05, speedRatio: 0.8)!;
      expect(env2.upper.first.$2, closeTo(math.pow(0.8 * 1.05, 2) * curve.shutoffHead, 1e-9));
    });

    test('V3-P-ENV-2 içerik testi ve geçersiz aralık', () {
      final env = impellerEnvelope(curve, loRatio: 0.7, hiRatio: 1.05)!;
      final q = curve.qMax * 0.5;
      expect(env.contains(q, curve.headAt(q), curve), isTrue);
      expect(env.contains(q, 1.2 * 1.2 * curve.headAt(q / 1.2), curve), isFalse);
      expect(env.contains(q, 0.4 * curve.headAt(q), curve), isFalse);
      expect(impellerEnvelope(curve, loRatio: 1, hiRatio: 0.9), isNull);
      expect(impellerEnvelope(curve, loRatio: 0, hiRatio: 0.9), isNull);
    });

    test('V3-P-ENV-3 kütüphaneden yükleme zarfı çap sınırlarından kurar', () {
      final d = _cwDoc();
      expect(d.envLo, closeTo(0.1524 / 0.233, 1e-12));
      expect(d.envHi, closeTo(0.254 / 0.233, 1e-12));
      final c = PumpCalc.run(d);
      expect(c.envelope, isNotNull);
      expect(c.envelope!.upper.first.$2, closeTo(math.pow(0.254 / 0.233, 2) * c.curve!.shutoffHead, 1e-9));
      // paralel düzende zarf çizilmez
      expect(PumpCalc.run(_cwDoc()..combo = 'parallel').envelope, isNull);
      // kütüphane kaydına dönüşte çap sınırları korunur
      final lp = d.asLibraryPump(id: 'x', nameTr: 'a', nameEn: 'a')!;
      expect(lp.minDiameterM, closeTo(0.1524, 1e-12));
      expect(lp.maxDiameterM, closeTo(0.254, 1e-12));
    });
  });

  group('V3-P-ISO eş-verim çizgileri', () {
    test('V3-P-ISO-1 düzeyler: en yüksek verimin altındaki 5 puanlık katlar', () {
      expect(isoEtaLevels(0.7258), [0.70, 0.65, 0.60, 0.55, 0.50]);
      expect(isoEtaLevels(0.70), [0.65, 0.60, 0.55, 0.50, 0.45]);
      expect(isoEtaLevels(0.12, count: 5), [0.10, 0.05]);
      expect(isoEtaLevels(0), isEmpty);
    });

    test('V3-P-ISO-2 her nokta kendi çapında düzey verimini verir ve benzeşim parabolü üstündedir', () {
      final curve = builtinPumpById('cw2450')!.curve;
      final ratios = ratioSteps(0.7, 1.05, count: 6);
      final members = [for (final r in ratios) PumpState.ratios(curve, diameterRatio: r)];
      final lines = isoEfficiencyLines(members, const [0.70, 0.65]);
      // 0,70: sol ve sağ kol; 0,65: sağ kesişim eğri sonunun ötesinde (son nokta %66) → yalnız sol kol
      expect(lines.where((l) => l.eta == 0.70).length, 2);
      expect(lines.where((l) => l.eta == 0.65).map((l) => l.right), [false]);
      for (final l in lines) {
        expect(l.points.length, members.length);
        final c0 = l.points.first.$2 / (l.points.first.$1 * l.points.first.$1);
        for (var i = 0; i < l.points.length; i++) {
          final (q, h) = l.points[i];
          expect(members[i].etaAt(q), closeTo(l.eta, 1e-6));
          expect(h, closeTo(members[i].headAt(q), 1e-9));
          // saf benzeşim: aynı koldaki noktalar H = c·Q² üstünde
          expect(h / (q * q), closeTo(c0, c0 * 1e-6));
        }
        final bep = curve.bepQ!;
        // sol kol BEP'in solunda, sağ kol sağında (taban çapta)
        final q0 = l.points.last.$1 / ratios.last;
        expect(l.right ? q0 > bep : q0 < bep, isTrue);
      }
    });

    test('V3-P-ISO-3 düzey bazı üyelerde yoksa kol bölünür; verimsiz eğride çizgi yok', () {
      final curve = builtinPumpById('cw2450')!.curve;
      // devir düşüşünde verim cezası: düşük devirde 0,72 düzeyine ulaşılmaz
      final members = [
        for (final r in ratioSteps(0.5, 1.0, count: 6)) PumpState.ratios(curve, speedRatio: r, etaDropPer50: 0.1)
      ];
      final lines = isoEfficiencyLines(members, const [0.72]);
      for (final l in lines) {
        expect(l.points.length, lessThan(members.length));
        expect(l.points.length, greaterThanOrEqualTo(2));
      }
      final noEta = PumpCurve(const [PumpPoint(0, 30), PumpPoint(0.01, 25), PumpPoint(0.02, 15)]);
      expect(isoEfficiencyLines([PumpState.ratios(noEta, diameterRatio: 0.8), PumpState.ratios(noEta)], const [0.5]),
          isEmpty);
    });

    test('V3-P-ISO-4 hesap zinciri: zarf → çap bazlı; zarf yok + devir ≠ 1 → devir bazlı', () {
      final c = PumpCalc.run(_cwDoc());
      expect(c.isoBasis, 'diameter');
      expect(c.isoLines, isNotEmpty);
      expect(c.isoLines.first.eta, 0.70); // BEP ≈ %72,6
      final d = _cwDoc()
        ..envLo = null
        ..envHi = null
        ..speedRatio = 0.8;
      final c2 = PumpCalc.run(d);
      expect(c2.isoBasis, 'speed');
      expect(c2.isoLines, isNotEmpty);
      final d3 = _cwDoc()
        ..envLo = null
        ..envHi = null;
      expect(PumpCalc.run(d3).isoLines, isEmpty);
      // grafik verisine geçer
      final data = chartData(c);
      expect(data.iso.length, c.isoLines.length);
      expect(data.envUpper, isNotNull);
    });
  });

  group('V3-P-LOG logaritmik eksen', () {
    test('V3-P-LOG-1 log eşleme: on yıllar eşit aralıklı', () {
      const x = AxisCal(100, 1, 300, 100, log: true);
      expect(x.valid, isTrue);
      expect(x.value(200), closeTo(10, 1e-9));
      expect(x.value(150), closeTo(math.sqrt(10), 1e-9));
      expect(x.pixel(10), closeTo(200, 1e-9));
      expect(x.pixel(x.value(237)), closeTo(237, 1e-9));
      expect(x.pixel(0).isNaN, isTrue);
      expect(const AxisCal(100, 0, 300, 100, log: true).valid, isFalse);
      // doğrusal davranış değişmedi
      expect(const AxisCal(100, 0, 300, 100).value(200), closeTo(50, 1e-12));
    });

    test('V3-P-LOG-2 log Y ekseniyle sayısallaştırılan noktalar', () {
      const x = AxisCal(0, 0, 400, 0.04);
      const y = AxisCal(300, 1, 0, 1000, log: true); // 300 px → 1 m, 0 px → 1000 m
      final pts = digitisedPoints(const [Offset(200, 100), Offset(0, 0)], x, y);
      expect(pts.first.q, 0);
      expect(pts.first.h, closeTo(1000, 1e-9));
      expect(pts.last.q, closeTo(0.02, 1e-12));
      expect(pts.last.h, closeTo(100, 1e-9));
    });

    testWidgets('V3-P-LOG-3 görsel zemini: doğrusal kalibrasyonla SI kenarları, log eksende yok', (tester) async {
      final img = await tester.runAsync(() async {
        final rec = ui.PictureRecorder();
        Canvas(rec).drawRect(const Rect.fromLTWH(0, 0, 600, 400), Paint()..color = const Color(0xFFFFFFFF));
        return rec.endRecording().toImage(600, 400);
      });
      const x = AxisCal(100, 0, 500, 0.05);
      const y = AxisCal(400, 0, 100, 60);
      final r = DigitiseResult(const [PumpPoint(0, 50), PumpPoint(0.03, 30)], image: img, x: x, y: y);
      final b = r.backdrop()!;
      expect(b.qLeft, closeTo(-0.0125, 1e-12));
      expect(b.qRight, closeTo(0.0625, 1e-12));
      expect(b.hTop, closeTo(80, 1e-9));
      expect(b.hBottom, closeTo(0, 1e-9));
      expect(DigitiseResult(r.points, image: img, x: x, y: const AxisCal(400, 1, 100, 60, log: true)).backdrop(),
          isNull);
      expect(DigitiseResult(r.points).backdrop(), isNull);
      // zarf + eş-verim + zemin ile PNG üretimi
      final c = PumpCalc.run(_cwDoc());
      const t = T(true);
      final png = await tester.runAsync(() => renderChartPng(
          chartData(c, backdrop: b), chartFmt(t, AppSettings(), c.doc), {'eta', 'env', 'iso', 'img', 'bep'}));
      expect(png!.sublist(1, 4), [0x50, 0x4E, 0x47]);
    });
  });

  group('V3-P-FILE pompa dosyası', () {
    final cw = builtinPumpById('cw2450')!;
    test('V3-P-FILE-1 yaz → oku aynı pompa (kullanıcı kaydı olarak)', () {
      final text = encodePumpFile(cw);
      expect(jsonDecode(text)['format'], pumpFileFormat);
      final r = decodePumpFile(text);
      expect(r.user, isTrue);
      expect(samePump(r, cw), isTrue);
      expect(r.curve.points.length, cw.curve.points.length);
      expect(r.maxDiameterM, cw.maxDiameterM);
      // UTF-8 BOM ve çıplak kayıt da kabul edilir
      expect(samePump(decodePumpFile('﻿$text'), cw), isTrue);
      expect(samePump(decodePumpFile(jsonEncode(cw.toJson())), cw), isTrue);
    });

    test('V3-P-FILE-2 hatalı dosyalar türüyle reddedilir', () {
      PumpFileError err(String s) {
        try {
          decodePumpFile(s);
        } on PumpFileException catch (e) {
          return e.error;
        }
        fail('beklenen hata yok');
      }

      expect(err('{bozuk'), PumpFileError.notJson);
      expect(err('[1,2]'), PumpFileError.notPump);
      expect(err('{"format":"baska","pump":{}}'), PumpFileError.notPump);
      expect(err(jsonEncode({'format': pumpFileFormat, 'v': 99, 'pump': cw.toJson()})), PumpFileError.newerVersion);
      expect(
          err(jsonEncode({
            'format': pumpFileFormat,
            'v': 1,
            'pump': {
              'id': 'a',
              'tr': 'a',
              'c': {
                'pts': [
                  {'q': 0, 'h': 10}
                ]
              }
            }
          })),
          PumpFileError.badCurve);
    });
  });

  group('V3-P-LIB kullanıcı kütüphanesi', () {
    late PumpLibraryStore lib;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      lib = PumpLibraryStore(UserDb.forTest());
      await lib.load();
    });

    test('V3-P-LIB-1 yerleşik pompa eklenir, ikinci ekleme çoğaltmaz', () async {
      final cw = builtinPumpById('cw2450')!;
      final a = await lib.save(cw);
      expect(a.id, 'my-cw2450');
      expect(a.user, isTrue);
      final b = await lib.save(cw);
      expect(b.id, a.id);
      expect(lib.pumps.length, 1);
      expect(lib.db.itemCount(pumpItemKind), 1);
      expect(lib.db.item(pumpItemKind, a.id)!['name'], cw.nameTr);
    });

    test('V3-P-LIB-2 eski proje pompaları taşınır; kimlik çakışmasında yeni kimlik', () async {
      final legacy = PumpDoc.fromJson({
        'my': [
          withUser(builtinPumpById('es4')!, id: 'my-1').toJson(),
          withUser(builtinPumpById('ex1')!, id: 'my-2').toJson(),
        ]
      }).my;
      expect(legacy.length, 2);
      expect(lib.notInLibrary(legacy).length, 2);
      // aynı kimlikte başka içerik zaten var
      await lib.save(withUser(builtinPumpById('ex2')!, id: 'my-1'));
      final out = await lib.promote(legacy);
      expect(out.length, 2);
      expect(out.first.id, isNot('my-1'));
      expect(out[1].id, 'my-2');
      expect(lib.pumps.length, 3);
      expect(lib.notInLibrary(legacy), isEmpty);
      // tekrar taşımak çoğaltmaz
      await lib.promote(legacy);
      expect(lib.pumps.length, 3);
    });

    test('V3-P-LIB-3 dosyadan içe aktarma, silme; kayıt başka depo örneğinden okunur', () async {
      final p = await lib.importText(encodePumpFile(builtinPumpById('esA50')!));
      expect(lib.has(p.id), isTrue);
      await expectLater(lib.importText('x'), throwsA(isA<PumpFileException>()));
      // kalıcı: aynı tercihlerden yeni örnek
      final other = PumpLibraryStore(UserDb.forTest());
      await other.load();
      expect(other.pumps.map((e) => e.id), contains(p.id));
      expect(await lib.remove(p.id), isTrue);
      expect(lib.pumps, isEmpty);
      expect(await lib.remove(p.id), isFalse);
    });
  });

  group('V3-P-DOC yük uyumluluğu', () {
    test('V3-P-DOC-1 v3 öncesi yük: yeni grafik katmanları açık, zarf yok', () {
      final old = PumpDoc.fromJson({
        'v': 1,
        'show': ['eta', 'por'],
        'pump': {
          'kind': 'curve',
          'pts': [
            {'q': 0, 'h': 30},
            {'q': 0.01, 'h': 25, 'e': 0.6},
            {'q': 0.02, 'h': 15, 'e': 0.55}
          ]
        }
      });
      expect(old.show, containsAll(['eta', 'por', 'env', 'iso', 'img']));
      expect(old.hasEnvelope, isFalse);
      final c = PumpCalc.run(old);
      expect(c.envelope, isNull);
      expect(c.isoLines, isEmpty);
    });

    test('V3-P-DOC-2 yeni alanlar gidiş-dönüşte korunur; kullanıcı kapattığı katman kapalı kalır', () {
      final d = _cwDoc()
        ..show = {'eta'}
        ..envLo = 0.8
        ..envHi = 1.0;
      final j = d.toJson();
      final r = PumpDoc.fromJson(jsonDecode(jsonEncode(j)));
      expect(r.show, {'eta'});
      expect(r.envLo, 0.8);
      expect(r.envHi, 1.0);
      expect(r.toJson().toString(), j.toString());
    });
  });

  group('V3-P-XLSX tablo', () {
    test('V3-P-XLSX-1 sayfalar, sayısal hücreler, gösterge basıncı', () {
      final c = PumpCalc.run(_cwDoc());
      const t = T(true);
      final s = AppSettings();
      final sheets = pumpXlsxSheets(t, s, c);
      expect(xlsxSheetNames(sheets), ['Özet', 'Eğri', 'Noktalar', 'Yük profili']);
      final sum = sheets.first.rows;
      final suction = sum.firstWhere((r) => r.first == 'Emme basıncı');
      final factor = unitFactor('pressure', s.unitFor('pressure'));
      expect(suction[1], isA<num>());
      expect(suction[1] as num, closeTo(toDisplayPa(c.ports!.suctionAbsPa, s) * factor, 1e-9));
      final flow = sum.firstWhere((r) => r.first == 'Debi');
      expect(flow[1] as num, closeTo(c.duty!.q * unitFactor('flow', s.unitFor('flow')), 1e-9));
      expect(sheets[1].rows.length, 42);
      final bytes = buildXlsx(sheets);
      expect(String.fromCharCodes(bytes.take(2)), 'PK');
      // paralel: pompa başına sayfası
      final par = pumpXlsxSheets(const T(false), s, PumpCalc.run(_cwDoc()..combo = 'parallel'));
      expect(xlsxSheetNames(par), contains('Per pump'));
    });
  });
}
