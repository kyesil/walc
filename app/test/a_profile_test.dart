import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/friction_limits.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/profile.dart';

Project _line(List<El> els, {double flow = 20, String size = 'DN80'}) =>
    Project(flow: flow, startSpec: PipeSpec('steel_sch40', size))..els = els;

void main() {
  test('A-PRF-1 12 m boru: istasyonlar 5, 10, 12 ve doğrusal kayıp', () {
    final r = calculate(_line([El('pipe', len: 12)]));
    final s = lossProfile(r);
    expect([for (final x in s) x.x], [5, 10, 12]);
    expect(s.last.isEnd, isTrue);
    final grad = r.hLoss / 12;
    expect(s[0].hInterval, closeTo(grad * 5, 1e-12));
    expect(s[1].hInterval, closeTo(grad * 5, 1e-12));
    expect(s[2].hInterval, closeTo(grad * 2, 1e-12));
    expect(s[0].frac, closeTo(5 / 12, 1e-12));
    expect(s.last.hCum, closeTo(r.hLoss, 1e-12));
  });

  test('A-PRF-2 aralık kayıplarının toplamı toplam kayba eşit (1e-9)', () {
    final p = _line([
      El('fit', fit: 'entrance'),
      El('pipe', len: 5),
      El('fit', fit: 'gate'), // tam istasyon üstünde
      El('elbow', kind: 'std', to: '+z'),
      El('pipe', len: 7.3),
      El('reducer', spec: PipeSpec('steel_sch40', 'DN50')),
      El('pipe', len: 0.4),
      El('fit', fit: 'chk_swing'),
      El('pipe', len: 31.7),
      El('fit', fit: 'exit'),
    ], flow: 25);
    final r = calculate(p);
    for (final step in FrictionView.steps) {
      final s = lossProfile(r, step: step);
      final sum = s.fold(0.0, (a, x) => a + x.hInterval);
      expect(sum, closeTo(r.hLoss, 1e-9), reason: 'step $step');
      expect(s.last.x, closeTo(r.totalLen, 1e-9));
      expect(s.last.hCum, closeTo(r.hLoss, 1e-9));
      for (var i = 1; i < s.length; i++) {
        expect(s[i].x, greaterThan(s[i - 1].x));
      }
    }
  });

  test('A-PRF-3 istasyon üstündeki ekipman biten aralığa yazılır', () {
    final p = _line([El('pipe', len: 5), El('fit', fit: 'globe'), El('pipe', len: 5)]);
    final r = calculate(p);
    final s = lossProfile(r);
    expect(s.length, 2);
    final pipe5 = r.rows[0].hf;
    expect(s[0].hInterval, closeTo(pipe5 + r.rows[1].hf, 1e-12));
    expect(s[1].hInterval, closeTo(r.rows[2].hf, 1e-12));
  });

  test('A-PRF-4 hat ortasında redüksiyon eğimi değiştirir', () {
    final p = _line([
      El('pipe', len: 10),
      El('reducer', spec: PipeSpec('steel_sch40', 'DN50')),
      El('pipe', len: 10),
    ]);
    final r = calculate(p);
    final s = lossProfile(r);
    expect([for (final x in s) x.x], [5, 10, 15, 20]);
    // DN80 aralıkları eşit, redüksiyon 10 m istasyonuna yazılır
    expect(s[1].hInterval, closeTo(s[0].hInterval + r.rows[1].hf, 1e-12));
    expect(s[2].hInterval, closeTo(s[3].hInterval, 1e-12));
    // DN50'de birim kayıp DN80'den büyük
    expect(s[2].hInterval, greaterThan(s[0].hInterval * 3));
    expect(s[2].v, greaterThan(s[0].v));
  });

  test('A-PRF-5 basınç: basma hattında son basınç p2, kot ve hız', () {
    final p = _line([
      El('pipe', len: 6),
      El('elbow', kind: 'lr', to: '+z'),
      El('pipe', len: 10),
      El('elbow', kind: 'lr', to: '+x'),
      El('pipe', len: 4),
    ])
      ..p1Bar = 0.5
      ..p2Bar = 1.5;
    final r = calculate(p);
    final s = lossProfile(r, p1Bar: p.p1Bar, pumpHead: pumpHeadFor(LineRole.discharge, r));
    expect(s.last.z, closeTo(10, 1e-9));
    // aynı çap: hız yüksekliği değişmez, son basınç tam olarak p2
    expect(s.last.pBar, closeTo(1.5, 1e-9));
    expect(s.last.head, closeTo((1.5 - 0.5) * 1e5 / (r.rho * gravity), 1e-9));
    // emme hattında pompa sonda: basınç düşer
    final su = lossProfile(r, p1Bar: 0, pumpHead: pumpHeadFor(LineRole.suction, r));
    expect(su.last.pBar, lessThan(0));
    expect(pumpHeadFor(LineRole.gravity, r), 0);
  });

  test('A-PRF-6 eğim çizgileri: EGL toplam kayıp kadar düşer, adım ekipmanlarda', () {
    final p = _line([El('pipe', len: 8), El('fit', fit: 'globe'), El('pipe', len: 8)]);
    final r = calculate(p);
    final g = gradeLines(r);
    expect(g.length, r.rows.length + 1);
    expect(g.first.egl - g.last.egl, closeTo(r.hLoss, 1e-12));
    expect(g[1].x, g[2].x); // vana: aynı x, dikey adım
    expect(g[1].egl - g[2].egl, closeTo(r.rows[1].hf, 1e-12));
    for (final x in g) {
      expect(x.egl, greaterThanOrEqualTo(x.hgl));
    }
    final pr = rowPressures(r, p1Bar: 2);
    expect(pr.length, r.rows.length);
    expect(pr.first, lessThan(2));
    expect(pr.last, lessThan(pr.first));
  });

  test('A-PRF-7 borusuz hat tek bitiş istasyonu verir', () {
    final r = calculate(_line([El('fit', fit: 'gate'), El('fit', fit: 'exit')]));
    final s = lossProfile(r);
    expect(s.length, 1);
    expect(s.single.row, -1);
    expect(s.single.hInterval, closeTo(r.hLoss, 1e-12));
  });

  test('A-VEL-1 hız bantları: rol ve viskozite', () {
    expect(velocityBand(LineRole.suction, 1e-6).max, 1.5);
    expect(velocityBand(LineRole.discharge, 1e-6).min, 1.0);
    expect(velocityBand(LineRole.gravity, 1e-6).max, 2.0);
    final diesel = velocityBand(LineRole.discharge, 3.5e-6);
    expect(diesel.max, lessThan(3.0));
    expect(diesel.max, greaterThan(2.4));
    expect(viscousFactor(1e-3), 0.35);
    final p = Project();
    expect(lineRoleOf(p), LineRole.discharge);
    setLineRole(p, LineRole.suction);
    final back = Project.fromJson(p.toJson());
    expect(lineRoleOf(back), LineRole.suction);
    const v = FrictionView(show: 'v', stations: true, step: 10, style: 'schematic');
    v.store(back);
    final v2 = FrictionView.of(Project.fromJson(back.toJson()));
    expect([v2.show, v2.stations, v2.step, v2.style], ['v', true, 10, 'schematic']);
    expect(lineRoleOf(back), LineRole.suction);
  });
}
