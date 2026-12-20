// Lane gaz (v4) — custom gases with critical data and Sutherland viscosity, the mixture builder (Kay, mixed
// cp, Wilke) and the payload of the new restriction fields. Expected numbers come from the hand
// calculations written out in each test.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/modules/gas/gas_core.dart';
import 'package:walc/modules/gas/gas_mix.dart';
import 'package:walc/modules/gas/gas_report.dart';
import 'package:walc/modules/gas/gas_state.dart';
import 'package:walc/modules/gas/gas_user.dart';
import 'package:walc/ui/common.dart';

Matcher rel(num expected, double tol) => closeTo(expected, expected.abs() * tol);

const _plain = UserGas(name: 'Plain', molarMass: 0.0276, viscosity: 1.2e-5, k: 1.32);

/// CO2 entered by hand (critical data and Sutherland data of the listed gas).
const _co2 = UserGas(
    name: 'CO2 by hand',
    molarMass: 0.0440095,
    viscosity: 1.466e-5,
    k: 1.2987,
    tcK: 304.13,
    pcPa: 7.3773e6,
    omega: 0.2239,
    muRefK: 293.15,
    sutherlandK: 240);

GasReportData _data(GasDoc doc) {
  final st = AppSettings();
  final input = doc.input(st.stdCondition, st.atmPa);
  return GasReportData(
      doc: doc,
      input: input,
      result: solveGasPipe(input),
      settings: st,
      project: 'Line',
      compare: doc.compare ? compareEquations(input) : null);
}

