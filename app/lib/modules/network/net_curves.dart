/// Eğri, desen ve kontrol düzenleyicileri (tam ekran / iletişim kutusu) ve ortak
/// boyutsuz sayı alanı.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/units.dart' show quantity;
import '../../ui/common.dart';
import '../../ui/unit_field.dart';
import 'net_editor.dart';
import 'net_model.dart';

// ---------------------------------------------------------------- boyutsuz sayı alanı

/// Birimsiz sayı alanı (sayısal klavye, sınır denetimi). Geçersiz girişte [onChanged]
/// çağrılmaz, hata metni gösterilir.
class NumField extends StatefulWidget {
  const NumField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
    this.suffix,
    this.min,
    this.max,
    this.minExclusive = false,
    this.enabled = true,
    this.helper,
    this.integer = false,
    this.dense = false,
  });
  final double? value;
  final ValueChanged<double> onChanged;
  final String? label, suffix, helper;
  final double? min, max;
  final bool minExclusive, enabled, integer, dense;

  @override
  State<NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<NumField> {
  late final TextEditingController _c = TextEditingController(text: _fmt(widget.value));
  final FocusNode _f = FocusNode();
  String? _err;

  String _fmt(double? v) {
    if (v == null || v.isNaN) return '';
    if (widget.integer) return v.round().toString();
    final s = v.toStringAsPrecision(6);
    return s.contains('e') ? s : double.parse(s).toString().replaceFirst(RegExp(r'\.0$'), '');
  }

  @override
  void didUpdateWidget(NumField old) {
    super.didUpdateWidget(old);
    if (!_f.hasFocus && old.value != widget.value) _c.text = _fmt(widget.value);
  }

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  void _changed(String s, T t) {
    final v = parseNum(s);
    String? e;
    if (s.trim().isEmpty) {
      e = null;
    } else if (v == null) {
      e = t('Sayı girin', 'Enter a number');
    } else if (widget.min != null && (widget.minExclusive ? v <= widget.min! : v < widget.min!)) {
      e = widget.minExclusive ? t('> ${t.trim(widget.min!)} olmalı', 'Must be > ${t.trim(widget.min!)}') : t('≥ ${t.trim(widget.min!)} olmalı', 'Must be ≥ ${t.trim(widget.min!)}');
    } else if (widget.max != null && v > widget.max!) {
      e = t('≤ ${t.trim(widget.max!)} olmalı', 'Must be ≤ ${t.trim(widget.max!)}');
    }
    setState(() => _err = e);
    if (e == null && v != null) widget.onChanged(widget.integer ? v.roundToDouble() : v);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return TextField(
      controller: _c,
      focusNode: _f,
      enabled: widget.enabled,
      keyboardType: TextInputType.numberWithOptions(decimal: !widget.integer, signed: (widget.min ?? -1) < 0),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,eE+\-]'))],
      style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      decoration: InputDecoration(
        labelText: widget.label,
        suffixText: widget.suffix,
        helperText: widget.helper,
        errorText: _err,
        isDense: widget.dense,
        border: const OutlineInputBorder(),
      ),
      onChanged: (s) => _changed(s, t),
    );
  }
}

// ---------------------------------------------------------------- panel kabuğu

/// Telefonda tam ekran, geniş ekranda ortalanmış iletişim kutusu.
Future<void> showNetPanel(BuildContext context, String title, WidgetBuilder body, {List<Widget> actions = const []}) {
  final wide = MediaQuery.sizeOf(context).width >= 700;
  Widget frame(BuildContext c) => Scaffold(
        appBar: AppBar(
          title: Text(title),
          leading: IconButton(
            tooltip: T.of(c)('Kapat', 'Close'),
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(c).pop(),
          ),
          actions: actions,
        ),
        body: SafeArea(child: body(c)),
      );
  return showDialog<void>(
    context: context,
    builder: (c) => wide
        ? Dialog(
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760, maxHeight: 760), child: frame(c)),
          )
        : Dialog.fullscreen(child: frame(c)),
  );
}

