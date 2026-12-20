/// Basınç referansı: gösterge (efektif) ↔ mutlak dönüşümü, ayarlardan yönetilir.
///
/// Kural: çekirdekler basıncı **mutlak Pa** ile taşır. Ekranda / raporda gösterirken
/// [toDisplayPa], kullanıcı girişini çekirdeğe verirken [toAbsPa] kullanılır.
/// `AppSettings.gaugePressure` true → gösterge (p_g = p_a − p_atm), false → mutlak.
/// `AppSettings.atmPa` yerel atmosfer basıncıdır (varsayılan 101 325 Pa).
/// Basınç farkları (`dp`) referanstan bağımsızdır; bunlara uygulanmaz.
/// Saf Dart, SI (Pa).
library;

import 'settings.dart';

/// Mutlak basıncı ayardaki referansa çevirir, Pa: gösterge modunda `absPa − atmPa`,
/// mutlak modda değişmez.
double toDisplayPa(double absPa, AppSettings s) => s.gaugePressure ? absPa - s.atmPa : absPa;

/// Ayardaki referansta girilmiş basıncı mutlak Pa'ya çevirir: gösterge modunda
/// `displayPa + atmPa`, mutlak modda değişmez. [toDisplayPa]'nın tersi.
double toAbsPa(double displayPa, AppSettings s) => s.gaugePressure ? displayPa + s.atmPa : displayPa;

/// Referans kısaltması: gösterge `(g)`, mutlak `(a)` (her iki dilde aynı).
String pressureRefSuffix(AppSettings s) => s.gaugePressure ? '(g)' : '(a)';

/// Birim simgesine referans eki: `bar` → `bar(g)` / `bar(a)`.
/// `psi` için yerleşik `psig` / `psia` yazımı kullanılır.
String pressureUnitLabel(String symbol, AppSettings s) {
  if (symbol == 'psi') return s.gaugePressure ? 'psig' : 'psia';
  return '$symbol${pressureRefSuffix(s)}';
}

/// Referansın sözcük adı: TR `gösterge` / `mutlak`, EN `gauge` / `absolute`.
String pressureRefWord(AppSettings s, {required bool isTr}) => s.gaugePressure
    ? (isTr ? 'gösterge' : 'gauge')
    : (isTr ? 'mutlak' : 'absolute');

/// Rapor/CSV notu: ör. TR "Basınçlar gösterge değeridir (atmosfer 101,325 kPa)."
String pressureRefNote(AppSettings s, {required bool isTr}) {
  final kpa = (s.atmPa / 1000).toStringAsFixed(3);
  final atm = isTr ? kpa.replaceAll('.', ',') : kpa;
  if (s.gaugePressure) {
    return isTr
        ? 'Basınçlar gösterge (efektif) değeridir; mutlak = gösterge + $atm kPa.'
        : 'Pressures are gauge values; absolute = gauge + $atm kPa.';
  }
  return isTr
      ? 'Basınçlar mutlak değerdir (yerel atmosfer $atm kPa).'
      : 'Pressures are absolute values (local atmosphere $atm kPa).';
}
