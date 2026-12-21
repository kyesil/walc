import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';

void main() {
  Project line(double draw) => Project(flow: 36, flowUnit: 'm³/h', els: [
        El('pipe', len: 10),
        El('tee', kind: 'run', draw: draw),
        El('pipe', len: 10),
      ]);

  test('te çekişi sonraki elemanların debisini düşürür', () {
    final r = calculate(line(18 / 3600));
    expect(r.rows[0].qIn, closeTo(0.01, 1e-12));
    expect(r.rows[1].qDraw, closeTo(0.005, 1e-12));
    expect(r.rows[2].qIn, closeTo(0.005, 1e-12));
    expect(r.rows[2].v, closeTo(r.rows[0].v / 2, 1e-9));
    expect(r.q, closeTo(0.01, 1e-12)); // pompa toplam debiyi basar
    expect(r.hMajor, lessThan(calculate(line(0)).hMajor));
  });

  test('çekiş JSON ile korunur, sistem eğrisinde orantılı ölçeklenir', () {
    final p = line(18 / 3600);
    expect(El.fromJson(p.els[1].toJson()).draw, closeTo(0.005, 1e-12));
    final half = calculate(p, qOverride: 0.005);
    expect(half.rows[2].qIn, closeTo(0.0025, 1e-12));
  });

  test('çekiş debiden büyükse akış sıfırda kalır', () {
    final r = calculate(line(1));
    expect(r.rows[2].qIn, 0);
    expect(r.rows[2].hf, 0);
  });
}
