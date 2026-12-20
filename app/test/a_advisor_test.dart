import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/advisor.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';

void _checkList(Project p, List<Advice> list, {int max = 6}) {
  final r = calculate(p);
  expect(list.length, lessThanOrEqualTo(max));
  expect({for (final a in list) a.key}.length, list.length, reason: 'no duplicates');
  for (var i = 0; i < list.length; i++) {
    final a = list[i];
    expect(a.gain, greaterThan(0), reason: a.key);
    expect(a.hLossBefore, closeTo(r.hLoss, 1e-12));
    if (i > 0) expect(a.gain, lessThanOrEqualTo(list[i - 1].gain));
    // the advice applied to a copy gives exactly the reported loss
    final c = cloneProject(p);
    a.apply(c);
    final r2 = calculate(c);
    expect(r2.hLoss, closeTo(a.hLossAfter, 1e-9), reason: a.key);
    expect(r2.hTotal, closeTo(a.hmAfter, 1e-9), reason: a.key);
  }
  // advising never mutates the original
  expect(calculate(p).hLoss, closeTo(r.hLoss, 1e-12));
}

void main() {
  test('A-ADV-1 DN50 çelik, 30 m³/h: DN65 ve DN80 önerisi, kazanç doğrudan hesapla aynı', () {
    final p = Project(flow: 30, startSpec: PipeSpec('steel_sch40', 'DN50'))
      ..els = [
        El('pipe', len: 40),
        El('elbow', kind: 'lr', to: '+y'),
        El('pipe', len: 20),
      ];
    final r = calculate(p);
    final trig = adviceTriggers(p, r);
    expect(trig.any((t) => t.kind == TriggerKind.unitLoss && t.strong), isTrue);
    expect(trig.any((t) => t.kind == TriggerKind.velocity), isTrue);
    final list = advise(p, r);
    _checkList(p, list);
    for (final (size, steps) in [('DN65', 1), ('DN80', 2)]) {
      final a = list.firstWhere((a) => a.kind == AdviceKind.upsizeRun && a.to == size);
      expect(a.steps, steps);
      final direct = Project(flow: 30, startSpec: PipeSpec('steel_sch40', size))
        ..els = [
          El('pipe', len: 40),
          El('elbow', kind: 'lr', to: '+y'),
          El('pipe', len: 20),
        ];
      final rd = calculate(direct);
      expect(a.hLossAfter, closeTo(rd.hLoss, 1e-9));
      expect(a.gain, closeTo(r.hLoss - rd.hLoss, 1e-9));
      expect(a.vAfter, closeTo(rd.vMax, 1e-9));
      expect(a.vAfter, lessThan(a.vBefore));
    }
    // two sizes up saves more and ranks first among the upsizing advice
    final up = list.where((a) => a.kind == AdviceKind.upsizeRun).toList();
    expect(up.first.to, 'DN80');
  });

  test('A-ADV-2 glob vanalı hat: sürgülü / küresel vana önerisi', () {
    final p = Project(flow: 50, startSpec: PipeSpec('steel_sch40', 'DN100'))
      ..els = [El('pipe', len: 10), El('fit', fit: 'globe'), El('pipe', len: 5)];
    final r = calculate(p);
    expect(adviceTriggers(p, r).any((t) => t.kind == TriggerKind.fitting), isTrue);
    final list = advise(p, r);
    _checkList(p, list);
    final a = list.firstWhere((a) => a.kind == AdviceKind.valveSwap);
    expect(a.from, 'globe');
    expect(['gate', 'ball'], contains(a.to));
    expect(a.trigger, TriggerKind.fitting);
    expect(list.first.kind, AdviceKind.valveSwap); // biggest gain
    final c = cloneProject(p);
    a.apply(c);
    expect(c.els[1].fit, a.to);
  });

  test('A-ADV-3 dengeli hat: öneri yok', () {
    final p = Project(flow: 50, startSpec: PipeSpec('steel_sch40', 'DN100'))
      ..els = [
        El('pipe', len: 60),
        El('fit', fit: 'gate'),
        El('elbow', kind: 'lr', to: '+y'),
        El('pipe', len: 40),
      ];
    final r = calculate(p);
    expect(adviceTriggers(p, r), isEmpty);
    expect(advise(p, r), isEmpty);
    expect(advise(Project(), calculate(Project())), isEmpty);
  });

  test('A-ADV-4 lift çekvalf, kesme dirsekler, malzeme: geçerli ve sıralı', () {
    final p = Project(flow: 18, startSpec: PipeSpec('galv_en10255', 'DN50'))
      ..els = [
        El('fit', fit: 'chk_lift'),
        El('pipe', len: 12),
        El('elbow', kind: 'mitre', to: '+z'),
        El('pipe', len: 6),
        El('elbow', kind: 'mitre', to: '+x'),
        El('reducer', spec: PipeSpec('galv_en10255', 'DN40')),
        El('pipe', len: 15),
      ];
    final r = calculate(p);
    final list = advise(p, r, limits: const AdvisorLimits(maxAdvice: 20));
    _checkList(p, list, max: 20);
    final kinds = {for (final a in list) a.kind};
    expect(kinds, containsAll([AdviceKind.checkSwap, AdviceKind.elbowKind, AdviceKind.upsizeRun]));
    final chk = list.firstWhere((a) => a.kind == AdviceKind.checkSwap);
    expect(['chk_swing', 'chk_dual'], contains(chk.to));
    final elb = list.firstWhere((a) => a.kind == AdviceKind.elbowKind);
    expect(elb.count, 2);
    if (kinds.contains(AdviceKind.elbow2x45)) {
      final s = list.firstWhere((a) => a.kind == AdviceKind.elbow2x45);
      final c = cloneProject(p);
      s.apply(c);
      // the route keeps its end direction
      final rc = calculate(c);
      expect(rc.endDir.x, closeTo(r.endDir.x, 1e-9));
      expect(rc.endDir.z, closeTo(r.endDir.z, 1e-9));
      expect(rc.hStatic, closeTo(r.hStatic, 1e-9));
    }
    final mat = list.where((a) => a.kind == AdviceKind.material);
    for (final m in mat) {
      expect(m.from, 'galv_en10255');
      expect(m.to, isNot('galv_en10255'));
    }
    // capped default list
    expect(advise(p, r).length, lessThanOrEqualTo(6));
  });
}
