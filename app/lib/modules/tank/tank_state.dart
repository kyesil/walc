/// Tank modülü proje yükü (`p.ext['tank']`) ve hesap akışı — saf Dart, SI.
library;

import 'tank_core.dart';
import 'thermal_core.dart';

double _d(Object? v, double def) => v is num && v.isFinite ? v.toDouble() : def;
String _s(Object? v, String def) => v is String && v.isNotEmpty ? v : def;

/// Şekil kimlikleri ↔ [TankShape].
const Map<String, TankShape> tankShapeIds = {
  'rect': TankShape.rectangular,
  'vcyl': TankShape.verticalCylinder,
  'hcyl': TankShape.horizontalCylinder,
  'sphere': TankShape.sphere,
  'frustum': TankShape.frustum,
  'cone': TankShape.cone,
  'hopper': TankShape.hopper,
  'pyramid': TankShape.pyramid,
};

class TankState {
  TankState({
    this.tab = 'volume',
    this.shape = 'vcyl',
    this.l = 2,
    this.w = 1.5,
    this.h = 2,
    this.d = 1.5,
    this.d2 = 0.4,
    this.l2 = 0.4,
    this.w2 = 0.4,
    this.level = 1.5,
    this.wall = 0.005,
    this.roof = true,
    this.matId = 'steel',
    this.rhoM = 7850,
    this.liqId = 'water',
    this.rhoL = 998,
    this.mode = 'drain',
    this.outShape = 'circ',
    this.outSize = 0.05,
    this.outType = 'square',
    this.cd = 0.80,
    this.h2 = 0,
    this.inflow = 0,
    this.pipeDrop = 0,
    this.pipeLen = 0,
    this.t1 = 10,
    this.t2 = 60,
    this.alpha = 12e-6,
    this.beta = 7e-4,
  });

  /// volume | drain | thermal
  String tab;

  /// [tankShapeIds] anahtarı.
  String shape;

  /// Ölçüler, m: uzunluk/üst uzunluk, genişlik/üst genişlik, yükseklik, çap/üst çap, alt çap, alt ölçüler.
  double l, w, h, d, d2, l2, w2;

  /// Sıvı seviyesi (tank tabanından), m.
  double level;

  /// Cidar kalınlığı m, üst kapalı mı.
  double wall;
  bool roof;
  String matId;
  double rhoM;
  String liqId;
  double rhoL;

  /// drain | fill
  String mode;

  /// circ | sq
  String outShape;
  double outSize;
  String outType;
  double cd;

  /// Son seviye (boşaltmada alt, doldurmada üst), m.
  double h2;

  /// Giriş debisi m³/s, çıkış borusu düşüsü m, yatay boru boyu m.
  double inflow, pipeDrop, pipeLen;

  /// Sıcaklıklar °C, α 1/K (kabuk), β 1/K (su dışı sıvı).
  double t1, t2, alpha, beta;

  Map<String, String> units = {};

  TankShape get tankShape => tankShapeIds[shape] ?? TankShape.verticalCylinder;

  TankGeometry get geometry => TankGeometry(
        tankShape,
        length: switch (tankShape) {
          TankShape.horizontalCylinder => l,
          TankShape.rectangular || TankShape.hopper || TankShape.pyramid => l,
          _ => 0,
        },
        width: w,
        height: h,
        diameter: d,
        bottomDiameter: d2,
        bottomLength: l2,
        bottomWidth: w2,
      );

  Map<String, dynamic> toJson() => {
        'v': 1,
        'tab': tab,
        'shape': shape,
        'l': l,
        'w': w,
        'h': h,
        'd': d,
        'd2': d2,
        'l2': l2,
        'w2': w2,
        'level': level,
        'wall': wall,
        'roof': roof,
        'mat': matId,
        'rhoM': rhoM,
        'liq': liqId,
        'rhoL': rhoL,
        'mode': mode,
        'outShape': outShape,
        'outSize': outSize,
        'outType': outType,
        'cd': cd,
        'h2': h2,
        'inflow': inflow,
        'pipeDrop': pipeDrop,
        'pipeLen': pipeLen,
        't1': t1,
        't2': t2,
        'alpha': alpha,
        'beta': beta,
        'units': units,
      };

  static TankState fromJson(Object? raw) {
    final j = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final d = TankState();
    final s = TankState(
      tab: _s(j['tab'], d.tab),
      shape: _s(j['shape'], d.shape),
      l: _d(j['l'], d.l),
      w: _d(j['w'], d.w),
      h: _d(j['h'], d.h),
      d: _d(j['d'], d.d),
      d2: _d(j['d2'], d.d2),
      l2: _d(j['l2'], d.l2),
      w2: _d(j['w2'], d.w2),
      level: _d(j['level'], d.level),
      wall: _d(j['wall'], d.wall),
      roof: j['roof'] is bool ? j['roof'] as bool : d.roof,
      matId: _s(j['mat'], d.matId),
      rhoM: _d(j['rhoM'], d.rhoM),
      liqId: _s(j['liq'], d.liqId),
      rhoL: _d(j['rhoL'], d.rhoL),
      mode: _s(j['mode'], d.mode),
      outShape: _s(j['outShape'], d.outShape),
      outSize: _d(j['outSize'], d.outSize),
      outType: _s(j['outType'], d.outType),
      cd: _d(j['cd'], d.cd),
      h2: _d(j['h2'], d.h2),
      inflow: _d(j['inflow'], d.inflow),
      pipeDrop: _d(j['pipeDrop'], d.pipeDrop),
      pipeLen: _d(j['pipeLen'], d.pipeLen),
      t1: _d(j['t1'], d.t1),
      t2: _d(j['t2'], d.t2),
      alpha: _d(j['alpha'], d.alpha),
      beta: _d(j['beta'], d.beta),
    );
    if (!tankShapeIds.containsKey(s.shape)) s.shape = d.shape;
    if (!const ['volume', 'drain', 'thermal'].contains(s.tab)) s.tab = d.tab;
    final u = j['units'];
    if (u is Map) {
      s.units = {for (final e in u.entries) if (e.value is String) '${e.key}': e.value as String};
    }
    return s;
  }

