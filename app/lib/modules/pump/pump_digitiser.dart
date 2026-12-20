/// Eğri sayısallaştırıcı (#20, AG-097/098): katalog görselinden H–Q, verim ve
/// NPSHr noktaları. Adımlar: görsel yükle → eksen referansları (düz görselde iki X
/// ve iki Y; eğik fotoğrafta dört ızgara kesişimi ile perspektif düzeltme) → eğri
/// üzerinde noktalar (sürükle = büyüteçle ince ayar) → istenirse verim ve NPSHr
/// eğrileri kendi değer ekseniyle → uydurma önizleme → tabloya aktar. Debi ve
/// basma eksenleri doğrusal ya da logaritmik olabilir. Doğrusal eksenlerde görsel
/// pompa grafiğinin altına da bindirilir.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/common.dart';
import '../../ui/unit_field.dart';
import 'pump_chart.dart';
import 'pump_core.dart';
import 'pump_digitise_session.dart';
import 'pump_widgets.dart';

/// Eksen kalibrasyonu (saf, test edilebilir): iki referans piksel ve değeri.
/// Doğrusal eksen: v = v₁ + (p − p₁)/(p₂ − p₁)·(v₂ − v₁).
/// Logaritmik eksen ([log]): log v = log v₁ + (p − p₁)/(p₂ − p₁)·(log v₂ − log v₁)
/// (değerler > 0 olmalı).
class AxisCal {
  const AxisCal(this.p1, this.v1, this.p2, this.v2, {this.log = false});

  /// Referans pikselleri ve değerleri (SI).
  final double p1, v1, p2, v2;

  /// Logaritmik eksen.
  final bool log;

  bool get valid =>
      (p2 - p1).abs() > 2 &&
      (v2 - v1).abs() > 0 &&
      v1.isFinite &&
      v2.isFinite &&
      (!log || (v1 > 0 && v2 > 0));

  /// Piksel → değer.
  double value(double px) {
    final f = (px - p1) / (p2 - p1);
    if (!log) return v1 + f * (v2 - v1);
    return math.exp(math.log(v1) + f * (math.log(v2) - math.log(v1)));
  }

  /// Değer → piksel (log eksende v ≤ 0 → NaN).
  double pixel(double v) {
    if (!log) return p1 + (v - v1) / (v2 - v1) * (p2 - p1);
    if (!(v > 0)) return double.nan;
    return p1 + (math.log(v) - math.log(v1)) / (math.log(v2) - math.log(v1)) * (p2 - p1);
  }
}

/// Sayısallaştırma sonucu: noktalar + görsel + kalibrasyon.
class DigitiseResult {
  const DigitiseResult(this.points, {this.image, this.x, this.y, this.session});
  final List<PumpPoint> points;
  final ui.Image? image;
  final AxisCal? x, y;

  /// Oturum: aynı görselden başka bir eğri okumak için.
  final DigitiserSession? session;

  /// Görselin grafik altına bindirilmesi için SI kenarları (iki eksen de doğrusal
  /// olmalı; logaritmik eksende görsel doğrusal grafiğe eşlenemez → null).
  ChartBackdrop? backdrop({double opacity = 0.35}) {
    final img = image, xc = x, yc = y;
    if (img == null || xc == null || yc == null || xc.log || yc.log || !xc.valid || !yc.valid) return null;
    final b = ChartBackdrop(img,
        qLeft: xc.value(0),
        qRight: xc.value(img.width.toDouble()),
        hTop: yc.value(0),
        hBottom: yc.value(img.height.toDouble()),
        opacity: opacity);
    return b.valid ? b : null;
  }
}

/// Pikselden noktalara (Q, H) dönüştürür; Q'ya göre sıralar, negatifleri sıfırlar.
List<PumpPoint> digitisedPoints(List<Offset> px, AxisCal x, AxisCal y) {
  final out = [
    for (final p in px) PumpPoint(math.max(0, x.value(p.dx)), math.max(0, y.value(p.dy))),
  ]..sort((a, b) => a.q.compareTo(b.q));
  return out;
}

