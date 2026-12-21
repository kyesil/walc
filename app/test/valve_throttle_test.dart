import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/catalog.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';

void main() {
  test('tam açık vana katalog K değerini korur', () {
    for (final id in ['gate', 'ball', 'butterfly', 'globe']) {
      final d = fitById(id);
      expect(throttledK(d, 1.23, 100), 1.23);
    }
  });

  test('kısma K değerini artırır ve monoton büyür', () {
    for (final id in ['gate', 'knife', 'ball', 'plug', 'butterfly', 'globe', 'angle', 'diaphragm']) {
      final d = fitById(id);
      var prev = throttledK(d, 0.2, 100);
      for (final o in <double>[90, 75, 50, 25, 10]) {
        final k = throttledK(d, 0.2, o);
        expect(k, greaterThan(prev), reason: '$id %$o');
        prev = k;
      }
    }
  });

  test('sürgülü vana yarı açık: Idelchik tablosu', () {
    expect(throttledK(fitById('gate'), 0.1, 50), closeTo(0.1 + 2.06, 1e-9));
  });

  test('çekvalf kısılmaz', () {
    expect(throttledK(fitById('chk_swing'), 1.5, 50), 1.5);
  });

  test('açıklık JSON ile korunur ve kaybı artırır', () {
    final p = Project(els: [El('pipe', len: 10), El('fit', fit: 'gate')]);
    final h0 = calculate(p).hMinor;
    p.els[1].open = 50;
    final back = El.fromJson(p.els[1].toJson());
    expect(back.open, 50);
    expect(calculate(p).hMinor, greaterThan(h0 * 5));
  });
}
