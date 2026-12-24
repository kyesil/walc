import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/edit_ops.dart';
import '../core/fitting_snapshot.dart';
import '../core/friction_limits.dart';
import '../core/hydraulics.dart';
import '../core/model.dart';
import '../core/pressure_ref.dart';
import '../core/profile.dart';
import '../data/db/db.dart' show FittingRec, UserDb;
import '../data/db/fitting_library.dart';
import 'common.dart';
import 'db_pickers.dart';
import 'friction_units.dart';
import 'friction_widgets.dart';
import 'iso_shapes.dart';
import 'unit_field.dart' show settingsOf;

/// [pipe]: düzenlenen borunun yeni çapı/malzemesi (değişmediyse null).
typedef ElAction = ({String action, El el, PipeSpec? pipe});

final _numFmt = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]'))];
const _numKb = TextInputType.numberWithOptions(decimal: true, signed: true);

Future<R?> _sheet<R>(BuildContext context, Widget child) => showModalBottomSheet<R>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: child,
        ),
      ),
    );

class _Header extends StatelessWidget {
  final String title;
  final String? sub;
  final IsoSpec? glyph;
  const _Header(this.title, [this.sub, this.glyph]);
  @override
  Widget build(BuildContext context) {
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      if (sub != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(sub!,
              style: TextStyle(
                  fontSize: 14, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
    ]);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: glyph == null
          ? text
          : Row(children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(14)),
                child: IsoGlyph(glyph!, size: 72),
              ),
              const SizedBox(width: 14),
              Expanded(child: text),
            ]),
    );
  }
}

/// Sayısal alan (virgül ve nokta kabul eder).
class NumField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? suffix;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  const NumField(this.controller, this.label,
      {super.key, this.suffix, this.autofocus = false, this.onSubmitted, this.onChanged});
  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: _numKb,
        inputFormatters: _numFmt,
        textInputAction: TextInputAction.done,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        onSubmitted: onSubmitted,
        onChanged: onChanged,
        decoration: InputDecoration(labelText: label, suffixText: suffix),
      );
}

/// İzometrik yön seçici: ok, ekrandaki çizim yönünü gösterir.
class DirPad extends StatelessWidget {
  final List<String> options;
  final String? selected;
  final ValueChanged<String> onPick;
  const DirPad({super.key, required this.options, this.selected, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    Widget btn(String code) {
      final enabled = options.contains(code);
      final sel = code == selected;
      final fg = !enabled
          ? cs.onSurface.withValues(alpha: 0.3)
          : (sel ? cs.onPrimary : cs.onSurface);
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Material(
            color: sel ? cs.primary : cs.surfaceContainerLowest,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: enabled ? cs.outline : cs.outlineVariant)),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: enabled ? () => onPick(code) : null,
              child: SizedBox(
                height: 68,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Transform.rotate(
                      angle: dirScreenAngle(dirVec(code)),
                      child: Icon(Icons.arrow_forward, color: fg, size: 26)),
                  Text(dirLabel(t, code),
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600, color: fg)),
                ]),
              ),
            ),
          ),
        ),
      );
    }

    return Column(children: [
      Row(children: [btn('+z'), btn('+x'), btn('+y')]),
      Row(children: [btn('-z'), btn('-x'), btn('-y')]),
    ]);
  }
}

class _Chips<V> extends StatelessWidget {
  final List<V> values;
  final V? selected;
  final String Function(V) label;
  final ValueChanged<V> onPick;
  const _Chips(this.values, this.selected, this.label, this.onPick);
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final v in values)
          ChoiceChip(
              label: Text(label(v)), selected: v == selected, onSelected: (_) => onPick(v)),
      ]);
}

/// Boru serisi + ölçü seçici.
class SpecPicker extends StatefulWidget {
  final PipeSpec spec;
  final VoidCallback onChanged;
  final VoidCallback? onSizeTap;
  const SpecPicker(this.spec, {super.key, required this.onChanged, this.onSizeTap});
  @override
  State<SpecPicker> createState() => _SpecPickerState();
}