/// Sayısallaştırıcıyı açar; aktarılan noktaları (görsel ve kalibrasyonla) döndürür.
/// [session]: önceki oturum (aynı görsel ve eksenlerle başka bir eğri okumak için).
/// [target]: başlıkta gösterilecek hedef (ör. "Ø 210 mm").
Future<DigitiseResult?> openDigitiser(BuildContext context, {DigitiserSession? session, String? target}) =>
    Navigator.of(context).push<DigitiseResult>(
        MaterialPageRoute(builder: (_) => _DigitiserPage(session: session, target: target)));

enum _Mode { x1, x2, y1, y2, c0, c1, c2, c3, v1, v2, pts }

const _corners = [_Mode.c0, _Mode.c1, _Mode.c2, _Mode.c3];

class _DigitiserPage extends StatefulWidget {
  const _DigitiserPage({this.session, this.target});
  final DigitiserSession? session;
  final String? target;
  @override
  State<_DigitiserPage> createState() => _DigitiserPageState();
}

class _DigitiserPageState extends State<_DigitiserPage> {
  late DigitiserSession? _s = widget.session;
  String? _error;
  bool _loading = false, _busy = false;
  DigSeries _series = DigSeries.head;
  late _Mode _mode = _firstMissing();
  Offset? _drag; // görsel pikseli
  Rect _imgRect = Rect.zero;

  /// Görsel opaklığı (1 = soldurmasız).
  double _opacity = 1;

