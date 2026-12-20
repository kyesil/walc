/// Tank modülü sabit verileri: çıkış tipleri (tank-cikis-tipleri.csv) ve malzemeler
/// (tank-malzemeleri.csv + -ek.csv, tablo 12-7). Saf Dart.
library;

/// Çıkış ağzı tipi ve boşaltma katsayısı C_d (KT-029, `görülen`).
class OutletType {
  const OutletType(this.id, this.tr, this.en, this.cd);
  final String id, tr, en;
  final double cd;
}

/// Dört çıkış tipi: yuvarlatılmış 0.98, kare kenar 0.80, keskin kenar 0.61, Borda 0.51.
const List<OutletType> outletTypes = [
  OutletType('rounded', 'Yuvarlatılmış kenar', 'Rounded edge', 0.98),
  OutletType('square', 'Dik (kare) kenar', 'Square edge', 0.80),
  OutletType('sharp', 'Keskin kenar', 'Sharp edge', 0.61),
  OutletType('borda', 'Borda ağzı (içe taşan)', 'Re-entrant (projecting inside)', 0.51),
];

/// Kimlikle çıkış tipi (bilinmiyorsa kare kenar).
OutletType outletTypeById(String id) =>
    outletTypes.firstWhere((o) => o.id == id, orElse: () => outletTypes[1]);

/// Malzeme: yoğunluk kg/m³ ve doğrusal ısıl genleşme katsayısı α 1/K (KT-027, KT-038).
class ShellMaterial {
  const ShellMaterial(this.id, this.tr, this.en, this.density, this.alpha);
  final String id, tr, en;
  final double density, alpha;
}

/// Malzeme listesi. Adlar ürün listesinde `görülen`; çelik yoğunluğu 7850 `görülen`;
/// diğer yoğunluk ve α değerleri -ek.csv (`genel-bilgi`). Alüminyum (ürünün uzama ekranında
/// adı `görülen`), PE ve CTP tipik değerlerle eklendi (`genel-bilgi`).
const List<ShellMaterial> shellMaterials = [
  ShellMaterial('steel', 'Çelik', 'Steel', 7850, 12.0e-6),
  ShellMaterial('stainless', 'Paslanmaz çelik', 'Stainless steel', 7900, 15.4e-6),
  ShellMaterial('castIron', 'Dökme demir', 'Cast iron', 7200, 10.0e-6),
  ShellMaterial('iron', 'Demir', 'Iron', 7874, 11.8e-6),
  ShellMaterial('copper', 'Bakır', 'Copper', 8920, 16.9e-6),
  ShellMaterial('brass', 'Pirinç', 'Brass', 8530, 19.9e-6),
  ShellMaterial('lead', 'Kurşun', 'Lead', 11340, 29.0e-6),
  ShellMaterial('aluminium', 'Alüminyum', 'Aluminium', 2700, 23.1e-6),
  ShellMaterial('concrete', 'Beton', 'Concrete', 2400, 10.0e-6),
  ShellMaterial('glass', 'Cam', 'Glass', 2500, 8.3e-6),
  ShellMaterial('pp', 'Polipropilen', 'Polypropylene', 900, 80.0e-6),
  ShellMaterial('pe', 'Polietilen (PE-HD)', 'Polyethylene (HDPE)', 950, 150.0e-6),
  ShellMaterial('grp', 'Cam elyaf takviyeli polyester (CTP)', 'Glass-reinforced plastic (GRP)',
      1800, 25.0e-6),
];

/// Kimlikle malzeme (bilinmiyorsa çelik).
ShellMaterial shellMaterialById(String id) =>
    shellMaterials.firstWhere((m) => m.id == id, orElse: () => shellMaterials.first);

/// Hızlı sıvı seçenekleri (yalnız yoğunluk; boşalma hesabı suya benzer akışkan varsayar, KT-004).
class LiquidPreset {
  const LiquidPreset(this.id, this.tr, this.en, this.density);
  final String id, tr, en;
  final double density;
}

/// Tipik sıvı yoğunlukları, kg/m³ (~20 °C, `genel-bilgi`; su 998 ürün ekranında `görülen`).
const List<LiquidPreset> liquidPresets = [
  LiquidPreset('water', 'Su', 'Water', 998),
  LiquidPreset('seawater', 'Deniz suyu', 'Seawater', 1025),
  LiquidPreset('diesel', 'Motorin', 'Diesel fuel', 840),
  LiquidPreset('fuelOil', 'Fuel oil', 'Fuel oil', 950),
  LiquidPreset('glycol30', '%30 etilen glikol', '30 % ethylene glycol', 1040),
  LiquidPreset('milk', 'Süt', 'Milk', 1030),
];
