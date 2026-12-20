/// Şebeke çiziminin PDF'e vektör olarak basılması (çizgi, sembol ve seçilebilir metin).
/// Semboller ekrandaki [NetPainter] ile aynıdır; seçim, ızgara ve arka plan görseli basılmaz.
library;

import 'dart:math' as math;
import 'dart:ui' show Color, Offset, Size;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../ui/common.dart' show T;
import '../../ui/pdf_kit.dart';
import '../../ui/unit_field.dart' show fmtSi;
import 'net_canvas.dart';
import 'net_editor.dart';
import 'net_model.dart';
import 'net_report.dart' show fmtNetP;
import 'net_results_view.dart' show colorByName;

PdfColor _pc(Color c) => PdfColor.fromInt(c.toARGB32());

const _ink = PdfColor.fromInt(0xFF1F2937);

/// Çerçeveli plan çizimi ve altında renk ölçekleri. [net]: çizilecek ağ (sonuçların ait olduğu
/// model; null → [ed] ağı). Renkler, değer etiketleri ve oklar [ed] görünüm ayarlarını izler.
pw.Widget networkDrawing(PdfKit k, NetEditor ed, {Network? net, double height = 300}) {
  final t = k.t;
  final n = net ?? ed.net;
  String val(String q, double v) => switch (q) {
        ColorBy.pressure => fmtNetP(t, k.settings, v),
        ColorBy.unitHeadloss => '${t.n(v, 2)} m/km',
        _ => fmtSi(t, k.settings, q, v),
      };
  pw.Widget? scale(bool nodes) {
    final r = ed.range(nodes);
    if (r == null) return null;
    final q = nodes ? ed.nodeColor : ed.linkColor;
    final st = pw.TextStyle(fontSize: 7, color: pdfGrey);
    return pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
      pw.Text(pdfSafe('${nodes ? t('Düğüm', 'Node') : t('Boru', 'Pipe')}: ${colorByName(t, q)}  ${val(q, r.$1)}'), style: st),
      pw.Container(
        width: 60,
        height: 5,
        margin: const pw.EdgeInsets.symmetric(horizontal: 4),
        decoration: pw.BoxDecoration(gradient: pw.LinearGradient(colors: [for (final c in scaleColors) _pc(c)])),
      ),
      pw.Text(pdfSafe(val(q, r.$2)), style: st),
    ]);
  }

  final scales = [scale(true), scale(false)].nonNulls.toList();
  return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
    pw.Container(
      height: height,
      decoration: pw.BoxDecoration(border: pw.Border.all(color: pdfLine, width: 0.5)),
      child: _Drawing(ed, n, k.regular, k.bold, t.isTr),
    ),
    if (scales.isNotEmpty)
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 4),
        child: pw.Wrap(spacing: 18, runSpacing: 3, children: scales),
      ),
    if (ed.hasResults && _labels(n) && (ed.nodeColor.isNotEmpty || ed.linkColor.isNotEmpty))
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 3),
        child: pw.Text(
            pdfSafe('${t('Çizimdeki değerler', 'Values on the drawing')}: ${[
              if (ed.nodeColor.isNotEmpty) '${colorByName(t, ed.nodeColor)} (${_unit(t, ed.nodeColor)})',
              if (ed.linkColor.isNotEmpty) '${colorByName(t, ed.linkColor)} (${_unit(t, ed.linkColor)})',
            ].join(', ')}'),
            style: pw.TextStyle(fontSize: 7, color: pdfGrey)),
      ),
  ]);
}

/// [colorLabel] etiketlerinin birimi.
String _unit(T t, String q) => switch (q) {
      ColorBy.pressure => 'bar',
      ColorBy.flow => 'L/s',
      ColorBy.velocity => 'm/s',
      ColorBy.unitHeadloss => 'm/km',
      _ => 'm',
    };

/// Kimlik ve değer etiketleri yalnız okunabilir büyüklükteki ağlarda basılır.
bool _labels(Network n) => n.nodes.length + n.links.length <= 120;

class _Drawing extends pw.Widget {
  _Drawing(this.ed, this.net, this.font, this.boldFont, this.tr);
  final bool tr;
  final NetEditor ed;
  final Network net;
  final pw.Font font, boldFont;