class _SpecPickerState extends State<SpecPicker> {
  final _id = TextEditingController();
  final _rough = TextEditingController();
  late FrictionUnits _u;
  String? _unitKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _u = FrictionUnits(settingsOf(context));
    final key = '${_u.sym('diameter')}|${_u.sym('roughness')}';
    if (key == _unitKey) return;
    _unitKey = key;
    _id.text = _u.edit('diameter', widget.spec.customId);
    _rough.text = _u.edit('roughness', widget.spec.customRough);
  }

  @override
  void dispose() {
    _id.dispose();
    _rough.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final s = widget.spec;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      DropdownButtonFormField<String>(
        initialValue: s.series,
        isExpanded: true,
        decoration: InputDecoration(labelText: t('Boru malzemesi / standardı', 'Pipe material / standard')),
        items: [
          for (final p in pipeCatalog)
            DropdownMenuItem(
                value: p.id,
                child: Text('${p.name(t.isTr)}  ·  ${p.std}', overflow: TextOverflow.ellipsis)),
          DropdownMenuItem(value: 'custom', child: Text(t('Özel boru (iç çap gir)', 'Custom pipe (enter ID)'))),
        ],
        onChanged: (v) {
          if (v == null) return;
          setState(() {
            final oldId = s.idMm;
            s.series = v;
            if (v == 'custom') {
              s.customId = oldId;
              _id.text = _u.edit('diameter', oldId);
            } else {
              s.size = seriesById(v).nearest(oldId).label;
            }
          });
          widget.onChanged();
        },
      ),
      const SizedBox(height: 12),
      if (s.isCustom)
        Row(children: [
          Expanded(
              child: NumField(_id, t('İç çap', 'Inner diameter'), suffix: _u.sym('diameter'),
                  onChanged: (v) {
            final n = parseNum(v);
            if (n != null && n > 0) {
              s.customId = _u.back('diameter', n);
              widget.onChanged();
            }
          })),
          const SizedBox(width: 12),
          Expanded(
              child: NumField(_rough, t('Pürüzlülük', 'Roughness'), suffix: _u.sym('roughness'),
                  onChanged: (v) {
            final n = parseNum(v);
            if (n != null && n >= 0) {
              s.customRough = _u.back('roughness', n);
              widget.onChanged();
            }
          })),
        ])
      else ...[
        _Chips<PipeSize>(
          seriesById(s.series).sizes,
          seriesById(s.series).sizeByLabel(s.size),
          (z) => z.label,
          (z) {
            setState(() => s.size = z.label);
            widget.onChanged();
            widget.onSizeTap?.call();
          },
        ),
        const SizedBox(height: 8),
        Text(
            '${t('İç çap', 'ID')} ${_u.nu(t, 'diameter', s.idMm, 1)}  ·  ε ${_u.trimU(t, 'roughness', s.roughMm, 4)}',
            style: TextStyle(
                fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
    ]);
  }
}

/// Eleman ekleme / düzenleme sayfası.
Future<ElAction?> showElementSheet(BuildContext context,
        {required El el,
        required bool isNew,
        required PipeSpec spec,
        required Vec3 dir,
        String flowUnit = 'm³/h',
        double? qIn}) =>
    _sheet<ElAction>(context, _ElementForm(el, isNew, spec, dir, flowUnit, qIn));

class _ElementForm extends StatefulWidget {
  final El el;
  final bool isNew;
  final PipeSpec spec;
  final Vec3 dir;
  final String flowUnit; // projenin debi birimi
  final double? qIn; // elemana giren debi (m³/s), düzenlemede
  const _ElementForm(this.el, this.isNew, this.spec, this.dir, this.flowUnit, this.qIn);
  @override
  State<_ElementForm> createState() => _ElementFormState();
}

class _ElementFormState extends State<_ElementForm> {
  late final El e = widget.el;
  late final _pipe = widget.spec.copy();
  final _len = TextEditingController();
  late final _name = TextEditingController(text: e.name);
  late final _k = TextEditingController(text: e.k == 0 ? '' : _trim(e.k));
  final _dh = TextEditingController();
  final _draw = TextEditingController();
  String? _error;
  late FrictionUnits _u;
  String? _unitKey;

