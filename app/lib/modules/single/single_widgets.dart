/// Tek boru modülü — ortak görsel parçalar: mod renkleri, mod seçici, kayıp çubuğu,
/// boru şeması ve enerji / hidrolik eğim çizgisi (CustomPainter, paket yok).
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../ui/common.dart';
import 'single_core.dart';

/// Mod renk kodu (TB-013 / MB-049 fikri, kendi paletimiz): her bilinmeyenin rengi ayrı.
Color modeColor(SingleUnknown m, ColorScheme cs) {
  final dark = cs.brightness == Brightness.dark;
  return switch (m) {
    SingleUnknown.pressureDrop => dark ? const Color(0xFFA5B4FC) : const Color(0xFF4338CA),
    SingleUnknown.flow => dark ? const Color(0xFF67D4F5) : const Color(0xFF0369A1),
    SingleUnknown.diameter => dark ? const Color(0xFFF9A8D4) : const Color(0xFFBE185D),
    SingleUnknown.length => dark ? const Color(0xFFE8B86D) : const Color(0xFF8A5A12),
  };
}

/// Mod rengi üzerindeki yazı rengi.
Color onModeColor(SingleUnknown m, ColorScheme cs) =>
    cs.brightness == Brightness.dark ? const Color(0xFF0B1220) : Colors.white;

String modeTitle(T t, SingleUnknown m) => switch (m) {
      SingleUnknown.pressureDrop => t('Basınç kaybı', 'Pressure drop'),
      SingleUnknown.flow => t('Debi', 'Flow'),
      SingleUnknown.diameter => t('İç çap', 'Diameter'),
      SingleUnknown.length => t('Uzunluk', 'Length'),
    };

String modeVerb(T t, SingleUnknown m) => switch (m) {
      SingleUnknown.pressureDrop => t('Basınç kaybını bul', 'Find pressure drop'),
      SingleUnknown.flow => t('Debiyi bul', 'Find flow'),
      SingleUnknown.diameter => t('Asgari iç çapı bul', 'Find minimum diameter'),
      SingleUnknown.length => t('Azami uzunluğu bul', 'Find maximum length'),
    };

IconData modeIcon(SingleUnknown m) => switch (m) {
      SingleUnknown.pressureDrop => Icons.speed,
      SingleUnknown.flow => Icons.water_drop_outlined,
      SingleUnknown.diameter => Icons.radio_button_unchecked,
      SingleUnknown.length => Icons.straighten,
    };

/// Dört yollu bilinmeyen seçici: büyük dokunma alanı, seçili mod kendi renginde dolu.
class ModeSelector extends StatelessWidget {
  const ModeSelector({super.key, required this.value, required this.onChanged, this.enabled = true});
  final SingleUnknown value;
  final ValueChanged<SingleUnknown> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: t('Bilinmeyen', 'Unknown'),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: cs.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          for (final m in SingleUnknown.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: _ModeButton(
                  mode: m,
                  selected: m == value,
                  onTap: enabled ? () => onChanged(m) : null,
                  label: modeTitle(t, m),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({required this.mode, required this.selected, required this.onTap, required this.label});
  final SingleUnknown mode;
  final bool selected;
  final VoidCallback? onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = modeColor(mode, cs);
    final fg = selected ? onModeColor(mode, cs) : cs.onSurface;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: selected ? c : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(modeIcon(mode), size: 20, color: selected ? fg : c),
                  const SizedBox(height: 2),
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Kayıp kırılımı için yığılmış yatay çubuk (sürtünme / bağlantı / kot).
class LossBar extends StatelessWidget {
  const LossBar({super.key, required this.friction, required this.fittings, required this.elevation, required this.colors});
  final double friction, fittings, elevation;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    final parts = [friction, fittings, math.max(0.0, elevation)];
    final sum = parts.fold<double>(0, (a, b) => a + b);
    final cs = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 14,
        child: sum <= 0
            ? ColoredBox(color: cs.surfaceContainerHighest)
            : Row(children: [
                for (var i = 0; i < 3; i++)
                  if (parts[i] > 0)
                    Expanded(
                      flex: math.max(1, (parts[i] / sum * 1000).round()),
                      child: ColoredBox(color: colors[i]),
                    ),
              ]),
      ),
    );
  }
}

/// Boru şeması: giriş/çıkış kotu, akış oku, bağlantı elemanı sayıları.
class PipeSchematic extends StatelessWidget {
  const PipeSchematic({
    super.key,
    required this.dz,
    required this.inletCount,
    required this.outletCount,
    required this.accent,
    required this.labels,
  });

  /// Kot farkı z2 − z1 (m) — yalnız eğimin yönü/büyüklüğü için.
  final double dz;
  final int inletCount, outletCount;
  final Color accent;

