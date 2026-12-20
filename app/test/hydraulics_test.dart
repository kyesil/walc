import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/catalog.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';

void main() {
  test('Colebrook sürtünme katsayısı Moody diyagramı ile uyumlu', () {
    expect(frictionFactor(1000, 0.001), closeTo(0.064, 1e-9));
    // Re=1e5, e/D=0.001 -> f ~ 0.0222
    expect(frictionFactor(1e5, 0.001), closeTo(0.0222, 0.0004));
    // Re=1e6, e/D=0.0001 -> f ~ 0.0134
    expect(frictionFactor(1e6, 0.0001), closeTo(0.0134, 0.0004));
  });

  test('Crane fT değerleri (ticari çelik)', () {
    expect(fT(52.5), closeTo(0.019, 0.001)); // 2"
    expect(fT(102.3), closeTo(0.017, 0.001)); // 4"
  });

  test('katalog iç çapları', () {
    final s40 = seriesById('steel_sch40');
    expect(s40.sizeByLabel('DN50').id, closeTo(52.48, 0.01));
    expect(s40.sizeByLabel('DN100').id, closeTo(102.26, 0.01));
    final pe = seriesById('hdpe_sdr11');
    expect(pe.sizeByLabel('Ø110').id, closeTo(90.0, 0.01)); // et 10.0
    expect(pe.sizeByLabel('Ø63').id, closeTo(51.4, 0.01)); // et 5.8
    for (final s in pipeCatalog) {
      for (final z in s.sizes) {
        expect(z.id > 0 && z.id < z.od, isTrue, reason: '${s.id} ${z.label}');
      }
    }
  });

  test('düz boru kaybı el hesabı ile uyumlu', () {
    // 100 m DN100 SCH40, 20°C su, 50 m3/h
    final p = Project(flow: 50, startSpec: PipeSpec('steel_sch40', 'DN100'))
      ..els = [El('pipe', len: 100)];
    final r = calculate(p);
    final v = (50 / 3600) / (3.141592653589793 * 0.10226 * 0.10226 / 4);
    expect(r.rows.first.v, closeTo(v, 1e-6)); // ~1.691 m/s
    expect(r.rows.first.re, closeTo(v * 0.10226 / p.nu, 1));
    // Re ~ 172000, e/D = 0.00044 -> f ~ 0.0188 -> hf ~ 2.69 m
    expect(r.rows.first.f, closeTo(0.0188, 0.0004));
    expect(r.hMajor, closeTo(2.69, 0.05));
    expect(r.hStatic, 0);
    expect(r.hTotal, closeTo(r.hMajor, 1e-9));
  });

  test('yön, kot ve redüksiyon takibi', () {
    final p = Project(flow: 20, startSpec: PipeSpec('steel_sch40', 'DN80'))
      ..els = [
        El('pipe', len: 5),
        El('elbow', angle: 90, kind: 'lr', to: '+z'),
        El('pipe', len: 12),
        El('reducer', spec: PipeSpec('steel_sch40', 'DN50')),
        El('fit', fit: 'gate'),
        El('elbow', angle: 90, kind: 'lr', to: '+y'),
        El('pipe', len: 3),
      ];
    final r = calculate(p);
    expect(r.hStatic, closeTo(12, 1e-9));
    expect(r.totalLen, 20);
    expect(r.endSpec.size, 'DN50');
    expect(r.rows.last.v, greaterThan(r.rows.first.v));
    expect(r.hMinor, greaterThan(0));
    expect(r.hTotal, closeTo(12 + r.hMajor + r.hMinor, 1e-9));
    // basınç farkı: 1 bar ~ 10.2 m
    p.p2Bar = 1;
    expect(calculate(p).hPressure, closeTo(10.21, 0.03));
  });

  test('45° dirsek çifti yönü geri getirir', () {
    var d = dirVec('+x');
    d = turn(d, '+y', 45);
    expect(d.x, closeTo(0.7071, 1e-3));
    d = turn(d, '+x', 45);
    expect(d.x, closeTo(1, 1e-6));
    expect(d.y, closeTo(0, 1e-6));
  });

  test('sistem eğrisi debi ile artar, JSON gidiş-dönüş', () {
    final p = Project(flow: 30)
      ..els = [El('pipe', len: 50), El('fit', fit: 'chk_swing'), El('custom', name: 'x', dh: 2)];
    final c = systemCurve(p);
    expect(c.first.$2, closeTo(0, 1e-9));
    for (var i = 1; i < c.length; i++) {
      expect(c[i].$2, greaterThan(c[i - 1].$2));
    }
    final back = Project.fromJson(p.toJson());
    expect(calculate(back).hTotal, closeTo(calculate(p).hTotal, 1e-12));
  });
}