  // ilk gösterilen metinler: dokunulmayan alan birim çevriminden geçmez
  String _len0 = '', _dh0 = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _u = FrictionUnits(settingsOf(context));
    final key = '${_u.sym('length')}|${_u.sym('head')}';
    if (key == _unitKey) return;
    _unitKey = key;
    _len.text = _len0 = widget.isNew ? '' : _u.edit('length', e.len);
    _dh.text = _dh0 = e.dh == 0 ? '' : _u.edit('head', e.dh);
    _draw.text = _draw0 = e.draw <= 0 ? '' : FrictionUnits.plain(_fu.flowSi(e.draw));
  }

  /// Debi gösterimi: ayarlardaki debi birimi, yoksa projenin birimi.
  FrictionUnits get _fu => FrictionUnits(settingsOf(context), projectFlowUnit: widget.flowUnit);
  String _draw0 = '';

  /// Hızlı uzunluk seçenekleri (gösterilen birimde).
  List<double> get _quickLengths => switch (_u.sym('length')) {
        'm' => const [0.5, 1, 2, 3, 5, 6, 10, 12, 20, 50, 100],
        'ft' => const [1, 2, 3, 5, 10, 20, 21, 40, 50, 100, 200],
        _ => [for (final m in const [0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0]) _u.v('length', m)],
      };

  String _trim(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    for (final c in [_len, _name, _k, _dh, _draw]) {
      c.dispose();
    }
    super.dispose();
  }

  void _done([String action = 'save']) {
    final t = T.of(context);
    if (action == 'save' || action == 'side') {
      if (e.type == 'pipe') {
        final n = parseNum(_len.text);
        if (n == null || n <= 0) {
          setState(() => _error = t('Geçerli bir uzunluk girin', 'Enter a valid length'));
          return;
        }
        if (_len.text != _len0) e.len = _u.back('length', n);
      }
      if (e.type == 'tee' && _draw.text != _draw0) {
        final n = _draw.text.trim().isEmpty ? 0.0 : parseNum(_draw.text);
        if (n == null || n < 0) {
          setState(() => _error = t('Geçerli bir debi girin', 'Enter a valid flow'));
          return;
        }
        final q = n == 0 ? 0.0 : flowToM3s(_fu.flowBack(n), widget.flowUnit);
        final qIn = widget.qIn == null ? null : math.max(0.0, widget.qIn! - e.nestedSideFlow);
        if (qIn != null && q > qIn * (1 + 1e-9)) {
          setState(() => _error = t(
              'Bu debi, te\'ye gelen debiden (${_fu.trimFlow(t, qIn)}) büyük olamaz',
              'This flow cannot exceed the flow reaching the tee (${_fu.trimFlow(t, qIn)})'));
          return;
        }
        e.draw = q;
      }
      if (e.type == 'custom' && e.rec == null) {
        e.name = _name.text.trim();
        e.k = parseNum(_k.text) ?? 0;
        if (_dh.text != _dh0) e.dh = _u.back('head', parseNum(_dh.text) ?? 0);
        if (e.k <= 0 && e.dh <= 0) {
          setState(() => _error = t('K veya kayıp değeri girin', 'Enter K or head loss'));
          return;
        }
      }
    }
    final pipe = !widget.isNew && e.type == 'pipe' && !sameSpec(_pipe, widget.spec) ? _pipe : null;
    Navigator.pop(context, (action: action, el: e, pipe: pipe));
  }

  /// Eklenmiş elemanı aynı yerde başka bir cinsle ([group]: valve | check | other) ya da
  /// türle (elbow | tee) değiştirir. Kaydedilene kadar projeye yazılmaz.
  Future<void> _swap(String group) async {
    if (group == 'elbow' || group == 'tee') {
      setState(() => convertEl(e, group, series: widget.spec.series, dir: widget.dir));
      return;
    }
    final pick = await showFitPicker(context, group, StoreScope.read(context).recentFits,
        series: widget.spec.series, dMm: widget.spec.idMm, swap: true);
    if (pick == null || !mounted) return;
    setState(() {
      _error = null;
      final snap = pick.user == null ? null : snapshotOf(pick.user!);
      if (snap == null && pick.id != 'custom') {
        swapFit(e, pick.id);
        return;
      }
      if (e.type == 'custom' && e.rec == null && snap == null) return; // zaten elle girilen kayıp
      convertEl(e..type = '', 'custom', series: widget.spec.series, dir: widget.dir);
      if (snap != null) setElFitting(e, snap, widget.spec.idMm);
      _name.text = _k.text = _dh.text = _dh0 = '';
    });
  }

  /// "Cinsini değiştir" ve "Türünü değiştir" düğmeleri.
  Widget _swapRow(T t) {
    final group = switch (e.type) {
      'fit' => fitById(e.fit).group,
      'custom' => const ['valve', 'check'].contains(e.rec?['group']) ? e.rec!['group'] as String : 'other',
      _ => e.type,
    };
    final fitting = e.type == 'fit' || e.type == 'custom';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        if (fitting)
          OutlinedButton.icon(
              key: const ValueKey('swap-kind'),
              onPressed: () => _swap(group),
              icon: const Icon(Icons.swap_horiz),
              label: Text(t('Cinsini değiştir', 'Change kind'))),
        MenuAnchor(
          menuChildren: [
            for (final (id, name) in [
              ('elbow', t('Dirsek', 'Elbow')),
              ('tee', t('Te', 'Tee')),
              ('valve', t('Vana', 'Valve')),
              ('check', t('Çekvalf', 'Check valve')),
              ('other', t('Diğer ekipman', 'Other equipment')),
            ])
              if (id != group)
                MenuItemButton(
                    key: ValueKey('swap-$id'),
                    onPressed: () => _swap(id),
                    child: Text(name, style: const TextStyle(fontSize: 16))),
          ],
          builder: (context, menu, _) => OutlinedButton.icon(
              key: const ValueKey('swap-type'),
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
              icon: const Icon(Icons.arrow_drop_down),
              label: Text(t('Türünü değiştir', 'Change type'))),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final isNew = widget.isNew;
    final body = <Widget>[];
    final glyph = IsoSpec.el(e, spec: e.type == 'pipe' ? _pipe : widget.spec);

    switch (e.type) {
      case 'pipe':
        body.addAll([
          _Header(t('Boru', 'Pipe'),
              '${_pipe.label(t.isTr)} · ${dirLabel(t, _dirCode(widget.dir))}', glyph),
          NumField(_len, t('Uzunluk', 'Length'),
              suffix: _u.sym('length'), autofocus: isNew, onSubmitted: (_) => _done()),
          const SizedBox(height: 12),
          _Chips<double>(_quickLengths, null,
              (v) => '${t.trim(v)} ${_u.sym('length')}', (v) {
            _len.text = FrictionUnits.plain(v);
            if (isNew) _done();
          }),
          if (!isNew) ...[
            SectionTitle(t('Malzeme ve çap', 'Material and size')),
            SpecPicker(_pipe, onChanged: () => setState(() {})),
            const SizedBox(height: 8),
            Text(
                t('Yalnız bu boru değişir. Çapı ya da malzemesi farklı kalan komşusuyla arasına redüksiyon girer, kaybı hesaba katılır.',
                    'Only this pipe changes. A reducer goes in where a neighbour keeps another size or material, and its loss counts.'),
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          ],
        ]);
      case 'elbow':
        body.addAll([
          _Header(t('Dirsek', 'Elbow'), widget.spec.label(t.isTr), glyph),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 90, label: Text('90°')),
              ButtonSegment(value: 45, label: Text('45°')),
            ],
            selected: {e.angle},
            onSelectionChanged: (s) => setState(() => e.angle = s.first),
          ),
          const SizedBox(height: 12),
          _Chips<String>(elbowKinds, e.kind, (k) => elbowKindLabel(t, k),
              (k) => setState(() => e.kind = k)),
          SectionTitle(isNew
              ? t('Dönüş yönü — dokun ve ekle', 'Turn direction — tap to add')
              : t('Dönüş yönü', 'Turn direction')),
          DirPad(
              options: turnOptions(widget.dir),
              selected: isNew ? null : e.to,
              onPick: (c) {
                setState(() => e.to = c);
                if (isNew) _done();
              }),
        ]);
      case 'tee':
        final series = widget.spec.isCustom ? null : seriesById(widget.spec.series);
        body.addAll([
          _Header(t('Te', 'Tee'), widget.spec.label(t.isTr), glyph),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'branch', label: Text(t('Hat branşa döner', 'Line turns into branch'))),
              ButtonSegment(value: 'run', label: Text(t('Hat düz gider', 'Line goes straight'))),
            ],
            selected: {e.kind},
            onSelectionChanged: (s) => setState(() => e.kind = s.first),
          ),
          if (series != null) ...[
            SectionTitle(t('Branş çapı', 'Branch size')),
            _Chips<String>(
                [
                  '=',
                  for (final z in series.sizes)
                    if (z.id < widget.spec.idMm) z.label
                ],
                e.spec?.size ?? '=',
                (v) => v == '=' ? t('Eşit te', 'Equal tee') : '${t('İnegal', 'Reducing')} $v',
                (v) => setState(() =>
                    e.spec = v == '=' ? null : PipeSpec(widget.spec.series, v))),
          ],
          SectionTitle(e.side.isNotEmpty
              ? t('Kol ucundaki debi', 'Flow at the branch end')
              : e.kind == 'branch'
                  ? t('Düz çıkıştan giden debi', 'Flow through the straight outlet')
                  : t('Branştan giden debi', 'Flow through the branch')),
          NumField(_draw, t('Debi (boş = akış yok)', 'Flow (empty = no flow)'),
              suffix: _fu.flowSym),
          const SizedBox(height: 6),
          Text(
              [
                t('Bu debi hattın toplamından ayrılır; hattın devamı kalan debiyle hesaplanır.',
                    'This flow leaves the line total; the rest of the line carries the remainder.'),
                if (e.nestedSideFlow > 0)
                  t('Kolun içindeki te\'lerden ayrıca ${_fu.trimFlow(t, e.nestedSideFlow)} gider.',
                      'The tees inside the branch take another ${_fu.trimFlow(t, e.nestedSideFlow)}.'),
                if (widget.qIn != null)
                  t('Te\'ye gelen debi: ${_fu.trimFlow(t, widget.qIn!)}.',
                      'Flow reaching the tee: ${_fu.trimFlow(t, widget.qIn!)}.'),
              ].join(' '),
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          if (!isNew) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
                key: const ValueKey('tee-side'),
                onPressed: () => _done('side'),
                icon: const Icon(Icons.call_split),
                label: Text(e.side.isEmpty
                    ? t('Bu çıkıştan devam et', 'Continue from this outlet')
                    : t('Kolun sonuna ekle', 'Add to the end of the branch'))),
          ],
          SectionTitle(e.kind == 'branch'
              ? (isNew
                  ? t('Branş yönü — dokun ve ekle', 'Branch direction — tap to add')
                  : t('Branş yönü', 'Branch direction'))
              : t('Branş yönü', 'Branch direction')),
          DirPad(
              options: turnOptions(widget.dir),
              selected: isNew ? null : e.to,
              onPick: (c) {
                setState(() => e.to = c);
                if (isNew) _done();
              }),
        ]);
      case 'reducer':
        e.spec ??= widget.spec.copy();
        body.addAll([
          _Header(t('Redüksiyon / geçiş', 'Reducer / transition'),
              '${t('Giriş', 'Inlet')}: ${widget.spec.label(t.isTr)}', glyph),
          SectionTitle(isNew
              ? t('Çıkış çapı — dokun ve ekle', 'Outlet size — tap to add')
              : t('Çıkış çapı', 'Outlet size')),
          SpecPicker(e.spec!,
              onChanged: () => setState(() {}), onSizeTap: isNew ? _done : null),
        ]);
      case 'fit':
        final d = fitById(e.fit);
        final k0 = fitK(d, widget.spec.idMm, fT(widget.spec.idMm));
        final k = throttledK(d, k0, e.open);
        body.addAll([
          _Header(d.name(t.isTr), '${widget.spec.label(t.isTr)} · K = ${t.n(k)}', glyph),
          if (isThrottleable(d)) ...[
            SectionTitle(t('Açıklık (kısma)', 'Opening (throttling)')),
            Row(children: [
              Expanded(
                child: Slider(
                  value: e.open.clamp(10, 100).toDouble(),
                  min: 10,
                  max: 100,
                  divisions: 18,
                  label: '%${e.open.round()}',
                  semanticFormatterCallback: (v) => t('Yüzde ${v.round()} açık', '${v.round()} percent open'),
                  onChanged: (v) => setState(() => e.open = v.roundToDouble()),
                ),
              ),
              SizedBox(
                width: 64,
                child: Text(t('%${e.open.round()}', '${e.open.round()}%'),
                    textAlign: TextAlign.end, style: Theme.of(context).textTheme.titleMedium),
              ),
            ]),
            _Chips<double>(
                const [100, 75, 50, 25],
                e.open,
                (v) => v == 100 ? t('Tam açık', 'Fully open') : t('%${v.round()}', '${v.round()}%'),
                (v) => setState(() => e.open = v)),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                e.open >= 100
                    ? t('Tam açık K = ${t.n(k0)}', 'Fully open K = ${t.n(k0)}')
                    : t('Tam açık K = ${t.n(k0)} → kısılmış K = ${t.n(k)} (×${t.n(k / k0, 1)})',
                        'Fully open K = ${t.n(k0)} → throttled K = ${t.n(k)} (×${t.n(k / k0, 1)})'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ],
          if (d.specs.isNotEmpty) ...[
            SectionTitle(t('Tip', 'Type')),
            _Chips<String>(d.specs, e.variant, (v) => v,
                (v) => setState(() => e.variant = e.variant == v ? '' : v)),
          ],
          if (hasPressureClass(d)) ...[
            SectionTitle(t('Basınç sınıfı', 'Pressure class')),
            _Chips<String>(pressureClasses, e.pn, (v) => v,
                (v) => setState(() => e.pn = e.pn == v ? '' : v)),
          ],
        ]);
      case 'custom' when e.rec != null:
        final rec = fittingFromSnapshot(e.rec);
        final turns = const ['elbow', 'tee'].contains(e.rec!['group']);
        body.addAll([
          _Header(
              snapshotName(e.rec!, t.isTr),
              [
                widget.spec.label(t.isTr),
                if (rec != null) kLabel(t, rec, dMm: widget.spec.idMm),
              ].join(' · '),
              glyph),
          SnapshotHint(
              snap: e.rec!,
              onUpdate: (s) => setState(() => setElFitting(e, s, widget.spec.idMm))),
          Text(
              t('Elemanın tanımı bu projede saklanır; kütüphanedeki değişiklik ya da silme sonucu değiştirmez.',
                  'The definition is stored in this project; editing or deleting it in the library does not change the result.'),
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          if (turns)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  t('Yalnız kayıp hesabına girer; çizimde hattın yönünü değiştirmez.',
                      'Counts for the loss only; it does not turn the line in the drawing.'),
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            ),
        ]);
      case 'custom':
        body.addAll([
          _Header(t('Özel kayıp', 'Custom loss'),
              t('Eşanjör, filtre, katalog değeri bilinen ekipman', 'Heat exchanger, filter, catalogued equipment'),
              glyph),
          TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: t('Ad', 'Name'))),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: NumField(_k, t('K katsayısı', 'K coefficient'))),
            const SizedBox(width: 12),
            Expanded(
                child: NumField(_dh, t('Sabit kayıp', 'Fixed loss'),
                    suffix: _u.headSym(t))),
          ]),
          const SizedBox(height: 6),
          Text(
              t('Sabit kayıp, tasarım debisindeki değerdir; sistem eğrisinde Q² ile ölçeklenir.',
                  'Fixed loss is at design flow; it scales with Q² on the system curve.'),
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
        ]);
    }
    if (!isNew && e.type != 'pipe' && e.type != 'reducer') body.insert(1, _swapRow(t));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ...body,
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: TextStyle(color: cs.error, fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 20),
        if (isNew)
          FilledButton.icon(
              onPressed: _done, icon: const Icon(Icons.add), label: Text(t('Ekle', 'Add')))
        else
          Row(children: [
            IconButton.outlined(
                tooltip: t('Sil', 'Delete'),
                onPressed: () => _done('delete'),
                icon: Icon(Icons.delete_outline, color: cs.error)),
            const SizedBox(width: 8),
            IconButton.outlined(
                tooltip: t('Çoğalt', 'Duplicate'),
                onPressed: () => _done('duplicate'),
                icon: const Icon(Icons.copy_outlined)),
            const SizedBox(width: 12),
            Expanded(
                child: FilledButton(onPressed: _done, child: Text(t('Kaydet', 'Save')))),
          ]),
      ],
    );
  }
}

