/// Borular için veritabanından türetilen veriler: et kalınlığı, dış çap, boş ağırlık,
/// akışkan hacmi ve dolu ağırlık (boru başına ve toplam).
///
/// Malzeme/ölçü bağlantı kaydından ([NetLink.matRef], [NetLink.size]) bulunur; eski
/// kayıtlarda malzeme adı (TR/EN) ile eşleştirilir. Ölçü tablosunda birim ağırlık yoksa
/// dış/iç çap ve malzeme yoğunluğundan tahmin edilir ve "tahmini" olarak işaretlenir.
library;

import 'dart:math' as math;

import '../../data/db/db.dart';
import 'net_model.dart';

/// Veritabanında bulunan malzeme ve ölçü (ikisi de null olabilir).
typedef PipeDbMatch = ({PipeMaterial? material, PipeSize? size});

/// İki SI değeri pratikte aynı mı (birim dönüşümü yuvarlamasını yok sayar).
bool sameSi(double a, double b) => a == b || (a - b).abs() <= 1e-9 * math.max(a.abs(), b.abs());

/// Boru iç çapını yazar. Çap gerçekten değişirse katalog ölçü etiketi silinir; aksi
/// halde türetilen et kalınlığı / dış çap / birim ağırlık eski ölçüden okunurdu
/// ([resolvePipeDb] önce etikete bakar). Tek boru alanı, toplu düzenleme ve tablo
/// hücresi bunu kullanır.
void setPipeDiam(NetLink l, double v) {
  if (sameSi(l.diam, v)) return;
  l
    ..diam = v
    ..size = '';
}

/// Bağlantının veritabanı malzemesi ve ölçüsü.
PipeDbMatch resolvePipeDb(NetLink l) {
  PipeMaterial? m;
  if (l.matRef.isNotEmpty) m = Db.materialById(l.matRef);
  if (m == null && l.material.trim().isNotEmpty) {
    final name = l.material.trim();
    for (final x in Db.materials()) {
      if (x.tr == name || x.en == name || x.id == name) {
        m = x;
        break;
      }
    }
  }
  if (m == null) return (material: null, size: null);
  PipeSize? s;
  final lbl = l.size.trim();
  if (lbl.isNotEmpty) {
    for (final z in Db.sizes(m.id)) {
      if (z.label == lbl || z.nominal == lbl) {
        s = z;
        break;
      }
    }
  }
  if (s == null && l.diam > 0) {
    // ölçü etiketi yoksa: iç çapı modeldekiyle %1 içinde eşleşen ölçü
    final n = Db.nearestSize(m.id, l.diam * 1000);
    if (n != null && (n.idMm - l.diam * 1000).abs() <= 0.01 * l.diam * 1000) s = n;
  }
  return (material: m, size: s);
}

/// Malzeme yoğunluğu (kg/m³) — ağırlığı tablo vermeyen ölçüler için tahmin. Bilinmiyorsa null.
double? materialDensity(PipeMaterial m) {
  final id = m.id.toLowerCase();
  if (id.contains('chlorinated') || id.contains('cpvc')) return 1550;
  if (id.contains('pvc')) return 1400;
  if (id.contains('hdpe') || id.startsWith('pe-') || id.contains('-pe-') || id.contains('polyethylene')) return 955;
  if (id.startsWith('pp') || id.contains('polypropylene')) return 905;
  if (id.contains('alumin')) return 2700;
  if (id.contains('brass')) return 8500;
  if (id.contains('copper')) return 8940;
  if (id.contains('stainless')) return 7930;
  if (id.contains('concrete')) return 2400;
  if (id.contains('iron')) return 7200;
  if (id.contains('steel')) return 7850;
  return switch (m.group) {
    'steel' => 7850,
    'stainless' => 7930,
    'copper' => 8940,
    'iron' => 7200,
    'concrete' => 2400,
    _ => null,
  };
}

/// Bir borunun türetilmiş verileri (SI: m, kg, m³). Bilinmeyenler null.
class PipeDerived {
  final String id;
  final PipeMaterial? material;
  final PipeSize? size;

  /// Et kalınlığı ve dış çap [m].
  final double? wall, od;

  /// Boş boru birim ağırlığı [kg/m].
  final double? kgPerM;

  /// true: birim ağırlık tablodan değil, çap ve yoğunluktan tahmin.
  final bool estimated;

  /// İçteki akışkan hacmi [m³] (model iç çapı ve uzunluğu ile).
  final double volume;

  /// Boş ve dolu ağırlık [kg].
  final double? empty, filled;

  /// Akışkan kütlesi [kg].
  final double fluidMass;

  const PipeDerived(this.id, this.material, this.size, this.wall, this.od, this.kgPerM, this.estimated,
      this.volume, this.empty, this.filled, this.fluidMass);
}

/// [l] borusunun türetilmiş verileri; akışkan yoğunluğu [fluid]'den.
PipeDerived pipeDerived(NetLink l, NetFluid fluid, {PipeDbMatch? match}) {
  final mm = match ?? resolvePipeDb(l);
  final s = mm.size;
  double? wall, od, kg;
  var est = false;
  if (s != null) {
    od = s.odMm == null ? null : s.odMm! / 1000;
    wall = s.wallMm != null ? s.wallMm! / 1000 : (s.odMm != null ? (s.odMm! - s.idMm) / 2000 : null);
    kg = s.weightKgM;
    if (kg == null && s.odMm != null && mm.material != null) {
      final rho = materialDensity(mm.material!);
      if (rho != null) {
        final o = s.odMm! / 1000, i = s.idMm / 1000;
        kg = math.pi / 4 * (o * o - i * i) * rho;
        est = true;
      }
    }
  }
  final vol = math.pi / 4 * l.diam * l.diam * l.length;
  final fm = vol * fluid.rho;
  final empty = kg == null ? null : kg * l.length;
  return PipeDerived(l.id, mm.material, s, wall, od, kg, est, vol, empty, empty == null ? null : empty + fm, fm);
}

/// Ağdaki tüm borular için türetilmiş veriler ve toplamlar.
class PipeDerivedTotals {
  final List<PipeDerived> rows;
  final double length, volume, fluidMass;

  /// Ağırlığı bilinen boruların toplam boş/dolu ağırlığı [kg].
  final double empty, filled;

  /// Ağırlığı bilinmeyen boru sayısı (toplama girmez).
  final int unknownWeight;

  /// Tahmini ağırlıklı boru sayısı.
  final int estimated;

  const PipeDerivedTotals(this.rows, this.length, this.volume, this.fluidMass, this.empty, this.filled,
      this.unknownWeight, this.estimated);
}

PipeDerivedTotals pipeDerivedAll(Network net) {
  final rows = [for (final l in net.links) if (l.isPipe) pipeDerived(l, net.fluid)];
  var len = 0.0, vol = 0.0, fm = 0.0, e = 0.0, f = 0.0;
  var unk = 0, est = 0;
  for (final r in rows) {
    len += net.link(r.id)!.length;
    vol += r.volume;
    fm += r.fluidMass;
    if (r.empty == null) {
      unk++;
    } else {
      e += r.empty!;
      f += r.filled!;
      if (r.estimated) est++;
    }
  }
  return PipeDerivedTotals(rows, len, vol, fm, e, f, unk, est);
}

/// Bağlantının malzeme adı arayüz dilinde (veritabanında bulunursa), yoksa kayıttaki ad.
String materialLabel(NetLink l, bool isTr) {
  final m = resolvePipeDb(l).material;
  return m == null ? l.material : m.name(isTr);
}