// ---------------------------------------------------------------- eğriler

String curveTypeName(T t, String type) => switch (type) {
      CurveType.pump => t('Pompa (Q–H)', 'Pump (Q–H)'),
      CurveType.eff => t('Verim (Q–η)', 'Efficiency (Q–η)'),
      CurveType.vol => t('Tank hacmi (seviye–V)', 'Tank volume (level–V)'),
      CurveType.hloss => t('Kayıp (Q–Δh)', 'Head loss (Q–Δh)'),
      CurveType.valve => t('Vana (açıklık–oran)', 'Valve (opening–ratio)'),
      CurveType.npshr => 'NPSHr (Q–NPSHr)',
      _ => type,
    };

/// Eğri eksenlerinin büyüklükleri (boş: birimsiz) ve etiketleri.
(String, String, String, String) curveAxes(T t, String type) => switch (type) {
      CurveType.pump => ('flow', 'head', t('Debi', 'Flow'), t('Basma yüksekliği', 'Head')),
      CurveType.eff => ('flow', '', t('Debi', 'Flow'), t('Verim %', 'Efficiency %')),
      CurveType.vol => ('level', 'volume', t('Seviye', 'Level'), t('Hacim', 'Volume')),
      CurveType.hloss => ('flow', 'head', t('Debi', 'Flow'), t('Kayıp', 'Loss')),
      CurveType.valve => ('', '', t('Açıklık %', 'Opening %'), t('Akış oranı %', 'Flow ratio %')),
      CurveType.npshr => ('flow', 'head', t('Debi', 'Flow'), 'NPSHr'),
      _ => ('', '', 'x', 'y'),
    };

/// Pompanın eğrisini düzenler; eğrisi yoksa yeni pompa eğrisi oluşturup bağlar.
Future<void> editPumpCurves(BuildContext context, NetEditor ed, String linkId, {bool readOnly = false}) async {
  final l = ed.net.link(linkId);
  if (l == null) return;
  var id = l.curve;
  if ((id.isEmpty || ed.net.curveById(id) == null) && !readOnly) {
    id = ed.net.nextId('C');
    final nid = id;
    ed.edit((m) {
      m.curves.add(NetCurve(id: nid, type: CurveType.pump, pts: [
        [0, 40],
        [0.02, 35],
        [0.04, 24],
      ]));
      m.link(linkId)?.curve = nid;
    });
  }
  if (!context.mounted) return;
  await showCurveManager(context, ed, readOnly: readOnly, focus: id);
}

Future<void> showCurveManager(BuildContext context, NetEditor ed, {bool readOnly = false, String? focus}) {
  final t = T.of(context);
  return showNetPanel(context, t('Eğriler', 'Curves'), (c) => _CurveManager(ed: ed, ro: readOnly, focus: focus));
}

class _CurveManager extends StatefulWidget {
  const _CurveManager({required this.ed, required this.ro, this.focus});
  final NetEditor ed;
  final bool ro;
  final String? focus;

  @override
  State<_CurveManager> createState() => _CurveManagerState();
}

class _CurveManagerState extends State<_CurveManager> {
  String? _sel;

  @override
  void initState() {
    super.initState();
    _sel = widget.focus ?? (widget.ed.net.curves.isEmpty ? null : widget.ed.net.curves.first.id);
  }

