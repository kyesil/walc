/// Projeye gömülü bağlantı elemanı kopyaları ↔ kullanıcı kütüphanesi.
///
/// Kullanım: eleman seçilince [snapshotOf] sonucunu projede saklayın; hesapta
/// [resolveFitting] ile çözün (önce kopya, yoksa kütüphane); [snapshotState] `changed`
/// ise ipucu + "Kütüphaneden güncelle" gösterin ve [librarySnapshot] ile tazeleyin.
library;

import '../../core/fitting_snapshot.dart';
import 'db.dart';

/// Kopyanın kütüphane kaydına göre durumu.
enum SnapState {
  /// Kopya yok (yerleşik eleman ya da eski proje).
  none,

  /// Kütüphane kaydıyla aynı.
  same,

  /// Kütüphanede aynı kimlikli kayıt var ama tanımı farklı.
  changed,

  /// Kütüphanede kayıt yok (silinmiş ya da başka cihaz).
  missing,
}

/// Kullanıcı elemanının projeye yazılacak kopyası; yerleşik elemanlar için null
/// (onlar uygulamayla gelir, kopyaya gerek yoktur).
Map<String, dynamic>? snapshotOf(FittingRec f) => f.user ? cleanSnapshot(f.toJson()) : null;

/// Kopyayı kayda çevirir; null/bozuksa null.
FittingRec? fittingFromSnapshot(Map<String, dynamic>? snap) {
  final c = cleanSnapshot(snap);
  return c == null ? null : FittingRec.fromJson(c);
}

/// Hesapta kullanılacak tanım: önce projedeki kopya, yoksa kütüphane/yerleşik kayıt.
FittingRec? resolveFitting(String id, Map<String, dynamic>? snap) =>
    fittingFromSnapshot(snap) ?? Db.fittingById(id);

/// Aynı kimlikli kullanıcı kaydının güncel kopyası; yoksa null.
Map<String, dynamic>? librarySnapshot(String id) {
  final f = Db.fittingById(id);
  return f == null ? null : snapshotOf(f);
}

/// Kopya ile kütüphane kaydını karşılaştırır (ad, grup, yöntem, katsayılar, sembol).
SnapState snapshotState(Map<String, dynamic>? snap) {
  final a = cleanSnapshot(snap);
  if (a == null) return SnapState.none;
  if (!UserDb.instance.loaded) return SnapState.same; // henüz karşılaştırılamaz
  final b = librarySnapshot(a['id'] as String);
  if (b == null) return SnapState.missing;
  return _eq(a, b) ? SnapState.same : SnapState.changed;
}

bool _eq(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length && a.keys.every((k) => b.containsKey(k) && _eq(a[k], b[k]));
  }
  return a == b;
}
