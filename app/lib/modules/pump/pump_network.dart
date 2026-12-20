/// Boru ağı projesinden pompa sistemi okuma (salt okunur): ağ, ağ modülünün
/// [runNetwork] girişiyle çözülür; seçilen pompanın çalışma debisi, basması ve
/// emme/basma basınçları ile pompanın gördüğü sistem eğrisi alınır.
///
/// Sistem eğrisi: pompa yerine sabit basma artışı konup ağ birkaç basma için
/// yeniden çözülür; her çözümün (debi, basma, emme basıncı) üçlüsü bir noktadır.
/// Ağdaki diğer pompalar kendi eğrileriyle çalışmayı sürdürür. Süreli
/// simülasyonda yalnız başlangıç anı (t = 0) kullanılır.
library;

import '../network/net_issue.dart';
import '../network/net_model.dart';
import '../network/net_run.dart';

double? _f(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

/// Çözülmüş ağ pompasının anlık kopyası (pompa projesinin yükünde saklanır).
class NetPumpSnapshot {
  const NetPumpSnapshot({
    required this.linkId,
    required this.q,
    required this.h,
    required this.suctionPa,
    required this.dischargePa,
    required this.atmPa,
    required this.hash,
    this.riseM = 0,
    this.linkName = '',
    this.pts = const [],
    this.eps = false,
  });

  /// Ağdaki pompa kimliği ve adı.
  final String linkId, linkName;

  /// Ağ çözümündeki debi [m³/s] ve basma [m].
  final double q, h;

  /// Emme / basma düğümü basıncı [Pa, gösterge; ağın atmosferine göre].
  final double suctionPa, dischargePa;

  /// Ağ çözümünde kullanılan atmosfer basıncı [Pa, mutlak].
  final double atmPa;

  /// Okunan ağın özeti ([networkHash]); ağ değişince farklılaşır.
  final int hash;

  /// Sistem eğrisi noktaları (debi, basma, emme gösterge basıncı), debiye göre
  /// artan. Boş: ağın debisini talepler belirliyor, eğri çıkarılamadı.
  final List<(double, double, double)> pts;

  /// Ağ süreli simülasyon (yalnız t = 0 okundu).
  final bool eps;

  bool get hasCurve => pts.length >= 3;

  String get label => linkName.isEmpty ? linkId : '$linkId · $linkName';

  /// Emme gösterge basıncı [Pa], [flow] debisinde (noktalar arasında doğrusal,
  /// dışında uç eğimiyle; nokta yoksa ağ çözümündeki değer).
  double suctionAt(double flow) {
    if (pts.length < 2) return suctionPa;
    var i = 1;
    while (i < pts.length - 1 && flow > pts[i].$1) {
      i++;
    }
    final a = pts[i - 1], b = pts[i];
    return a.$3 + (b.$3 - a.$3) * (flow - a.$1) / (b.$1 - a.$1);
  }

  /// Basma düğümünün emme düğümünden yüksekliği [m].
  final double riseM;

  Map<String, dynamic> toJson() => {
        'l': linkId,
        if (linkName.isNotEmpty) 'ln': linkName,
        'q': q,
        'h': h,
        'ps': suctionPa,
        'pd': dischargePa,
        'atm': atmPa,
        'hash': hash,
        if (riseM != 0) 'dz': riseM,
        if (eps) 'eps': true,
        'pts': [for (final p in pts) [p.$1, p.$2, p.$3]],
      };

  static NetPumpSnapshot? fromJson(Object? j) {
    if (j is! Map) return null;
    final q = _f(j['q']), h = _f(j['h']), ps = _f(j['ps']), pd = _f(j['pd']), atm = _f(j['atm']);
    if (q == null || h == null || ps == null || pd == null || atm == null) return null;
    return NetPumpSnapshot(
      linkId: '${j['l'] ?? ''}',
      linkName: '${j['ln'] ?? ''}',
      q: q,
      h: h,
      suctionPa: ps,
      dischargePa: pd,
      atmPa: atm,
      hash: _f(j['hash'])?.toInt() ?? 0,
      riseM: _f(j['dz']) ?? 0,
      eps: j['eps'] == true,
      pts: [
        for (final p in (j['pts'] is List ? j['pts'] as List : const []))
          if (p is List && p.length >= 3 && p.take(3).every((v) => _f(v) != null)) (_f(p[0])!, _f(p[1])!, _f(p[2])!)
      ],
    );
  }
}

/// Okuma neden başarısız oldu.
enum NetPumpError {
  /// Ağda bu pompa yok.
  pumpMissing,

  /// Ağ hesap öncesi kontrolden geçmedi.
  blocked,

  /// Hesap motoru yüklenemedi.
  unavailable,

  /// Ağ çözülemedi.
  failed,

  /// Pompa çözümde kapalı ya da debi vermiyor.
  noFlow,
}

/// Okuma sonucu: [snapshot] ya da [error]; [detail] motorun/kontrolün ilk iletisi.
class NetPumpRead {
  const NetPumpRead.ok(NetPumpSnapshot this.snapshot)
      : error = null,
        detail = null;
  const NetPumpRead.fail(NetPumpError this.error, [this.detail]) : snapshot = null;
  final NetPumpSnapshot? snapshot;
  final NetPumpError? error;
  final NetIssue? detail;
}

/// Ağ yükünün özeti (çizim görünümü hariç) — "ağ değişti" uyarısı için. Anahtar
/// sırasından ve 1 / 1.0 yazım farkından (eşitleme sunucusu, web) bağımsızdır.
int networkHash(Object? ext) {
  if (ext is! Map) return 0;
  var h = 7;
  void put(String s) {
    for (final c in s.codeUnits) {
      h = (h * 31 + c) % 0x7fffffff;
    }
  }

  void walk(Object? v) {
    if (v is Map) {
      final keys = [for (final k in v.keys) '$k']..sort();
      for (final k in keys) {
        put('{$k:');
        walk(v[k]);
      }
      put('}');
    } else if (v is List) {
      put('[');
      for (final x in v) {
        walk(x);
        put(',');
      }
    } else if (v is num) {
      final d = v.toDouble();
      put(d == d.truncateToDouble() && d.abs() < 1e15 ? d.toInt().toString() : d.toString());
    } else {
      put('$v');
    }
  }

  walk({
    for (final e in ext.entries)
      if (e.key != 'view') '${e.key}': e.value
  });
  return h;
}

/// Ağdaki pompalar.
List<NetLink> networkPumps(Network net) => [for (final l in net.links) if (l.isPump) l];

/// Deneme basmaları, çalışma basmasının katı olarak.
const _sweep = [1.3, 1.15, 0.95, 0.9, 0.8, 0.65, 0.5, 0.3];

/// [net]'i çözer ve [linkId] pompasının sistemini okur. [pAtm] yerel atmosfer
/// [Pa, mutlak]; [hash] özgün yükün [networkHash] değeri. [net] değiştirilmez.
Future<NetPumpRead> readNetworkPump(Network net, String linkId, {double pAtm = 101325, int hash = 0}) async {
  final base = net.copy()..options.duration = 0;
  final link = base.link(linkId);
  if (link == null || !link.isPump) return const NetPumpRead.fail(NetPumpError.pumpMissing);
  final run = await runNetwork(base, pAtm: pAtm);
  if (run.unavailable != null) return const NetPumpRead.fail(NetPumpError.unavailable);
  NetIssue? firstError() {
    for (final i in run.issues) {
      if (i.severity == Severity.error) return i;
    }
    return null;
  }

  if (run.blocked) return NetPumpRead.fail(NetPumpError.blocked, firstError());
  if (!run.ok) return NetPumpRead.fail(NetPumpError.failed, firstError());
  final duty = _read(run, linkId);
  if (duty == null) return const NetPumpRead.fail(NetPumpError.noFlow);

  final pts = <(double, double, double)>[(duty.q, duty.h, duty.ps)];
  if (duty.h > 0) {
    for (final k in _sweep) {
      final n = base.copy();
      final l = n.link(linkId)!
        ..pumpModel = PumpModel.head
        ..hFix = duty.h * k
        ..speed = 1
        ..speedPattern = ''
        ..status = PipeStatus.open;
      n.controls.removeWhere((c) => c.link == l.id);
      final r = await runNetwork(n, pAtm: pAtm);
      if (!r.ok) continue;
      final p = _read(r, linkId);
      if (p == null || pts.any((e) => (e.$1 - p.q).abs() <= 0.005 * duty.q)) continue;
      pts.add((p.q, p.h, p.ps));
    }
  }
  pts.sort((a, b) => a.$1.compareTo(b.$1));
  // basma debiyle artmalı ve debi gerçekten değişmeli; yoksa debi talepten geliyor
  var usable = pts.length >= 3 && pts.last.$1 > pts.first.$1 * 1.05;
  for (var i = 1; i < pts.length; i++) {
    if (pts[i].$2 < pts[i - 1].$2 - 1e-6) usable = false;
  }
  return NetPumpRead.ok(NetPumpSnapshot(
    linkId: linkId,
    linkName: link.name,
    q: duty.q,
    h: duty.h,
    suctionPa: duty.ps,
    dischargePa: duty.pd,
    atmPa: pAtm,
    hash: hash,
    riseM: base.node(link.to)!.elev - base.node(link.from)!.elev,
    eps: net.options.duration > 0,
    pts: usable ? List.unmodifiable(pts) : const [],
  ));
}

({double q, double h, double ps, double pd})? _read(NetRun run, String linkId) {
  final res = run.results!;
  final l = res.links[linkId], a = run.net.link(linkId);
  if (l == null || a == null || l.flow.isEmpty || l.headloss.isEmpty) return null;
  if (l.status.isNotEmpty && l.status.first == 0) return null;
  final q = l.flow.first, h = -l.headloss.first;
  if (!(q > 1e-7) || !h.isFinite) return null;
  final rg = run.net.fluid.rho * gStd;
  // basınç düğüm kotundan: sabit yüklü düğümde motorun basıncı 0'dır
  double p(String id) => (res.nodes[id]!.head.first - run.net.node(id)!.elev) * rg;
  if (!res.nodes.containsKey(a.from) || !res.nodes.containsKey(a.to)) return null;
  return (q: q, h: h, ps: p(a.from), pd: p(a.to));
}
