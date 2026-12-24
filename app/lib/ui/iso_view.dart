import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/advisor.dart';
import '../core/catalog.dart';
import '../core/fitting_snapshot.dart';
import '../core/friction_limits.dart';
import '../core/hydraulics.dart';
import '../core/model.dart';
import '../core/profile.dart';
import '../core/settings.dart';
import 'common.dart';
import 'friction_units.dart';
import 'image_copy.dart';
import 'iso_bom.dart';
import 'iso_shapes.dart';
import 'iso_tech.dart';
import 'unit_field.dart' show settingsOf;

class IsoSeg {
  final ElRow row;
  final Offset a;
  final Offset b;
  final Offset? stub; // te'nin kullanılmayan ağzı
  final String? label;

  /// World (layout space) points of [a], [b] and [stub].
  final Vec3 wa;
  final Vec3 wb;
  final Vec3? ws;

  /// Bir önceki / sonraki elemanın sırası (-1: yok). Kolun ilk elemanından önce te gelir.
  final int prev;
  final int next;
  const IsoSeg(this.row, this.a, this.b, this.stub, this.label,
      {this.prev = -1, this.next = -1, this.wa = const Vec3(0, 0, 0), this.wb = const Vec3(0, 0, 0), this.ws});
  Offset get mid => (a + b) / 2;
}

/// Çizimde dokunulan yer: eleman ve te'nin boş ikinci ağzı mı ([side]).
typedef IsoHit = ({String id, bool side});

/// Bir kolun ucu.
class IsoEnd {
  final LineRun line;
  final Offset at;
  final double angle;
  const IsoEnd(this.line, this.at, this.angle);
}

class IsoLayout {
  final List<IsoSeg> segs;
  final Offset start;

  /// Ana hattın ve kolların uçları (`CalcResult.lines` sırasıyla).
  final List<IsoEnd> ends;
  final int critical;

  /// Pixels per layout unit and screen offset: `screen = isoProject(w)·scale + off`.
  final double scale;
  final Offset off;
  const IsoLayout(this.segs, this.start, this.ends, this.critical,
      {this.scale = 1, this.off = Offset.zero});

  IsoProjection get proj => IsoProjection(scale, off);

  /// Dokunulan noktaya en yakın eleman.
  IsoHit? hit(Offset p, {double tolerance = 30}) {
    IsoHit? best;
    var bestD = tolerance;
    void test(double d, String id, bool side) {
      if (d < bestD) {
        bestD = d;
        best = (id: id, side: side);
      }
    }

    for (final s in segs) {
      final d = _distToSeg(p, s.a, s.b);
      // boru dışı elemanlar küçük olduğu için öncelikli
      test(s.row.el.type == 'pipe' ? d : d * 0.6 - 2, s.row.el.id, false);
      if (s.stub != null) test((p - s.stub!).distance * 0.6, s.row.el.id, true);
    }
    return best;
  }
}

double _distToSeg(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final l2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (l2 < 1e-6) return (p - a).distance;
  final tt = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l2).clamp(0.0, 1.0);
  return (p - (a + ab * tt)).distance;
}

/// Ölçeksiz izometri: boru boyu logaritmik sıkıştırılır, ekipman sabit boydadır.
/// [u]: uzunluk etiketlerinin birimi.
IsoLayout layoutIso(CalcResult r, Size size, T t,
    {double pad = 44, FrictionUnits u = const FrictionUnits(null)}) {
  final raw = <(ElRow, Vec3, Vec3, Vec3?, String?)>[];
  final lineEnd = <Vec3>[];
  final lastSizes = <int, String>{}; // te sırası -> kolun başındaki etiketli çap
  for (final l in r.lines) {
    // kol, te'nin merkezinden başlar
    var pos = l.isMain ? const Vec3(0, 0, 0) : raw[l.teeAt].$2;
    var lastSize = lastSizes[l.teeAt];
    for (final (k, row) in l.rows.indexed) {
      final e = row.el;
      final a = pos;
      Vec3? stub;
      String? label;
      switch (e.type) {
        case 'pipe':
          pos = pos + row.dirIn * (1.0 + 1.4 * math.log(1 + e.len) / math.ln10);
          final sz = row.spec.short;
          final len = u.trimU(t, 'length', e.len);
          label = sz == lastSize ? len : '$sz · $len';
          lastSize = sz;
        case 'elbow':
          break;
        case 'tee':
          if (e.side.isEmpty) {
            stub = pos + (row.side?.dirOut ?? row.dirIn) * 0.55;
            if (row.qDraw > 0) label = 'Q ${u.trimFlow(t, row.qDraw)}';
          }
          if (lastSize != null) lastSizes[l.first + k] = lastSize;
        default:
          pos = pos + row.dirIn * 1.0;
          if (e.type == 'fit' && e.open < 100) label = t('%${e.open.round()}', '${e.open.round()}%');
      }
      raw.add((row, a, pos, stub, label));
    }
    lineEnd.add(pos);
  }

  final pts = <Offset>[
    isoProject(const Vec3(0, 0, 0)),
    for (final s in raw) ...[
      isoProject(s.$2),
      isoProject(s.$3),
      if (s.$4 != null) isoProject(s.$4!)
    ],
  ];
  var minX = pts.first.dx, maxX = pts.first.dx, minY = pts.first.dy, maxY = pts.first.dy;
  for (final p in pts) {
    minX = math.min(minX, p.dx);
    maxX = math.max(maxX, p.dx);
    minY = math.min(minY, p.dy);
    maxY = math.max(maxY, p.dy);
  }
  final bw = math.max(maxX - minX, 0.01), bh = math.max(maxY - minY, 0.01);
  final scale = math.max(
      1.0,
      math.min(
          math.min((size.width - 2 * pad) / bw, (size.height - 2 * pad) / bh), 64.0));
  final off = Offset((size.width - bw * scale) / 2 - minX * scale,
      (size.height - bh * scale) / 2 - minY * scale);
  Offset tr(Vec3 v) => isoProject(v) * scale + off;

  int prevOf(LineRun l, int i) => i > l.first ? i - 1 : l.teeAt;
  int nextOf(LineRun l, int i) => i < l.first + l.rows.length - 1 ? i + 1 : -1;
  return IsoLayout(
    [
      for (final l in r.lines)
        for (var i = l.first; i < l.first + l.rows.length; i++)
          IsoSeg(raw[i].$1, tr(raw[i].$2), tr(raw[i].$3),
              raw[i].$4 == null ? null : tr(raw[i].$4!), raw[i].$5,
              prev: prevOf(l, i),
              next: nextOf(l, i),
              wa: raw[i].$2,
              wb: raw[i].$3,
              ws: raw[i].$4)
    ],
    tr(const Vec3(0, 0, 0)),
    [for (final l in r.lines) IsoEnd(l, tr(lineEnd[l.index]), dirScreenAngle(l.endDir))],
    r.critical,
    scale: scale,
    off: off,
  );
}

