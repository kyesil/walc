/// Yerleşik örnek pompa kütüphanesi (lane P) — saf Dart.
///
/// Kaynak tablolar (depoda yok):
/// - `04-tablolar/ornek-pompa-egrileri.csv` eğri 1–4 (`görülen`),
/// - `04-tablolar/tamamlama/ornek-pompa-egrileri-ek.csv` eğri 5–10 (`türetilen`,
///   benzeşimle; eşdeğer noktada verim sabit; NPSHr yok),
/// - `06-videolar/video-05-genel-bakis-pompalar.md` soğutulmuş su pompası eğrisi (`görülen`).
///
/// Değerler tablolardaki özgün birimlerde yazılır ve yükleme sırasında SI'ya
/// çevrilir (izlenebilirlik için). Kapama satırındaki NPSHr = 0 değerleri
/// "veri yok" yer tutucusudur ve atlanır. Hiçbir ticari ad kullanılmaz.
library;

import 'pump_core.dart';

const double _gpm = 3.785411784e-3 / 60; // US gpm → m³/s
const double _ft = 0.3048; // ft → m
const double _inch = 0.0254; // in → m
const double _m3min = 1 / 60; // m³/min → m³/s
const double _lmin = 1e-3 / 60; // L/min → m³/s
const double _ft3s = 0.028316846592; // ft³/s → m³/s

class _Raw {
  const _Raw(this.id, this.tr, this.en,
      {required this.series,
      required this.rpm,
      required this.dia,
      required this.qf,
      required this.hf,
      required this.pts,
      this.hz,
      this.nMin,
      this.nMax,
      this.dMin,
      this.dMax,
      this.source = ''});
  final String id, tr, en, series, source;
  final double rpm, dia, qf, hf; // dia [m]
  final double? hz, nMin, nMax, dMin, dMax; // d* [m]
  // [Q, H, verim %, NPSHr] özgün birimlerde; NPSHr < 0 = yok
  final List<List<double>> pts;
}

