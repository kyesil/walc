/// Ağ düzenleyicisinin durumu: model, seçim, araç, geri al/yinele, hesap, sonuç gösterimi.
/// Flutter'a yalnız `ChangeNotifier` / `Offset` / `Rect` için bağlıdır (dart:ui).
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../engine/epanet.dart';

import 'net_issue.dart';
import 'net_model.dart';
import 'net_run.dart';

/// Tuval araçları.
enum NetTool {
  select,
  pan,
  junction,
  reservoir,
  pnode,
  tank,
  pipe,
  pump,
  valve,
  split,
  box,
  text,
}

/// Sonuçlarda renklendirme büyüklüğü.
abstract final class ColorBy {
  static const none = '';
  static const pressure = 'pressure';
  static const head = 'head';
  static const flow = 'absflow';
  static const velocity = 'velocity';
  static const unitHeadloss = 'unitHeadloss';
  static const nodeQs = [none, pressure, head];
  static const linkQs = [none, flow, velocity, unitHeadloss];
}

class NetEditor extends ChangeNotifier {
  NetEditor(this.net);

  Network net;

  // ---- seçim
  final Set<String> selNodes = {};
  final Set<String> selLinks = {};

  /// Boru çizerken ilk düğüm.
  String? pipeStart;

  NetTool tool = NetTool.select;

  /// Pompa/vana aracında yerleştirilecek vana türü.
  String valveType = ValveType.prv;

  /// İzometrik görünümde çizim düzleminin kotu (m): yeni düğümler bu kota eklenir.
  /// Oturum durumudur, projeyle kaydedilmez.
  double isoPlane = 0;

  // ---- geri al / yinele (JSON anlık görüntüsü)
  final List<String> _undo = [];
  final List<String> _redo = [];
  static const _maxUndo = 80;

  /// Model değişince çağrılır (kaydetme).
  VoidCallback? onChanged;

  // ---- hesap
  NetRun? run;
  bool running = false;
  bool stale = false; // sonuçlar eski modele ait
  int t = 0; // EPS zaman indeksi
  String nodeColor = ColorBy.pressure;
  String linkColor = ColorBy.velocity;

  /// Kopyalama panosu (düğüm kümesi JSON'u).
  String? clipboard;

  /// Yerel atmosfer basıncı (Pa, mutlak) ve basınç gösterim referansı (ayarlardan; sayfa günceller).
  double atmPa = pAtmStd;
  bool gaugeRef = true;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  bool get hasSelection => selNodes.isNotEmpty || selLinks.isNotEmpty;
  bool get hasResults => run?.results?.ok == true;

  /// Tek seçili öğe ('node'/'link', kimlik) ya da null.
  (String, String)? get single {
    if (selNodes.length == 1 && selLinks.isEmpty) return ('node', selNodes.first);
    if (selLinks.length == 1 && selNodes.isEmpty) return ('link', selLinks.first);
    return null;
  }

  void touch() => notifyListeners();

  /// Model değişikliği: önce anlık görüntü alınır, sonra [f] uygulanır.
  void edit(void Function(Network n) f) {
    _lastKey = '';
    _undo.add(jsonEncode(net.toJson()));
    if (_undo.length > _maxUndo) _undo.removeAt(0);
    _redo.clear();
    f(net);
    _afterEdit();
  }

  String _lastKey = '';
  DateTime _lastAt = DateTime(0);

  /// Alan düzenlemesi: aynı [key] için 2 s içindeki ardışık değişiklikler tek geri alma
  /// adımında birleşir (yazarken her tuşta anlık görüntü alınmaz).
  void set(String key, void Function(Network n) f) {
    final now = DateTime.now();
    if (key != _lastKey || now.difference(_lastAt).inMilliseconds > 2000 || _undo.isEmpty) {
      _undo.add(jsonEncode(net.toJson()));
      if (_undo.length > _maxUndo) _undo.removeAt(0);
    }
    _lastKey = key;
    _lastAt = now;
    _redo.clear();
    f(net);
    _afterEdit();
  }

  /// Sürekli değişiklik (ör. sürükleme) başlangıcı: anlık görüntü alır; ardından
  /// [live] ile değişiklik yapılabilir, [endLive] kaydeder.
  void beginLive() {
    _undo.add(jsonEncode(net.toJson()));
    if (_undo.length > _maxUndo) _undo.removeAt(0);
    _redo.clear();
  }

  /// Yalnız yeniden çizim gerektiren değişiklikler (kaydırma, yakınlaştırma, sürükleme
  /// sırasında taşıma). Sayfa yeniden kurulmaz; tuval ve mini harita dinler.
  final ValueNotifier<int> paintTick = ValueNotifier(0);

  /// Tuvalin dinlediği birleşik bildirim.
  late final Listenable repaint = Listenable.merge([this, paintTick]);

