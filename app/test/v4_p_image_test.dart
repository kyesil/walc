// Lane pompa (v4) — görsel testleri: homografi, sayısallaştırma oturumu (eğik
// görsel, verim/NPSHr eksenleri, birleştirme), JPEG yazıcı ve projede saklama sınırı.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/pump/pump_core.dart';
import 'package:walc/modules/pump/pump_digitise_session.dart';
import 'package:walc/modules/pump/pump_extras.dart';
import 'package:walc/modules/pump/pump_imaging.dart';
import 'package:walc/ui/pdf_kit.dart';

const _corner = [ui.Offset(120, 610), ui.Offset(880, 700), ui.Offset(800, 130), ui.Offset(170, 60)];

Future<ui.Image> _paint(int w, int h, void Function(ui.Canvas c) f) {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec)
    ..drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  f(c);
  return rec.endRecording().toImage(w, h);
}

Future<ui.Image> _noise(int w, int h) async {
  final r = math.Random(7);
  final px = Uint8List(w * h * 4);
  for (var i = 0; i < px.length; i++) {
    px[i] = i % 4 == 3 ? 255 : r.nextInt(256);
  }
  final b = await ui.ImmutableBuffer.fromUint8List(px);
  final d = ui.ImageDescriptor.raw(b, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
  return (await (await d.instantiateCodec()).getNextFrame()).image;
}

/// Gerçek eğriler: H = 60 − 30000·Q², η = 0,8 − (Q−0,025)²·900, NPSHr = 2 + 3000·Q².
double _h(double q) => 60 - 30000 * q * q;
double _e(double q) => 0.8 - math.pow(q - 0.025, 2) * 900;
double _n(double q) => 2 + 3000 * q * q;

/// Perspektifle çekilmiş sayfa: düzlemde x 0–800 → Q 0–0,04; y 600–0 → H 0–60,
/// verim 0–1, NPSHr 0–12 m. [toImg] düzlem → fotoğraf pikseli.
DigitiserSession _skewed(ui.Image img) {
  final toImg = Homography.fromPoints(
      const [ui.Offset(0, 600), ui.Offset(800, 600), ui.Offset(800, 0), ui.Offset.zero], _corner)!;
  ui.Offset at(double q, double f) => toImg.map(ui.Offset(q / 0.04 * 800, 600 * (1 - f)));
  final s = DigitiserSession(img)
    ..skew = true
    ..vx2 = 0.04
    ..vy2 = 60
    ..e1 = at(0.041, 0)
    ..e2 = at(0.041, 1)
    ..ve2 = 1
    ..n1 = at(0.042, 0)
    ..n2 = at(0.042, 0.5)
    ..vn2 = 6;
  for (var i = 0; i < 4; i++) {
    s.corners[i] = _corner[i];
  }
  for (final q in [0.0, 0.01, 0.02, 0.03, 0.038]) {
    s.pts[DigSeries.head]!.add(at(q, _h(q) / 60));
  }
  for (final q in [0.005, 0.015, 0.02, 0.025, 0.035]) {
    s.pts[DigSeries.eta]!.add(at(q, _e(q)));
  }
  for (final q in [0.012, 0.025, 0.038]) {
    s.pts[DigSeries.npshr]!.add(at(q, _n(q) / 12));
  }
  return s;
}

void main() {
  group('V4-P-HOM homografi', () {
    test('V4-P-HOM-1 dört köşe tam eşlenir; ters dönüşüm geri getirir', () {
      const dst = [ui.Offset(0, 600), ui.Offset(800, 600), ui.Offset(800, 0), ui.Offset.zero];
      final h = Homography.fromPoints(_corner, dst)!, inv = Homography.fromPoints(dst, _corner)!;
      for (var i = 0; i < 4; i++) {
        expect((h.map(_corner[i]) - dst[i]).distance, lessThan(1e-8));
      }
      for (final p in const [ui.Offset(300, 300), ui.Offset(700, 200), ui.Offset(0, 0)]) {
        expect((inv.map(h.map(p)) - p).distance, lessThan(1e-6));
      }
      // gerçek perspektif: köşegenlerin kesişimi orta noktaya gider
      final a = _corner[0], b = _corner[2], c = _corner[1], d = _corner[3];
      final t = ((c.dx - a.dx) * (d.dy - c.dy) - (c.dy - a.dy) * (d.dx - c.dx)) /
          ((b.dx - a.dx) * (d.dy - c.dy) - (b.dy - a.dy) * (d.dx - c.dx));
      expect((h.map(a + (b - a) * t) - const ui.Offset(400, 300)).distance, lessThan(1e-6));
    });

    test('V4-P-HOM-2 yanlış sıra, aynalama, doğrusal ve küçük dörtgen reddedilir', () {
      const dst = [ui.Offset(0, 600), ui.Offset(800, 600), ui.Offset(800, 0), ui.Offset.zero];
      expect(Homography.fromPoints([_corner[0], _corner[2], _corner[1], _corner[3]], dst), isNull);
      expect(Homography.fromPoints(_corner.reversed.toList(), dst), isNull);
      expect(Homography.fromPoints(const [ui.Offset(0, 0), ui.Offset(10, 0), ui.Offset(20, 0), ui.Offset(30, 0)], dst),
          isNull);
      expect(Homography.fromPoints(const [ui.Offset(0, 2), ui.Offset(2, 2), ui.Offset(2, 0), ui.Offset(0, 0)], dst),
          isNull);
    });

    test('V4-P-HOM-3 görsel düzeltme: köşedeki işaret düzeltilmiş görselde beklenen yerde', () async {
      final toImg = Homography.fromPoints(
          const [ui.Offset(0, 600), ui.Offset(800, 600), ui.Offset(800, 0), ui.Offset.zero], _corner)!;
      final mark = toImg.map(const ui.Offset(600, 150));
      final img = await _paint(1000, 760, (c) => c.drawCircle(mark, 14, ui.Paint()..color = const ui.Color(0xFFFF0000)));
      final h = Homography.fromPoints(
          _corner, const [ui.Offset(0, 600), ui.Offset(800, 600), ui.Offset(800, 0), ui.Offset.zero])!;
      final out = await warpImage(img, h, 500, 400, dx: 100, dy: 100, scale: 0.5);
      final px = (await out.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      int green(int x, int y) => px.getUint8((y * 500 + x) * 4 + 1);
      expect(green(350, 125), lessThan(60)); // ((600+100)/2, (150+100)/2)
      expect(green(350, 160), greaterThan(200));
      expect(green(300, 125), greaterThan(200));
    });
  });

  group('V4-P-DIG sayısallaştırma oturumu', () {
    test('V4-P-DIG-1 eğik fotoğraftan üç eğri, kendi eksenleriyle gerçek değerleri verir', () async {
      final s = _skewed(await _paint(1000, 760, (_) {}));
      expect(s.calibrated, isTrue);
      expect(s.badCorners, isFalse);
      for (final (q, h) in s.values(DigSeries.head)) {
        expect(h, closeTo(_h(q), 1e-6));
      }
      for (final (q, e) in s.values(DigSeries.eta)) {
        expect(e, closeTo(_e(q), 1e-8));
      }
      for (final (q, n) in s.values(DigSeries.npshr)) {
        expect(n, closeTo(_n(q), 1e-6));
      }
      // düzeltme kapalı olsaydı (X1/X2/Y1/Y2 yok) kalibrasyon da olmazdı
      s.skew = false;
      expect(s.calibrated, isFalse);
      s
        ..x1 = _corner[0]
        ..x2 = _corner[1]
        ..y1 = _corner[0]
        ..y2 = _corner[3];
      final naive = s.values(DigSeries.head).last;
      expect((naive.$2 - _h(naive.$1)).abs(), greaterThan(1), reason: 'düzeltmesiz okuma belirgin hatalı');
    });

    test('V4-P-DIG-2 birleştirme: verim/NPSHr debilerinde basma eğriden, okunan değerler korunur', () async {
      final s = _skewed(await _paint(1000, 760, (_) {}));
      final m = s.merge();
      expect(m.dropped, 0);
      PumpPoint at(double q) => m.points.singleWhere((p) => (p.q - q).abs() < 1e-6);
      expect(m.points.map((p) => p.q), orderedEquals([...m.points.map((p) => p.q)]..sort()));
      // yalnız verim okunan debi
      expect(at(0.015).eta, closeTo(_e(0.015), 1e-8));
      expect(at(0.015).h, closeTo(_h(0.015), 0.2));
      expect(at(0.015).npshr, isNull);
      // 0,02: basma ve verim aynı debide → tek satır
      expect(at(0.02).h, closeTo(_h(0.02), 1e-6));
      expect(at(0.02).eta, closeTo(_e(0.02), 1e-6));
      // 0,025: verim ve NPSHr aynı satırda
      expect(at(0.025).npshr, closeTo(_n(0.025), 1e-6));
      expect(at(0.025).eta, closeTo(_e(0.025), 1e-6));
      // sonuç geçerli bir pompa eğrisidir
      final c = PumpCurve(m.points);
      expect(c.bepQ, closeTo(0.025, 0.001));
      expect(c.npshr!.eval(0.03), closeTo(_n(0.03), 0.1));
    });

    test('V4-P-DIG-3 aralık dışı ve eksensiz okumalar aktarılmaz ve sayılır', () async {
      final s = DigitiserSession(await _paint(600, 400, (_) {}))
        ..x1 = const ui.Offset(100, 350)
        ..x2 = const ui.Offset(500, 350)
        ..vx2 = 0.04
        ..y1 = const ui.Offset(100, 350)
        ..y2 = const ui.Offset(100, 50)
        ..vy2 = 60
        ..e1 = const ui.Offset(500, 350)
        ..e2 = const ui.Offset(500, 50)
        ..ve2 = 1;
      s.pts[DigSeries.head]!.addAll(const [ui.Offset(100, 60), ui.Offset(250, 100), ui.Offset(400, 200)]);
      s.pts[DigSeries.eta]!.addAll(const [ui.Offset(200, 200), ui.Offset(300, 120), ui.Offset(480, 150)]);
      s.pts[DigSeries.npshr]!.add(const ui.Offset(300, 300));
      final m = s.merge();
      expect(m.dropped, 2, reason: 'biri eğri sonunun ötesinde, biri eksensiz');
      expect(m.points.length, 5);
      expect(m.points.where((p) => p.eta != null).length, 2);
      // verim okunmamışsa tablo yalnız basma noktalarıdır (eski davranış)
      s.pts[DigSeries.eta]!.clear();
      s.pts[DigSeries.npshr]!.clear();
      expect(s.merge().points.length, 3);
      s.clearPoints();
      expect(s.calibrated, isTrue);
      expect(s.merge().points, isEmpty);
    });

    test('V4-P-DIG-4 düzeltilmiş görselin grafik kenarları eksenlerle tutarlı; düz görselde eskisi gibi', () async {
      final s = _skewed(await _paint(1000, 760, (_) {}));
      final r = await s.finish();
      final b = r.backdrop()!;
      // köşe dörtgeni Q 0–0,04 ve H 0–60; çevresinde %12 pay
      expect(b.qLeft, closeTo(-0.12 * 0.04, 1e-4));
      expect(b.qRight, closeTo(1.12 * 0.04, 1e-4));
      expect(b.hTop, closeTo(1.12 * 60, 0.15));
      expect(b.hBottom, closeTo(-0.12 * 60, 0.15));
      expect(identical(r.session, s), isTrue);
      s.yLog = true;
      s.vy1 = 1;
      expect((await s.finish()).backdrop(), isNull);
      s
        ..skew = false
        ..yLog = false
        ..vy1 = 0
        ..x1 = const ui.Offset(100, 0)
        ..x2 = const ui.Offset(900, 0)
        ..y1 = const ui.Offset(0, 700)
        ..y2 = const ui.Offset(0, 100);
      final flat = await s.finish();
      expect(identical(flat.image, s.image), isTrue);
      expect(flat.backdrop()!.qLeft, closeTo(-0.005, 1e-9));
    });

    test('V4-P-DIG-5 bozuk köşe sırası bildirilir', () async {
      final s = _skewed(await _paint(1000, 760, (_) {}));
      s.corners[1] = _corner[2];
      s.corners[2] = _corner[1];
      expect(s.badCorners, isTrue);
      expect(s.calibrated, isFalse);
      expect(s.merge().points, isEmpty);
      expect(s.guideLines(), isEmpty);
      expect((await s.finish()).points, isEmpty);
    });
  });

  group('V4-P-PIC projede saklanan görsel', () {
    test('V4-P-PIC-1 JPEG yazıcı: motor aynı boyda açar, renkler yakın', () async {
      const w = 85, h = 61; // 8'in katı değil
      final px = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final o = (y * w + x) * 4;
          px[o] = x * 3;
          px[o + 1] = y * 4;
          px[o + 2] = 255 - x * 2;
          px[o + 3] = 255;
        }
      }
      final jpg = encodeJpeg(px, w, h, quality: 92);
      expect(jpg.sublist(0, 2), [0xff, 0xd8]);
      final img = (await decodePicture(jpg))!;
      expect((img.width, img.height), (w, h));
      final back = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      var sum = 0.0, worst = 0;
      for (var i = 0; i < px.length; i++) {
        final e = (back.getUint8(i) - px[i]).abs();
        sum += e;
        worst = math.max(worst, e);
      }
      expect(sum / px.length, lessThan(2));
      expect(worst, lessThan(24));
    });

    test('V4-P-PIC-2 çizim PNG kalır; fotoğraf benzeri büyük görsel sınırın altına iner ve PDF\'e gömülür', () async {
      final line = await _paint(1800, 1200, (c) {
        final p = ui.Paint()
          ..color = const ui.Color(0xFF000000)
          ..strokeWidth = 3;
        for (var i = 0; i < 20; i++) {
          c.drawLine(ui.Offset(i * 90, 0), ui.Offset(i * 90, 1200), p);
        }
      });
      final a = (await shrinkImage(line))!;
      expect(a.bytes.sublist(1, 4), 'PNG'.codeUnits);
      expect((a.width, a.height), (1200, 800));
      expect(a.bytes.length, lessThanOrEqualTo(maxPumpPictureBytes));
      // gürültü: sıkıştırması en zor durum
      final b = (await shrinkImage(await _noise(1600, 1000)))!;
      expect(b.bytes.length, lessThanOrEqualTo(maxPumpPictureBytes));
      expect(b.bytes.sublist(0, 2), [0xff, 0xd8]);
      expect(b.width / b.height, closeTo(1.6, 0.01));
      expect(await decodePicture(b.bytes), isNotNull);
      expect(await reportLogoRenders(b.bytes), isTrue);
      expect(await shrinkImage(line, maxBytes: 50), isNull);
      // küçük görsel büyütülmez
      final c = (await shrinkImage(await _paint(300, 200, (_) {})))!;
      expect((c.width, c.height), (300, 200));
    });

    test('V4-P-PIC-3 kayıt: sınır okurken de uygulanır; bozuk kayıt atılır', () async {
      final ok = PumpPicture.fromBytes(Uint8List(maxPumpPictureBytes), 10, 10, edges: (0, 1, 60, 0));
      final r = PumpPicture.fromJson(ok.toJson())!;
      expect(r.edges, (0.0, 1.0, 60.0, 0.0));
      expect(r.bytes!.length, maxPumpPictureBytes);
      expect(PumpPicture.fromJson(PumpPicture.fromBytes(Uint8List(maxPumpPictureBytes + 3), 10, 10).toJson()), isNull);
      expect(PumpPicture.fromJson({'b': 'AAAA', 'w': 0, 'h': 5}), isNull);
      expect(PumpPicture.fromJson({'b': 'AAAA', 'w': 4, 'h': 5, 'e': [0, 0, 1, 2]})!.edges, isNull);
      expect(const PumpPicture('%%%', 1, 1).bytes, isNull);
      expect(await decodePicture(Uint8List.fromList([1, 2, 3])), isNull);
    });
  });
}