  NetEditor get ed => widget.ed;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return ListenableBuilder(
      listenable: ed,
      builder: (context, _) {
        final curves = ed.net.curves;
        final cur = _sel == null ? null : ed.net.curveById(_sel!);
        return ListView(padding: const EdgeInsets.all(16), children: [
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final c in curves)
              ChoiceChip(
                label: Text(c.id),
                selected: c.id == _sel,
                onSelected: (_) => setState(() => _sel = c.id),
              ),
            if (!widget.ro)
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(t('Yeni eğri', 'New curve')),
                onPressed: () {
                  final id = ed.net.nextId('C');
                  ed.edit((m) => m.curves.add(NetCurve(id: id, pts: [
                        [0, 30],
                        [0.01, 25],
                        [0.02, 15],
                      ])));
                  setState(() => _sel = id);
                },
              ),
          ]),
          const SizedBox(height: 16),
          if (cur == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                t('Henüz eğri yok. Pompa, verim, tank hacmi veya vana eğrisi ekleyin.',
                    'No curves yet. Add a pump, efficiency, tank volume or valve curve.'),
                textAlign: TextAlign.center,
              ),
            )
          else
            ..._editor(context, t, cur),
        ]);
      },
    );
  }

  List<Widget> _editor(BuildContext context, T t, NetCurve c) {
    final (qx, qy, lx, ly) = curveAxes(t, c.type);
    final used = [
      for (final l in ed.net.links)
        if (l.curve == c.id || l.effCurve == c.id || l.npshrCurve == c.id) l.id,
      for (final n in ed.net.nodes)
        if (n.tVolCurve == c.id) n.id,
    ];
    final problem = c.type == CurveType.pump ? pumpCurveIssue(t, c) : null;
    return [
      Row(children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: c.type,
            isExpanded: true,
            decoration: InputDecoration(labelText: t('Eğri türü', 'Curve type'), border: const OutlineInputBorder()),
            items: [for (final ty in CurveType.all) DropdownMenuItem(value: ty, child: Text(curveTypeName(t, ty)))],
            onChanged: widget.ro ? null : (v) => ed.edit((m) => m.curveById(c.id)!.type = v ?? c.type),
          ),
        ),
        if (!widget.ro)
          IconButton(
            tooltip: t('Eğriyi sil', 'Delete curve'),
            icon: const Icon(Icons.delete_outline),
            onPressed: () {
              ed.edit((m) {
                m.curves.removeWhere((x) => x.id == c.id);
                for (final l in m.links) {
                  if (l.curve == c.id) l.curve = '';
                  if (l.effCurve == c.id) l.effCurve = '';
                  if (l.npshrCurve == c.id) l.npshrCurve = '';
                }
                for (final n in m.nodes) {
                  if (n.tVolCurve == c.id) n.tVolCurve = '';
                }
              });
              setState(() => _sel = null);
            },
          ),
      ]),
      const SizedBox(height: 10),
      TextFormField(
        key: ValueKey('cnote.${c.id}'),
        initialValue: c.note,
        enabled: !widget.ro,
        decoration: InputDecoration(labelText: t('Açıklama', 'Description'), border: const OutlineInputBorder()),
        onChanged: (s) => ed.set('cnote.${c.id}', (m) => m.curveById(c.id)!.note = s),
      ),
      if (used.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(t('Kullanan: ${used.join(', ')}', 'Used by: ${used.join(', ')}'),
              style: Theme.of(context).textTheme.bodySmall),
        ),
      const SizedBox(height: 12),
      Semantics(
        label: t('Eğri grafiği', 'Curve chart'),
        child: SizedBox(
          height: 200,
          child: CustomPaint(
            size: Size.infinite,
            painter: CurveChartPainter(
              series: [c.pts],
              xLabel: lx,
              yLabel: ly,
              xFmt: (v) => _fmtAxis(context, qx, v),
              yFmt: (v) => _fmtAxis(context, qy, v),
              colors: [Theme.of(context).colorScheme.primary],
              cs: Theme.of(context).colorScheme,
            ),
          ),
        ),
      ),
      if (problem != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Icon(Icons.warning_amber, color: Theme.of(context).colorScheme.error, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(problem, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          ]),
        ),
      SectionTitle(t('Noktalar', 'Points')),
      for (var i = 0; i < c.pts.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 28, child: Padding(padding: const EdgeInsets.only(top: 14), child: Text('${i + 1}'))),
            Expanded(child: _axisField(context, 'cx.${c.id}.$i', qx, lx, c.pts[i][0], (m, v) => m.curveById(c.id)!.pts[i][0] = v)),
            const SizedBox(width: 8),
            Expanded(child: _axisField(context, 'cy.${c.id}.$i', qy, ly, c.pts[i][1], (m, v) => m.curveById(c.id)!.pts[i][1] = v)),
            if (!widget.ro)
              IconButton(
                tooltip: t('Noktayı sil', 'Remove point'),
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: c.pts.length <= 1 ? null : () => ed.edit((m) => m.curveById(c.id)!.pts.removeAt(i)),
              ),
          ]),
        ),
      if (!widget.ro)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.add),
            label: Text(t('Nokta ekle', 'Add point')),
            onPressed: () => ed.edit((m) {
              final p = m.curveById(c.id)!.pts;
              final last = p.isEmpty ? [0.0, 0.0] : p.last;
              final dx = p.length >= 2 ? (p.last[0] - p[p.length - 2][0]) : (last[0] == 0 ? 0.01 : last[0] * 0.25);
              p.add([last[0] + (dx <= 0 ? 0.01 : dx), last[1]]);
            }),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          c.type == CurveType.pump
              ? t('1 nokta: tasarım noktası (EPANET 3 noktalı eğri üretir). 3 nokta: kapalı vana, tasarım, en yüksek debi. Daha çok nokta: parça parça doğrusal.',
                  '1 point: design point (EPANET builds a 3-point curve). 3 points: shut-off, design, maximum flow. More points: piecewise linear.')
              : t('x değerleri artan sırada olmalı.', 'x values must increase.'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ];
  }

  Widget _axisField(BuildContext context, String key, String q, String label, double v, void Function(Network, double) f) {
    if (q.isEmpty) {
      return NumField(
        key: ValueKey(key),
        value: v,
        label: label,
        enabled: !widget.ro,
        dense: true,
        onChanged: (x) => ed.set(key, (m) => f(m, x)),
      );
    }
    return UnitField(
      key: ValueKey(key),
      quantity: q,
      si: v,
      label: label,
      enabled: !widget.ro,
      onChanged: (x) {
        if (x != null) ed.set(key, (m) => f(m, x));
      },
    );
  }
}