  void live() => paintTick.value++;

  void endLive() => _afterEdit();

  @override
  void notifyListeners() {
    _rangeCache.clear();
    super.notifyListeners();
  }

  @override
  void dispose() {
    paintTick.dispose();
    super.dispose();
  }

  final Map<String, (double, double)?> _rangeCache = {};

  void _afterEdit() {
    if (run != null) stale = true;
    selNodes.removeWhere((id) => net.node(id) == null);
    selLinks.removeWhere((id) => net.link(id) == null);
    if (pipeStart != null && net.node(pipeStart!) == null) pipeStart = null;
    onChanged?.call();
    notifyListeners();
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(jsonEncode(net.toJson()));
    net = Network.fromJson(jsonDecode(_undo.removeLast()) as Map<String, dynamic>);
    _afterEdit();
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(jsonEncode(net.toJson()));
    net = Network.fromJson(jsonDecode(_redo.removeLast()) as Map<String, dynamic>);
    _afterEdit();
  }

  /// Tüm modeli değiştirir (örnek, içe aktarma) — geri alınabilir.
  void replace(Network n) {
    edit((_) {});
    net = n;
    clearSelection(notify: false);
    run = null;
    stale = false;
    t = 0;
    _afterEdit();
  }

  void setTool(NetTool v) {
    tool = v;
    pipeStart = null;
    notifyListeners();
  }

  void clearSelection({bool notify = true}) {
    selNodes.clear();
    selLinks.clear();
    if (notify) notifyListeners();
  }

  void select(String kind, String id, {bool add = false}) {
    if (!add) clearSelection(notify: false);
    final s = kind == 'node' ? selNodes : selLinks;
    if (add && s.contains(id)) {
      s.remove(id);
    } else {
      s.add(id);
    }
    notifyListeners();
  }

  void selectAll() {
    selNodes
      ..clear()
      ..addAll(net.nodes.map((n) => n.id));
    selLinks
      ..clear()
      ..addAll(net.links.map((l) => l.id));
    notifyListeners();
  }

  /// Dikdörtgen içindeki düğümleri ve iki ucu da içeride olan bağlantıları seçer.
  void selectRect(Rect world, {bool add = false}) =>
      selectWhere((n) => world.contains(Offset(n.x, n.y)), add: add);

  /// [inside] koşulunu sağlayan düğümleri ve iki ucu da seçili bağlantıları seçer.
  void selectWhere(bool Function(NetNode n) inside, {bool add = false}) {
    if (!add) clearSelection(notify: false);
    for (final n in net.nodes) {
      if (inside(n)) selNodes.add(n.id);
    }
    for (final l in net.links) {
      if (selNodes.contains(l.from) && selNodes.contains(l.to)) selLinks.add(l.id);
    }
    notifyListeners();
  }

  /// Seçili öğeleri siler (AG-039).
  void deleteSelection() {
    if (!hasSelection) return;
    final ns = {...selNodes}, ls = {...selLinks};
    edit((n) {
      for (final id in ls) {
        n.removeLink(id);
      }
      for (final id in ns) {
        n.removeNode(id);
      }
    });
    clearSelection();
  }

  /// Seçili düğümleri ve aralarındaki bağlantıları panoya alır.
  void copySelection() {
    if (selNodes.isEmpty) return;
    final nodes = [for (final n in net.nodes) if (selNodes.contains(n.id)) n.toJson()];
    final links = [
      for (final l in net.links)
        if (selNodes.contains(l.from) && selNodes.contains(l.to)) l.toJson()
    ];
    clipboard = jsonEncode({'nodes': nodes, 'links': links});
    notifyListeners();
  }

  /// Panodakileri [dx],[dy] kaydırarak yapıştırır; yeni öğeleri seçer (AG-036).
  void paste(double dx, double dy) {
    final c = clipboard;
    if (c == null) return;
    final j = jsonDecode(c) as Map<String, dynamic>;
    edit((n) {
      final tmp = Network.fromJson({'nodes': j['nodes'], 'links': j['links']});
      final map = <String, String>{};
      clearSelection(notify: false);
      for (final nn in tmp.nodes) {
        final id = n.nextId(Network.nodePrefix(nn.kind));
        map[nn.id] = id;
        n.nodes.add(nn
          ..id = id
          ..x += dx
          ..y += dy);
        selNodes.add(id);
      }
      for (final l in tmp.links) {
        final id = n.nextId(Network.linkPrefix(l.kind));
        n.links.add(l
          ..id = id
          ..from = map[l.from]!
          ..to = map[l.to]!
          ..verts = [
            for (final v in l.verts) [v[0] + dx, v[1] + dy]
          ]);
        selLinks.add(id);
      }
    });
  }