  Future<void> _pick() async {
    final t = T.of(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final f = await FilePicker.pickFile(type: FileType.image);
      if (f == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      final Uint8List bytes = await f.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (!mounted) return;
      setState(() {
        _s = DigitiserSession(frame.image);
        _loading = false;
        _series = DigSeries.head;
        _mode = _Mode.x1;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = t('Görsel açılamadı: $e', 'Could not open the image: $e');
      });
    }
  }

  // ---- işaretler ----

  Offset? _markOf(_Mode m) {
    final s = _s!;
    final eta = _series == DigSeries.eta;
    return switch (m) {
      _Mode.x1 => s.x1,
      _Mode.x2 => s.x2,
      _Mode.y1 => s.y1,
      _Mode.y2 => s.y2,
      _Mode.c0 || _Mode.c1 || _Mode.c2 || _Mode.c3 => s.corners[_corners.indexOf(m)],
      _Mode.v1 => eta ? s.e1 : s.n1,
      _Mode.v2 => eta ? s.e2 : s.n2,
      _Mode.pts => null,
    };
  }

  void _setMark(_Mode m, Offset p) {
    final s = _s!;
    final eta = _series == DigSeries.eta;
    switch (m) {
      case _Mode.x1:
        s.x1 = p;
      case _Mode.x2:
        s.x2 = p;
      case _Mode.y1:
        s.y1 = p;
      case _Mode.y2:
        s.y2 = p;
      case _Mode.c0 || _Mode.c1 || _Mode.c2 || _Mode.c3:
        s.corners[_corners.indexOf(m)] = p;
      case _Mode.v1:
        eta ? s.e1 = p : s.n1 = p;
      case _Mode.v2:
        eta ? s.e2 = p : s.n2 = p;
      case _Mode.pts:
        s.pts[_series]!.add(p);
    }
  }

  List<_Mode> get _modes => [
        if (_series != DigSeries.head) ...[_Mode.v1, _Mode.v2]
        else if (_s?.skew ?? false) ..._corners
        else ...[_Mode.x1, _Mode.x2, _Mode.y1, _Mode.y2],
        _Mode.pts,
      ];

  /// İşaretlenmemiş ilk referans; hepsi tamamsa nokta kipi.
  _Mode _firstMissing() {
    if (_s == null) return _Mode.x1;
    return _modes.firstWhere((m) => m == _Mode.pts || _markOf(m) == null);
  }

  Offset _toImg(Offset local) {
    final r = _imgRect, img = _s!.image;
    final x = ((local.dx - r.left) / r.width * img.width).clamp(0.0, img.width.toDouble());
    final y = ((local.dy - r.top) / r.height * img.height).clamp(0.0, img.height.toDouble());
    return Offset(x, y);
  }

  void _place(Offset p) {
    setState(() {
      _drag = null;
      // yeniden işaretlenen referansta kalınır; ilk işaretlemede sıradakine geçilir
      final again = _mode != _Mode.pts && _markOf(_mode) != null;
      _setMark(_mode, p);
      if (!again) _mode = _firstMissing();
    });
  }

  String _name(T t, _Mode m) => switch (m) {
        _Mode.x1 => 'X1',
        _Mode.x2 => 'X2',
        _Mode.y1 => 'Y1',
        _Mode.y2 => 'Y2',
        _Mode.c0 => t('Sol alt', 'Bottom left'),
        _Mode.c1 => t('Sağ alt', 'Bottom right'),
        _Mode.c2 => t('Sağ üst', 'Top right'),
        _Mode.c3 => t('Sol üst', 'Top left'),
        _Mode.v1 => _series == DigSeries.eta ? 'E1' : 'N1',
        _Mode.v2 => _series == DigSeries.eta ? 'E2' : 'N2',
        _Mode.pts => t('Noktalar (${_s?.pts[_series]!.length ?? 0})', 'Points (${_s?.pts[_series]!.length ?? 0})'),
      };

  String _seriesName(T t, DigSeries s) => switch (s) {
        DigSeries.head => t('Basma', 'Head'),
        DigSeries.eta => t('Verim', 'Efficiency'),
        DigSeries.npshr => 'NPSHr',
      };

  String _modeText(T t, _Mode m) => switch (m) {
        _Mode.x1 => t('X1: debi ekseninde bilinen ilk değere dokunun', 'X1: tap a known value on the flow axis'),
        _Mode.x2 => t('X2: debi ekseninde ikinci değere dokunun (uzak olsun)', 'X2: tap a second flow-axis value (far apart)'),
        _Mode.y1 => t('Y1: basma ekseninde bilinen ilk değere dokunun', 'Y1: tap a known value on the head axis'),
        _Mode.y2 => t('Y2: basma ekseninde ikinci değere dokunun', 'Y2: tap a second head-axis value'),
        _Mode.c0 => t('Sol alt köşe: X1 ve Y1 çizgilerinin kesiştiği yere dokunun',
            'Bottom left: tap where the X1 and Y1 grid lines cross'),
        _Mode.c1 => t('Sağ alt köşe: X2 ve Y1 çizgilerinin kesiştiği yere dokunun',
            'Bottom right: tap where the X2 and Y1 grid lines cross'),
        _Mode.c2 => t('Sağ üst köşe: X2 ve Y2 çizgilerinin kesiştiği yere dokunun',
            'Top right: tap where the X2 and Y2 grid lines cross'),
        _Mode.c3 => t('Sol üst köşe: X1 ve Y2 çizgilerinin kesiştiği yere dokunun',
            'Top left: tap where the X1 and Y2 grid lines cross'),
        _Mode.v1 => t('${_name(t, m)}: ${_seriesName(t, _series)} ekseninde bilinen ilk değere dokunun',
            '${_name(t, m)}: tap a known value on the ${_seriesName(t, _series)} axis'),
        _Mode.v2 => t('${_name(t, m)}: ${_seriesName(t, _series)} ekseninde ikinci değere dokunun',
            '${_name(t, m)}: tap a second value on the ${_seriesName(t, _series)} axis'),
        _Mode.pts => _series == DigSeries.head
            ? t('Eğri üzerinde noktalara dokunun (kapama noktası dahil 5–10 nokta). Sürükleyerek büyüteçle konumlayın.',
                'Tap points on the curve (5–10 including shut-off). Drag to position with the magnifier.')
            : t('${_seriesName(t, _series)} eğrisi üzerinde noktalara dokunun (4–8 nokta).',
                'Tap points on the ${_seriesName(t, _series)} curve (4–8 points).'),
      };

  Future<void> _finish() async {
    final s = _s!;
    setState(() => _busy = true);
    final r = await s.finish();
    if (!mounted) return;
    Navigator.of(context).pop(r);
  }

  // ---- görünüm ----

  List<Widget> _axisInputs(T t, DigitiserSession s) {
    if (_series != DigSeries.head) {
      final eta = _series == DigSeries.eta;
      final q = eta ? 'fraction' : 'head';
      final max = eta ? 1.0 : null;
      return [
        Text(
            t('Debi ekseni basma eğrisiyle ortaktır; burada yalnız ${_seriesName(t, _series)} ekseninden iki değer işaretleyin.',
                'The flow axis is shared with the head curve; mark only two values on the ${_seriesName(t, _series)} axis here.')),
        gap12,
        FieldRow([
          UnitField(
              key: ValueKey('dig.$q.1'),
              quantity: q,
              si: eta ? s.ve1 : s.vn1,
              label: '${_name(t, _Mode.v1)} ${t('değeri', 'value')}',
              min: 0,
              max: max,
              onChanged: (v) => setState(() => eta ? s.ve1 = v : s.vn1 = v)),
          UnitField(
              key: ValueKey('dig.$q.2'),
              quantity: q,
              si: eta ? s.ve2 : s.vn2,
              label: '${_name(t, _Mode.v2)} ${t('değeri', 'value')}',
              min: 0,
              max: max,
              onChanged: (v) => setState(() => eta ? s.ve2 = v : s.vn2 = v)),
        ]),
      ];
    }
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: s.skew,
        title: Text(t('Eğik görseli düzelt', 'Correct a skewed picture')),
        subtitle: Text(t('Yandan ya da eğik çekilmiş fotoğraf için dört ızgara kesişimi işaretlenir.',
            'For photos taken at an angle: mark four grid-line crossings.')),
        onChanged: (v) => setState(() {
          s.skew = v;
          _mode = _firstMissing();
        }),
      ),
      if (s.badCorners)
        NoticeList([
          (t('Dört köşe düzgün bir dörtgen oluşturmuyor: sırayı (sol alt, sağ alt, sağ üst, sol üst) ve yerleri kontrol edin.',
              'The four corners do not form a proper quadrilateral: check their order (bottom left, bottom right, top right, top left) and positions.'), true)
        ]),
      gap12,
      FieldRow([
        UnitField(quantity: 'flow', si: s.vx1, label: t('X1 değeri', 'X1 value'), min: 0,
            onChanged: (v) => setState(() => s.vx1 = v)),
        UnitField(quantity: 'flow', si: s.vx2, label: t('X2 değeri', 'X2 value'), min: 0,
            onChanged: (v) => setState(() => s.vx2 = v)),
      ]),
      gap12,
      FieldRow([
        UnitField(quantity: 'head', si: s.vy1, label: t('Y1 değeri', 'Y1 value'), min: 0,
            onChanged: (v) => setState(() => s.vy1 = v)),
        UnitField(quantity: 'head', si: s.vy2, label: t('Y2 değeri', 'Y2 value'), min: 0,
            onChanged: (v) => setState(() => s.vy2 = v)),
      ]),
      gap12,
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: s.xLog,
        title: Text(t('Debi ekseni logaritmik', 'Logarithmic flow axis')),
        onChanged: (v) => setState(() => s.xLog = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: s.yLog,
        title: Text(t('Basma ekseni logaritmik', 'Logarithmic head axis')),
        onChanged: (v) => setState(() => s.yLog = v),
      ),
      if ((s.xLog && ((s.vx1 ?? 1) <= 0 || (s.vx2 ?? 1) <= 0)) || (s.yLog && ((s.vy1 ?? 1) <= 0 || (s.vy2 ?? 1) <= 0)))
        NoticeList([
          (t('Logaritmik eksende referans değerleri sıfırdan büyük olmalı.',
              'On a logarithmic axis the reference values must be greater than zero.'), false)
        ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final s = _s;
    final merged = s != null && s.calibrated ? s.merge() : (points: const <PumpPoint>[], dropped: 0);
    final shown = s == null ? const <(double, double)>[] : s.values(_series);
    final raw = s?.pts[_series] ?? const <Offset>[];
    final ready = s != null && s.xCal != null && s.valueCal(_series) != null;
    final small = TextStyle(color: cs.onSurfaceVariant, fontSize: 13);
    const tab = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

    final side = s == null
        ? const SizedBox.shrink()
        : ListView(padding: const EdgeInsets.all(16), children: [
            PCard(title: t('Okunacak eğri', 'Curve to read'), children: [
              SegmentedButton<DigSeries>(
                segments: [
                  for (final x in DigSeries.values)
                    ButtonSegment(value: x, label: Text('${_seriesName(t, x)}${s.pts[x]!.isEmpty ? '' : ' ✓'}')),
                ],
                selected: {_series},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setState(() {
                  _series = v.first;
                  _mode = _firstMissing();
                }),
              ),
              gap12,
              Text(
                  t('Önce basma eğrisini okuyun; aynı görselde varsa verim ve NPSHr eğrileri kendi eksenleriyle eklenir.',
                      'Read the head curve first; if the same picture shows them, efficiency and NPSHr curves are added with their own axes.'),
                  style: small),
            ]),
            PCard(title: t('Eksen referansları', 'Axis references'), children: [
              Text(t('İşaretlemek için önce düğmeyi seçin, sonra görselde dokunun.',
                  'Choose a marker, then tap on the image.')),
              gap12,
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final m in _modes)
                  ChoiceChip(
                    label: Text('${_name(t, m)}${m == _Mode.pts || _markOf(m) == null ? '' : ' ✓'}'),
                    selected: _mode == m,
                    onSelected: (_) => setState(() => _mode = m),
                  ),
              ]),
              gap12,
              ..._axisInputs(t, s),
              gap12,
              Row(children: [
                Expanded(
                    child: Text(t('Görsel opaklığı', 'Picture opacity'),
                        style: const TextStyle(fontWeight: FontWeight.w600))),
                Text('${t.n(_opacity * 100, 0)} %', style: tab),
              ]),
              Slider(
                value: _opacity,
                min: 0.15,
                max: 1,
                divisions: 17,
                label: '${t.n(_opacity * 100, 0)} %',
                semanticFormatterCallback: (v) => '${t('Görsel opaklığı', 'Picture opacity')} ${t.n(v * 100, 0)} %',
                onChanged: (v) => setState(() => _opacity = v),
              ),
              Text(
                  t('Görseli soldurarak uydurulan eğriyi (üstte) katalog eğrisiyle karşılaştırın.',
                      'Fade the picture to compare the fitted curve (drawn on top) with the catalogue curve.'),
                  style: small),
            ]),
            PCard(title: t('Noktalar', 'Points'), children: [
              if (!ready)
                NoticeList([
                  (s.xCal == null || _series == DigSeries.head
                      ? t('Önce dört eksen referansını işaretleyip değerlerini girin.',
                          'Mark the four axis references and enter their values first.')
                      : t('Önce bu eksenin iki referansını işaretleyip değerlerini girin.',
                          'Mark the two references of this axis and enter their values first.'), null)
                ])
              else if (shown.isEmpty)
                Text(t('Henüz nokta yok.', 'No points yet.'))
              else
                for (final (q, v) in shown)
                  Text(
                      '${fmtQ(context, 'flow', q)}  ·  ${_series == DigSeries.eta ? '${t.n(v * 100, 1)} %' : fmtQ(context, 'head', v)}',
                      style: tab),
              gap12,
              Wrap(spacing: 8, runSpacing: 4, children: [
                TextButton.icon(
                  onPressed: raw.isEmpty ? null : () => setState(() => raw.removeLast()),
                  icon: const Icon(Icons.undo),
                  label: Text(t('Son noktayı geri al', 'Undo last point')),
                ),
                TextButton.icon(
                  onPressed: raw.isEmpty ? null : () => setState(raw.clear),
                  icon: const Icon(Icons.clear_all),
                  label: Text(t('Noktaları temizle', 'Clear points')),
                ),
              ]),
            ]),
            NoticeList([
              if (merged.points.length >= 2 && merged.dropped > 0)
                (t('${merged.dropped} verim/NPSHr okuması aktarılmayacak: ekseni eksik, tek noktalı ya da basma eğrisinin debi aralığı dışında.',
                    '${merged.dropped} efficiency/NPSHr readings will not be sent: axis incomplete, single point, or outside the flow range of the head curve.'), false),
            ]),
            FilledButton.icon(
              onPressed: merged.points.length >= 2 && !_busy ? _finish : null,
              icon: const Icon(Icons.table_rows_outlined),
              label: Text(t('Tabloya aktar', 'Send to table')),
            ),
            const SizedBox(height: 8),
            Text(
                t('Verim ve NPSHr okunan debilerde basma, okunan H–Q eğrisinden hesaplanır. Doğrusal eksenlerde görsel, pompa grafiğinin altına soluk olarak bindirilir; istenirse projede saklanır.',
                    'At the flows where efficiency and NPSHr were read, head is taken from the digitised H–Q curve. With linear axes the picture is shown faded under the pump chart and can be kept in the project.'),
                style: small),
          ]);