String _dirCode(Vec3 d) {
  for (final c in dirCodes) {
    if (dirVec(c).dot(d) > 0.99) return c;
  }
  return d.z > 0.1 ? '+z' : (d.z < -0.1 ? '-z' : '+x');
}

/// Ekipman seçici sonucu: katalog kimliği (`id`), `custom` (elle özel kayıp) ya da
/// kullanıcı kütüphanesinden bir eleman ([user] dolu).
typedef FitPick = ({String id, FittingRec? user});

/// Kullanıcı elemanının sürtünme seçicisindeki grubu (valve | check | other).
String frictionFitGroup(FittingRec f) =>
    const ['valve', 'check'].contains(f.group) ? f.group : 'other';

/// [e]'yi kütüphane elemanı yapar: tanımın kopyası projeye girer. Ad ve K, kopyayı
/// tanımayan eski sürümler için de yazılır ([dMm] = boru iç çapı).
void setElFitting(El e, Map<String, dynamic> snap, double dMm) {
  e
    ..rec = snap
    ..name = snapshotName(snap, true)
    ..k = snapshotK(snap, dMm: dMm);
}

/// Ekipman seçici: son kullanılanlar üstte, ardından kullanıcının kendi elemanları.
/// [dMm] verilirse kullanıcı elemanlarının K'sı o iç çapa göre yazılır.
Future<FitPick?> showFitPicker(BuildContext context, String group, List<String> recents,
    {String series = 'steel_sch40', double? dMm, bool swap = false}) async {
  if (!UserDb.instance.loaded) await UserDb.instance.load();
  if (!context.mounted) return null;
  final t = T.of(context);
  final mine = [for (final f in UserDb.instance.fittings) if (frictionFitGroup(f) == group) f];
  final defs = fitCatalog.where((f) => f.group == group).toList();
  final recent = [
    for (final id in recents)
      if (defs.any((d) => d.id == id)) fitById(id)
  ];
  final title = switch (group) {
    'valve' => t('Vana', 'Valve'),
    'check' => t('Çekvalf', 'Check valve'),
    _ => t('Diğer ekipman', 'Other equipment'),
  };
  return _sheet<FitPick>(
    context,
    Builder(builder: (context) {
      final cs = Theme.of(context).colorScheme;
      String kText(FitDef d) => d.k != null ? 'K ${t.trim(d.k!)}' : 'K ${t.trim(d.ft!)}·fT';
      void pick(String id, [FittingRec? user]) =>
          Navigator.pop<FitPick>(context, (id: id, user: user));
      Widget card(IsoSpec glyph, String name, String k, VoidCallback onTap, double w) => SizedBox(
            width: w,
            child: Material(
              color: cs.surfaceContainerLowest,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: cs.outlineVariant)),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                  child: Column(children: [
                    IsoGlyph(glyph, size: 76),
                    const SizedBox(height: 4),
                    Text(name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, height: 1.2)),
                    Text(k,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5,
                            color: cs.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()])),
                  ]),
                ),
              ),
            ),
          );
      Widget grid(List<Widget Function(double w)> cards) => LayoutBuilder(builder: (context, c) {
            final cols = c.maxWidth >= 520 ? 4 : (c.maxWidth >= 340 ? 3 : 2);
            final w = (c.maxWidth - (cols - 1) * 8) / cols;
            return Wrap(spacing: 8, runSpacing: 8, children: [for (final f in cards) f(w)]);
          });
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Header(title, swap ? t('Dokun ve değiştir', 'Tap to replace') : t('Dokun ve ekle', 'Tap to add')),
        if (recent.isNotEmpty) ...[
          SectionTitle(t('Son kullanılan', 'Recent')),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final d in recent)
              ActionChip(
                  avatar: IsoGlyph.fit(d.id, series: series, size: 28),
                  label: Text(d.name(t.isTr)),
                  onPressed: () => pick(d.id)),
          ]),
        ],
        if (mine.isNotEmpty) ...[
          SectionTitle(t('Benim elemanlarım', 'My fittings')),
          grid([
            for (final f in mine)
              (w) => card(IsoSpec.user(f.symbol, f.group, series: series), f.name(t.isTr),
                  kLabel(t, f, dMm: dMm), () => pick(f.id, f), w)
          ]),
        ],
        if (recent.isNotEmpty || mine.isNotEmpty) SectionTitle(t('Tümü', 'All')),
        grid([
          for (final d in defs)
            (w) => card(IsoSpec.fit(d.id, series: series), d.name(t.isTr), kText(d), () => pick(d.id), w)
        ]),
        const SizedBox(height: 8),
        if (group == 'other')
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            minTileHeight: 56,
            leading: const Icon(Icons.tune),
            title: Text(t('Özel kayıp (K veya mSS)', 'Custom loss (K or head)'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            onTap: () => pick('custom'),
          ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          minTileHeight: 56,
          leading: const Icon(Icons.add_circle_outline),
          title: Text(t('Kütüphaneye yeni eleman ekle', 'Add a new fitting to the library'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          subtitle: Text(t('Adı, K değeri ve sembolüyle; tüm projelerde kullanılır',
              'With its name, K value and symbol; available in all projects')),
          onTap: () async {
            final f = await showFittingForm(context, group: group);
            if (f != null && context.mounted) pick(f.id, f);
          },
        ),
      ]);
    }),
  );
}