// ------------------------------------------------------- colour overlay ---

const _viridis = <Color>[
  Color(0xFF440154), Color(0xFF472D7B), Color(0xFF3B528B), Color(0xFF2C728E),
  Color(0xFF21918C), Color(0xFF28AE80), Color(0xFF5EC962), Color(0xFFADDC30),
  Color(0xFFFDE725),
];

/// Colour-blind safe sequential scale (perceptually uniform), trimmed per
/// theme so both ends stay visible: [f] 0..1.
Color isoScaleColor(double f, bool dark) {
  final t = (dark ? 0.15 + 0.85 * f : 0.88 * f).clamp(0.0, 1.0) * (_viridis.length - 1);
  final i = t.floor().clamp(0, _viridis.length - 2);
  return Color.lerp(_viridis[i], _viridis[i + 1], t - i)!;
}

/// What the drawing shows on top of the line: colour scale + value labels
/// per row and loss stations.
class IsoOverlay {
  /// none | v | unit | p
  final String quantity;
  final String title;
  final String unit;

  /// Per row value (null: drawn in its material colour).
  final List<double?> values;
  final double min;
  final double max;

  /// Legend marks (value, short label), e.g. recommended band limits.
  final List<(double, String)> marks;

  /// Per row value label (pipes only).
  final List<String?> labels;
  final List<Station> stations;
  final List<String> stationLabels;
  final int digits;

  /// Extra legend line (e.g. the recommended band when it is off the scale).
  final String? note;

  const IsoOverlay({
    this.quantity = 'none',
    this.title = '',
    this.unit = '',
    this.values = const [],
    this.min = 0,
    this.max = 1,
    this.marks = const [],
    this.labels = const [],
    this.stations = const [],
    this.stationLabels = const [],
    this.digits = 2,
    this.note,
  });

  bool get coloured => quantity != 'none' && values.any((v) => v != null);

  double frac(double v) => max - min < 1e-12 ? 0.5 : ((v - min) / (max - min)).clamp(0.0, 1.0);
}

