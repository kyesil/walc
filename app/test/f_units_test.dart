import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/units.dart';

void main() {
  group('F11 unit table integrity', () {
    test('every quantity has unique unit ids, an SI unit and valid defaults', () {
      for (final q in quantities.values) {
        final ids = q.units.map((u) => u.id).toList();
        expect(ids.toSet().length, ids.length, reason: 'duplicate id in ${q.id}');
        final si = q.find(q.si);
        expect(si, isNotNull, reason: '${q.id}: SI unit ${q.si} missing');
        expect(si!.factor, 1.0, reason: '${q.id}: SI factor');
        expect(si.offset, 0.0);
        expect(q.find(q.metric), isNotNull, reason: '${q.id} metric');
        expect(q.find(q.imperial), isNotNull, reason: '${q.id} imperial');
        expect(quantities[q.id], same(q));
      }
    });

    test('24 converter categories exist', () {
      expect(converterCategories.length, 24);
      expect(converterCategories.toSet().length, 24);
      for (final c in converterCategories) {
        expect(quantities.containsKey(c), isTrue, reason: c);
      }
    });

    test('round trip for every unit of every quantity', () {
      for (final q in quantities.values) {
        for (final u in q.units) {
          for (final v in [1.0, 37.25, 1234.5]) {
            final back = fromSi(q.id, u.id, toSi(q.id, u.id, v));
            expect(back, closeTo(v, v.abs() * 1e-12 + 1e-12),
                reason: '${q.id}/${u.id} v=$v');
          }
        }
      }
    });

    test('lookup accepts id or symbol; unknown throws', () {
      expect(toSi('flow', 'm³/h', 3600), closeTo(1, 1e-15));
      expect(toSi('flow', 'm3/h', 3600), closeTo(1, 1e-15));
      expect(() => toSi('flow', 'furlong/fortnight', 1), throwsArgumentError);
      expect(() => quantity('nope'), throwsArgumentError);
      expect(unitSymbol('pressure', 'mH2O'), 'mH₂O');
    });
  });

  group('F11 known constants', () {
    void near(String q, String u, double v, double si, [double rel = 1e-6]) =>
        expect(toSi(q, u, v), closeTo(si, si.abs() * rel), reason: '$q $u');

    test('length / area / volume (F11 table 1)', () {
      near('length', 'in', 1, 0.0254, 1e-12);
      near('length', 'ft', 1, 0.3048, 1e-12);
      near('length', 'mi', 1, 1609.344, 1e-12);
      near('area', 'ft2', 1, 0.09290304, 1e-12);
      near('volume', 'ft3', 1, 0.028316846592, 1e-12);
      near('volume', 'galUS', 1, 3.785411784e-3, 1e-12);
      near('volume', 'galUK', 1, 4.54609e-3, 1e-12);
      near('volume', 'in3', 231, 3.785411784e-3, 1e-12); // 231 in³ = 1 US gal
      near('volume', 'in3', 1728, 0.028316846592, 1e-12); // 1728 in³ = 1 ft³
    });

    test('flow (F11 table 2)', () {
      near('flow', 'gpm', 1, 6.30902e-5, 1e-5);
      expect(convert('flow', 'gpm', 'm3/h', 1), closeTo(0.2271247, 1e-6));
      near('flow', 'ukgpm', 1, 7.57682e-5, 1e-5);
      expect(convert('flow', 'L/s', 'm3/h', 1), closeTo(3.6, 1e-12));
      near('flow', 'ft3/s', 1, 0.0283168, 1e-5);
      // 1 MMSCFD = 28 316.85 m³/day (standard)
      expect(convert('stdflow', 'MMSCFD', 'Sm3/d', 1), closeTo(28316.85, 0.01));
    });

    test('mass / density (F11 table 3)', () {
      near('mass', 'lb', 1, 0.45359237, 1e-12);
      near('mass', 'slug', 1, 14.5939029, 1e-8);
      near('density', 'lb/ft3', 1, 16.018463, 1e-7);
      near('density', 'slug/ft3', 1, 515.379, 1e-5);
      near('density', 'g/cm3', 1, 1000, 1e-12);
    });

    test('pressure (F11 table 4)', () {
      near('pressure', 'bar', 1, 1e5, 1e-12);
      expect(convert('pressure', 'bar', 'psi', 1), closeTo(14.50377, 1e-5));
      near('pressure', 'psi', 1, 6894.757, 1e-6);
      near('pressure', 'atm', 1, 101325, 1e-12);
      expect(convert('pressure', 'atm', 'psi', 1), closeTo(14.696, 1e-3));
      expect(convert('pressure', 'atm', 'kPa', 1), closeTo(101.325, 1e-9));
      near('pressure', 'inHg', 1, 3386.39, 1e-6);
      near('pressure', 'mmHg', 1, 133.322, 1e-5);
      near('pressure', 'ftH2O', 1, 2989.0, 1e-4);
      // conventional mmHg (133.322387415 Pa) differs from Torr (101325/760) by 1.4e-7 relative
      expect(convert('pressure', 'atm', 'mmHg', 1), closeTo(760, 1e-3));
      expect(convert('pressure', 'atm', 'inHg', 1), closeTo(29.92, 0.01));
      expect(convert('pressure', 'atm', 'mH2O', 1), closeTo(10.33, 0.01));
      expect(convert('pressure', 'atm', 'ftH2O', 1), closeTo(33.9, 0.02));
      near('pressure', 'kgf/cm2', 1, 98066.5, 1e-12);
    });

    test('viscosity (F11 table 5)', () {
      near('dynvisc', 'cP', 1, 1e-3, 1e-12);
      expect(convert('dynvisc', 'Pa.s', 'P', 1), closeTo(10, 1e-12));
      near('dynvisc', 'lbf.s/ft2', 1, 47.88026, 1e-6);
      near('dynvisc', 'lb/ft.s', 1, 1.488164, 1e-6);
      expect(convert('dynvisc', 'lb/ft.s', 'cP', 8e-6), closeTo(0.0119, 1e-4));
      near('kinvisc', 'cSt', 1, 1e-6, 1e-12);
      expect(convert('kinvisc', 'ft2/s', 'cSt', 1), closeTo(92903.04, 1e-6));
      expect(convert('kinvisc', 'm2/s', 'St', 1), closeTo(1e4, 1e-9));
    });

    test('power / energy (F11 table 6)', () {
      near('power', 'hp', 1, 745.69987, 1e-8);
      near('power', 'PS', 1, 735.49875, 1e-12);
      near('energy', 'kWh', 1, 3.6e6, 1e-12);
      near('energy', 'Btu', 1, 1055.05585262, 1e-12);
    });

    test('flow coefficient and sprinkler K (F11 table 7)', () {
      expect(convert('flowcoef', 'Cv', 'Kv', 1), closeTo(0.86497767, 1e-9));
      expect(convert('flowcoef', 'Kv', 'Cv', 1), closeTo(1.1561, 1e-4));
      expect(convert('kfactor', 'gpm/psi', 'Lmin/bar', 1), closeTo(14.4163, 1e-3));
    });
  });

  group('temperature offsets', () {
    test('°C, °F, K, °R', () {
      expect(toSi('temperature', 'degC', 0), closeTo(273.15, 1e-12));
      expect(toSi('temperature', 'degC', 100), closeTo(373.15, 1e-12));
      expect(toSi('temperature', 'degF', 32), closeTo(273.15, 1e-9));
      expect(toSi('temperature', 'degF', 212), closeTo(373.15, 1e-9));
      expect(convert('temperature', 'degC', 'degF', -40), closeTo(-40, 1e-9));
      expect(convert('temperature', 'degF', 'degR', 0), closeTo(459.67, 1e-9));
      expect(toSi('temperature', 'degR', 491.67), closeTo(273.15, 1e-9));
      expect(convert('temperature', 'degC', 'degF', 20), closeTo(68, 1e-9));
      expect(convert('temperature', 'degC', 'degF', 15.5556), closeTo(60, 1e-3));
      expect(cToK(20), 293.15);
      expect(kToC(293.15), closeTo(20, 1e-12));
    });

    test('temperature difference has no offset', () {
      expect(convert('dtemp', 'degC', 'degF', 10), closeTo(18, 1e-12));
      expect(convert('dtemp', 'K', 'degC', 5), closeTo(5, 1e-12));
    });
  });

  group('inverse units (fuel consumption)', () {
    test('km/L ↔ L/100 km and mpg', () {
      expect(convert('fuel', 'km/L', 'L/100km', 20), closeTo(5, 1e-9));
      expect(convert('fuel', 'L/100km', 'km/L', 8), closeTo(12.5, 1e-9));
      expect(convert('fuel', 'mpgUS', 'L/100km', 30), closeTo(7.8405, 1e-4));
      expect(convert('fuel', 'mpgUK', 'L/100km', 30), closeTo(9.4160, 1e-4));
    });
  });

  group('helpers', () {
    test('gauge ↔ absolute (F11)', () {
      expect(gaugeToAbs(0), atmPa);
      expect(gaugeToAbs(2e5), 301325);
      expect(absToGauge(101325), 0);
      expect(gaugeToAbs(1e5, atm: 95000), 195000);
    });

    test('head ↔ pressure (F05-3): 1 m water at 998 kg/m³ = 9.789 kPa', () {
      expect(headToPa(1, 998), closeTo(9787, 1));
      expect(headToPa(1, 998) / 1000, closeTo(9.787, 0.003));
      expect(paToHead(headToPa(12.3, 850), 850), closeTo(12.3, 1e-12));
      expect(paToHead(atmPa, 999.97), closeTo(10.33, 0.01));
    });
  });
}
