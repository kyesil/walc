/// Boy kesit profili: hidrolik eğim çizgisi (HGL), enerji çizgisi (EGL) ve zemin kotu.
/// Saf Dart; değerler SI (m).
library;

import 'net_model.dart';
import 'net_results.dart';

/// Profil serileri; her nokta `[mesafe m, değer m]`.
class NetProfile {
  /// Düğüm hidrolik yükleri (H).
  final List<List<double>> hgl;

  /// Enerji çizgisi: her bağlantı boyunca H + v²/2g (bağlantının iki ucunda birer nokta).
  /// Çap değişen düğümlerde hız yükü farkı kadar sıçrar.
  final List<List<double>> egl;

  /// Düğüm zemin kotları.
  final List<List<double>> ground;

  const NetProfile(this.hgl, this.egl, this.ground);
}

/// [nodes]/[links] yolu (ör. `NetEditor.path`) boyunca zaman adımı [t]'deki profil.
/// Mesafe yalnız boru uzunluklarıyla ilerler (pompa/vana noktasaldır). Hız yükü
/// borunun ortalama hızıyla (|Q|/A) hesaplanır.
NetProfile profileSeries(NetResults r, Network net, List<String> nodes, List<String> links, int t,
    {double g = gStd}) {
  final hgl = <List<double>>[], egl = <List<double>>[], z = <List<double>>[];
  var x = 0.0;
  for (var i = 0; i < nodes.length; i++) {
    final x0 = x;
    if (i > 0) {
      final id = links[i - 1];
      final l = net.link(id);
      x += (l != null && l.isPipe) ? l.length : 0;
      final v = _velocity(r, l, id, t);
      final hv = v * v / (2 * g);
      egl.add([x0, r.nodeValue(nodes[i - 1], 'head', t) + hv]);
      egl.add([x, r.nodeValue(nodes[i], 'head', t) + hv]);
    }
    final n = nodes[i];
    hgl.add([x, r.nodeValue(n, 'head', t)]);
    z.add([x, net.node(n)?.elev ?? double.nan]);
  }
  return NetProfile(hgl, egl, z);
}

double _velocity(NetResults r, NetLink? l, String id, int t) {
  if (l == null) return 0;
  if (l.isPipe && l.diam > 0) {
    final q = r.linkValue(id, 'flow', t).abs();
    return q / (3.141592653589793 * l.diam * l.diam / 4);
  }
  final v = r.linkValue(id, 'velocity', t);
  return v.isFinite ? v.abs() : 0;
}