/// Builds the overlay for [p] with view options [v].
///
/// [settings] supplies the user's velocity band (colouring, legend marks, note),
/// the unit-loss limits and the pressure reference (gauge / absolute); without
/// it the built-in defaults apply and pressures are the model's gauge values.
IsoOverlay buildIsoOverlay(T t, Project p, CalcResult r, FrictionView v,
    {AppSettings? settings}) {
  final role = lineRoleOf(p);
  final u = FrictionUnits(settings);
  List<Station> st = const [];
  var stLabels = const <String>[];
  if (v.stations && r.rows.isNotEmpty) {
    st = lossProfile(r, step: v.step, p1Bar: p.p1Bar, pumpHead: pumpHeadFor(role, r));
    stLabels = [for (final s in st) '−${u.nu(t, 'head', s.hCum)}'];
  }
  if (v.show == 'none' || r.rows.isEmpty) {
    return IsoOverlay(stations: st, stationLabels: stLabels);
  }
  final n = r.rows.length;
  var values = List<double?>.filled(n, null);
  var marks = <(double, String)>[];
  String title, unit;
  String? note;
  var digits = 2;
  switch (v.show) {
    case 'unit':
      title = t('Birim kayıp', 'Unit loss');
      unit = u.unitLoss;
      // fittings take the unit loss of the pipe run they sit in
      for (final l in r.lines) {
        final end = l.first + l.rows.length;
        double? last;
        for (var i = l.first; i < end; i++) {
          final row = r.rows[i];
          if (row.el.type == 'pipe' && row.len > 0) last = unitLossPer100(row);
          if (row.el.type == 'reducer' || (row.el.type == 'tee' && row.el.spec != null)) {
            last = null;
          }
          values[i] = row.el.type == 'pipe' ? (row.len > 0 ? unitLossPer100(row) : null) : last;
        }
        // fill leading fittings from the first following pipe of the same run
        double? next;
        for (var i = end - 1; i >= l.first; i--) {
          final row = r.rows[i];
          if (row.el.type == 'pipe' && row.len > 0) next = values[i];
          if (values[i] == null && row.el.type != 'pipe') values[i] = next;
          if (row.el.type == 'reducer') next = null;
        }
      }
      final lim = settings == null ? const AdvisorLimits() : advisorLimitsForProject(p, settings);
      marks = [(lim.unitWarn, t.trim(lim.unitWarn)), (lim.unitStrong, t.trim(lim.unitStrong))];
      digits = 1;
    case 'p':
      title = t('Basınç', 'Pressure');
      unit = u.pressureSym;
      final gauge = rowPressures(r, p1Bar: p.p1Bar, pumpHead: pumpHeadFor(role, r));
      values = [for (final g in gauge) u.pressure(g)];
      digits = u.digits('pressure', 2);
      // the local atmosphere: 0 in gauge mode, atm in absolute mode
      final atm = u.pressure(0);
      final mn = values.whereType<double>().fold(double.infinity, math.min);
      if (mn < atm) marks = [(atm, t.trim(atm, 2))];
    default:
      title = t('Hız', 'Velocity');
      unit = u.sym('velocity');
      values = [for (final row in r.rows) u.v('velocity', row.v)];
      digits = u.digits('velocity', 2);
      final band = settings == null ? velocityBand(role, p.nu) : projectBand(p, settings);
      marks = [
        for (final b in [band.min, band.max]) (u.v('velocity', b), u.trim(t, 'velocity', b, 2))
      ];
      note = '${t('Önerilen', 'Recommended')}: ${u.n(t, 'velocity', band.min, 1)}–${u.nu(t, 'velocity', band.max, 1)}';
  }
  final vals = values.whereType<double>().toList();
  if (vals.isEmpty) return IsoOverlay(stations: st, stationLabels: stLabels);
  var mn = vals.reduce(math.min), mx = vals.reduce(math.max);
  final flat = mx - mn < 1e-6 * math.max(1.0, mx.abs());
  for (final m in marks) {
    // keep limits on the legend when they are close to the data (always
    // when all values are equal, so the legend shows where they sit)
    if (m.$1 < mn && (flat || m.$1 > mn - (mx - mn))) mn = m.$1;
    if (m.$1 > mx && (flat || m.$1 < mx + (mx - mn))) mx = m.$1;
  }
  if (mx - mn < 1e-6 * math.max(1.0, mx.abs())) {
    final d = math.max(0.1 * mx.abs(), 0.05);
    mn -= d;
    mx += d;
  }
  final labels = <String?>[
    for (final (i, row) in r.rows.indexed)
      row.el.type == 'pipe' && values[i] != null ? '${t.n(values[i]!, digits)} $unit' : null
  ];
  return IsoOverlay(
    quantity: v.show,
    title: title,
    unit: unit,
    values: values,
    min: mn,
    max: mx,
    marks: [for (final m in marks) if (m.$1 >= mn && m.$1 <= mx) m],
    labels: labels,
    stations: st,
    stationLabels: stLabels,
    digits: digits,
    note: note,
  );
}

// --------------------------------------------------------------- widget ---

class IsoView extends StatefulWidget {
  final CalcResult result;
  final String? selectedId;

  /// Seçim te'nin ikinci çıkışında mı (sonraki eleman kola eklenir).
  final bool selectedSide;
  final ValueChanged<IsoHit?>? onSelect;
  final FrictionView view;
  final IsoOverlay overlay;

  /// Elements to emphasise (e.g. the elements a suggestion changes).
  final Set<String> highlight;

  /// Show the colour legend over the drawing.
  final bool legend;

  /// Projenin debi birimi (te çekiş etiketleri).
  final String flowUnit;
  const IsoView({
    super.key,
    required this.result,
    this.selectedId,
    this.selectedSide = false,
    this.onSelect,
    this.view = const FrictionView(),
    this.overlay = const IsoOverlay(),
    this.highlight = const {},
    this.legend = true,
    this.flowUnit = 'm³/h',
  });

  @override
  State<IsoView> createState() => _IsoViewState();
}

class _IsoViewState extends State<IsoView> {
  final _tc = TransformationController();
  double _zoom = 1;

  @override
  void initState() {
    super.initState();
    _tc.addListener(() {
      final z = _tc.value.getMaxScaleOnAxis();
      // repaint labels only when the zoom changes noticeably
      final bucket = (z * 4).round() / 4;
      if (bucket != _zoom) setState(() => _zoom = bucket);
    });
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final w = widget;
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      final units = FrictionUnits(settingsOf(context), projectFlowUnit: w.flowUnit);
      final tech = w.view.technical;
      // teknik çizimde ölçü ve notlar için kenarda daha çok yer kalır
      final layout = layoutIso(w.result, size, t, u: units, pad: tech ? math.min(84, size.shortestSide * 0.2) : 44);
      final paint = RepaintBoundary(
        child: CustomPaint(
          size: size,
          painter: _IsoPainter(layout, w.selectedId, cs, t, w.view, w.overlay, w.highlight,
              Theme.of(context).textTheme.labelSmall ?? const TextStyle(),
              w.onSelect == null ? 1 : _zoom,
              selectedSide: w.selectedSide,
              openMarks: w.onSelect != null,
              units: units,
              bom: tech ? buildBom(t, w.result, units) : Bom.empty),
        ),
      );
      final legend = w.legend && w.overlay.coloured
          ? Positioned(
              right: 8,
              bottom: 8,
              child: IsoLegend(overlay: w.overlay, compact: size.width < 560))
          : null;
      if (w.onSelect == null) {
        return Stack(children: [paint, ?legend]);
      }
      return Stack(children: [
        Semantics(
          label: t('İzometrik hat çizimi', 'Isometric line drawing'),
          child: InteractiveViewer(
            transformationController: _tc,
            maxScale: 5,
            minScale: 0.8,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => w.onSelect!(layout.hit(d.localPosition)),
              child: paint,
            ),
          ),
        ),
        ?legend,
      ]);
    });
  }
}