const _raw = <_Raw>[
  _Raw('ex1', 'Örnek pompa 1 — 960 rpm, Ø250 mm', 'Sample pump 1 — 960 rpm, Ø250 mm',
      series: 'Örnek eğriler', rpm: 960, dia: 0.250, qf: _m3min, hf: 1,
      source: 'ornek-pompa-egrileri.csv #1 (görülen; test akışkanı 1632 kg/m³)',
      pts: [
        [0, 8.885, 0, 0.245],
        [0.1, 8.762, 65, 0.245],
        [0.2, 8.272, 75, 0.306],
        [0.3, 7.353, 78, 0.460],
        [0.4, 5.515, 70, 0.797],
        [0.5, 2.757, 50, 1.225],
      ]),
  _Raw('ex2', 'Örnek pompa 2 — 3450 rpm, Ø6.5 in', 'Sample pump 2 — 3450 rpm, Ø6.5 in',
      series: 'Örnek eğriler', rpm: 3450, dia: 6.5 * _inch, qf: _gpm, hf: _ft, hz: 60,
      source: 'ornek-pompa-egrileri.csv #2 (görülen)',
      pts: [
        [0, 199.359, 0, -1],
        [55.44, 197.436, 40, 3.9],
        [80.21, 193.590, 50, 4.2],
        [97.12, 191.026, 55, 4.9],
        [122.28, 183.974, 60, 6.0],
        [139.19, 176.923, 62, 7.7],
        [172.61, 159.615, 62, 9.9],
        [187.55, 146.795, 60, 12.5],
        [207.60, 127.564, 55, 16.2],
      ]),
  _Raw('ex3', 'Örnek pompa 3 — 1700 rpm, büyük debi', 'Sample pump 3 — 1700 rpm, large flow',
      series: 'Örnek eğriler', rpm: 1700, dia: 0, qf: _ft3s, hf: _ft,
      source: 'ornek-pompa-egrileri.csv #3 (görülen)',
      pts: [
        [0, 150, 0, 0.67],
        [50, 146, 66, 0.67],
        [100, 138, 70, 1.9],
        [150, 125, 75, 6.0],
        [200, 100, 72, 14.8],
        [250, 60, 65, 28.0],
      ]),
  _Raw('es4', 'Uç emişli 4×3-8 — 1000 rpm, Ø8.2 in', 'End suction 4×3-8 — 1000 rpm, Ø8.2 in',
      series: 'Uç emişli (genel)', rpm: 1000, dia: 8.2 * _inch, qf: _gpm, hf: _ft,
      nMin: 750, nMax: 1475, dMin: 6.0 * _inch, dMax: 8.375 * _inch,
      source: 'ornek-pompa-egrileri.csv #4 (görülen; devir 750–1475 rpm, çark 6.000–8.375 in)',
      pts: [
        [0, 25.235, 0, -1],
        [116.99, 24.000, 56.89, 1.383],
        [138.61, 23.512, 62.20, 1.383],
        [167.62, 22.760, 68.04, 1.484],
        [203.01, 21.602, 72.34, 1.534],
        [235.94, 20.342, 74.32, 1.633],
        [270.35, 18.936, 74.02, 1.880],
        [303.28, 17.473, 71.71, 2.177],
        [337.69, 15.771, 67.24, 2.533],
      ]),
  _Raw('esA50', 'Uç emişli A — 50 Hz, 975 rpm, Ø8.2 in', 'End suction A — 50 Hz, 975 rpm, Ø8.2 in',
      series: 'Uç emişli 50 Hz', rpm: 975, dia: 8.2 * _inch, qf: _gpm, hf: _ft, hz: 50,
      source: 'ornek-pompa-egrileri-ek.csv #5 (türetilen, benzeşim)',
      pts: [
        [0, 23.989, 0, -1],
        [114.065, 22.815, 56.89, -1],
        [135.145, 22.351, 62.20, -1],
        [163.430, 21.636, 68.04, -1],
        [197.935, 20.535, 72.34, -1],
        [230.042, 19.338, 74.32, -1],
        [263.591, 18.001, 74.02, -1],
        [295.698, 16.610, 71.71, -1],
        [329.248, 14.992, 67.24, -1],
      ]),
  _Raw('esA60', 'Uç emişli A — 60 Hz, 1170 rpm, Ø8.2 in', 'End suction A — 60 Hz, 1170 rpm, Ø8.2 in',
      series: 'Uç emişli 60 Hz', rpm: 1170, dia: 8.2 * _inch, qf: _gpm, hf: _ft, hz: 60,
      source: 'ornek-pompa-egrileri-ek.csv #6 (türetilen, benzeşim)',
      pts: [
        [0, 34.544, 0, -1],
        [136.878, 32.854, 56.89, -1],
        [162.174, 32.186, 62.20, -1],
        [196.115, 31.156, 68.04, -1],
        [237.522, 29.571, 72.34, -1],
        [276.050, 27.846, 74.32, -1],
        [316.310, 25.921, 74.02, -1],
        [354.838, 23.919, 71.71, -1],
        [395.097, 21.589, 67.24, -1],
      ]),
  _Raw('esB50', 'Uç emişli B — 50 Hz, 1450 rpm, Ø8.2 in', 'End suction B — 50 Hz, 1450 rpm, Ø8.2 in',
      series: 'Uç emişli 50 Hz', rpm: 1450, dia: 8.2 * _inch, qf: _gpm, hf: _ft, hz: 50,
      source: 'ornek-pompa-egrileri-ek.csv #7 (türetilen, benzeşim)',
      pts: [
        [0, 53.057, 0, -1],
        [169.636, 50.460, 56.89, -1],
        [200.985, 49.434, 62.20, -1],
        [243.049, 47.853, 68.04, -1],
        [294.365, 45.418, 72.34, -1],
        [342.113, 42.769, 74.32, -1],
        [392.008, 39.813, 74.02, -1],
        [439.756, 36.737, 71.71, -1],
        [489.651, 33.159, 67.24, -1],
      ]),
  _Raw('esB60', 'Uç emişli B — 60 Hz, 1740 rpm, Ø8.2 in', 'End suction B — 60 Hz, 1740 rpm, Ø8.2 in',
      series: 'Uç emişli 60 Hz', rpm: 1740, dia: 8.2 * _inch, qf: _gpm, hf: _ft, hz: 60,
      source: 'ornek-pompa-egrileri-ek.csv #8 (türetilen, benzeşim)',
      pts: [
        [0, 76.401, 0, -1],
        [203.563, 72.662, 56.89, -1],
        [241.181, 71.185, 62.20, -1],
        [291.659, 68.908, 68.04, -1],
        [353.237, 65.402, 72.34, -1],
        [410.536, 61.587, 74.32, -1],
        [470.409, 57.331, 74.02, -1],
        [527.707, 52.901, 71.71, -1],
        [587.581, 47.748, 67.24, -1],
      ]),
  _Raw('esC50', 'Uç emişli C — 50 Hz, 2900 rpm, Ø6.5 in', 'End suction C — 50 Hz, 2900 rpm, Ø6.5 in',
      series: 'Uç emişli 50 Hz', rpm: 2900, dia: 6.5 * _inch, qf: _gpm, hf: _ft, hz: 50,
      source: 'ornek-pompa-egrileri-ek.csv #9 (türetilen, benzeşim)',
      pts: [
        [0, 140.862, 0, -1],
        [46.602, 139.503, 40, -1],
        [67.423, 136.786, 50, -1],
        [81.637, 134.974, 55, -1],
        [102.786, 129.991, 60, -1],
        [117.000, 125.009, 62, -1],
        [145.092, 112.780, 62, -1],
        [157.651, 103.722, 60, -1],
        [174.504, 90.133, 55, -1],
      ]),
  _Raw('esC60', 'Uç emişli C — 60 Hz, 3480 rpm, Ø6.5 in', 'End suction C — 60 Hz, 3480 rpm, Ø6.5 in',
      series: 'Uç emişli 60 Hz', rpm: 3480, dia: 6.5 * _inch, qf: _gpm, hf: _ft, hz: 60,
      source: 'ornek-pompa-egrileri-ek.csv #10 (türetilen, benzeşim)',
      pts: [
        [0, 202.841, 0, -1],
        [55.922, 200.885, 40, -1],
        [80.907, 196.971, 50, -1],
        [97.965, 194.363, 55, -1],
        [123.343, 187.187, 60, -1],
        [140.400, 180.013, 62, -1],
        [174.111, 162.403, 62, -1],
        [189.181, 149.359, 60, -1],
        [209.405, 129.792, 55, -1],
      ]),
  _Raw('cw2450', 'Soğutulmuş su pompası — 2450 rpm, Ø233 mm',
      'Chilled water pump — 2450 rpm, Ø233 mm',
      series: 'Uç emişli 50 Hz', rpm: 2450, dia: 0.233, qf: _lmin, hf: 1, hz: 50,
      nMin: 1500, nMax: 2950, dMin: 0.1524, dMax: 0.254,
      source: 'video-05 (görülen; devir 1500–2950 rpm, çark 152.4–254 mm)',
      pts: [
        [0, 55.028, 0, -1],
        [800.36, 53.460, 60.28, 1.501],
        [993.33, 51.921, 65.68, 1.522],
        [1142.01, 50.406, 68.84, 1.673],
        [1338.15, 48.258, 71.62, 1.934],
        [1562.75, 45.028, 72.58, 2.347],
        [1844.30, 40.450, 71.61, 3.086],
        [2034.11, 37.169, 69.06, 3.672],
        [2230.24, 33.090, 66.08, 4.324],
      ]),
];

LibraryPump _build(_Raw r) => LibraryPump(
      id: r.id,
      nameTr: r.tr,
      nameEn: r.en,
      series: r.series,
      hz: r.hz,
      minSpeedRpm: r.nMin,
      maxSpeedRpm: r.nMax,
      minDiameterM: r.dMin,
      maxDiameterM: r.dMax,
      source: r.source,
      curve: PumpCurve(
        [
          for (final p in r.pts)
            PumpPoint(p[0] * r.qf, p[1] * r.hf,
                eta: p[2] / 100, npshr: p[3] < 0 ? null : p[3] * r.hf)
        ],
        speedRpm: r.rpm,
        diameterM: r.dia,
      ),
    );

/// Yerleşik örnek pompalar (SI). Hiçbiri gerçek bir üreticiye ait değildir.
final List<LibraryPump> builtinPumps = List.unmodifiable(_raw.map(_build));

/// Kimliğe göre yerleşik pompa (yoksa null).
LibraryPump? builtinPumpById(String id) {
  for (final p in builtinPumps) {
    if (p.id == id) return p;
  }
  return null;
}