  /// Seçili düğümleri taşır (canlı; [beginLive]/[endLive] arasında).
  void moveSelection(double dx, double dy) {
    for (final n in net.nodes) {
      if (selNodes.contains(n.id)) {
        n.x += dx;
        n.y += dy;
      }
    }
    for (final l in net.links) {
      if (selNodes.contains(l.from) && selNodes.contains(l.to)) {
        for (final v in l.verts) {
          v[0] += dx;
          v[1] += dy;
        }
      }
    }
    live();
  }

  /// Seçili düğümleri (ve iki ucu seçili bağlantıların ara noktalarını) ağırlık merkezi
  /// çevresinde [deg] derece döndürür (AG-037).
  void rotateSelection(double deg) {
    final ns = net.nodes.where((n) => selNodes.contains(n.id)).toList();
    if (ns.length < 2) return;
    var cx = 0.0, cy = 0.0;
    for (final n in ns) {
      cx += n.x;
      cy += n.y;
    }
    cx /= ns.length;
    cy /= ns.length;
    final a = deg * math.pi / 180, c = math.cos(a), s = math.sin(a);
    List<double> rot(double x, double y) => [cx + (x - cx) * c - (y - cy) * s, cy + (x - cx) * s + (y - cy) * c];
    edit((m) {
      for (final n in m.nodes) {
        if (!selNodes.contains(n.id)) continue;
        final r = rot(n.x, n.y);
        n
          ..x = r[0]
          ..y = r[1];
      }
      for (final l in m.links) {
        if (!(selNodes.contains(l.from) && selNodes.contains(l.to))) continue;
        l.verts = [for (final v in l.verts) rot(v[0], v[1])];
      }
    });
  }

  /// Seçili düğümleri ızgaraya oturtur (ızgaraya yapışma açıksa).
  void snapSelection() {
    final g = net.view.grid;
    if (!net.view.snap || g <= 0) return;
    for (final n in net.nodes) {
      if (selNodes.contains(n.id)) {
        n.x = (n.x / g).round() * g;
        n.y = (n.y / g).round() * g;
      }
    }
  }

  // ---- hesap

  int _runToken = 0;
  EpanetCancelToken? _cancel;

  /// Son hesap kullanıcı tarafından iptal edildi (sayfa sonuçlara geçmez).
  bool runCancelled = false;

  /// Karşılaştırma için sabitlenen önceki çözüm (senaryo karşılaştırması).
  NetRun? baseline;
  String baselineName = '';

  /// Ağı çözer. [runner] testlerde/karşılaştırmada değiştirilebilir; verilmezse
  /// [runNetwork] iptal belirteciyle çağrılır ([cancelRun] motoru gerçekten durdurur).
  Future<void> solve({Future<NetRun> Function(Network n)? runner}) async {
    if (running) return;
    running = true;
    runCancelled = false;
    final token = ++_runToken;
    final cancel = _cancel = EpanetCancelToken();
    notifyListeners();
    NetRun r;
    try {
      r = await (runner ?? (n) => runNetwork(n, pAtm: atmPa, cancel: cancel))(net);
    } catch (e) {
      r = NetRun(net.copy(), [
        NetIssue(Severity.error, 'run', 'Hesap yapılamadı: $e', 'The run failed: $e'),
      ], null, const [], null, '');
    }
    if (identical(_cancel, cancel)) _cancel = null;
    if (token != _runToken) return; // iptal edildi: önceki sonuç kalır
    running = false;
    if (r.cancelled) {
      runCancelled = true;
    } else {
      run = r;
      stale = false;
      t = 0;
    }
    notifyListeners();
  }

  /// Süren hesabı iptal eder: motor durdurulur (web: Worker kapatılıp yenisi açılır;
  /// masaüstü/test: Node süreci sonlandırılır; Android/iOS: yerel çağrı kesilemez, arka
  /// planda biter ve sonucu atılır). Önceki sonuç (varsa) olduğu gibi kalır.
  void cancelRun() {
    if (!running) return;
    _runToken++;
    _cancel?.cancel();
    _cancel = null;
    running = false;
    runCancelled = true;
    notifyListeners();
  }

  /// Güncel sonuçta akışı çizim yönünün tersine olan borular (zaman adımı [t]).
  List<String> get reversedPipes {
    final r = run?.results;
    if (r == null || !r.ok || stale) return const [];
    return [for (final id in r.reversedPipes(t)) if (net.link(id) != null) id];
  }