/// Colour legend: gradient bar, min / max and marked limits.
class IsoLegend extends StatelessWidget {
  final IsoOverlay overlay;
  final bool compact;
  const IsoLegend({super.key, required this.overlay, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final o = overlay;
    final dark = cs.brightness == Brightness.dark;
    final style = TextStyle(
        fontSize: 11.5,
        color: cs.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()]);
    return Semantics(
      label: '${o.title}: ${t.n(o.min, o.digits)} – ${t.n(o.max, o.digits)} ${o.unit}',
      child: Container(
        width: compact ? 150 : 188,
        padding: compact ? const EdgeInsets.fromLTRB(8, 5, 8, 4) : const EdgeInsets.fromLTRB(10, 7, 10, 6),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLowest.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(o.unit.contains('(') ? '${o.title} ${o.unit}' : '${o.title} (${o.unit})',
              style: TextStyle(fontSize: compact ? 11 : 12, fontWeight: FontWeight.w700, color: cs.onSurface)),
          SizedBox(height: compact ? 2 : 5),
          SizedBox(
            height: 22,
            child: CustomPaint(
                painter: _LegendBar(o, dark, cs, Theme.of(context).textTheme.labelSmall ?? const TextStyle())),
          ),
          Row(children: [
            Text(t.n(o.min, o.digits), style: style),
            const Spacer(),
            Text(t.n(o.max, o.digits), style: style),
          ]),
          if (o.note != null && !compact) Text(o.note!, style: style),
        ]),
      ),
    );
  }
}

class _LegendBar extends CustomPainter {
  final IsoOverlay o;
  final bool dark;
  final ColorScheme cs;
  final TextStyle base;
  _LegendBar(this.o, this.dark, this.cs, this.base);

  @override
  void paint(Canvas canvas, Size size) {
    const h = 9.0;
    final bar = RRect.fromRectAndRadius(
        Rect.fromLTWH(0, size.height - h, size.width, h), const Radius.circular(4));
    canvas.drawRRect(
        bar,
        Paint()
          ..shader = LinearGradient(colors: [
            for (var i = 0; i <= 8; i++) isoScaleColor(i / 8, dark)
          ]).createShader(bar.outerRect));
    for (final m in o.marks) {
      final x = o.frac(m.$1) * size.width;
      canvas.drawLine(Offset(x, size.height - h - 3), Offset(x, size.height),
          Paint()
            ..color = cs.onSurface
            ..strokeWidth = 1.5);
      final tp = TextPainter(
          text: TextSpan(
              text: m.$2,
              style: base.copyWith(fontSize: 10, fontWeight: FontWeight.w700, color: cs.onSurface)),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(canvas,
          Offset((x - tp.width / 2).clamp(0, size.width - tp.width), size.height - h - 3 - tp.height));
    }
  }

  @override
  bool shouldRepaint(covariant _LegendBar old) => old.o != o || old.dark != dark;
}

// -------------------------------------------------------------- painter ---

class _IsoPainter extends CustomPainter {
  final IsoLayout l;
  final String? selectedId;
  final ColorScheme cs;
  final T t;
  final FrictionView view;
  final IsoOverlay ov;
  final Set<String> highlight;
  final TextStyle base;
  final double zoom;
  final bool selectedSide;

  /// Te'nin boş ağzında "+" (buradan devam edilebilir).
  final bool openMarks;
  final FrictionUnits units;
  final Bom bom;
  _IsoPainter(this.l, this.selectedId, this.cs, this.t, this.view, this.ov, this.highlight,
      this.base, this.zoom, {this.selectedSide = false, this.openMarks = false,
      this.units = const FrictionUnits(null), this.bom = Bom.empty});

  bool get _flat => view.schematic || view.technical;

  bool get _dark => cs.brightness == Brightness.dark;

  /// Label scale: labels keep their screen size while zooming in.
  double get _ls => (1 / zoom).clamp(0.4, 1.0);

  Color? _valueColor(int i) {
    if (!ov.coloured || i >= ov.values.length) return null;
    final v = ov.values[i];
    return v == null ? null : isoScaleColor(ov.frac(v), _dark);
  }

  /// Screen diameter of the pipe drawn for [spec].
  double _w(PipeSpec spec) {
    final base = (l.scale * 0.2).clamp(5.0, 15.0);
    final f = 0.8 + 0.45 * ((spec.idMm - 15) / 285).clamp(0.0, 1.0);
    return base * f;
  }

  @override
  void paint(Canvas canvas, Size size) {
    _axes(canvas, size);
    if (l.segs.isEmpty) return;
    final placed = <Rect>[];
    _glow(canvas);
    if (view.technical) {
      if (openMarks) {
        // düzenleyicide köşelerdeki düğmelerin altına yazı konmaz
        placed.add(const Rect.fromLTWH(0, 0, 104, 114));
        placed.add(Rect.fromLTWH(size.width - 60, 0, 60, 60));
        for (final (_, c) in _openAt()) {
          placed.add(Rect.fromCircle(center: c, radius: 12));
        }
      }
      TechIso(canvas, size, l, cs, base, t, units, bom, _ls, _valueColor, selectedId, placed).paint();
      _stations(canvas, placed);
      for (final (i, s) in l.segs.indexed) {
        if (i < ov.labels.length && ov.labels[i] != null) {
          _label(canvas, s, ov.labels[i]!, placed, above: false, swatch: _valueColor(i));
        }
      }
      _openMarks(canvas);
      return;
    }
    if (view.schematic) {
      _schematic(canvas);
    } else {
      _illustrated(canvas);
    }
    _stations(canvas, placed);
    for (final (i, s) in l.segs.indexed) {
      if (s.label != null) {
        if (s.row.el.type == 'tee' && s.stub != null) {
          _stubLabel(canvas, s, s.label!, placed);
        } else {
          _label(canvas, s, s.label!, placed, above: true);
        }
      }
      if (i < ov.labels.length && ov.labels[i] != null) {
        _label(canvas, s, ov.labels[i]!, placed, above: false, swatch: _valueColor(i));
      }
    }
    _openMarks(canvas);
    _ends(canvas, placed);
  }