  /// [giriş, çıkış, kot metni, uzunluk metni]
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: '${labels[0]} → ${labels[1]}, ${labels[2]}, ${labels[3]}',
      child: AspectRatio(
        aspectRatio: 2.4,
        child: CustomPaint(
          painter: _SchematicPainter(
            dz: dz,
            inletCount: inletCount,
            outletCount: outletCount,
            accent: accent,
            labels: labels,
            line: cs.onSurface,
            muted: cs.onSurfaceVariant,
            grid: cs.outlineVariant,
            surface: cs.surfaceContainerLow,
            scaler: MediaQuery.textScalerOf(context),
          ),
        ),
      ),
    );
  }
}

class _SchematicPainter extends CustomPainter {
  _SchematicPainter({
    required this.dz,
    required this.inletCount,
    required this.outletCount,
    required this.accent,
    required this.labels,
    required this.line,
    required this.muted,
    required this.grid,
    required this.surface,
    required this.scaler,
  });
  final double dz;
  final int inletCount, outletCount;
  final Color accent, line, muted, grid, surface;
  final List<String> labels;
  final TextScaler scaler;

  void _text(Canvas c, String s, Offset at, {Color? color, double size = 11, bool bold = false, TextAlign align = TextAlign.left, double maxW = 140}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: size, color: color ?? muted, fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: 2,
      textScaler: scaler.clamp(maxScaleFactor: 1.4),
    )..layout(maxWidth: maxW);
    final dx = switch (align) {
      TextAlign.right => at.dx - tp.width,
      TextAlign.center => at.dx - tp.width / 2,
      _ => at.dx,
    };
    tp.paint(c, Offset(dx, at.dy));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rise = dz == 0 ? 0.0 : (dz > 0 ? 1.0 : -1.0) * (0.18 + 0.12 * math.min(1, dz.abs() / 20));
    final x1 = w * 0.16, x2 = w * 0.84;
    final yMid = h * 0.58;
    final y1 = yMid + rise * h, y2 = yMid - rise * h;
    final p1 = Offset(x1, y1), p2 = Offset(x2, y2);

    // kot referans çizgileri
    final dash = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final y in {y1, y2}) {
      for (var x = 8.0; x < w - 8; x += 10) {
        canvas.drawLine(Offset(x, y), Offset(x + 5, y), dash);
      }
    }

    // boru
    final pipe = Paint()
      ..color = line
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(p1, p2, pipe);
    final bore = Paint()
      ..color = surface
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(p1, p2, bore);

    // akış oku
    final dir = (p2 - p1) / (p2 - p1).distance;
    final mid = Offset.lerp(p1, p2, 0.5)!;
    final n = Offset(-dir.dy, dir.dx);
    final tip = mid + dir * 16;
    final arrow = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo((mid - dir * 8 + n * 9).dx, (mid - dir * 8 + n * 9).dy)
      ..lineTo((mid - dir * 8 - n * 9).dx, (mid - dir * 8 - n * 9).dy)
      ..close();
    canvas.drawPath(arrow, Paint()..color = accent);

    // uç düğümleri + bağlantı sayıları
    void node(Offset o, int count) {
      canvas.drawCircle(o, 8, Paint()..color = accent);
      canvas.drawCircle(o, 3.5, Paint()..color = surface);
      if (count > 0) {
        final b = o + const Offset(0, -24);
        final r = RRect.fromRectAndRadius(Rect.fromCenter(center: b, width: 30, height: 20), const Radius.circular(10));
        canvas.drawRRect(r, Paint()..color = accent.withValues(alpha: 0.16));
        _text(canvas, '×$count', b + const Offset(0, -7), color: accent, size: 11, bold: true, align: TextAlign.center, maxW: 40);
      }
    }

    node(p1, inletCount);
    node(p2, outletCount);

    _text(canvas, labels[0], Offset(x1, math.min(h - 18, y1 + 14)), align: TextAlign.center, color: line, bold: true, maxW: w * 0.3);
    _text(canvas, labels[1], Offset(x2, math.min(h - 18, y2 + 14)), align: TextAlign.center, color: line, bold: true, maxW: w * 0.3);
    _text(canvas, labels[2], Offset(w - 8, 6), align: TextAlign.right, maxW: w * 0.5);
    _text(canvas, labels[3], Offset(8, 6), maxW: w * 0.5);
  }

  @override
  bool shouldRepaint(covariant _SchematicPainter o) =>
      o.dz != dz ||
      o.inletCount != inletCount ||
      o.outletCount != outletCount ||
      o.accent != accent ||
      o.line != line ||
      o.labels.join() != labels.join();
}

/// Enerji (EGL) ve hidrolik (HGL) eğim çizgisi taslağı (TB-036, F05-2).
class GradeLineChart extends StatelessWidget {
  const GradeLineChart({super.key, required this.points, required this.accent, required this.labels});
  final List<GradePoint> points;
  final Color accent;