/// Debi girişi.
Future<void> showFlowSheet(BuildContext context, Project p, VoidCallback onChanged) =>
    _sheet<void>(context, _FlowForm(p, onChanged));

class _FlowForm extends StatefulWidget {
  final Project p;
  final VoidCallback onChanged;
  const _FlowForm(this.p, this.onChanged);
  @override
  State<_FlowForm> createState() => _FlowFormState();
}

class _FlowFormState extends State<_FlowForm> {
  final _c = TextEditingController();
  late FrictionUnits _u;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _u = FrictionUnits.of(settingsOf(context), widget.p);
    if (!_init) {
      _init = true;
      _c.text = T.of(context).trim(_u.flow(widget.p.flow));
      _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _apply() {
    final n = parseNum(_c.text);
    if (n != null && n >= 0) {
      widget.p.flow = _u.flowBack(n);
      widget.onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final p = widget.p;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Header(t('Debi', 'Flow rate')),
      NumField(_c, t('Debi', 'Flow rate'),
          suffix: _u.flowSym,
          autofocus: true,
          onChanged: (_) => _apply(),
          onSubmitted: (_) => Navigator.pop(context)),
      const SizedBox(height: 12),
      if (_u.flowFromSettings)
        Text(
            t('Birim Ayarlar › Birimler bölümünden gelir (${_u.flowSym}).',
                'The unit comes from Settings › Units (${_u.flowSym}).'),
            style: TextStyle(
                fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant))
      else
      SegmentedButton<String>(
        segments: [for (final u in flowUnits) ButtonSegment(value: u, label: Text(u))],
        selected: {p.flowUnit},
        onSelectionChanged: (s) {
          setState(() {
            p.flowUnit = s.first;
            _u = FrictionUnits.of(settingsOf(context), p);
          });
          widget.onChanged();
        },
      ),
      const SizedBox(height: 20),
      FilledButton(
          onPressed: () => Navigator.pop(context), child: Text(t('Tamam', 'Done'))),
    ]);
  }
}