  /// Seviye tankın yüksekliğine kırpılmış.
  double get levelClamped => level.clamp(0.0, geometry.totalHeight);

  DrainSpec get drainSpec => DrainSpec(
        tank: geometry,
        outletShape: outShape == 'sq' ? OutletShape.square : OutletShape.circular,
        outletSize: outSize,
        cd: cd,
        startLevel: levelClamped,
        endLevel: h2,
        inflow: inflow,
        pipeDrop: pipeDrop,
        pipeLength: pipeLen,
      );

  /// Sıvı su mu (Kell ile genleşme)?
  bool get isWater => liqId == 'water';
}

/// Hacim sonucu (geçersiz ölçüde null).
TankVolumeResult? tankVolumeOf(TankState s) {
  final g = s.geometry;
  if (!g.isValid) return null;
  return tankVolume(g,
      level: s.levelClamped,
      wallThickness: s.wall,
      materialDensity: s.rhoM,
      liquidDensity: s.rhoL,
      roof: s.roof);
}

/// Boşalma / doldurma girdi sorunları.
enum TankIssue { invalidTank, invalidOutlet, badLevels, levelAboveTop }

/// Boşalma/doldurma çözümü; sorun varsa yalnız [issue] dolu.
({DrainResult? result, TankIssue? issue}) tankDrainOf(TankState s) {
  final g = s.geometry;
  if (!g.isValid) return (result: null, issue: TankIssue.invalidTank);
  final top = g.totalHeight;
  if (s.level > top * (1 + 1e-9)) return (result: null, issue: TankIssue.levelAboveTop);
  final spec = s.drainSpec;
  if (s.mode == 'fill') {
    if (!(s.h2 > s.levelClamped) || s.h2 > top * (1 + 1e-9) || !(s.inflow > 0)) {
      return (result: null, issue: TankIssue.badLevels);
    }
    if (s.outSize < 0) return (result: null, issue: TankIssue.invalidOutlet);
    return (result: fillTime(spec), issue: null);
  }
  if (!(s.outSize > 0) || !(s.cd > 0) || s.cd > 1) {
    return (result: null, issue: TankIssue.invalidOutlet);
  }
  if (!(s.levelClamped > 0) || s.h2 < 0 || s.h2 >= s.levelClamped) {
    return (result: null, issue: TankIssue.badLevels);
  }
  return (result: drainTime(spec), issue: null);
}

/// Isıl genleşme sonucu (KT-019, KT-026).
class ThermalResult {
  const ThermalResult({
    required this.liquidExpansion,
    required this.shellGrowth,
    required this.net,
    required this.freeSpace,
    required this.heightGrowth,
    required this.sizeGrowth,
    required this.rho1,
    required this.rho2,
  });

  /// Sıvı hacim artışı, m³.
  final double liquidExpansion;

  /// Tank iç hacim artışı (3αVΔT), m³.
  final double shellGrowth;

  /// Net taşma / genleşme kabı ihtiyacı, m³.
  final double net;

  /// Sıvı üstündeki boş hacim, m³.
  final double freeSpace;

  /// Tank yüksekliğinin ve ana yatay ölçünün (çap / uzunluk) doğrusal uzaması, m.
  final double heightGrowth, sizeGrowth;

  /// Suda Kell yoğunlukları (T1, T2), kg/m³ (su değilse NaN).
  final double rho1, rho2;

  bool get overflows => net > freeSpace;
}

ThermalResult? tankThermalOf(TankState s) {
  final g = s.geometry;
  if (!g.isValid) return null;
  final dT = s.t2 - s.t1;
  final v = g.volumeAt(s.levelClamped);
  final cap = g.capacity;
  final liq = s.isWater
      ? waterVolumeExpansion(v, s.t1, s.t2)
      : liquidVolumeExpansion(s.beta, v, dT);
  final shell = solidVolumeExpansion(s.alpha, cap, dT);
  final mainSize = switch (g.shape) {
    TankShape.rectangular || TankShape.hopper || TankShape.pyramid || TankShape.horizontalCylinder => g.length,
    _ => g.diameter,
  };
  return ThermalResult(
    liquidExpansion: liq,
    shellGrowth: shell,
    net: liq - shell,
    freeSpace: cap - v,
    heightGrowth: linearExpansion(s.alpha, g.totalHeight, dT),
    sizeGrowth: linearExpansion(s.alpha, mainSize, dT),
    rho1: s.isWater ? waterDensityKell(s.t1) : double.nan,
    rho2: s.isWater ? waterDensityKell(s.t2) : double.nan,
  );
}