    final canvas = s == null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.image_outlined, size: 48, color: cs.outline),
                gap12,
                Text(t('Pompa eğrisi görselini (PNG/JPEG) yükleyin.', 'Load a pump curve picture (PNG/JPEG).'),
                    textAlign: TextAlign.center),
                gap12,
                FilledButton.icon(
                  onPressed: _loading ? null : _pick,
                  icon: const Icon(Icons.upload_file),
                  label: Text(t('Görsel seç', 'Choose picture')),
                ),
                if (_error != null) ...[gap12, NoticeList([(_error!, true)])],
              ]),
            ),
          )
        : Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(children: [
                Expanded(child: Text(_modeText(t, _mode), style: const TextStyle(fontWeight: FontWeight.w600))),
                IconButton(
                  tooltip: t('Başka görsel', 'Another picture'),
                  onPressed: _loading ? null : _pick,
                  icon: const Icon(Icons.upload_file),
                ),
              ]),
            ),
            if (_error != null) NoticeList([(_error!, true)]),
            Expanded(
              child: LayoutBuilder(builder: (context, c) {
                final img = s.image;
                final k = math.min(c.maxWidth / img.width, c.maxHeight / img.height);
                final w = img.width * k, h = img.height * k;
                _imgRect = Rect.fromLTWH((c.maxWidth - w) / 2, (c.maxHeight - h) / 2, w, h);
                return GestureDetector(
                  key: const ValueKey('dig.canvas'),
                  onTapUp: (d) => _place(_toImg(d.localPosition)),
                  onPanStart: (d) => setState(() => _drag = _toImg(d.localPosition)),
                  onPanUpdate: (d) => setState(() => _drag = _toImg(d.localPosition)),
                  onPanEnd: (_) {
                    final p = _drag;
                    if (p != null) _place(p);
                  },
                  child: CustomPaint(
                    size: Size(c.maxWidth, c.maxHeight),
                    painter: _DigPainter(
                      img: img,
                      rect: _imgRect,
                      refs: {for (final m in _modes) if (m != _Mode.pts) _name(t, m): _markOf(m)},
                      guides: s.guideLines(),
                      pts: raw,
                      drag: _drag,
                      fit: s.fitPath(_series),
                      opacity: _opacity,
                      color: cs.error,
                      fitColor: cs.secondary,
                    ),
                  ),
                );
              }),
            ),
          ]);

    final target = widget.target;
    return Scaffold(
      appBar: AppBar(
          title: Text(target == null
              ? t('Görselden eğri al', 'Digitise curve')
              : t('Görselden eğri al · $target', 'Digitise curve · $target'))),
      body: SafeArea(
        child: wide
            ? Row(children: [
                Expanded(child: canvas),
                if (s != null) SizedBox(width: 420, child: side),
              ])
            : Column(children: [
                Expanded(flex: 3, child: canvas),
                if (s != null) Expanded(flex: 2, child: side),
              ]),
      ),
    );
  }
}