  void _glow(Canvas canvas) {
    for (final s in l.segs) {
      final id = s.row.el.id;
      final sel = id == selectedId;
      if (sel && selectedSide && s.stub != null) continue; // ağızdaki "+" işaretlenir
      if (!sel && !highlight.contains(id)) continue;
      final w = _w(s.row.spec);
      final hl = Paint()
        ..color = (sel ? cs.secondary : cs.tertiary).withValues(alpha: sel ? 0.30 : 0.26)
        ..strokeWidth = w + (_flat ? 18 : 22)
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      if ((s.a - s.b).distance < 1) {
        canvas.drawCircle(s.a, (w + 22) / 2, Paint()..color = hl.color);
      } else {
        canvas.drawLine(s.a, s.b, hl);
      }
    }
  }

  // ---------------------------------------------------------- 3D mode --

  void _illustrated(Canvas canvas) {
    final pal = IsoPalette.of(cs);
    final pr = l.proj;
    final segs = l.segs;
    final n = segs.length;
    double rW(PipeSpec s) => _w(s) / 2 / (l.scale * isoRadiusScale); // world radius
    IsoMat mat(int i, PipeSpec spec) {
      final c = _valueColor(i);
      return c == null ? pipeMat(spec.isCustom ? 'custom' : spec.series) : IsoMat(c, gloss: 0.3);
    }

    double wlen(IsoSeg s) => (s.wb - s.wa).length;
    // bend tangent lengths at elbows (limited by the neighbouring pieces)
    final tan = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final row = segs[i].row;
      if (row.el.type != 'elbow') continue;
      final th = math.acos(row.dirIn.dot(row.dirOut).clamp(-1.0, 1.0));
      if (th < 1e-3) continue;
      final factor = switch (row.el.kind) { 'lr' => 1.5, 'sr' => 1.0, 'mitre' => 1.0, _ => 0.9 };
      final d = 2 * rW(row.spec);
      var tl = factor * d * math.tan(th / 2);
      if (row.el.kind == 'mitre') tl = d * 0.9;
      final prev = segs[i].prev >= 0 ? wlen(segs[segs[i].prev]) : 0.0;
      final next = segs[i].next >= 0 ? wlen(segs[segs[i].next]) : 0.0;
      tl = math.min(tl, math.min(prev, next) * 0.45);
      tan[i] = tl;
    }
    final sc = IsoScene();
    final collars = IsoScene();
    for (var i = 0; i < n; i++) {
      final s = segs[i];
      final row = s.row;
      final r = rW(row.spec);
      final m = mat(i, row.spec);
      final d = row.dirIn;
      switch (row.el.type) {
        case 'elbow':
          if (tan[i] > 1e-9) {
            final th = math.acos(row.dirIn.dot(row.dirOut).clamp(-1.0, 1.0));
            sc.bend(s.wa, row.dirIn, row.dirOut, r, tan[i] / math.tan(th / 2), m,
                mitre: row.el.kind == 'mitre');
          } else {
            sc.joint(s.wa, r, m);
          }
          if (row.el.kind == 'std' && tan[i] > 1e-9) {
            final hub = IsoMat(Color.lerp(m.base, Colors.white, 0.12)!, gloss: m.gloss);
            final a1 = s.wa - row.dirIn * tan[i], b0 = s.wa + row.dirOut * tan[i];
            collars.tube(a1 - row.dirIn * (r * 0.1), a1 + row.dirIn * (r * 0.36), r * 1.2, hub);
            collars.tube(b0 - row.dirOut * (r * 0.36), b0 + row.dirOut * (r * 0.1), r * 1.2, hub);
          }
        case 'tee':
          final out = row.dirOut;
          final stubDir = row.side?.dirOut ?? d;
          final rOut = rW(row.specOut);
          final branchR = row.el.kind == 'branch' ? rOut : rW(row.side?.specOut ?? row.spec);
          if (s.ws != null) {
            // çekiş varsa ağız açık (akış çıkar), yoksa kör flanşla kapalı
            final open = row.qDraw > 0;
            sc.tube(s.wa, s.ws!, row.el.kind == 'branch' ? r : math.min(branchR, r) * 0.92, m,
                capA: IsoCap.none, capB: open ? IsoCap.open : IsoCap.closed);
            if (!open) {
              collars.tube(s.ws! - stubDir * (r * 0.12), s.ws!, r * 1.55, pal.zinc, bolts: 4);
            }
          }
          final brDir = row.el.kind == 'branch' ? out : stubDir;
          final c1 = IsoMat(Color.lerp(m.base, Colors.white, 0.1)!, gloss: m.gloss);
          collars.tube(s.wa - d * (r * 1.3), s.wa + d * (r * 1.3), r * 1.18, c1);
          collars.tube(s.wa, s.wa + brDir * (r * 1.4), math.min(branchR, r) * 1.18, c1);
        case 'reducer':
          final r2 = rW(row.specOut);
          sc.tube(s.wa, s.wb, r, m, r2: r2, capA: IsoCap.none, capB: IsoCap.none);
        default:
          final len = wlen(s);
          if (len < 1e-9) break;
          var a = s.wa, b = s.wb;
          if (s.prev >= 0 && segs[s.prev].row.el.type == 'elbow') a = a + d * tan[s.prev];
          if (s.next >= 0 && segs[s.next].row.el.type == 'elbow') b = b - d * tan[s.next];
          sc.tube(a, b, r, m,
              capA: s.prev < 0 ? IsoCap.open : IsoCap.none,
              capB: s.next < 0 ? IsoCap.open : IsoCap.none);
      }
    }
    // tek hatta sıra yeterli; kollar birbirinin önünden geçebilir
    sc.draw(canvas, pr, pal, sort: l.ends.length > 1);
    collars.draw(canvas, pr, pal);

