/// Orifis kayıp bağıntıları (F04-17…F04-21): keskin, yuvarlatılmış, pahlı ve kalın kenar;
/// düz boru, kesit geçişi ve tanka/atmosfere boşaltma yerleşimleri. Saf Dart, SI.
library;

import 'dart:math' as math;

/// Orifis kenar biçimleri.
abstract final class OrificeEdge {
  /// Keskin kenarlı ince plaka (F04-18).
  static const sharp = 'sharp';

  /// Yuvarlatılmış giriş / lüle (F04-19); kenar ölçüsü yuvarlatma yarıçapı r.
  static const round = 'round';

  /// Pahlı giriş (F04-20); kenar ölçüsü pah derinliği t, ayrıca pah açısı ψ.
  static const bevel = 'bevel';

  /// Kalın plaka / uzun delik (F04-21); kenar ölçüsü plaka kalınlığı t.
  static const thick = 'thick';

  static const all = [sharp, round, bevel, thick];
}

/// `d2` alanında "tanka / atmosfere boşaltma" işareti (mansap çapı sonsuz).
const double orificeDischarge = -1;

/// F04-21'in geçerli olduğu en büyük kalınlık oranı t/d₀. Daha uzun delikte K₀ bu
/// orandaki değerinde tutulur; delik içi sürtünme eklenmez.
const double orificeThickMax = 1.4;

/// Orifis hızına göre kayıp katsayısı K₀ (F04-18…21), Δh = K₀·V₀²/(2g).
///
/// [beta] = d₀/d₁ (0..1). [e]: kenar ölçüsünün d₀'a oranı (r/d₀ ya da t/d₀; keskinde
/// yok sayılır). [psi]: pah açısı, derece (yalnız pahlı). [beta2] = d₀/d₂; null → düz boru
/// (d₂ = d₁), 0 → tanka/atmosfere boşaltma.
///
/// Boşaltmada λ'nın β'ya bağlı tam ifadesi kullanılır (ag-sivi-57 yayımlanan değerleri
/// bununla uyuşur; sabit λ yalnız β → 0 sınırıdır).
double orificeK0(double beta, {String edge = OrificeEdge.sharp, double e = 0, double psi = 45, double? beta2}) {
  final b = beta.clamp(0.0, 1.0).toDouble();
  final s = math.pow(beta2 ?? b, 2).toDouble(); // son terimdeki (d₀/d₂)²
  final b5 = 1 - math.pow(b, 5).toDouble();
  final shape = 1 - 0.215 * b * b - 0.785 * math.pow(b, 5);
  double sq(double v) => v * v;
  if (e > 0 && edge == OrificeEdge.round) {
    if (e >= 1) return 0.030 * (1 - b) * b5 + sq(1 - s);
    final lam = 1 + 0.622 * math.pow(1 - 0.30 * math.sqrt(e) - 0.70 * e, 4) * shape;
    return 0.0696 * (1 - 0.569 * e) * (1 - math.sqrt(e) * b) * b5 * lam * lam + sq(lam - s);
  }
  if (e > 0 && edge == OrificeEdge.bevel) {
    final t = math.min(e, 1.0); // bağıntı verisi t/d₀ ≤ 1
    final a = (psi / 90).clamp(0.0, 1.0);
    final cb = (1 - a) * math.pow(a, 1 / (2 + t));
    final lam = 1 + 0.622 * (1 - cb * math.pow(t, (1 - math.pow(t, 0.25)) / 2)) * shape;
    return 0.0696 * (1 - cb * t) * (1 - 0.42 * math.sqrt(t) * b * b) * b5 * lam * lam + sq(lam - s);
  }
  final lam = 1 + 0.622 * shape;
  final first = 0.0696 * b5 * lam * lam;
  if (e > 0 && edge == OrificeEdge.thick) {
    final x = math.min(e / orificeThickMax, 1.0);
    final c = math.pow(1 - 0.5 * math.pow(x, 2.5) - 0.5 * math.pow(x, 3), 4.5).toDouble();
    return first + c * sq(lam - s) + (1 - c) * (sq(lam - 1) + sq(1 - s));
  }
  return first + sq(lam - s);
}

/// Memba borusu hızına göre kayıp katsayısı K = K₀/β⁴ (F04-17).
///
/// [d0] delik çapı, [d] memba borusu iç çapı, [dim] kenar ölçüsü (r ya da t), [d2] mansap
/// çapı (0: memba ile aynı, [orificeDischarge]: boşaltma) — hepsi m; [psi] derece.
/// Geçersiz delik çapı → 0.
double orificeK(double d0, double d, {String edge = OrificeEdge.sharp, double dim = 0, double psi = 45, double d2 = 0}) {
  if (d0 <= 0 || d <= 0 || d0 >= d) return 0;
  final b = d0 / d;
  final b2 = d2 == 0 ? null : (d2 < 0 ? 0.0 : math.min(1.0, d0 / d2));
  return orificeK0(b, edge: edge, e: math.max(0.0, dim) / d0, psi: psi, beta2: b2) / math.pow(b, 4);
}

/// Orifis geometrisinin bağıntı sınırları dışında kalma nedeni; sorun yoksa null.
///
/// `bore`: 0 < d₀ < d değil · `down`: delik mansap çapından büyük · `dim`: kenar ölçüsü ≤ 0 ·
/// `mouth`: yuvarlatma/pah boru çapını aşıyor · `angle`: pah açısı 0–90° dışında ·
/// `deep`: pah derinliği delik çapından büyük · `long`: t > 1.4·d₀ (delik sürtünmesi hesaba girmez).
String? orificeIssue(double d0, double d,
    {String edge = OrificeEdge.sharp, double dim = 0, double psi = 45, double d2 = 0}) {
  if (!(d0 > 0 && d0 < d)) return 'bore';
  if (d2 > 0 && d0 > d2 * (1 + 1e-9)) return 'down';
  if (edge == OrificeEdge.sharp) return null;
  if (!(dim > 0)) return 'dim';
  if (edge == OrificeEdge.bevel && !(psi > 0 && psi < 90)) return 'angle';
  final mouth = switch (edge) {
    OrificeEdge.round => 2 * dim,
    OrificeEdge.bevel => 2 * dim * math.tan(psi * math.pi / 180),
    _ => 0.0,
  };
  if (d0 + mouth > d * (1 + 1e-9)) return 'mouth';
  if (edge == OrificeEdge.bevel && dim > d0 * (1 + 1e-9)) return 'deep';
  if (edge == OrificeEdge.thick && dim > orificeThickMax * d0 * (1 + 1e-9)) return 'long';
  return null;
}