  @override
  void layout(pw.Context context, pw.BoxConstraints constraints, {bool parentUsesSize = false}) {
    box = PdfRect.fromPoints(PdfPoint.zero, constraints.biggest);
  }

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final b = net.bounds();
    if (b == null) return;
    final g = context.canvas;
    final s = _Pen(g, font.getFont(context), boldFont.getFont(context), box!);
    // sembol ve etiket payı bırakılarak sığdırma
    final size = Size(s.w, s.h);
    final w = math.max(b[2] - b[0], 1e-6), h = math.max(b[3] - b[1], 1e-6);
    final scale = math.min((s.w - 170) / w, (s.h - 80) / h);
    final x = NetXform((b[0] + b[2]) / 2, (b[1] + b[3]) / 2, math.min(scale, 1e4), size);
    g.saveContext();
    g.drawBox(box!);
    g.clipPath();
    g
      ..setLineCap(PdfLineCap.round)
      ..setLineJoin(PdfLineJoin.round);
    _links(s, x);
    _nodes(s, x);
    for (final lb in net.labels) {
      s.text(x.toScreen(lb.x, lb.y) + Offset(0, 11 * lb.size), lb.text, 12 * lb.size, _ink, bold: true);
    }
    g.restoreContext();
  }

  void _links(_Pen s, NetXform x) {
    final lr = ed.range(false);
    final res = ed.hasResults ? ed.run!.results! : null;
    final labels = _labels(net);
    for (final l in net.links) {
      final pts = linkPoints(net, l, x);
      if (pts.length < 2) continue;
      final v = ed.linkValue(l.id);
      var c = l.color != null ? _pc(Color(l.color!)) : pdfGrey;
      if (lr != null && !v.isNaN && l.isPipe) c = _pc(scaleColor(v, lr.$1, lr.$2));
      final w = (l.isPipe ? 2.2 : 2.0) * l.width;
      s.line(pts, c, w, dash: linkClosed(ed, l));
      final mid = polyMid(pts);
      if (mid == null) continue;
      final (p, ang) = mid;
      const tri = [Offset(-4, -5), Offset(6, 0), Offset(-4, 5)];
      if (l.isPump) {
        s.circle(p, 9, fill: PdfColors.white, stroke: c, width: 2);
        s.poly(tri, at: p, ang: ang, fill: c);
      } else if (l.isValve) {
        s.poly(const [Offset(-8, -6), Offset(8, 6), Offset(8, -6), Offset(-8, 6)],
            at: p, ang: ang, fill: PdfColors.white, stroke: c, width: 1.8);
        s.text(p + const Offset(0, 18), l.vtype, 9, c, center: true);
      } else if (l.status == PipeStatus.cv) {
        s.line(s.place(const [Offset(4, -6), Offset(4, 6)], p, ang), c, 2);
        s.poly(const [Offset(-5, -5), Offset(3, 0), Offset(-5, 5)], at: p, ang: ang, fill: c);
      }
      if (res != null && net.view.showArrows) {
        final q = res.linkValue(l.id, 'flow', ed.t);
        if (!q.isNaN && q.abs() > 1e-7 && polyLength(pts) > 36) {
          final o = l.isPipe ? 0.0 : 14.0;
          s.line(s.place([Offset(o - 5, -5), Offset(o + 3, 0), Offset(o - 5, 5)], p, q >= 0 ? ang : ang + math.pi), c, 2.2);
        }
      }
      if (labels && polyLength(pts) > 46) {
        final txt = [l.id, if (res != null && ed.linkColor.isNotEmpty && !v.isNaN) colorLabel(ed, v, ed.linkColor, tr: tr)];
        s.text(p + const Offset(0, -9), txt.join(' · '), 10, pdfGrey, center: true);
      }
    }
  }

  void _nodes(_Pen s, NetXform x) {
    final nr = ed.range(true);
    final res = ed.hasResults ? ed.run!.results! : null;
    final labels = _labels(net);
    for (final n in net.nodes) {
      final p = x.nodeAt(n);
      final v = ed.nodeValue(n.id);
      var c = _ink;
      if (nr != null && !v.isNaN && n.isJunction) c = _pc(scaleColor(v, nr.$1, nr.$2));
      switch (n.kind) {
        case NodeKind.reservoir:
          s.rect(p, 18, 14, fill: PdfColors.white, stroke: c, width: 2);
          s.line([p + const Offset(-6, -1), p + const Offset(6, -1)], c, 1.5);
        case NodeKind.pnode:
          s.poly(const [Offset(0, -9), Offset(9, 0), Offset(0, 9), Offset(-9, 0)],
              at: p, fill: PdfColors.white, stroke: c, width: 2);
          s.circle(p, 2.5, fill: c);
        case NodeKind.tank:
          final f = tankFill(ed, n);
          s.rect(p, 16, 20, fill: PdfColors.white);
          if (f > 0) s.rect(p + Offset(0, 10 - 10 * f), 16, 20 * f, fill: const PdfColor.fromInt(0xFF7DC3D4));
          s.rect(p, 16, 20, stroke: c, width: 2);
        default:
          if (n.emitK > 0) {
            s.circle(p, 7, fill: PdfColors.white, stroke: c, width: 1.6);
            s.circle(p, 3, fill: c);
          } else {
            s.circle(p, 5.5, fill: c, stroke: PdfColors.white, width: 1.2);
          }
      }
      if (n.isJunction && n.baseDemand.abs() > 1e-12) {
        final out = n.baseDemand > 0;
        final dc = out ? const PdfColor.fromInt(0xFF15803D) : const PdfColor.fromInt(0xFF2563EB);
        final a = p + const Offset(0, 8), b = p + const Offset(0, 20);
        final tip = out ? b : a;
        final d = out ? -4.0 : 4.0;
        s.line([a, b], dc, 1.8);
        s.line([tip + Offset(-4, d), tip, tip + Offset(4, d)], dc, 1.8);
      }
      if (labels) {
        final txt = [n.id, if (res != null && ed.nodeColor.isNotEmpty && !v.isNaN) colorLabel(ed, v, ed.nodeColor, tr: tr)];
        s.text(p + Offset(12 + n.lx * x.scale, 18 - n.ly * x.scale), txt.join(' · '), 11, _ink);
      }
    }
  }
}

