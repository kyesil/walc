/// Kullanıcı bağlantı elemanının projeye gömülen tanımı (anlık kopya).
///
/// Projeler kullanıcı elemanını yalnız kimliğiyle değil tanımıyla birlikte saklar;
/// kütüphane kaydı silinse, değişse ya da proje başka cihazda açılsa da sonuç aynı kalır.
/// Anlık kopya düz bir JSON haritasıdır (`FittingRec.toJson()` ile aynı alanlar):
/// `id, tr, en, group, method (K|2K|3K), k, params, sym?`.
///
/// Pure Dart; kütüphaneyle karşılaştırma yardımcıları `data/db/fitting_library.dart` içindedir.
library;

import 'dart:math' as math;

import 'catalog.dart';

double _n(Object? v, [double or = 0]) => v is num && v.isFinite ? v.toDouble() : or;

/// Sabit K, Hooper 2K ve Darby 3K elemanların K'sı (boru hızına göre).
/// [dMm] iç çap (3K için [nominalMm] verilirse o), [re] yoksa tam türbülans değeri.
double formulaK(String method, double k, Map<dynamic, dynamic> params,
    {required double dMm, double? re, double? nominalMm}) {
  final reOk = re != null && re > 0 && re.isFinite;
  switch (method) {
    case '2K':
      final dia = params['dia'] is bool ? params['dia'] as bool : true;
      return (reOk ? _n(params['k1']) / re : 0) +
          _n(params['kinf']) * (dia ? (1 + 1 / (dMm / 25.4)) : 1);
    case '3K':
      final dn = ((nominalMm != null && nominalMm > 0) ? nominalMm : dMm) / 25.4;
      return (reOk ? _n(params['k1']) / re : 0) +
          _n(params['ki']) * (1 + _n(params['kd']) / math.pow(dn, 0.3));
    default:
      return k;
  }
}

/// [j] geçerli bir anlık kopyaysa derin kopyası, değilse null.
Map<String, dynamic>? cleanSnapshot(Object? j) {
  if (j is! Map) return null;
  final id = j['id'], tr = j['tr'], method = j['method'] ?? 'K', params = j['params'];
  if (id is! String || id.isEmpty || tr is! String || tr.isEmpty) return null;
  if (!const ['K', '2K', '3K'].contains(method)) return null;
  final k = j['k'];
  if (k is! num || !k.isFinite || k < 0) return null;
  final p = <String, Object?>{
    if (params is Map)
      for (final e in params.entries)
        if (e.key is String && (e.value is num || e.value is bool)) e.key as String: e.value,
  };
  if (method == '2K' && (p['k1'] is! num || p['kinf'] is! num)) return null;
  if (method == '3K' && (p['k1'] is! num || p['ki'] is! num || p['kd'] is! num)) return null;
  return {
    'id': id,
    'tr': tr,
    'en': j['en'] is String ? j['en'] : tr,
    'group': j['group'] is String ? j['group'] : 'other',
    'method': method,
    'k': k.toDouble(),
    if (j['sizeLabel'] is String) 'sizeLabel': j['sizeLabel'],
    if (p.isNotEmpty) 'params': p,
    if (j['sym'] is String) 'sym': j['sym'],
  };
}

/// Anlık kopyanın K'sı; kopya bozuksa NaN.
double snapshotK(Map<String, dynamic> snap, {required double dMm, double? re}) => formulaK(
    snap['method'] as String? ?? 'K',
    _n(snap['k'], double.nan),
    snap['params'] as Map? ?? const {},
    dMm: dMm,
    re: re);

/// Anlık kopyanın adı.
String snapshotName(Map<String, dynamic> snap, bool isTr) =>
    (snap[isTr ? 'tr' : 'en'] ?? snap['tr'] ?? '') as String;

/// Kullanıcı elemanının çizim sembolü: seçilen [symbol] (katalog kimliği), yoksa gruba
/// uygun varsayılan. null → genel kutu. Bilinmeyen kimlik varsayılana düşer.
String? fittingGlyphId(String? symbol, String? group) {
  if (symbol == genericSymbol) return null;
  if (symbol != null && fitCatalog.any((f) => f.id == symbol)) return symbol;
  return switch (group) {
    'valve' => 'gate',
    'check' => 'chk_swing',
    'entrance' => 'entrance',
    'exit' => 'exit',
    _ => null,
  };
}

/// "Genel kutu" sembolünün kaydedilen kimliği.
const genericSymbol = 'box';
