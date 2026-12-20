/// Katalog görseli işlemleri: dört noktadan perspektif (homografi) düzeltme,
/// projede saklamak için küçültme ve sıkıştırma (PNG ya da JPEG), geri açma.
///
/// JPEG yazıcı bu dosyadadır (temel/baseline DCT, 4:4:4): motor yalnız PNG yazar
/// ve fotoğraflar PNG olarak proje sınırına sığmaz.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'pump_extras.dart';

// ---------------------------------------------------------------------------
// Homografi
// ---------------------------------------------------------------------------

/// Düzlemler arası perspektif dönüşüm (3×3, h₃₃ = 1):
/// x' = (a·x + b·y + c)/(g·x + h·y + 1), y' = (d·x + e·y + f)/(g·x + h·y + 1).
class Homography {
  const Homography._(this.m);

  /// Satır öncelikli 9 katsayı.
  final List<double> m;

  /// Dört nokta çiftinden kurar (köşeler sırayla dolaşılmalı). Kaynak ya da
  /// hedef dörtgen dışbükey değilse, çok küçükse ya da yönleri ters ise (aynalama:
  /// köşe sırası yanlış) null.
  static Homography? fromPoints(List<ui.Offset> src, List<ui.Offset> dst) {
    if (src.length != 4 || dst.length != 4 || !convexQuad(src) || !convexQuad(dst)) return null;
    if ((_turn(src) > 0) != (_turn(dst) > 0)) return null;
    final a = List.generate(8, (_) => List<double>.filled(9, 0));
    for (var i = 0; i < 4; i++) {
      final x = src[i].dx, y = src[i].dy, u = dst[i].dx, v = dst[i].dy;
      a[2 * i] = [x, y, 1, 0, 0, 0, -u * x, -u * y, u];
      a[2 * i + 1] = [0, 0, 0, x, y, 1, -v * x, -v * y, v];
    }
    for (var c = 0; c < 8; c++) {
      var p = c;
      for (var r = c + 1; r < 8; r++) {
        if (a[r][c].abs() > a[p][c].abs()) p = r;
      }
      if (a[p][c].abs() < 1e-12) return null;
      final t = a[c];
      a[c] = a[p];
      a[p] = t;
      for (var r = 0; r < 8; r++) {
        if (r == c) continue;
        final f = a[r][c] / a[c][c];
        if (f == 0) continue;
        for (var k = c; k < 9; k++) {
          a[r][k] -= f * a[c][k];
        }
      }
    }
    final m = [for (var i = 0; i < 8; i++) a[i][8] / a[i][i], 1.0];
    return m.every((v) => v.isFinite) ? Homography._(List.unmodifiable(m)) : null;
  }

  /// Nokta dönüşümü.
  ui.Offset map(ui.Offset p) {
    final w = m[6] * p.dx + m[7] * p.dy + m[8];
    return ui.Offset((m[0] * p.dx + m[1] * p.dy + m[2]) / w, (m[3] * p.dx + m[4] * p.dy + m[5]) / w);
  }

  /// `Canvas.transform` için 4×4 sütun öncelikli matris; [dx]/[dy] hedefte öteleme,
  /// [scale] hedef ölçeği.
  Float64List canvasMatrix({double dx = 0, double dy = 0, double scale = 1}) {
    double r0(int c) => scale * (m[c] + dx * m[6 + c]);
    double r1(int c) => scale * (m[3 + c] + dy * m[6 + c]);
    return Float64List.fromList([
      r0(0), r1(0), 0, m[6], //
      r0(1), r1(1), 0, m[7], //
      0, 0, 1, 0, //
      r0(2), r1(2), 0, m[8],
    ]);
  }
}

double _turn(List<ui.Offset> p) =>
    (p[1].dx - p[0].dx) * (p[2].dy - p[1].dy) - (p[1].dy - p[0].dy) * (p[2].dx - p[1].dx);

/// Sırayla dolaşılan dört nokta dışbükey ve yeterince büyük mü (her köşe üçgeni
/// aynı yönlü ve alanı > 8 px²).
bool convexQuad(List<ui.Offset> p) {
  if (p.length != 4 || p.any((o) => !o.isFinite)) return false;
  var sign = 0;
  for (var i = 0; i < 4; i++) {
    final a = p[i], b = p[(i + 1) % 4], c = p[(i + 2) % 4];
    final z = (b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx);
    if (z.abs() < 16) return false;
    final s = z > 0 ? 1 : -1;
    if (sign == 0) sign = s;
    if (s != sign) return false;
  }
  return true;
}

/// [img]'yi [h] ile düzeltir; çıktı [w]×[height] piksel, hedef düzlemin
/// (−[dx], −[dy]) noktası sol üsttedir. Boş alan beyaz.
Future<ui.Image> warpImage(ui.Image img, Homography h, int w, int height,
    {double dx = 0, double dy = 0, double scale = 1}) {
  final rec = ui.PictureRecorder();
  final area = ui.Rect.fromLTWH(0, 0, w.toDouble(), height.toDouble());
  final c = ui.Canvas(rec, area)
    ..drawRect(area, ui.Paint()..color = const ui.Color(0xFFFFFFFF))
    ..clipRect(area)
    ..transform(h.canvasMatrix(dx: dx, dy: dy, scale: scale));
  c.drawImage(img, ui.Offset.zero, ui.Paint()..filterQuality = ui.FilterQuality.medium);
  return _finish(rec, w, height);
}