/// Hat ayarları: akışkan, başlangıç borusu, basınçlar.
Future<void> showLineSettings(BuildContext context, Project p, VoidCallback onChanged) =>
    _sheet<void>(context, _LineSettings(p, onChanged));

class _LineSettings extends StatefulWidget {
  final Project p;
  final VoidCallback onChanged;
  const _LineSettings(this.p, this.onChanged);
  @override
  State<_LineSettings> createState() => _LineSettingsState();
}

class _LineSettingsState extends State<_LineSettings> {
  late final Project p = widget.p;
  // Fields show the settings' units and pressure reference; the project keeps its own
  // units as before (°C, kg/m³, m²/s, gauge bar `p1Bar`, `p2Bar`).
  final _temp = TextEditingController();
  final _rho = TextEditingController();
  final _nu = TextEditingController();
  final _p1 = TextEditingController();
  final _p2 = TextEditingController();
  late final _eff = TextEditingController(text: FrictionUnits.plain(p.pumpEff, true));
  late final _notes = TextEditingController(text: p.notes);
  late FrictionUnits _u;
  (String, double)? _refKey;

  String _pText(double gaugeBar) =>
      FrictionUnits.plain(double.parse(_u.pressure(gaugeBar).toStringAsFixed(5)), true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final st = settingsOf(context);
    _u = FrictionUnits(st);
    final key = (
      [_u.pressureSym, for (final q in const ['temperature', 'density', 'kinvisc']) _u.sym(q)].join('|'),
      st.atmPa
    );
    if (_refKey == key) return;
    _refKey = key;
    _p1.text = _pText(p.p1Bar);
    _p2.text = _pText(p.p2Bar);
    _temp.text = _u.edit('temperature', p.tempC);
    _rho.text = _u.edit('density', p.customRho);
    _nu.text = _u.edit('kinvisc', p.customNu * 1e6);
  }