String _fmtAxis(BuildContext context, String q, double v) {
  if (q.isEmpty) return T.of(context).trim(v, 2);
  return fmtQ(context, q, v, withUnit: false);
}

/// Pompa eğrisi sorunu (yerel denetim; hesap öncesi kontrol ayrıca yapılır).
String? pumpCurveIssue(T t, NetCurve c) {
  final p = c.pts;
  if (p.isEmpty) return t('Eğride nokta yok.', 'The curve has no points.');
  for (var i = 1; i < p.length; i++) {
    if (p[i][0] <= p[i - 1][0]) return t('Debiler artan sırada olmalı.', 'Flows must increase.');
    if (p[i][1] >= p[i - 1][1]) return t('Basma yüksekliği debi arttıkça azalmalı.', 'Head must fall as flow rises.');
  }
  if (p.length == 2) return t('2 noktalı eğri EPANET\'te kabul edilmez; 1 veya ≥3 nokta girin.', 'EPANET does not accept a 2-point curve; enter 1 or ≥3 points.');
  return null;
}

// ---------------------------------------------------------------- grafik

/// Basit XY çizgi grafiği (eksen, ızgara, seriler, isteğe bağlı işaretli nokta).
class CurveChartPainter extends CustomPainter {
  CurveChartPainter({
    required this.series,
    required this.xLabel,
    required this.yLabel,
    required this.xFmt,
    required this.yFmt,
    required this.colors,
    required this.cs,
    this.marker,
    this.cursorX,
    this.dashed = const {},
    this.yZero = true,
  });
  final List<List<List<double>>> series;
  final String xLabel, yLabel;
  final String Function(double) xFmt, yFmt;
  final List<Color> colors;
  final ColorScheme cs;
  final Offset? marker; // veri koordinatında işaretli nokta (çalışma noktası)
  final double? cursorX; // düşey imleç (zaman)
  final Set<int> dashed;
  final bool yZero;

