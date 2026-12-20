/// Isıl genleşme hesapları (F10-11) — saf Dart, SI birimleri.
///
/// Kanal ve tank modülleri ortak kullanır. Sıcaklık farkları K (= °C farkı),
/// uzunluklar m, hacimler m³, katsayılar 1/K.
library;

/// Su yoğunluğu, Kell (1975) bağıntısı (F09, `genel-bilgi`), 0…150 °C.
///
/// [tempC] °C → kg/m³. Aralık dışı sıcaklıklar sınıra kırpılır.
double waterDensityKell(double tempC) {
  final t = tempC.clamp(0.0, 150.0);
  final num = 999.83952 +
      16.945176 * t -
      7.9870401e-3 * t * t -
      46.170461e-6 * t * t * t +
      105.56302e-9 * t * t * t * t -
      280.54253e-12 * t * t * t * t * t;
  return num / (1 + 16.879850e-3 * t);
}

/// Doğrusal ısıl uzama ΔL = α·L·ΔT (F10-11).
///
/// [alpha] 1/K, [length] m, [deltaT] K → m.
double linearExpansion(double alpha, double length, double deltaT) =>
    alpha * length * deltaT;

/// Katı cismin (ör. tank kabuğunun iç hacmi) hacimsel genleşmesi
/// ΔV ≈ 3α·V·ΔT (F10-11, izotrop malzeme yaklaşımı).
///
/// [alpha] 1/K (doğrusal), [volume] m³, [deltaT] K → m³.
double solidVolumeExpansion(double alpha, double volume, double deltaT) =>
    3 * alpha * volume * deltaT;

/// Sıvının sabit hacimsel genleşme katsayısıyla genleşmesi ΔV = β·V·ΔT
/// (`genel-bilgi`). [beta] 1/K, [volume] m³, [deltaT] K → m³.
double liquidVolumeExpansion(double beta, double volume, double deltaT) =>
    beta * volume * deltaT;

/// Suyun T1 → T2 ısınmasında hacim artışı, kütle korunumundan
/// ΔV = V1·(ρ(T1)/ρ(T2) − 1), ρ: Kell (F09; `genel-bilgi`).
///
/// [volume] m³ (T1'deki hacim), sıcaklıklar °C → m³ (soğumada negatif).
double waterVolumeExpansion(double volume, double t1C, double t2C) =>
    volume * (waterDensityKell(t1C) / waterDensityKell(t2C) - 1);

/// Tank içindeki sıvının ısınmasında taşan / genleşme kabına gereken net hacim:
/// sıvı genleşmesi − tank iç hacminin genleşmesi (3α·V_tank·ΔT) (F10-11 + `genel-bilgi`).
///
/// [liquidExpansion] m³ (ör. [waterVolumeExpansion]), [alphaShell] 1/K,
/// [tankVolume] m³, [deltaT] K → m³ (negatifse taşma yok).
double netExpansionVolume({
  required double liquidExpansion,
  required double alphaShell,
  required double tankVolume,
  required double deltaT,
}) =>
    liquidExpansion - solidVolumeExpansion(alphaShell, tankVolume, deltaT);