  /// [ids] bağlantılarının çizim yönünü çevirir (tek geri alma adımı). Sonuçlar güncelse
  /// onlar da çevrilir ve geçerli kalır (hidrolik çözüm yönden bağımsızdır); ilgili
  /// "ters akış" iletileri kaldırılır.
  void flipLinks(Iterable<String> ids) {
    final list = [for (final id in ids.toSet()) if (net.link(id) != null) id];
    if (list.isEmpty) return;
    final wasStale = stale;
    final r = run;
    // yön yalnız çekvalfsiz boruda hidrolik açıdan önemsizdir; pompa/vana/çekvalfte
    // çevirme çözümü değiştirir, sonuçlar eskir
    final neutral = list.every((id) {
      final l = net.link(id)!;
      return l.isPipe && l.status != PipeStatus.cv;
    });
    edit((m) {
      for (final id in list) {
        m.reverseLink(id);
      }
    });
    final res = r?.results;
    if (neutral && r != null && res != null && res.ok && !wasStale) {
      for (final id in list) {
        res.flipLink(id);
      }
      run = NetRun(r.net, r.pre, res,
          [for (final i in r.post) if (!(i.code == 'reversed' && list.contains(i.ref))) i], r.unavailable, r.inp);
      stale = false;
      notifyListeners();
    }
  }

  /// Güncel çözümü karşılaştırma tabanı yapar.
  void pinBaseline(String name) {
    if (!hasResults) return;
    baseline = run;
    baselineName = name;
    notifyListeners();
  }

  void clearBaseline() {
    baseline = null;
    notifyListeners();
  }

  void setTime(int v) {
    t = v;
    notifyListeners();
  }

  /// Sonuçlardaki bir değeri (renk ölçeği için) döndürür; yoksa NaN.
  double nodeValue(String id) {
    final r = run?.results;
    if (r == null || !r.ok || nodeColor.isEmpty) return double.nan;
    return r.nodeValue(id, nodeColor, t);
  }

  double linkValue(String id) {
    final r = run?.results;
    if (r == null || !r.ok || linkColor.isEmpty) return double.nan;
    return r.linkValue(id, linkColor, t);
  }

  /// Renk ölçeği aralığı (tüm zamanlar üzerinde, kararlı lejant için).
  (double, double)? range(bool nodes) {
    final key = '$nodes:${nodes ? nodeColor : linkColor}';
    if (_rangeCache.containsKey(key)) return _rangeCache[key];
    return _rangeCache[key] = _range(nodes);
  }

  (double, double)? _range(bool nodes) {
    final r = run?.results;
    if (r == null || !r.ok) return null;
    final q = nodes ? nodeColor : linkColor;
    if (q.isEmpty) return null;
    var lo = double.infinity, hi = -double.infinity;
    for (var k = 0; k < math.max(r.periods, 1); k++) {
      if (nodes) {
        for (final n in net.nodes) {
          if (!n.isJunction) continue;
          final v = r.nodeValue(n.id, q, k);
          if (v.isNaN) continue;
          lo = math.min(lo, v);
          hi = math.max(hi, v);
        }
      } else {
        for (final l in net.links) {
          if (!l.isPipe) continue;
          final v = r.linkValue(l.id, q, k);
          if (v.isNaN) continue;
          lo = math.min(lo, v);
          hi = math.max(hi, v);
        }
      }
    }
    if (!lo.isFinite || !hi.isFinite) return null;
    if (hi - lo < 1e-12) hi = lo + 1e-12;
    return (lo, hi);
  }

  /// İletiler (hesap öncesi + sonrası) — hesap yoksa yalnız güncel ön kontrol.
  List<NetIssue> get issues => run?.issues ?? const [];

  /// İki düğüm arasındaki en kısa yol (bağlantı uzunluğuyla), HGL profili için.
  /// Düğüm ve bağlantı kimlik listeleri; yol yoksa null.
  (List<String>, List<String>)? path(String from, String to) {
    final dist = <String, double>{from: 0};
    final prev = <String, (String, String)>{};
    final open = <String>{from};
    final done = <String>{};
    while (open.isNotEmpty) {
      var cur = open.first;
      for (final o in open) {
        if (dist[o]! < dist[cur]!) cur = o;
      }
      open.remove(cur);
      if (cur == to) break;
      done.add(cur);
      for (final l in net.linksAt(cur)) {
        final o = net.otherEnd(l, cur);
        if (done.contains(o)) continue;
        final w = l.isPipe ? math.max(l.length, 0.01) : 0.01;
        final nd = dist[cur]! + w;
        if (nd < (dist[o] ?? double.infinity)) {
          dist[o] = nd;
          prev[o] = (cur, l.id);
          open.add(o);
        }
      }
    }
    if (!dist.containsKey(to)) return null;
    final nodes = <String>[to], links = <String>[];
    var c = to;
    while (c != from) {
      final p = prev[c]!;
      links.add(p.$2);
      nodes.add(p.$1);
      c = p.$1;
    }
    return (nodes.reversed.toList(), links.reversed.toList());
  }
}