  /// Pressure typed in the settings' reference -> gauge bar of the model.
  void _setPressure(String v, void Function(double) apply) {
    final st = settingsOf(context);
    final n = parseNum(v);
    if (n == null) return;
    if (!st.gaugePressure && n < 0) return; // absolute pressure cannot be negative
    final g = _u.pressureBack(n);
    final bar = _u.sym('pressure') == 'bar';
    apply(bar && st.gaugePressure ? g : double.parse(g.toStringAsFixed(bar ? 6 : 9)));
    widget.onChanged();
  }

  @override
  void dispose() {
    for (final c in [_temp, _rho, _nu, _p1, _p2, _eff, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  /// [q]: alanın büyüklüğü (gösterilen birimden model birimine çevrilir); [min]/[max] modelde.
  void _set(String v, void Function(double) apply, {String? q, double? min, double? max}) {
    final shown = parseNum(v);
    if (shown == null) return;
    final n = q == null ? shown : _u.back(q, shown);
    if (min != null && n < min) return;
    if (max != null && n > max) return;
    apply(n);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Header(t('Hat ayarları', 'Line settings')),
      SectionTitle(t('Hat görevi', 'Line role')),
      SegmentedButton<LineRole>(
        showSelectedIcon: false,
        segments: [
          for (final r in LineRole.values)
            ButtonSegment(value: r, label: Text(lineRoleLabel(t, r).split(' ').first)),
        ],
        selected: {lineRoleOf(p)},
        onSelectionChanged: (s) {
          setState(() => setLineRole(p, s.first));
          widget.onChanged();
        },
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Builder(builder: (context) {
          final b = projectBand(p, settingsOf(context));
          return Text(
              '${t('Önerilen hız', 'Recommended velocity')}: ${_u.n(t, 'velocity', b.min, 1)}–${_u.nu(t, 'velocity', b.max, 1)}'
              '${lineRoleOf(p) == LineRole.discharge ? '' : t(' · pompa yüksekliği profile eklenmez', ' · pump head not added to the profile')}',
              style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant));
        }),
      ),
      SectionTitle(t('Akışkan', 'Fluid')),
      DropdownButtonFormField<String>(
        initialValue: p.fluid,
        isExpanded: true,
        items: [
          for (final f in fluidCatalog)
            DropdownMenuItem(value: f.id, child: Text(f.name(t.isTr)))
        ],
        onChanged: (v) {
          setState(() => p.fluid = v ?? 'water');
          widget.onChanged();
        },
      ),
      const SizedBox(height: 12),
      if (p.fluid == 'water')
        NumField(_temp, t('Sıcaklık', 'Temperature'),
            suffix: _u.sym('temperature'),
            onChanged: (v) => _set(v, (n) => p.tempC = n, q: 'temperature', min: 0, max: 100)),
      if (p.fluid == 'custom')
        Row(children: [
          Expanded(
              child: NumField(_rho, t('Yoğunluk', 'Density'),
                  suffix: _u.sym('density'),
                  onChanged: (v) => _set(v, (n) => p.customRho = n, q: 'density', min: 1))),
          const SizedBox(width: 12),
          Expanded(
              child: NumField(_nu, t('Kin. viskozite', 'Kin. viscosity'),
                  suffix: _u.sym('kinvisc'),
                  onChanged: (v) => _set(v, (n) => p.customNu = n / 1e6, q: 'kinvisc', min: 0.001))),
        ]),
      SectionTitle(t('Hat başı borusu', 'Starting pipe')),
      SpecPicker(p.startSpec, onChanged: widget.onChanged),
      SectionTitle(t('Başlangıç yönü', 'Starting direction')),
      DirPad(
          options: dirCodes,
          selected: p.startDir,
          onPick: (c) {
            setState(() => p.startDir = c);
            widget.onChanged();
          }),
      SectionTitle(
          '${t('Basınçlar', 'Pressures')} (${pressureRefWord(settingsOf(context), isTr: t.isTr)})'),
      Row(children: [
        Expanded(
            child: NumField(_p1, t('Hat başı', 'At start'),
                suffix: _u.pressureSym,
                onChanged: (v) => _setPressure(v, (n) => p.p1Bar = n))),
        const SizedBox(width: 12),
        Expanded(
            child: NumField(_p2, t('Hat sonu (istenen)', 'At end (required)'),
                suffix: _u.pressureSym,
                onChanged: (v) => _setPressure(v, (n) => p.p2Bar = n))),
      ]),
      const SizedBox(height: 12),
      NumField(_eff, t('Pompa verimi', 'Pump efficiency'),
          suffix: '%', onChanged: (v) => _set(v, (n) => p.pumpEff = n, min: 1, max: 100)),
      SectionTitle(t('Notlar', 'Notes')),
      TextField(
          controller: _notes,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (v) {
            p.notes = v;
            widget.onChanged();
          }),
      const SizedBox(height: 20),
      FilledButton(
          onPressed: () => Navigator.pop(context), child: Text(t('Tamam', 'Done'))),
    ]);
  }
}

Future<String?> promptText(BuildContext context,
    {required String title, String initial = '', String? label}) {
  final c = TextEditingController(text: initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  final t = T.of(context);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: label),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim())),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('Vazgeç', 'Cancel'))),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: Text(t('Tamam', 'OK'))),
      ],
    ),
  );
}