  /// [EGL etiketi, HGL etiketi, boru ekseni etiketi, giriş değeri, çıkış değeri]
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget key(Color c, String s, {bool dashed = false, double h = 3}) => Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 22,
            height: 10,
            child: CustomPaint(painter: _KeyPainter(c, dashed: dashed, h: h)),
          ),
          const SizedBox(width: 6),
          Text(s, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
        ]);
    return Semantics(
      label: '${labels[0]}, ${labels[1]}: ${labels[3]} → ${labels[4]}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 16, runSpacing: 4, children: [
          key(accent, labels[0]),
          key(cs.onSurface, labels[1], dashed: true, h: 2),
          key(cs.onSurfaceVariant, labels[2], h: 5),
        ]),
        const SizedBox(height: 6),
        AspectRatio(
          aspectRatio: 2.0,
          child: CustomPaint(
            painter: _GradePainter(
              points: points,
              accent: accent,
              labels: labels,
              line: cs.onSurface,
              muted: cs.onSurfaceVariant,
              grid: cs.outlineVariant,
              scaler: MediaQuery.textScalerOf(context),
            ),
          ),
        ),
      ]),
    );
  }
}

class _KeyPainter extends CustomPainter {
  _KeyPainter(this.color, {this.dashed = false, this.h = 3});
  final Color color;
  final bool dashed;
  final double h;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = h
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    if (!dashed) {
      canvas.drawLine(Offset(1, y), Offset(size.width - 1, y), p);
      return;
    }
    for (var x = 0.0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, y), Offset(math.min(size.width, x + 5), y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _KeyPainter o) => o.color != color || o.dashed != dashed || o.h != h;
}

class _GradePainter extends CustomPainter {
  _GradePainter({
    required this.points,
    required this.accent,
    required this.labels,
    required this.line,
    required this.muted,
    required this.grid,
    required this.scaler,
  });
  final List<GradePoint> points;
  final Color accent, line, muted, grid;
  final List<String> labels;
  final TextScaler scaler;

  void _text(Canvas c, String s, Offset at, Color color, {TextAlign align = TextAlign.left, bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: 11, color: color, fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
      textDirection: TextDirection.ltr,
      textScaler: scaler.clamp(maxScaleFactor: 1.4),
    )..layout(maxWidth: 160);
    final dx = align == TextAlign.right ? at.dx - tp.width : at.dx;
    tp.paint(c, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    const padL = 10.0, padR = 10.0, padT = 10.0, padB = 22.0;
    final xs = points.map((p) => p.x);
    final ys = [for (final p in points) ...[p.egl, p.hgl, p.z]];
    final xMax = math.max(1e-9, xs.reduce(math.max));
    var yMin = ys.reduce(math.min), yMax = ys.reduce(math.max);
    if ((yMax - yMin).abs() < 1e-9) {
      yMax += 1;
      yMin -= 1;
    }
    final pad = (yMax - yMin) * 0.08;
    yMin -= pad;
    yMax += pad;
    final w = size.width - padL - padR, h = size.height - padT - padB;
    // uçlardaki basamakların görünmesi için x'i hafif içeri al
    Offset map(double x, double y, {double nudge = 0}) => Offset(
          padL + w * (0.06 + 0.88 * x / xMax) + nudge,
          padT + h * (1 - (y - yMin) / (yMax - yMin)),
        );

    final gridP = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(padL, padT + h), Offset(padL + w, padT + h), gridP);

    // boru ekseni (z)
    final zP = Paint()
      ..color = muted
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(map(0, points.first.z), map(xMax, points.last.z), zP);

    Path path(double Function(GradePoint) f) {
      final p = Path();
      for (var i = 0; i < points.length; i++) {
        final q = points[i];
        // aynı x'teki ikinci nokta basamak: küçük yatay kaydırma
        final nudge = (i == 1) ? 6.0 : (i == 3 ? 6.0 : 0.0);
        final o = map(q.x, f(q), nudge: i == 3 ? 0 : nudge);
        if (i == 0) {
          p.moveTo(o.dx, o.dy);
        } else {
          p.lineTo(o.dx, o.dy);
        }
      }
      return p;
    }

    final eglPaint = Paint()
      ..color = accent
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path((p) => p.egl), eglPaint);

    final hglPaint = Paint()
      ..color = line
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;
    final hp = path((p) => p.hgl);
    for (final m in hp.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, math.min(d + 5, m.length)), hglPaint);
      }
    }

    _text(canvas, labels[3], Offset(padL, size.height - 9), muted);
    _text(canvas, labels[4], Offset(size.width - padR, size.height - 9), muted, align: TextAlign.right);
  }

  @override
  bool shouldRepaint(covariant _GradePainter o) =>
      o.points != points || o.accent != accent || o.line != line || o.labels.join() != labels.join();
}