void main() {
  group('custom gas with critical and viscosity data', () {
    test('no optional data: fluid, record, JSON and default Z exactly as before', () {
      final f = _plain.toFluid(330, pPa: 9e5);
      expect(f.molarMass, 0.0276);
      expect(f.viscosity, 1.2e-5);
      expect(f.k, 1.32);
      expect(f.record, isNull);
      expect(defaultZMethod(_plain.toRecord()), ZMethod.ideal);
      expect(_plain.toJson().keys.toSet(), {'name', 'v', 'molarMass', 'viscosity', 'k'});
    });

    test('with Tc, Pc, omega Peng-Robinson uses the gas\'s own critical point, also on the line', () {
      final rec = _co2.toRecord();
      expect(defaultZMethod(rec), ZMethod.pengRobinson);
      for (final (tK, p) in [(310.0, 30e5), (350.0, 60e5)]) {
        final z = zFactor(ZMethod.pengRobinson, p, tK, rec.molarMass / mAir, record: rec).z;
        // same as the listed gas with the same critical data
        expect(z, zFactor(ZMethod.pengRobinson, p, tK, rec.molarMass / mAir, record: gasById('co2')).z);
        expect(z, lessThan(0.9));
      }
      final i = GasPipeInput(
          unknown: GasUnknown.flow,
          gas: _co2.toFluid(320, pPa: 30e5),
          tK: 320,
          p1: 30e5,
          p2: 28e5,
          d: 0.1,
          length: 500,
          roughness: 0.045e-3,
          zMethod: ZMethod.pengRobinson);
      final r = solveGasPipe(i);
      expect(r.ok, isTrue);
      expect(r.zAvg, rel(zFactor(ZMethod.pengRobinson, r.pAvg, 320, 1.52, record: rec).z, 1e-9));
      expect(r.warnings, isNot(contains(GasWarning.zMethodFallback)));
    });

    test('Sutherland: mu(60 °C) = 1.466e-5*(333.15/293.15)^1.5*(293.15+240)/(333.15+240) = 1.6521e-5 Pa·s', () {
      // (333.15/293.15)^1.5 = 1.211498 ; 533.15/573.15 = 0.930210 ; product with 1.466e-5 = 1.65211e-5
      expect(_co2.toFluid(333.15).viscosity, closeTo(1.6521e-5, 2e-9));
      expect(_co2.toFluid(293.15).viscosity, rel(1.466e-5, 1e-12));
      // Sutherland data without critical data: only the viscosity changes
      const s = UserGas(name: 's', molarMass: 0.03, viscosity: 1e-5, muRefK: 300, sutherlandK: 100);
      expect(s.toFluid(300).viscosity, rel(1e-5, 1e-12));
      expect(s.toFluid(360).viscosity, greaterThan(1e-5));
      expect(s.toFluid(360).record, isNull);
    });

    test('Tc and Pc without omega: corresponding states (DAK) with the gas\'s own critical point', () {
      const g = UserGas(name: 'x', molarMass: 0.0440095, viscosity: 1.4e-5, k: 1.3, tcK: 304.13, pcPa: 7.3773e6);
      expect(g.valid, isTrue);
      final rec = g.toRecord();
      expect(defaultZMethod(rec), ZMethod.dak);
      // methane's critical point would give a clearly different value
      final own = zFactor(ZMethod.dak, 40e5, 350, 1.52, record: rec).z;
      final pc = pseudoCritical(rec, 1.52);
      expect(pc.tK, 304.13);
      expect(pc.pPa, 7.3773e6);
      expect(zFactor(ZMethod.pengRobinson, 40e5, 350, 1.52, record: rec).z, own); // PR needs omega
    });

    test('JSON round trip; incomplete or unusable optional data is dropped, the gas stays', () {
      final j = _co2.copyWith(id: 'u-1').toJson();
      final back = UserGas.fromJson(j)!;
      expect(back.sameAs(_co2), isTrue);
      expect(back.toJson(), j);
      final noPc = UserGas.fromJson({...j, 'pc': null})!;
      expect(noPc.hasCritical, isFalse);
      expect(noPc.tcK, isNull);
      expect(noPc.omega, isNull);
      expect(UserGas.fromJson({...j, 'suth': 'x'})!.hasSutherland, isFalse);
      expect(const UserGas(name: '', molarMass: 0.02, viscosity: 1e-5, tcK: 200).valid, isFalse);
    });

    test('project: copy of every field survives save/load and sync; old payloads have none', () {
      final d = GasDoc()..useUserGas(_co2.copyWith(id: 'u-9'));
      d.zMethod = d.suggestedZMethod;
      expect(d.zMethod, ZMethod.pengRobinson);
      final j = d.toJson();
      final e = GasDoc.fromJson(j);
      expect(e.toJson(), j);
      expect(e.customAsUserGas.sameAs(_co2), isTrue);
      expect(e.syncUserGas(_co2.copyWith(id: 'u-9')), isFalse);
      expect(
          e.syncUserGas(const UserGas(
              id: 'u-9', name: 'CO2 by hand', molarMass: 0.0440095, viscosity: 1.466e-5, k: 1.2987)),
          isTrue);
      expect(e.customTc, isNull);
      final old = GasDoc.fromJson({'gas': 'custom', 'cM': 0.04, 'cMu': 1.1e-5, 'cK': 1.3, 'zm': 'ideal'});
      expect(old.customAsUserGas.hasCritical, isFalse);
      expect(old.fluid().record, isNull);
      expect(old.toJson().keys.where((k) => const {'cTc', 'cPc', 'cW', 'cMuT', 'cS', 'cMix'}.contains(k)), isEmpty);
    });

    test('ideal Z for missing critical data is stated in the report; not when the data exists', () {
      final d = GasDoc()
        ..useUserGas(_plain)
        ..zMethod = ZMethod.ideal;
      expect(d.zIdealForMissingData, isTrue);
      for (final t in [const T(true), const T(false)]) {
        expect(gasSummaryText(t, _data(d)), contains(t('kritik veri yok', 'no critical data')));
        expect(gasCsv(t, _data(d)), contains(t('kritik veri yok', 'no critical data')));
      }
      d.useUserGas(_co2);
      expect(d.zIdealForMissingData, isFalse);
      expect(gasSummaryText(const T(false), _data(d)), isNot(contains('no critical data')));
      expect((GasDoc()..zMethod = ZMethod.ideal).zIdealForMissingData, isFalse); // listed gas
    });
  });

  group('mixture', () {
    final x = mixGases([(id: 'methane', y: 0.6), (id: 'co2', y: 0.4)])!;
    final biogas = UserGas(
        name: 'Biogas',
        molarMass: x.molarMass,
        viscosity: x.viscosity,
        k: x.k,
        tcK: x.tcK,
        pcPa: x.pcPa,
        omega: x.omega,
        muRefK: mixReferenceK,
        sutherlandK: x.sutherlandK,
        mix: x.parts);

    test('methane 60 % + carbon dioxide 40 %, hand calculation', () {
      // M  = 0.6*16.0428 + 0.4*44.0095 = 27.22948 g/mol
      expect(x.molarMass * 1000, closeTo(27.22948, 1e-4));
      // Kay: Tpc = 0.6*190.564 + 0.4*304.13 = 235.9904 K ; Ppc = 0.6*4.5992 + 0.4*7.3773 = 5.71044 MPa
      expect(x.tcK, closeTo(235.9904, 1e-3));
      expect(x.pcPa / 1e6, closeTo(5.71044, 1e-4));
      // omega = 0.6*0.0114 + 0.4*0.2239 = 0.0964
      expect(x.omega, closeTo(0.0964, 1e-4));
      // k: cp/R = k/(k-1) of each gas at 15 °C, mixed by mole fraction, then k = (cp/R)/(cp/R - 1)
      final k1 = gasKAtmospheric(gasById('methane')!, 288.15), k2 = gasKAtmospheric(gasById('co2')!, 288.15);
      final cp = 0.6 * k1 / (k1 - 1) + 0.4 * k2 / (k2 - 1);
      expect(x.k, closeTo(cp / (cp - 1), 1e-12));
      expect(x.k, inExclusiveRange(1.2995, 1.3105)); // between carbon dioxide and methane
      // Wilke at 15 °C: mu1 = 1.0872327e-5, mu2 = 1.4421791e-5 Pa·s (Sutherland)
      //   phi12 = [1 + (mu1/mu2)^0.5*(M2/M1)^0.25]^2 / [8(1 + M1/M2)]^0.5, phi21 likewise
      //   mu = 0.6*mu1/(0.6 + 0.4*phi12) + 0.4*mu2/(0.4 + 0.6*phi21) = 1.297643e-5 Pa·s
      const mu1 = 1.0872327e-5, mu2 = 1.4421791e-5, m1 = 16.0428, m2 = 44.0095;
      final p12 = math.pow(1 + math.sqrt(mu1 / mu2) * math.pow(m2 / m1, 0.25), 2) / math.sqrt(8 * (1 + m1 / m2));
      final p21 = math.pow(1 + math.sqrt(mu2 / mu1) * math.pow(m1 / m2, 0.25), 2) / math.sqrt(8 * (1 + m2 / m1));
      final hand = 0.6 * mu1 / (0.6 + 0.4 * p12) + 0.4 * mu2 / (0.4 + 0.6 * p21);
      expect(hand, closeTo(1.297643e-5, 1e-11)); // same value computed separately
      expect(x.viscosity, rel(hand, 1e-4));
      expect(x.kayDoubtful, isEmpty);
    });

    test('the fitted Sutherland constant reproduces Wilke at 60 °C exactly and at 35 °C within 0.05 %', () {
      expect(biogas.valid, isTrue);
      double wilke(double tK) => wilkeViscosity(
          [0.6, 0.4], [gasViscosity(gasById('methane')!, tK), gasViscosity(gasById('co2')!, tK)], [16.0428, 44.0095]);
      expect(biogas.toFluid(333.15).viscosity, rel(wilke(333.15), 1e-6));
      expect(biogas.toFluid(308.15).viscosity, rel(wilke(308.15), 5e-4));
    });

    test('a pure gas stays itself; air from N2/O2/Ar matches the listed air', () {
      final p = mixGases([(id: 'propane', y: 0.3), (id: 'propane', y: 0.7)])!;
      final rec = gasById('propane')!;
      expect(p.parts.length, 1);
      expect(p.molarMass, rel(rec.molarMass, 1e-12));
      expect(p.tcK, rel(rec.tcK!, 1e-12));
      expect(p.k, rel(gasKAtmospheric(rec, mixReferenceK), 1e-12));
      expect(p.sutherlandK, rel(rec.sutherlandK, 1e-6));
      final a = mixGases([(id: 'nitrogen', y: 78.084), (id: 'oxygen', y: 20.946), (id: 'argon', y: 0.934)])!;
      final air = gasById('air')!;
      expect(a.molarMass, rel(air.molarMass, 1e-3)); // 28.960 vs 28.959
      expect(a.tcK, rel(air.tcK!, 5e-3));
      expect(a.pcPa, rel(air.pcPa!, 2e-2));
      expect(a.k, rel(gasKAtmospheric(air, mixReferenceK), 2e-3));
      expect(a.viscosity, rel(gasViscosity(air, mixReferenceK), 5e-3));
    });

    test('Kay warning for hydrogen in carbon dioxide; invalid lists give null', () {
      expect(mixGases([(id: 'hydrogen', y: 0.3), (id: 'co2', y: 0.7)])!.kayDoubtful, contains('hydrogen'));
      expect(mixGases([]), isNull);
      expect(mixGases([(id: 'nope', y: 1)]), isNull);
      final ng = gasTable.firstWhere((g) => g.naturalGas);
      expect(mixGases([(id: ng.id, y: 1)]), isNull);
      expect(mixGases([(id: 'co2', y: -1), (id: 'air', y: 2)]), isNull);
    });

    test('biogas mixture on the line: Peng-Robinson at the pseudo-critical point, composition in the report', () {
      final d = GasDoc()..useUserGas(biogas);
      d.zMethod = d.suggestedZMethod;
      expect(d.zMethod, ZMethod.pengRobinson);
      final data = _data(d);
      expect(data.result.ok, isTrue, reason: '${data.result.error}');
      expect(data.result.zAvg, inExclusiveRange(0.9, 1));
      expect(GasDoc.fromJson(d.toJson()).toJson(), d.toJson());
      expect(gasSummaryText(const T(true), data), contains('Metan %60 + Karbondioksit %40'));
      expect(gasSummaryText(const T(false), data), contains('Methane 60 % + Carbon dioxide 40 %'));
      expect(gasXlsxSheets(const T(false), data).first.rows.any((r) => r.first == 'Critical pressure Pc'), isTrue);
    });
  });

  group('restriction payload and report', () {
    test('valve and approach fields round trip; older payloads keep their results', () {
      final d = GasDoc()
        ..solveFor(GasUnknown.restrictionSize)
        ..rsKv = 33
        ..rsXt = 0.42;
      expect(d.rsOn && d.rsValve, isTrue);
      final e = GasDoc.fromJson(d.toJson());
      expect(e.toJson(), d.toJson());
      expect(e.unknown, GasUnknown.restrictionSize);
      e.setRestriction(false);
      expect(e.unknown, GasUnknown.outletPressure);
      // v3 payloads: active orifice -> approach velocity off, unchanged result; inactive -> new default
      final o = GasDoc.fromJson({
        'rs': {'on': true, 'd': 0.03, 'cd': 0.61, 'pos': 'out'}
      });
      expect(o.restriction!.approach, isFalse);
      expect(o.restriction!.isValve, isFalse);
      final off = GasDoc.fromJson({
        'rs': {'on': false, 'd': 0.03, 'cd': 0.61, 'pos': 'out'}
      });
      expect(off.rsApproach, isTrue);
      expect(GasDoc.fromJson(const {}).rsApproach, isTrue);
      // a size unknown without a restriction is not loadable state
      expect(GasDoc.fromJson({'unk': 'restrictionSize'}).unknown, GasUnknown.outletPressure);
    });

    test('valve report in both languages: required Kv, x, Y, method and the comparison sheet', () {
      final d = GasDoc()
        ..solveFor(GasUnknown.restrictionSize)
        ..compare = true;
      for (final t in [const T(true), const T(false)]) {
        final data = _data(d);
        expect(data.result.ok, isTrue, reason: '${data.result.error}');
        final s = gasSummaryText(t, data);
        expect(s, contains(t('Gerekli vana katsayısı', 'Required valve coefficient')));
        expect(s, contains(t('Genleşme katsayısı Y', 'Expansion factor Y')));
        expect(restrictionMethodText(t, data.input.restriction!), contains('IEC 60534-2-1'));
        final sheets = gasXlsxSheets(t, data);
        final kvRow = sheets
            .expand((x) => x.rows)
            .firstWhere((r) => r.first == t('Gerekli vana katsayısı', 'Required valve coefficient'));
        expect(kvRow[1], closeTo(solvedValue(data.result), 1e-9));
      }
    });
  });
}