  @override
  void paint(Canvas canvas, Size size) {
    const l = 52.0, r = 26.0, top = 10.0, b = 34.0;
    final w = size.width - l - r, h = size.height - top - b;
    if (w <= 10 || h <= 10) return;
    var x0 = double.infinity, x1 = -double.infinity, y0 = double.infinity, y1 = -double.infinity;
    for (final s in series) {
      for (final p in s) {
        if (!p[0].isFinite || !p[1].isFinite) continue;
        x0 = math.min(x0, p[0]);
        x1 = math.max(x1, p[0]);
        y0 = math.min(y0, p[1]);
        y1 = math.max(y1, p[1]);
      }
    }
    if (marker != null) {
      x0 = math.min(x0, marker!.dx);
      x1 = math.max(x1, marker!.dx);
      y0 = math.min(y0, marker!.dy);
      y1 = math.max(y1, marker!.dy);
    }
    final axis = Paint()
      ..color = cs.outline
      ..strokeWidth = 1;
    final grid = Paint()
      ..color = cs.outlineVariant.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    if (!x0.isFinite) {
      canvas.drawLine(Offset(l, top + h), Offset(l + w, top + h), axis);
      return;
    }
    if (yZero && y0 > 0) y0 = 0;
    if (x1 - x0 < 1e-12) {
      x1 = x0 + 1;
    }
    if (y1 - y0 < 1e-12) {
      y1 = y0 + 1;
    }
    final py = (y1 - y0) * 0.08;
    y1 += py;
    if (!yZero || y0 < 0) y0 -= py;
    Offset tr(double x, double y) => Offset(l + (x - x0) / (x1 - x0) * w, top + h - (y - y0) / (y1 - y0) * h);
    final ts = TextStyle(color: cs.onSurfaceVariant, fontSize: 10, fontFeatures: const [FontFeature.tabularFigures()]);
    void text(String s, Offset p, {bool right = false, bool center = false}) {
      final tp = TextPainter(text: TextSpan(text: s, style: ts), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, p - Offset(right ? tp.width : (center ? tp.width / 2 : 0), tp.height / 2));
    }

    for (var i = 0; i <= 4; i++) {
      final yv = y0 + (y1 - y0) * i / 4;
      final p = tr(x0, yv);
      canvas.drawLine(p, Offset(l + w, p.dy), grid);
      text(yFmt(yv), Offset(l - 4, p.dy), right: true);
      final xv = x0 + (x1 - x0) * i / 4;
      final q = tr(xv, y0);
      canvas.drawLine(Offset(q.dx, top), Offset(q.dx, top + h), grid);
      text(xFmt(xv), Offset(q.dx, top + h + 9), center: true);
    }
    canvas.drawLine(Offset(l, top), Offset(l, top + h), axis);
    canvas.drawLine(Offset(l, top + h), Offset(l + w, top + h), axis);
    text(xLabel, Offset(l + w / 2, size.height - 7), center: true);
    canvas.save();
    canvas.translate(10, top + h / 2);
    canvas.rotate(-math.pi / 2);
    text(yLabel, Offset.zero, center: true);
    canvas.restore();

    for (var k = 0; k < series.length; k++) {
      final s = series[k].where((p) => p[0].isFinite && p[1].isFinite).toList();
      if (s.isEmpty) continue;
      final c = colors[k % colors.length];
      final pen = Paint()
        ..color = c
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      if (dashed.contains(k)) {
        for (var i = 0; i < s.length - 1; i += 2) {
          canvas.drawLine(tr(s[i][0], s[i][1]), tr(s[i + 1][0], s[i + 1][1]), pen);
        }
      } else {
        final path = Path();
        for (var i = 0; i < s.length; i++) {
          final p = tr(s[i][0], s[i][1]);
          i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, pen);
      }
      if (s.length <= 12) {
        for (final p in s) {
          canvas.drawCircle(tr(p[0], p[1]), 3.5, Paint()..color = c);
        }
      }
    }
    if (cursorX != null && cursorX! >= x0 && cursorX! <= x1) {
      final p = tr(cursorX!, y0);
      canvas.drawLine(Offset(p.dx, top), Offset(p.dx, top + h), Paint()
        ..color = cs.tertiary
        ..strokeWidth = 1.5);
    }
    if (marker != null) {
      final p = tr(marker!.dx, marker!.dy);
      canvas.drawCircle(p, 7, Paint()..color = cs.surface);
      canvas.drawCircle(p, 7, Paint()
        ..color = cs.error
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5);
    }
  }