/// Ekran benzeri (y aşağı) sanal koordinatlardan PDF noktalarına çizen yardımcı.
class _Pen {
  _Pen(this.g, this.font, this.boldFont, this.box);
  final PdfGraphics g;
  final PdfFont font, boldFont;
  final PdfRect box;

  /// PDF noktası / sanal birim: semboller ekrandakinin yaklaşık 2/3'ü, metin ≥ 6.5 pt.
  static const k = 0.66;

  double get w => box.width / k;
  double get h => box.height / k;

  (double, double) _p(Offset o) => (box.left + o.dx * k, box.top - o.dy * k);

  List<Offset> place(List<Offset> pts, Offset at, double ang) {
    final c = math.cos(ang), s = math.sin(ang);
    return [for (final q in pts) at + Offset(q.dx * c - q.dy * s, q.dx * s + q.dy * c)];
  }

  void _trace(List<Offset> pts) {
    for (final (i, q) in pts.indexed) {
      final (x, y) = _p(q);
      i == 0 ? g.moveTo(x, y) : g.lineTo(x, y);
    }
  }

  void line(List<Offset> pts, PdfColor c, double width, {bool dash = false}) {
    g
      ..setStrokeColor(c)
      ..setLineWidth(width * k);
    if (dash) {
      g
        ..setLineCap(PdfLineCap.butt)
        ..setLineDashPattern([4, 4]);
    }
    _trace(pts);
    g.strokePath();
    if (dash) {
      g
        ..setLineDashPattern()
        ..setLineCap(PdfLineCap.round);
    }
  }

  void _finish(PdfColor? fill, PdfColor? stroke, double width) {
    if (fill != null) g.setFillColor(fill);
    if (stroke != null) {
      g
        ..setStrokeColor(stroke)
        ..setLineWidth(width * k);
    }
    if (fill != null && stroke != null) {
      g.fillAndStrokePath();
    } else if (fill != null) {
      g.fillPath();
    } else {
      g.strokePath();
    }
  }

  void poly(List<Offset> pts, {Offset at = Offset.zero, double ang = 0, PdfColor? fill, PdfColor? stroke, double width = 1}) {
    _trace(place(pts, at, ang));
    g.closePath();
    _finish(fill, stroke, width);
  }

  void rect(Offset center, double w, double h, {PdfColor? fill, PdfColor? stroke, double width = 1}) => poly(
      [Offset(-w / 2, -h / 2), Offset(w / 2, -h / 2), Offset(w / 2, h / 2), Offset(-w / 2, h / 2)],
      at: center, fill: fill, stroke: stroke, width: width);

  void circle(Offset c, double r, {PdfColor? fill, PdfColor? stroke, double width = 1}) {
    final (x, y) = _p(c);
    g.drawEllipse(x, y, r * k, r * k);
    _finish(fill, stroke, width);
  }

  /// Taban çizgisi [p] olan metin; altına beyaz zemin (çizgi üstünde okunurluk).
  void text(Offset p, String s, double size, PdfColor c, {bool center = false, bool bold = false}) {
    final f = bold ? boldFont : font;
    // gömülü yazı tipinde olmayan karakter raporu kırmasın
    final safe = String.fromCharCodes([for (final r in pdfSafe(s).runes) f.isRuneSupported(r) ? r : 0x3F]);
    if (safe.trim().isEmpty) return;
    final pt = size * k;
    var (x, y) = _p(p);
    final tw = f.stringMetrics(safe).width * pt;
    if (center) x -= tw / 2;
    g
      ..setFillColor(PdfColors.white)
      ..drawRect(x - 0.8, y - pt * 0.22, tw + 1.6, pt * 1.02)
      ..fillPath()
      ..setFillColor(c)
      ..drawString(f, pt, safe, x, y);
  }
}