    // equipment illustrations on top of the line
    for (var i = 0; i < n; i++) {
      final s = segs[i];
      final row = s.row;
      if (row.el.type != 'fit' && row.el.type != 'custom') continue;
      final spec = IsoSpec.el(row.el, spec: row.spec, out: row.specOut);
      final kPipe = _w(row.spec) / isoRadiusScale;
      final segPx = (s.b - s.a).distance;
      final hl = isoHalfLength(spec);
      final kSeg = segPx * 1.6 / (2 * hl * math.max(0.4, isoProject(row.dirIn).distance));
      final k = math.min(kPipe * 1.35, kSeg);
      IsoShape.paintAt(canvas, s.mid, row.dirIn, k, spec, pal, pipe: mat(i, row.spec));
    }
  }

  // --------------------------------------------------- schematic mode --

  void _schematic(Canvas canvas) {
    final line = Paint()
      ..color = cs.onSurface
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final (i, s) in l.segs.indexed) {
      final sel = s.row.el.id == selectedId;
      line
        ..color = sel ? cs.secondary : (_valueColor(i) ?? cs.onSurface)
        ..strokeWidth = (2.6 + s.row.spec.idMm / 120).clamp(2.6, 6.0) * (ov.coloured ? 1.5 : 1);
      if (s.row.el.type != 'reducer') canvas.drawLine(s.a, s.b, line);
      if (s.stub != null) canvas.drawLine(s.a, s.stub!, line);
    }
    for (final s in l.segs) {
      _symbol(canvas, s, s.row.el.id == selectedId);
    }
  }

  void _symbol(Canvas canvas, IsoSeg s, bool sel) {
    final e = s.row.el;
    final color = sel ? cs.secondary : cs.primary;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round;
    final fillBg = Paint()..color = cs.surface;
    final fill = Paint()..color = color;

    if (e.type == 'pipe') return;
    if (e.type == 'elbow' || e.type == 'tee') {
      canvas.drawCircle(s.a, e.type == 'tee' ? 5.5 : 4.5, fill);
      return;
    }
    final d = s.b - s.a;
    if (d.distance < 1) return;
    final u = d / d.distance;
    final n = Offset(-u.dy, u.dx);
    final c = s.mid;
    const z = 10.0;

    Path tri(Offset apex, Offset base, double half) => Path()
      ..moveTo(apex.dx, apex.dy)
      ..lineTo((base + n * half).dx, (base + n * half).dy)
      ..lineTo((base - n * half).dx, (base - n * half).dy)
      ..close();

    void bowtie({bool fillDownstream = false}) {
      final up = tri(c, c - u * z, z * 0.72);
      final down = tri(c, c + u * z, z * 0.72);
      canvas.drawPath(up, fillBg);
      canvas.drawPath(down, fillDownstream ? fill : fillBg);
      canvas.drawPath(up, stroke);
      canvas.drawPath(down, stroke);
    }

    if (e.type == 'reducer') {
      final shrink = s.row.specOut.idMm < s.row.spec.idMm;
      final w1 = shrink ? 8.0 : 4.0, w2 = shrink ? 4.0 : 8.0;
      final a = s.a + u * 2, b = s.b - u * 2;
      final path = Path()
        ..moveTo((a + n * w1).dx, (a + n * w1).dy)
        ..lineTo((b + n * w2).dx, (b + n * w2).dy)
        ..lineTo((b - n * w2).dx, (b - n * w2).dy)
        ..lineTo((a - n * w1).dx, (a - n * w1).dy)
        ..close();
      canvas.drawPath(path, fillBg);
      canvas.drawPath(path, stroke);
      return;
    }
    // kullanıcı elemanı: seçilen / türüne uygun sembol, yoksa genel kutu
    final glyph = e.type == 'custom'
        ? fittingGlyphId(e.rec?['sym'] as String?, e.rec?['group'] as String?)
        : e.fit;
    if (glyph == null) {
      final rect = Path()
        ..moveTo((c - u * 8 + n * 7).dx, (c - u * 8 + n * 7).dy)
        ..lineTo((c + u * 8 + n * 7).dx, (c + u * 8 + n * 7).dy)
        ..lineTo((c + u * 8 - n * 7).dx, (c + u * 8 - n * 7).dy)
        ..lineTo((c - u * 8 - n * 7).dx, (c - u * 8 - n * 7).dy)
        ..close();
      canvas.drawPath(rect, fillBg);
      canvas.drawPath(rect, stroke);
      return;
    }

    switch (fitById(glyph).sym) {
      case 'valve':
        bowtie();
        canvas.drawLine(c, c + n * (n.dy > 0 ? -12.0 : 12.0), stroke);
      case 'ball':
        bowtie();
        canvas.drawCircle(c, 4, fill);
      case 'butterfly':
        bowtie();
        canvas.drawLine(c - n * 9, c + n * 9, stroke..strokeWidth = 3);
      case 'globe':
        bowtie();
        canvas.drawCircle(c, 5.5, fill);
      case 'check':
        bowtie(fillDownstream: true);
      case 'strainer':
        final down = n.dy > 0 ? n : -n;
        final p = tri(c + down * 13, c, 7);
        canvas.drawPath(p, fillBg);
        canvas.drawPath(p, stroke);
      case 'meter':
        canvas.drawCircle(c, 9, fillBg);
        canvas.drawCircle(c, 9, stroke);
        canvas.drawLine(c, c + u * 6 - n * 4, stroke);
      case 'entrance':
        canvas.drawLine(s.a - n * 13, s.a + n * 13, stroke..strokeWidth = 4);
      case 'exit':
        canvas.drawLine(s.b - n * 13, s.b + n * 13, stroke..strokeWidth = 4);
      default: // joint
        canvas.drawLine(c - u * 3 - n * 8, c - u * 3 + n * 8, stroke);
        canvas.drawLine(c + u * 3 - n * 8, c + u * 3 + n * 8, stroke);
    }
  }

  // ------------------------------------------------------- overlays --

  void _stations(Canvas canvas, List<Rect> placed) {
    if (ov.stations.isEmpty) return;
    final pr = l.proj;
    final scene = IsoScene();
    final pts = <(Offset, Offset, int)>[]; // screen point, normal, station index
    for (final (k, st) in ov.stations.indexed) {
      if (st.row < 0 || st.row >= l.segs.length) continue;
      final s = l.segs[st.row];
      final w = s.wa + (s.wb - s.wa) * st.frac;
      final p = pr(w);
      final d = s.b - s.a;
      var nn = d.distance < 1 ? const Offset(0, -1) : Offset(-d.dy, d.dx) / d.distance;
      if (nn.dy > 0) nn = -nn;
      if (_flat) {
        canvas.drawLine(p - nn * 7, p + nn * 7,
            Paint()
              ..color = cs.onSurface
              ..strokeWidth = 2.2
              ..strokeCap = StrokeCap.round);
      } else {
        final r = _w(s.row.spec) / 2 / (l.scale * isoRadiusScale);
        scene.band(w, s.row.dirIn, r * 1.32, r * 0.5, cs.surface);
        scene.band(w, s.row.dirIn, r * 1.32, r * 0.28, cs.onSurface);
      }
      pts.add((p, nn, k));
    }
    scene.draw(canvas, pr, IsoPalette.of(cs), sort: false);
    // chips: line end first, then in order; skip the ones that would overlap
    final order = [...pts]..sort((a, b) => ov.stations[b.$3].isEnd ? 1 : (ov.stations[a.$3].isEnd ? -1 : 0));
    for (final (p, nn, k) in order) {
      final st = ov.stations[k];
      final text = k < ov.stationLabels.length ? ov.stationLabels[k] : '';
      final tp = _tp(text, 11.5 * _ls, cs.onSurface, bold: st.isEnd);
      final gap = (_w(l.segs[st.row].row.spec) / 2 + 7) * 1.0;
      final c = p - nn * (gap + tp.height / 2) + Offset(-nn.dx * tp.width / 2, 0);
      final rect = Rect.fromCenter(center: c, width: tp.width + 8 * _ls, height: tp.height + 3 * _ls);
      if (placed.any((r) => r.overlaps(rect.inflate(1)))) continue;
      placed.add(rect);
      final rr = RRect.fromRectAndRadius(rect, Radius.circular(5 * _ls));
      canvas.drawRRect(rr, Paint()..color = cs.surfaceContainerLowest.withValues(alpha: 0.94));
      canvas.drawRRect(
          rr,
          Paint()
            ..color = st.isEnd ? cs.tertiary : cs.outline
            ..style = PaintingStyle.stroke
            ..strokeWidth = st.isEnd ? 1.6 : 1);
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    }
  }

  TextPainter _tp(String s, double size, Color color, {bool bold = false}) => TextPainter(
      text: TextSpan(
          text: s,
          style: base.copyWith(
              fontSize: size,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()])),
      textDirection: TextDirection.ltr)
    ..layout();

  /// Te'nin yan çıkışından çekilen debi: çıkış ucunun ötesinde, akış yönünde.
  void _stubLabel(Canvas canvas, IsoSeg s, String text, List<Rect> placed) {
    final d = s.stub! - s.a;
    if (d.distance < 1) return;
    final u = d / d.distance;
    final tp = _tp(text, 12.5 * _ls, cs.tertiary, bold: true);
    final reach = (tp.width.abs() * u.dx.abs() + tp.height * u.dy.abs()) / 2 + 10 * _ls;
    final c = s.stub! + u * reach;
    final rect = Rect.fromCenter(center: c, width: tp.width + 6 * _ls, height: tp.height + 2 * _ls);
    placed.add(rect);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(4 * _ls)),
        Paint()..color = cs.surface.withValues(alpha: 0.88));
    tp.paint(canvas, Offset(rect.left + 3 * _ls, c.dy - tp.height / 2));
  }

  void _label(Canvas canvas, IsoSeg s, String text, List<Rect> placed,
      {required bool above, Color? swatch}) {
    final d = s.b - s.a;
    if (d.distance < 1) return;
    final u = d / d.distance;
    var n = Offset(-u.dy, u.dx);
    if (n.dy > 0) n = -n; // üst taraf
    if (!above) n = -n;
    final tp = _tp(text, 12.5 * _ls, cs.onSurfaceVariant);
    final sw = swatch == null ? 0.0 : 12 * _ls;
    final w = tp.width + sw;
    final gap = _flat ? 12.0 : _w(s.row.spec) / 2 + 8;
    final c = s.mid + n * (gap + tp.height / 2) + Offset(n.dx * w / 2, 0);
    final rect = Rect.fromCenter(center: c, width: w + 6 * _ls, height: tp.height + 2 * _ls);
    if (placed.any((r) => r.overlaps(rect))) return;
    placed.add(rect);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(4 * _ls)),
        Paint()..color = cs.surface.withValues(alpha: 0.88));
    if (swatch != null) {
      canvas.drawCircle(Offset(rect.left + 3 * _ls + 4 * _ls, c.dy), 4 * _ls, Paint()..color = swatch);
    }
    tp.paint(canvas, Offset(rect.left + 3 * _ls + sw, c.dy - tp.height / 2));
  }

  /// Açık te çıkışlarındaki "+" işaretlerinin yerleri.
  Iterable<(IsoSeg, Offset)> _openAt() sync* {
    for (final s in l.segs) {
      if (s.stub == null || s.row.qDraw > 0 && !(selectedSide && s.row.el.id == selectedId)) continue;
      final d = s.stub! - s.a;
      yield (s, s.stub! + (d.distance < 1 ? Offset.zero : d / d.distance * 13));
    }
  }

  void _openMarks(Canvas canvas) {
    if (!openMarks) return;
    for (final (s, c) in _openAt()) {
      final sel = selectedSide && s.row.el.id == selectedId;
      canvas.drawCircle(c, 9, Paint()..color = sel ? cs.secondary : cs.surfaceContainerLowest);
      final line = Paint()
        ..color = sel ? cs.secondary : cs.outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      canvas.drawCircle(c, 9, line);
      line.color = sel ? cs.onSecondary : cs.onSurfaceVariant;
      canvas.drawLine(c - const Offset(4.5, 0), c + const Offset(4.5, 0), line);
      canvas.drawLine(c - const Offset(0, 4.5), c + const Offset(0, 4.5), line);
    }
  }

  void _ends(Canvas canvas, List<Rect> placed) {
    canvas.drawCircle(l.start, 7, Paint()..color = cs.tertiary);
    canvas.drawCircle(
        l.start,
        7,
        Paint()
          ..color = cs.surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    final branched = l.ends.length > 1;
    for (final e in l.ends) {
      final crit = e.line.index == l.critical;
      final color = crit ? cs.tertiary : cs.outline;
      final u = Offset(math.cos(e.angle), math.sin(e.angle));
      final n = Offset(-u.dy, u.dx);
      final base = e.at + u * (view.schematic ? 0 : _w(e.line.endSpec) * 0.6 + 4);
      final tip = base + u * 13;
      canvas.drawPath(
          Path()
            ..moveTo(tip.dx, tip.dy)
            ..lineTo((base + n * 7).dx, (base + n * 7).dy)
            ..lineTo((base - n * 7).dx, (base - n * 7).dy)
            ..close(),
          Paint()..color = color);
      if (!branched) continue;
      final text = crit
          ? '${lineLabel(t, e.line.index)} · ${t('kritik', 'critical')}'
          : lineLabel(t, e.line.index);
      final tp = _tp(text, 11.5 * _ls, crit ? cs.tertiary : cs.onSurfaceVariant, bold: true);
      final w = tp.width + 6 * _ls, h = tp.height + 2 * _ls;
      final reach = (w * u.dx.abs() + h * u.dy.abs()) / 2 + 3;
      final rect = Rect.fromCenter(center: tip + u * reach, width: w, height: h);
      if (placed.any((r) => r.overlaps(rect))) continue;
      placed.add(rect);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(4 * _ls)),
          Paint()..color = cs.surface.withValues(alpha: 0.88));
      tp.paint(canvas, Offset(rect.left + 3 * _ls, rect.top + _ls));
    }
  }

  void _axes(Canvas canvas, Size size) {
    final o = Offset(30, size.height - 26);
    final p = Paint()
      ..color = cs.outline
      ..strokeWidth = 1.5;
    void ax(Vec3 v, String name) {
      final a = dirScreenAngle(v);
      final e = o + Offset(math.cos(a), math.sin(a)) * 18;
      canvas.drawLine(o, e, p);
      final tp = TextPainter(
          text: TextSpan(
              text: name,
              style: base.copyWith(
                  fontSize: 11, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(canvas,
          e + Offset(math.cos(a), math.sin(a)) * 8 - Offset(tp.width / 2, tp.height / 2));
    }

    ax(const Vec3(1, 0, 0), 'X');
    ax(const Vec3(0, 1, 0), 'Y');
    ax(const Vec3(0, 0, 1), 'Z');
  }

  @override
  bool shouldRepaint(covariant _IsoPainter old) => true;
}

/// Floating round button over the drawing: copies the drawing behind
/// [boundaryKey] as an image (web: clipboard, other platforms: share sheet /
/// file). Wrap the [IsoView] (not this button) in a `RepaintBoundary(key: boundaryKey)`.
class IsoCopyButton extends StatefulWidget {
  final GlobalKey boundaryKey;
  final String fileName;

  /// Fill behind the drawing (null = theme surface).
  final Color? background;
  const IsoCopyButton(
      {super.key, required this.boundaryKey, this.fileName = 'walc', this.background});

  @override
  State<IsoCopyButton> createState() => _IsoCopyButtonState();
}

class _IsoCopyButtonState extends State<IsoCopyButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await copyWidgetImage(context, widget.boundaryKey,
          fileName: widget.fileName, background: widget.background);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final label = copyImageLabel(t);
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: cs.surfaceContainerLowest.withValues(alpha: 0.95),
          shape: CircleBorder(side: BorderSide(color: cs.outlineVariant)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _busy ? null : _run,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: _busy
                    ? const SizedBox(
                        width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(Icons.image_outlined, size: 22, color: cs.primary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