Future<ui.Image> _finish(ui.PictureRecorder rec, int w, int h) async {
  final pic = rec.endRecording();
  try {
    return await pic.toImage(w, h);
  } finally {
    pic.dispose();
  }
}

// ---------------------------------------------------------------------------
// Projede saklama
// ---------------------------------------------------------------------------

/// Görseli beyaz zemin üstünde küçültüp [maxBytes] altına sıkıştırır: her boyda
/// önce PNG (çizimlerde keskin), sığmazsa JPEG. Hiçbiri sığmazsa null.
Future<({Uint8List bytes, int width, int height})?> shrinkImage(ui.Image img,
    {int maxBytes = maxPumpPictureBytes}) async {
  final longest = math.max(img.width, img.height);
  for (final side in const [1200, 900, 700, 500, 360]) {
    if (longest <= side * 0.75 && side != 360) continue; // büyütme yok, aynı boy tekrarlanmaz
    final k = math.min(1.0, side / longest);
    final w = math.max(1, (img.width * k).round()), h = math.max(1, (img.height * k).round());
    final area = ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    final rec = ui.PictureRecorder();
    ui.Canvas(rec, area)
      ..drawRect(area, ui.Paint()..color = const ui.Color(0xFFFFFFFF))
      ..drawImageRect(img, ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), area,
          ui.Paint()..filterQuality = ui.FilterQuality.medium);
    final small = await _finish(rec, w, h);
    try {
      final png = await small.toByteData(format: ui.ImageByteFormat.png);
      if (png != null && png.lengthInBytes <= maxBytes) {
        return (bytes: png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes), width: w, height: h);
      }
      final raw = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (raw == null) continue;
      final px = raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes);
      for (final q in const [80, 60]) {
        final jpg = encodeJpeg(px, w, h, quality: q);
        if (jpg.length <= maxBytes) return (bytes: jpg, width: w, height: h);
      }
    } finally {
      small.dispose();
    }
  }
  return null;
}