  @override
  bool shouldRepaint(CurveChartPainter o) => true;
}

// ---------------------------------------------------------------- desenler

Future<void> showPatternManager(BuildContext context, NetEditor ed, {bool readOnly = false}) {
  final t = T.of(context);
  return showNetPanel(context, t('Zaman desenleri', 'Time patterns'), (c) => _PatternManager(ed: ed, ro: readOnly));
}

class _PatternManager extends StatefulWidget {
  const _PatternManager({required this.ed, required this.ro});
  final NetEditor ed;
  final bool ro;

  @override
  State<_PatternManager> createState() => _PatternManagerState();
}

class _PatternManagerState extends State<_PatternManager> {
  String? _sel;
  NetEditor get ed => widget.ed;

  @override
  void initState() {
    super.initState();
    _sel = ed.net.patterns.isEmpty ? null : ed.net.patterns.first.id;
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return ListenableBuilder(
      listenable: ed,
      builder: (context, _) {
        final p = _sel == null ? null : ed.net.patternById(_sel!);
        final step = ed.net.options.patternStep;
        return ListView(padding: const EdgeInsets.all(16), children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final x in ed.net.patterns)
              ChoiceChip(label: Text(x.id), selected: x.id == _sel, onSelected: (_) => setState(() => _sel = x.id)),
            if (!widget.ro)
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(t('Yeni desen', 'New pattern')),
                onPressed: () {
                  final id = ed.net.nextId('PT');
                  ed.edit((m) => m.patterns.add(NetPattern(id: id, mult: List.filled(24, 1.0))));
                  setState(() => _sel = id);
                },
              ),
          ]),
          const SizedBox(height: 16),
          if (p == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                t('Desen, talebi veya rezervuar yükünü zamana göre çarpar. Süreli simülasyonda kullanılır.',
                    'A pattern multiplies demand or reservoir head over time. Used in extended-period runs.'),
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            SizedBox(
              height: 160,
              child: CustomPaint(
                size: Size.infinite,
                painter: _BarsPainter(p.mult, Theme.of(context).colorScheme),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              t('${p.mult.length} adım × ${step ~/ 60} dk = ${(p.mult.length * step / 3600).toStringAsFixed(1)} saat (sonra başa döner)',
                  '${p.mult.length} steps × ${step ~/ 60} min = ${(p.mult.length * step / 3600).toStringAsFixed(1)} h (then repeats)'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _MultText(
              key: ValueKey('pm.${p.id}'),
              mult: p.mult,
              ro: widget.ro,
              onChanged: (v) => ed.set('pm.${p.id}', (m) => m.patternById(p.id)!.mult = v),
            ),
            if (!widget.ro)
              Wrap(spacing: 8, children: [
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline),
                  label: Text(t('Deseni sil', 'Delete pattern')),
                  onPressed: () {
                    ed.edit((m) {
                      m.patterns.removeWhere((x) => x.id == p.id);
                      for (final n in m.nodes) {
                        for (final d in n.demands) {
                          if (d.pattern == p.id) d.pattern = '';
                        }
                        if (n.headPattern == p.id) n.headPattern = '';
                      }
                      for (final l in m.links) {
                        if (l.speedPattern == p.id) l.speedPattern = '';
                      }
                    });
                    setState(() => _sel = null);
                  },
                ),
              ]),
          ],
        ]);
      },
    );
  }
}

class _MultText extends StatefulWidget {
  const _MultText({super.key, required this.mult, required this.onChanged, required this.ro});
  final List<double> mult;
  final ValueChanged<List<double>> onChanged;
  final bool ro;

  @override
  State<_MultText> createState() => _MultTextState();
}