/// Rejim etiketi.
String regimeLabel(T t, FlowRegime r) => switch (r) {
      FlowRegime.none => t('Akış yok', 'No flow'),
      FlowRegime.laminar => t('Laminer', 'Laminar'),
      FlowRegime.transition => t('Geçiş bölgesi', 'Transition'),
      FlowRegime.turbulent => t('Türbülanslı', 'Turbulent'),
    };

/// Bilgi çipi: küçük etiket + değer (dokunma hedefi değil).
class InfoChip extends StatelessWidget {
  const InfoChip({super.key, required this.label, required this.value, this.color});
  final String label, value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = color ?? cs.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: (color ?? cs.surfaceContainerHigh).withValues(alpha: color == null ? 1 : 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: '$label ', style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          TextSpan(text: value, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c)),
        ]),
      ),
    );
  }
}

/// Seçici açan satır (akışkan, boru): ikon + başlık + alt satır + ok.
class PickTile extends StatelessWidget {
  const PickTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.semantics,
  });
  final IconData icon;
  final String title, subtitle, semantics;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: '$semantics: $title, $subtitle',
      excludeSemantics: true,
      child: Material(
        color: cs.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: cs.outlineVariant),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Row(children: [
                Icon(icon, color: cs.secondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                  ]),
                ),
                Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// İki alanı genişlik yeterse yan yana, değilse alt alta dizer.
class FieldPair extends StatelessWidget {
  const FieldPair({super.key, required this.a, required this.b});
  final Widget a, b;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        if (c.maxWidth >= 440) {
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: a),
            const SizedBox(width: 12),
            Expanded(child: b),
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 12), b]);
      });
}

/// Aranan büyüklüğün girdi yerinde gösterimi (mod renginde, düzenlenemez).
class SolvedSlot extends StatelessWidget {
  const SolvedSlot({super.key, required this.label, required this.value, required this.color});
  final String label, value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.55), width: 1.2),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(label, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: color)),
        ]),
      ),
    );
  }
}

/// Bağlantı elemanı satırı: ad, adet × K, düzenle / kaldır.
class FittingRow extends StatelessWidget {
  const FittingRow({
    super.key,
    required this.name,
    required this.qty,
    required this.k,
    required this.custom,
    required this.enabled,
    required this.onEdit,
    required this.onRemove,
  });
  final String name;
  final int qty;
  final double k;
  final bool custom, enabled;
  final VoidCallback onEdit, onRemove;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: enabled ? onEdit : null,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(children: [
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: name, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (custom) TextSpan(text: '  ${t('özel', 'custom')}', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text('$qty × K ${t.n(k, 2)}',
              style: TextStyle(fontFeatures: const [FontFeature.tabularFigures()], color: cs.onSurfaceVariant)),
          IconButton(
            tooltip: t('Kaldır', 'Remove'),
            onPressed: enabled ? onRemove : null,
            icon: const Icon(Icons.close, size: 20),
          ),
        ]),
      ),
    );
  }
}

/// Hazen-Williams C girişi + tipik değer seçimi (tablo 12-1).
class HwCField extends StatefulWidget {
  const HwCField({super.key, required this.value, required this.onChanged, this.enabled = true});
  final double value;
  final ValueChanged<double> onChanged;
  final bool enabled;

  @override
  State<HwCField> createState() => _HwCFieldState();
}

class _HwCFieldState extends State<HwCField> {
  late final _c = TextEditingController(text: _fmt(widget.value));
  String? _err;

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void didUpdateWidget(HwCField old) {
    super.didUpdateWidget(old);
    final cur = parseNum(_c.text);
    if (cur != widget.value && old.value != widget.value) _c.text = _fmt(widget.value);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return TextField(
      controller: _c,
      enabled: widget.enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      onChanged: (s) {
        final v = parseNum(s);
        if (v == null || !v.isFinite || v <= 0 || v > 200) {
          setState(() => _err = t('1–200 arası bir sayı girin', 'Enter a number from 1 to 200'));
          return;
        }
        setState(() => _err = null);
        widget.onChanged(v);
      },
      decoration: InputDecoration(
        labelText: t('Hazen-Williams C', 'Hazen-Williams C'),
        errorText: _err,
        suffixIcon: PopupMenuButton<double>(
          tooltip: t('Tipik C değerleri', 'Typical C values'),
          enabled: widget.enabled,
          icon: const Icon(Icons.list_alt),
          onSelected: (v) {
            _c.text = _fmt(v);
            setState(() => _err = null);
            widget.onChanged(v);
          },
          itemBuilder: (_) => [
            for (final r in hwCTable)
              PopupMenuItem(
                value: r.c,
                height: 48,
                child: Text('${t(r.tr, r.en)} · ${_fmt(r.c)}'),
              ),
          ],
        ),
      ),
    );
  }
}