/// PNG/JPEG baytlarını açar; açılamazsa null.
Future<ui.Image?> decodePicture(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// JPEG (baseline, 4:4:4)
// ---------------------------------------------------------------------------

const _zigzag = [
  0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, //
  28, 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, //
  54, 47, 55, 62, 63,
];

// Standart nicemleme çizelgeleri (ITU-T T.81 Ek K), doğal sırada.
const _qLum = [
  16, 11, 10, 16, 24, 40, 51, 61, 12, 12, 14, 19, 26, 58, 60, 55, 14, 13, 16, 24, 40, 57, 69, 56, 14, 17, 22, 29, //
  51, 87, 80, 62, 18, 22, 37, 56, 68, 109, 103, 77, 24, 35, 55, 64, 81, 104, 113, 92, 49, 64, 78, 87, 103, 121, //
  120, 101, 72, 92, 95, 98, 112, 100, 103, 99,
];
const _qChr = [
  17, 18, 24, 47, 99, 99, 99, 99, 18, 21, 26, 66, 99, 99, 99, 99, 24, 26, 56, 99, 99, 99, 99, 99, 47, 66, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99,
];

// Huffman: DC çizelgesi her iki bileşen için; AC için parlaklık çizelgesi.
const _dcBits = [0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0];
const _dcVals = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
const _acBits = [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 0x7d];
const _acVals = [
  0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07, 0x22, 0x71, //
  0x14, 0x32, 0x81, 0x91, 0xa1, 0x08, 0x23, 0x42, 0xb1, 0xc1, 0x15, 0x52, 0xd1, 0xf0, 0x24, 0x33, 0x62, 0x72, //
  0x82, 0x09, 0x0a, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x34, 0x35, 0x36, 0x37, //
  0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, //
  0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x83, //
  0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, //
  0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, //
  0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, 0xe1, 0xe2, //
  0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, 0xf9, 0xfa,
];

/// sembol → (kod, uzunluk)
(List<int>, List<int>) _huff(List<int> bits, List<int> vals) {
  final code = List<int>.filled(256, 0), len = List<int>.filled(256, 0);
  var c = 0, k = 0;
  for (var l = 1; l <= 16; l++) {
    for (var i = 0; i < bits[l - 1]; i++) {
      code[vals[k]] = c++;
      len[vals[k]] = l;
      k++;
    }
    c <<= 1;
  }
  return (code, len);
}

/// RGBA pikselleri (saydamlık yok sayılır) baseline JPEG'e yazar.
/// [quality] 1–100.
Uint8List encodeJpeg(Uint8List rgba, int width, int height, {int quality = 80}) {
  if (width < 1 || height < 1 || rgba.length < width * height * 4) throw ArgumentError('encodeJpeg: bad size');
  final int q = quality.clamp(1, 100);
  final sf = q < 50 ? 5000 ~/ q : 200 - 2 * q;
  List<int> scaled(List<int> t) => [for (final v in t) ((v * sf + 50) ~/ 100).clamp(1, 255)];
  final tables = [scaled(_qLum), scaled(_qChr)];
  final out = BytesBuilder(copy: false);
  void seg(int marker, List<int> body) {
    final n = body.length + 2;
    out.add([0xff, marker, n >> 8, n & 255, ...body]);
  }

  out.add([0xff, 0xd8]);
  seg(0xe0, const [0x4a, 0x46, 0x49, 0x46, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]);
  for (var i = 0; i < 2; i++) {
    seg(0xdb, [i, for (final z in _zigzag) tables[i][z]]);
  }
  seg(0xc0, [8, height >> 8, height & 255, width >> 8, width & 255, 3, 1, 0x11, 0, 2, 0x11, 1, 3, 0x11, 1]);
  seg(0xc4, [0x00, ..._dcBits, ..._dcVals]);
  seg(0xc4, [0x10, ..._acBits, ..._acVals]);
  seg(0xda, const [3, 1, 0, 2, 0, 3, 0, 0, 63, 0]);

  final (dcC, dcL) = _huff(_dcBits, _dcVals);
  final (acC, acL) = _huff(_acBits, _acVals);
  var acc = 0, nb = 0;
  final buf = <int>[];
  void put(int v, int n) {
    // en çok 16 bit; birikeç 24 biti aşmaz (web'de 32 bit kaydırma güvenli)
    for (var i = n - 1; i >= 0; i--) {
      acc = (acc << 1) | ((v >> i) & 1);
      if (++nb == 8) {
        buf.add(acc);
        if (acc == 0xff) buf.add(0);
        acc = 0;
        nb = 0;
      }
    }
  }

  int size(int v) => v.abs().bitLength;
  void amp(int v, int n) => put(v < 0 ? v + (1 << n) - 1 : v, n);

  // DCT-II taban çarpanları: c[u][x] = α(u)/2·cos((2x+1)uπ/16)
  final cos = Float64List(64);
  for (var u = 0; u < 8; u++) {
    for (var x = 0; x < 8; x++) {
      cos[u * 8 + x] = (u == 0 ? math.sqrt1_2 : 1) / 2 * math.cos((2 * x + 1) * u * math.pi / 16);
    }
  }
  final blocks = [Float64List(64), Float64List(64), Float64List(64)];
  final tmp = Float64List(64);
  final coef = Int32List(64);
  final pred = [0, 0, 0];
  for (var by = 0; by < height; by += 8) {
    for (var bx = 0; bx < width; bx += 8) {
      for (var y = 0; y < 8; y++) {
        final sy = math.min(by + y, height - 1);
        for (var x = 0; x < 8; x++) {
          final sx = math.min(bx + x, width - 1);
          final o = (sy * width + sx) * 4;
          final r = rgba[o], g = rgba[o + 1], b = rgba[o + 2];
          final i = y * 8 + x;
          blocks[0][i] = 0.299 * r + 0.587 * g + 0.114 * b - 128;
          blocks[1][i] = -0.168736 * r - 0.331264 * g + 0.5 * b;
          blocks[2][i] = 0.5 * r - 0.418688 * g - 0.081312 * b;
        }
      }
      for (var k = 0; k < 3; k++) {
        final s = blocks[k], t = tables[k == 0 ? 0 : 1];
        for (var y = 0; y < 8; y++) {
          for (var u = 0; u < 8; u++) {
            var v = 0.0;
            for (var x = 0; x < 8; x++) {
              v += s[y * 8 + x] * cos[u * 8 + x];
            }
            tmp[y * 8 + u] = v;
          }
        }
        for (var u = 0; u < 8; u++) {
          for (var w = 0; w < 8; w++) {
            var v = 0.0;
            for (var y = 0; y < 8; y++) {
              v += tmp[y * 8 + u] * cos[w * 8 + y];
            }
            coef[w * 8 + u] = (v / t[w * 8 + u]).round();
          }
        }
        final diff = coef[0] - pred[k];
        pred[k] = coef[0];
        final dn = size(diff);
        put(dcC[dn], dcL[dn]);
        if (dn > 0) amp(diff, dn);
        var run = 0;
        for (var i = 1; i < 64; i++) {
          final v = coef[_zigzag[i]];
          if (v == 0) {
            run++;
            continue;
          }
          while (run > 15) {
            put(acC[0xf0], acL[0xf0]);
            run -= 16;
          }
          final n = size(v), sym = run << 4 | n;
          put(acC[sym], acL[sym]);
          amp(v, n);
          run = 0;
        }
        if (run > 0) put(acC[0], acL[0]);
      }
    }
  }
  if (nb > 0) put((1 << (8 - nb)) - 1, 8 - nb);
  out
    ..add(buf)
    ..add([0xff, 0xd9]);
  return out.toBytes();
}