class _MultTextState extends State<_MultText> {
  late final TextEditingController _c =
      TextEditingController(text: widget.mult.map((v) => v.toString().replaceFirst(RegExp(r'\.0$'), '')).join(' '));
  String? _err;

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
      enabled: !widget.ro,
      maxLines: 4,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.;\s\n]'))],
      decoration: InputDecoration(
        labelText: t('Çarpanlar (boşluk veya ; ile)', 'Multipliers (space or ; separated)'),
        errorText: _err,
        border: const OutlineInputBorder(),
      ),
      onChanged: (s) {
        final parts = s.split(RegExp(r'[\s;]+')).where((x) => x.isNotEmpty).toList();
        final v = [for (final x in parts) double.tryParse(x)];
        if (v.isEmpty || v.any((x) => x == null || x < 0)) {
          setState(() => _err = t('Negatif olmayan sayılar girin.', 'Enter non-negative numbers.'));
          return;
        }
        setState(() => _err = null);
        widget.onChanged(v.cast<double>());
      },
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.v, this.cs);
  final List<double> v;
  final ColorScheme cs;

  @override
  void paint(Canvas canvas, Size size) {
    if (v.isEmpty) return;
    final mx = math.max(v.reduce(math.max), 1e-9);
    final w = size.width / v.length;
    final p = Paint()..color = cs.primary.withValues(alpha: 0.8);
    for (var i = 0; i < v.length; i++) {
      final h = v[i] / mx * (size.height - 14);
      canvas.drawRect(Rect.fromLTWH(i * w + 1, size.height - h, math.max(w - 2, 1), h), p);
    }
    final one = size.height - 1 / mx * (size.height - 14);
    canvas.drawLine(Offset(0, one), Offset(size.width, one), Paint()
      ..color = cs.outline
      ..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(_BarsPainter o) => true;
}

// ---------------------------------------------------------------- kontroller

Future<void> showControlManager(BuildContext context, NetEditor ed, {bool readOnly = false}) {
  final t = T.of(context);
  return showNetPanel(context, t('Basit kontroller', 'Simple controls'), (c) => _ControlManager(ed: ed, ro: readOnly));
}

class _ControlManager extends StatelessWidget {
  const _ControlManager({required this.ed, required this.ro});
  final NetEditor ed;
  final bool ro;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return ListenableBuilder(
      listenable: ed,
      builder: (context, _) {
        final net = ed.net;
        final linkIds = [for (final l in net.links) if (!l.isPipe || l.status != PipeStatus.cv) l.id];
        final nodeIds = [for (final n in net.nodes) n.id];
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text(
            t('Bir pompayı, vanayı veya boruyu tank seviyesine, düğüm basıncına ya da zamana göre açar, kapatır veya ayarlar.',
                'Opens, closes or sets a pump, valve or pipe from a tank level, a node pressure or the time.'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          if (net.controls.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(t('Kontrol yok.', 'No controls.'), textAlign: TextAlign.center),
            ),
          for (var i = 0; i < net.controls.length; i++) _row(context, t, i, linkIds, nodeIds),
          if (!ro && linkIds.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.add),
                label: Text(t('Kontrol ekle', 'Add control')),
                onPressed: () => ed.edit((m) => m.controls.add(NetControl(
                    link: linkIds.first,
                    action: 'closed',
                    cond: 'above',
                    node: m.nodes.firstWhere((n) => n.isTank, orElse: () => m.nodes.first).id,
                    value: 3))),
              ),
            ),
          if (net.rules.trim().isNotEmpty) ...[
            SectionTitle(t('Kurallar (ham)', 'Rules (raw)')),
            Text(net.rules, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ],
        ]);
      },
    );
  }

  Widget _row(BuildContext context, T t, int i, List<String> linkIds, List<String> nodeIds) {
    final c = ed.net.controls[i];
    void upd(void Function(NetControl c) f) => ed.edit((m) => f(m.controls[i]));
    final node = ed.net.node(c.node);
    final timeCond = c.cond == 'time' || c.cond == 'clock';
    final link = ed.net.link(c.link);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          Row(children: [
            Checkbox(value: c.enabled, onChanged: ro ? null : (v) => upd((c) => c.enabled = v ?? true)),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: linkIds.contains(c.link) ? c.link : null,
                isExpanded: true,
                decoration: InputDecoration(labelText: t('Bağlantı', 'Link'), border: const OutlineInputBorder()),
                items: [for (final id in linkIds) DropdownMenuItem(value: id, child: Text(id))],
                onChanged: ro ? null : (v) => upd((c) => c.link = v ?? c.link),
              ),
            ),
            if (!ro)
              IconButton(
                tooltip: t('Kontrolü sil', 'Delete control'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () => ed.edit((m) => m.controls.removeAt(i)),
              ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: c.action,
                isExpanded: true,
                decoration: InputDecoration(labelText: t('Eylem', 'Action'), border: const OutlineInputBorder()),
                items: [
                  DropdownMenuItem(value: 'open', child: Text(t('Aç', 'Open'))),
                  DropdownMenuItem(value: 'closed', child: Text(t('Kapat', 'Close'))),
                  DropdownMenuItem(value: 'set', child: Text(t('Ayarla', 'Set'))),
                ],
                onChanged: ro ? null : (v) => upd((c) => c.action = v ?? c.action),
              ),
            ),
            if (c.action == 'set') ...[
              const SizedBox(width: 8),
              Expanded(
                child: NumField(
                  key: ValueKey('ctl.s.$i'),
                  value: c.setting,
                  label: link?.isPump == true ? t('Devir oranı', 'Speed ratio') : t('Ayar (SI)', 'Setting (SI)'),
                  enabled: !ro,
                  onChanged: (v) => ed.set('ctl.s.$i', (m) => m.controls[i].setting = v),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: c.cond,
                isExpanded: true,
                decoration: InputDecoration(labelText: t('Koşul', 'Condition'), border: const OutlineInputBorder()),
                items: [
                  DropdownMenuItem(value: 'above', child: Text(t('Düğüm üstünde', 'Node above'))),
                  DropdownMenuItem(value: 'below', child: Text(t('Düğüm altında', 'Node below'))),
                  DropdownMenuItem(value: 'time', child: Text(t('Başlangıçtan sonra', 'After start'))),
                  DropdownMenuItem(value: 'clock', child: Text(t('Saatte', 'At clock time'))),
                ],
                onChanged: ro ? null : (v) => upd((c) => c.cond = v ?? c.cond),
              ),
            ),
            if (!timeCond) ...[
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: nodeIds.contains(c.node) ? c.node : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: t('Düğüm', 'Node'), border: const OutlineInputBorder()),
                  items: [for (final id in nodeIds) DropdownMenuItem(value: id, child: Text(id))],
                  onChanged: ro ? null : (v) => upd((c) => c.node = v ?? c.node),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 8),
          if (timeCond)
            NumField(
              key: ValueKey('ctl.v.$i.t'),
              value: c.value / 3600,
              label: t('Zaman', 'Time'),
              suffix: 'h',
              min: 0,
              enabled: !ro,
              onChanged: (v) => ed.set('ctl.v.$i', (m) => m.controls[i].value = v * 3600),
            )
          else
            UnitField(
              key: ValueKey('ctl.v.$i.${node?.isTank == true}'),
              quantity: node?.isTank == true ? 'level' : 'pressure',
              si: c.value,
              label: node?.isTank == true ? t('Seviye', 'Level') : t('Basınç', 'Pressure'),
              enabled: !ro,
              onChanged: (v) {
                if (v != null) ed.set('ctl.v.$i', (m) => m.controls[i].value = v);
              },
            ),
        ]),
      ),
    );
  }
}

/// Bir büyüklüğün kullanıcı birim sembolü (lejant ve tablolar için).
String unitSymbol(BuildContext context, String q) {
  final s = settingsOf(context);
  final id = s.unitFor(q);
  return quantity(q).find(id)?.symbol ?? id;
}
