/// Kanal modülü sabit verileri: Manning n listesi (manning-katsayilari.csv + -ek.csv,
/// F10 tablo 12-2). Saf Dart.
library;

/// Manning n kaydı. [n] tipik (normal) değer, [nMin]…[nMax] önerilen aralık (s/m^(1/3)).
class ManningMaterial {
  const ManningMaterial(this.id, this.tr, this.en, this.n,
      {double? nMin, double? nMax, required this.group})
      : nMin = nMin ?? n,
        nMax = nMax ?? n;

  final String id, tr, en;
  final double n, nMin, nMax;

  /// 'pipe' kapalı boru/yüzey, 'lined' kaplamalı kanal, 'earth' toprak/çakıl kanal,
  /// 'natural' doğal akarsu/taşkın ovası.
  final String group;
}

/// Manning n listesi. Kaynaklar: ürün ekranında görülen iki kayıt (çelik 0.012, alüminyum 0.011),
/// tablo 12-2 tipik değerleri (`genel-bilgi`, ders kitapları) ve -ek.csv (hidrolik referans
/// tablosu normal değerleri ve aralıkları, `genel-bilgi`).
const List<ManningMaterial> manningMaterials = [
  // --- borular / düz yüzeyler
  ManningMaterial('pvc', 'PVC / PE (pürüzsüz plastik)', 'PVC / PE (smooth plastic)', 0.010,
      nMin: 0.009, nMax: 0.011, group: 'pipe'),
  ManningMaterial('glass', 'Cam', 'Glass', 0.010, nMin: 0.009, nMax: 0.011, group: 'pipe'),
  ManningMaterial('aluminium', 'Alüminyum', 'Aluminium', 0.011, group: 'pipe'),
  ManningMaterial('steel', 'Çelik', 'Steel', 0.012, group: 'pipe'),
  ManningMaterial('castIron', 'Dökme demir (kaplamalı)', 'Cast iron (coated)', 0.013,
      nMin: 0.012, nMax: 0.014, group: 'pipe'),
  ManningMaterial('concretePipe', 'Beton boru', 'Concrete pipe', 0.013,
      nMin: 0.012, nMax: 0.014, group: 'pipe'),
  ManningMaterial('clay', 'Pişmiş kil (vitrifiye) boru', 'Vitrified clay pipe', 0.013,
      group: 'pipe'),
  ManningMaterial('corrugatedPipe', 'Oluklu metal boru', 'Corrugated metal pipe', 0.024,
      nMin: 0.022, nMax: 0.026, group: 'pipe'),
  // --- kaplamalı kanallar
  ManningMaterial('trowelConcrete', 'Çelik mala perdahlı beton', 'Trowel-finished concrete',
      0.013,
      nMin: 0.011, nMax: 0.015, group: 'lined'),
  ManningMaterial('floatConcrete', 'Ahşap mala perdahlı beton', 'Float-finished concrete',
      0.015,
      nMin: 0.013, nMax: 0.016, group: 'lined'),
  ManningMaterial('unfinishedConcrete', 'Perdahsız beton', 'Unfinished concrete', 0.017,
      nMin: 0.014, nMax: 0.020, group: 'lined'),
  ManningMaterial('shotcreteUniform', 'Düzgün yüzeyde püskürtme beton',
      'Shotcrete, uniform surface', 0.019,
      nMin: 0.016, nMax: 0.023, group: 'lined'),
  ManningMaterial('shotcreteUneven', 'Dalgalı yüzeyde püskürtme beton',
      'Shotcrete, uneven surface', 0.022,
      nMin: 0.018, nMax: 0.025, group: 'lined'),
  ManningMaterial('concreteStone', 'Beton taban, harçlı kesme taş yanlar',
      'Concrete bottom, dressed mortared stone sides', 0.017,
      nMin: 0.015, nMax: 0.020, group: 'lined'),
  ManningMaterial('concreteRubble', 'Beton taban, harçlı moloz taş yanlar',
      'Concrete bottom, mortared rubble sides', 0.025,
      nMin: 0.020, nMax: 0.030, group: 'lined'),
  ManningMaterial('gravelConcrete', 'Çakıl taban, beton yanlar',
      'Gravel bottom, concrete sides', 0.020,
      nMin: 0.017, nMax: 0.025, group: 'lined'),
  ManningMaterial('gravelRiprap', 'Çakıl taban, iri taş tahkimatlı yanlar',
      'Gravel bottom, riprap sides', 0.033,
      nMin: 0.023, nMax: 0.036, group: 'lined'),
  ManningMaterial('glazedBrick', 'Sırlı tuğla kaplama', 'Glazed brick lining', 0.013,
      nMin: 0.011, nMax: 0.015, group: 'lined'),
  ManningMaterial('brick', 'Çimento harçlı tuğla kaplama', 'Brick lining, cement mortar',
      0.015,
      nMin: 0.012, nMax: 0.018, group: 'lined'),
  ManningMaterial('corrugatedLining', 'Oluklu metal kaplama', 'Corrugated metal lining', 0.025,
      nMin: 0.021, nMax: 0.030, group: 'lined'),
  ManningMaterial('asphaltSmooth', 'Düzgün asfalt kaplama', 'Smooth asphalt lining', 0.013,
      group: 'lined'),
  ManningMaterial('asphaltRough', 'Pürüzlü asfalt kaplama', 'Rough asphalt lining', 0.016,
      group: 'lined'),
  // --- toprak / çakıl kanallar
  ManningMaterial('earthNew', 'Yeni, temiz ve düz toprak kanal',
      'Earth channel, new, clean, straight', 0.018,
      nMin: 0.016, nMax: 0.020, group: 'earth'),
  ManningMaterial('earthWeathered', 'Yıpranmış, temiz ve düz toprak kanal',
      'Earth channel, weathered, clean, straight', 0.022,
      nMin: 0.018, nMax: 0.025, group: 'earth'),
  ManningMaterial('gravelChannel', 'Temiz ve düzgün çakıl kanal',
      'Clean uniform gravel channel', 0.025,
      nMin: 0.022, nMax: 0.030, group: 'earth'),
  ManningMaterial('earthGrass', 'Kısa çimli, seyrek otlu toprak kanal',
      'Earth channel, short grass, few weeds', 0.027,
      nMin: 0.022, nMax: 0.033, group: 'earth'),
  ManningMaterial('earthWinding', 'Bitkisiz, kıvrımlı toprak kanal',
      'Winding earth channel, no vegetation', 0.025,
      nMin: 0.023, nMax: 0.030, group: 'earth'),
  ManningMaterial('earthWindingGrass', 'Çimli ve otlu, kıvrımlı toprak kanal',
      'Winding earth channel, grass and weeds', 0.030,
      nMin: 0.025, nMax: 0.033, group: 'earth'),
  // --- doğal akarsular
  ManningMaterial('streamClean', 'Temiz ve düz doğal akarsu', 'Clean straight natural stream',
      0.030,
      nMin: 0.025, nMax: 0.033, group: 'natural'),
  ManningMaterial('streamPools', 'Temiz, kıvrımlı, göllenmeli akarsu',
      'Clean winding stream with pools', 0.040,
      nMin: 0.033, nMax: 0.045, group: 'natural'),
  ManningMaterial('mountainGravel', 'Çakıl ve iri çakıl tabanlı dağ akarsuyu',
      'Mountain stream, gravel and cobbles', 0.040,
      nMin: 0.030, nMax: 0.050, group: 'natural'),
  ManningMaterial('mountainBoulders', 'İri çakıl ve kaya bloklu dağ akarsuyu',
      'Mountain stream, cobbles and boulders', 0.050,
      nMin: 0.040, nMax: 0.070, group: 'natural'),
  ManningMaterial('floodplain', 'Kısa çimli taşkın ovası merası',
      'Floodplain pasture, short grass', 0.030,
      nMin: 0.025, nMax: 0.035, group: 'natural'),
];

/// Kimlikle Manning kaydı (yoksa null).
ManningMaterial? manningById(String id) {
  for (final m in manningMaterials) {
    if (m.id == id) return m;
  }
  return null;
}