class _DigPainter extends CustomPainter {
  _DigPainter({
    required this.img,
    required this.rect,
    required this.refs,
    required this.pts,
    required this.drag,
    required this.fit,
    required this.color,
    required this.fitColor,
    this.guides = const [],
    this.opacity = 1,
  });

  final double opacity;

  /// Perspektif denetim ızgarası [görsel pikseli].
  final List<(Offset, Offset)> guides;
  final ui.Image img;
  final Rect rect;
  final Map<String, Offset?> refs;
  final List<Offset> pts;
  final Offset? drag;
  final List<Offset>? fit;
  final Color color, fitColor;

  Offset _s(Offset p) =>
      Offset(rect.left + p.dx / img.width * rect.width, rect.top + p.dy / img.height * rect.height);

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
    canvas.drawImageRect(
        img,
        src,
        rect,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0)));
    final grid = Paint()
      ..color = const Color(0x992563EB)
      ..strokeWidth = 1;
    for (final (a, b) in guides) {
      if (a.isFinite && b.isFinite) canvas.drawLine(_s(a), _s(b), grid);
    }
    final ref = Paint()
      ..color = const Color(0xFF2563EB)
      ..strokeWidth = 2;
    for (final e in refs.entries) {
      final p = e.value;
      if (p == null) continue;
      final o = _s(p);
      canvas.drawLine(o - const Offset(10, 0), o + const Offset(10, 0), ref);
      canvas.drawLine(o - const Offset(0, 10), o + const Offset(0, 10), ref);
      final tp = TextPainter(
        text: TextSpan(
            text: e.key,
            style: const TextStyle(
                color: Color(0xFF2563EB), fontWeight: FontWeight.w800, fontSize: 13, backgroundColor: Color(0xCCFFFFFF))),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, o + const Offset(6, 4));
    }
    if (fit != null) {
      final path = Path();
      for (var i = 0; i < fit!.length; i++) {
        final o = _s(fit![i]);
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
          path,
          Paint()
            ..color = fitColor
            ..strokeWidth = 2.5
            ..style = PaintingStyle.stroke);
    }
    for (final p in pts) {
      canvas.drawCircle(_s(p), 5, Paint()..color = color);
      canvas.drawCircle(
          _s(p),
          5,
          Paint()
            ..color = const Color(0xFFFFFFFF)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5);
    }
    final d = drag;
    if (d != null) {
      final o = _s(d);
      // büyüteç: dokunulan yerin 3× görüntüsü, parmağın üstünde
      const r = 56.0, z = 3.0;
      var c = o - const Offset(0, 90);
      if (c.dy < r) c = o + const Offset(0, 90);
      final scale = rect.width / img.width * z;
      final srcR = Rect.fromCenter(center: d, width: 2 * r / scale, height: 2 * r / scale);
      canvas.save();
      canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
      canvas.drawRect(Rect.fromCircle(center: c, radius: r), Paint()..color = const Color(0xFFFFFFFF));
      canvas.drawImageRect(img, srcR, Rect.fromCircle(center: c, radius: r), Paint());
      final cross = Paint()
        ..color = color
        ..strokeWidth = 1.5;
      canvas.drawLine(c - const Offset(12, 0), c + const Offset(12, 0), cross);
      canvas.drawLine(c - const Offset(0, 12), c + const Offset(0, 12), cross);
      canvas.restore();
      canvas.drawCircle(
          c,
          r,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
      canvas.drawCircle(o, 3, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_DigPainter old) => true;
}
