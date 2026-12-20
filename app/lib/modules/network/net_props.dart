/// Özellik paneli: seçili düğüm/bağlantı, çoklu seçim (toplu düzenleme) ve ağ ayarları.
/// Telefonda alt sayfada, ≥700 px'te yan panelde gösterilir.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/db.dart';
import '../../ui/common.dart';
import '../../ui/db_pickers.dart';
import '../../ui/unit_field.dart';
import 'net_checks.dart' show orificeIssueText;
import 'net_curves.dart';
import 'net_derived.dart';
import 'net_editor.dart';
import 'net_flip.dart';
import 'net_orifice.dart';
import 'net_i18n.dart';
import 'net_model.dart';
import 'net_report.dart' show fmtNetP;

/// Panel içeriği (kaydırılabilir liste). [scroll] dış kaydırma denetleyicisi (alt sayfa).
class NetPropsPanel extends StatelessWidget {
  const NetPropsPanel({super.key, required this.ed, required this.readOnly, this.scroll});
  final NetEditor ed;
  final bool readOnly;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ed,
      builder: (context, _) {
        final s = ed.single;
        final List<Widget> body;
        if (s != null && s.$1 == 'node' && ed.net.node(s.$2) != null) {
          body = _NodeProps(ed: ed, n: ed.net.node(s.$2)!, ro: readOnly).items(context);
        } else if (s != null && s.$1 == 'link' && ed.net.link(s.$2) != null) {
          body = _LinkProps(ed: ed, l: ed.net.link(s.$2)!, ro: readOnly).items(context);
        } else if (ed.hasSelection) {
          body = _MultiProps(ed: ed, ro: readOnly).items(context);
        } else {
          body = _NetworkProps(ed: ed, ro: readOnly).items(context);
        }
        return ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: body,
        );
      },
    );
  }
}

// ---------------------------------------------------------------- ortak parçalar

/// Sayısal alan. [pRef] true ise (yalnız `pressure`) model değeri atmosfere göre
/// manometrik Pa'dır ve alan ayardaki gösterge/mutlak referansla gösterir/alır.
Widget numField(NetEditor ed, String key, String qty, String label, double? v, void Function(Network n, double v) set,
    {bool ro = false,
    double? min = 0,
    bool exclusive = false,
    double? max,
    String? helper,
    String? unit,
    bool pRef = false}) {
  if (pRef && qty == 'pressure') {
    return Builder(builder: (context) {
      final atm = settingsOf(context).atmPa;
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: UnitField(
          key: ValueKey(key),
          quantity: qty,
          si: v == null ? null : v + atm,
          label: label,
          min: min == null ? null : min + atm,
          max: max == null ? null : max + atm,
          minExclusive: exclusive,
          helper: helper,
          unit: unit,
          enabled: !ro,
          pressureRef: true,
          onChanged: (x) {
            if (x != null) ed.set(key, (n) => set(n, x - atm));
          },
        ),
      );
    });
  }
  if (qty.isEmpty) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: NumField(
        key: ValueKey(key),
        value: v,
        label: label,
        min: min,
        max: max,
        minExclusive: exclusive,
        helper: helper,
        suffix: unit,
        enabled: !ro,
        onChanged: (x) => ed.set(key, (n) => set(n, x)),
      ),
    );
  }
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: UnitField(
      key: ValueKey(key),
      quantity: qty,
      si: v,
      label: label,
      min: min,
      max: max,
      minExclusive: exclusive,
      helper: helper,
      unit: unit,
      enabled: !ro,
      onChanged: (x) {
        if (x != null) ed.set(key, (n) => set(n, x));
      },
    ),
  );
}

class _TextField extends StatefulWidget {
  const _TextField({super.key, required this.label, required this.value, required this.onSubmit, this.ro = false,
      this.maxLines = 1, this.validate});
  final String label;
  final String value;
  final bool ro;
  final int maxLines;
  final ValueChanged<String> onSubmit;
  final String? Function(String)? validate;

  @override
  State<_TextField> createState() => _TextFieldState();
}

class _TextFieldState extends State<_TextField> {
  late final TextEditingController _c = TextEditingController(text: widget.value);
  String? _err;

  @override
  void didUpdateWidget(_TextField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && _c.text != widget.value) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _commit() {
    final e = widget.validate?.call(_c.text);
    setState(() => _err = e);
    if (e == null && _c.text != widget.value) widget.onSubmit(_c.text);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Focus(
          onFocusChange: (f) {
            if (!f) _commit();
          },
          child: TextField(
            controller: _c,
            enabled: !widget.ro,
            maxLines: widget.maxLines,
            decoration: InputDecoration(labelText: widget.label, errorText: _err, border: const OutlineInputBorder()),
            onSubmitted: (_) => _commit(),
          ),
        ),
      );
}

Widget _header(BuildContext context, IconData icon, String title, String subtitle, {List<Widget> actions = const []}) {
  final tt = Theme.of(context).textTheme;
  final cs = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 12),
    child: Row(children: [
      Icon(icon, color: cs.primary),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: tt.titleMedium),
          if (subtitle.isNotEmpty) Text(subtitle, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ]),
      ),
      ...actions,
    ]),
  );
}

Widget _seg<V>(BuildContext context, List<(V, String)> items, V value, ValueChanged<V>? onChanged) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SegmentedButton<V>(
          showSelectedIcon: false,
          segments: [for (final i in items) ButtonSegment<V>(value: i.$1, label: Text(i.$2))],
          selected: {value},
          onSelectionChanged: onChanged == null ? null : (s) => onChanged(s.first),
        ),
      ),
    );

Widget _drop(BuildContext context, String label, String value, List<(String, String)> items, ValueChanged<String>? f) {
  final has = items.any((i) => i.$1 == value);
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: DropdownButtonFormField<String>(
      initialValue: has ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      items: [for (final i in items) DropdownMenuItem(value: i.$1, child: Text(i.$2, overflow: TextOverflow.ellipsis))],
      onChanged: f == null ? null : (v) => v == null ? null : f(v),
    ),
  );
}

String? _idCheck(T t, Network n, String old, String s) {
  if (s == old) return null;
  if (!isValidNetId(s)) return t('Boşluk, ; ve " içermeyen en çok 31 karakter.', 'Up to 31 characters without spaces, ; or ".');
  if (n.node(s) != null || n.link(s) != null) return t('Bu kimlik kullanılıyor.', 'This ID is already used.');
  return null;
}

List<(String, String)> _patterns(T t, Network n) =>
    [('', t('Sabit (desen yok)', 'Constant (no pattern)')), for (final p in n.patterns) (p.id, p.id)];

List<(String, String)> _curves(T t, Network n, String type) => [
      ('', t('Yok', 'None')),
      for (final c in n.curves.where((c) => c.type == type)) (c.id, c.note.isEmpty ? c.id : '${c.id} · ${netText(c.note, t.isTr)}'),
    ];

// ---------------------------------------------------------------- düğüm

class _NodeProps {
  _NodeProps({required this.ed, required this.n, required this.ro});
  final NetEditor ed;
  final NetNode n;
  final bool ro;

  String k(String f) => 'n.${n.id}.$f';
  NetNode? cur(Network m) => m.node(n.id);

  List<Widget> items(BuildContext context) {
    final t = T.of(context);
    final net = ed.net;
    final kindName = switch (n.kind) {
      NodeKind.reservoir => t('Rezervuar / sabit seviyeli tank', 'Reservoir / fixed-level tank'),
      NodeKind.pnode => t('Uç basınç düğümü', 'End-pressure node'),
      NodeKind.tank => t('Değişken seviyeli tank', 'Variable-level tank'),
      _ => t('Birleşim', 'Junction'),
    };
    return [
      _header(context, Icons.circle_outlined, n.id, kindName, actions: [
        if (!ro)
          IconButton(
            tooltip: t('Sil', 'Delete'),
            icon: const Icon(Icons.delete_outline),
            onPressed: ed.deleteSelection,
          ),
      ]),
      _seg<String>(
          context,
          [
            (NodeKind.junction, t('Birleşim', 'Junction')),
            (NodeKind.reservoir, t('Rezervuar', 'Reservoir')),
            (NodeKind.pnode, t('Uç basınç', 'End pressure')),
            (NodeKind.tank, t('Tank', 'Tank')),
          ],
          n.kind,
          ro ? null : (v) => ed.edit((m) => cur(m)!.kind = v)),
      _TextField(
        key: ValueKey(k('id')),
        label: t('Kimlik', 'ID'),
        value: n.id,
        ro: ro,
        validate: (s) => _idCheck(t, net, n.id, s),
        onSubmit: (s) {
          ed.edit((m) => m.renameNode(n.id, s));
          ed.select('node', s);
        },
      ),
      numField(ed, k('z'), 'elevation', t('Kot', 'Elevation'), n.elev, (m, v) => cur(m)!.elev = v, ro: ro, min: null),
      ...switch (n.kind) {
        NodeKind.reservoir => [
            numField(ed, k('lvl'), 'level', t('Sıvı seviyesi (kottan)', 'Liquid level (above elevation)'), n.level,
                (m, v) => cur(m)!.level = v,
                ro: ro),
            numField(ed, k('ps'), 'pressure', t('Yüzey basıncı', 'Surface pressure'), n.pSurf,
                (m, v) => cur(m)!.pSurf = v,
                ro: ro, min: null, pRef: true),
            _drop(context, t('Yük deseni', 'Head pattern'), n.headPattern, _patterns(t, net),
                ro ? null : (v) => ed.edit((m) => cur(m)!.headPattern = v)),
            _note(context, t('Hidrolik yük = kot + seviye + p/(ρg)', 'Hydraulic head = elevation + level + p/(ρg)')),
          ],
        NodeKind.pnode => [
            numField(ed, k('ps'), 'pressure', t('Sabit basınç', 'Fixed pressure'), n.pSurf,
                (m, v) => cur(m)!.pSurf = v,
                ro: ro, min: null, pRef: true),
            _note(context,
                t('Hattın ucunda basıncı sabit tutar; debi çözümden bulunur (giriş ya da çıkış).',
                    'Holds the pressure at the end of a line; the flow (in or out) comes from the solution.')),
          ],
        NodeKind.tank => [
            numField(ed, k('ti'), 'level', t('Başlangıç seviyesi', 'Initial level'), n.tInit, (m, v) => cur(m)!.tInit = v,
                ro: ro),
            numField(ed, k('tmin'), 'level', t('En düşük seviye', 'Minimum level'), n.tMin, (m, v) => cur(m)!.tMin = v,
                ro: ro),
            numField(ed, k('tmax'), 'level', t('En yüksek seviye', 'Maximum level'), n.tMax, (m, v) => cur(m)!.tMax = v,
                ro: ro, exclusive: true),
            numField(ed, k('td'), 'diameter', t('Tank çapı', 'Tank diameter'), n.tDiam, (m, v) => cur(m)!.tDiam = v,
                ro: ro, exclusive: true),
            numField(ed, k('tmv'), 'volume', t('En düşük seviyedeki hacim', 'Volume at minimum level'), n.tMinVol,
                (m, v) => cur(m)!.tMinVol = v,
                ro: ro),
            _drop(context, t('Hacim eğrisi', 'Volume curve'), n.tVolCurve, _curves(t, net, CurveType.vol),
                ro ? null : (v) => ed.edit((m) => cur(m)!.tVolCurve = v)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t('Taşabilir (dolunca taşma)', 'Can overflow when full')),
              value: n.tOverflow,
              onChanged: ro ? null : (v) => ed.edit((m) => cur(m)!.tOverflow = v),
            ),
          ],
        _ => _junction(context, t),
      },
      _TextField(
        key: ValueKey(k('name')),
        label: t('Ad / açıklama', 'Name / description'),
        value: n.name,
        ro: ro,
        onSubmit: (s) => ed.edit((m) => cur(m)!.name = s),
      ),
      _TextField(
        key: ValueKey(k('note')),
        label: t('Not', 'Note'),
        value: netText(n.note, t.isTr),
        ro: ro,
        maxLines: 3,
        onSubmit: (s) => ed.edit((m) => cur(m)!.note = s),
      ),
      ..._results(context, t),
    ];
  }

  List<Widget> _junction(BuildContext context, T t) {
    final net = ed.net;
    return [
      SectionTitle(t('Talepler (çıkış +, giriş −)', 'Demands (outflow +, inflow −)')),
      for (var i = 0; i < n.demands.length; i++)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 3,
            child: numField(ed, k('dq$i'), 'flow', t('Debi', 'Flow'), n.demands[i].q, (m, v) => cur(m)!.demands[i].q = v,
                ro: ro, min: null),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: _drop(context, t('Desen', 'Pattern'), n.demands[i].pattern, _patterns(t, net),
                ro ? null : (v) => ed.edit((m) => cur(m)!.demands[i].pattern = v)),
          ),
          if (!ro)
            IconButton(
              tooltip: t('Talebi sil', 'Remove demand'),
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () => ed.edit((m) => cur(m)!.demands.removeAt(i)),
            ),
        ]),
      if (!ro)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.add),
            label: Text(t('Talep ekle', 'Add demand')),
            onPressed: () => ed.edit((m) => cur(m)!.demands.add(NetDemand(0.001))),
          ),
        ),
      SectionTitle(t('Sprinkler / emitter', 'Sprinkler / emitter')),
      numField(ed, k('emit'), 'kfactor', t('K faktörü (0 = yok)', 'K-factor (0 = none)'), n.emitK,
          (m, v) => cur(m)!.emitK = v,
          ro: ro, helper: t('Q = K·√Δp; debi basınçla çözülür.', 'Q = K·√Δp; the flow follows the pressure.')),
    ];
  }

  List<Widget> _results(BuildContext context, T t) {
    final r = ed.run?.results;
    if (r == null || !r.ok || r.nodes[n.id] == null) return const [];
    final st = ed.t;
    return [
      SectionTitle(ed.stale ? t('Sonuçlar (eski)', 'Results (out of date)') : t('Sonuçlar', 'Results')),
      _kv(context, t('Hidrolik yük', 'Hydraulic head'), fmtQ(context, 'head', r.nodeValue(n.id, 'head', st))),
      _kv(context, t('Basınç', 'Pressure'), fmtNetP(t, settingsOf(context), r.nodeValue(n.id, 'pressure', st))),
      _kv(context, n.isFixedHead ? t('Ağa verilen debi', 'Flow into network') : t('Talep', 'Demand'),
          fmtQ(context, 'flow', n.isFixedHead ? -r.nodeValue(n.id, 'demand', st) : r.nodeValue(n.id, 'demand', st))),
      if (n.isTank) _kv(context, t('Seviye', 'Level'), fmtQ(context, 'level', r.nodeValue(n.id, 'level', st))),
    ];
  }
}

Widget _kv(BuildContext context, String k, String v) {
  final tt = Theme.of(context).textTheme;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(children: [
      Expanded(child: Text(k, style: tt.bodyMedium)),
      Text(v, style: tt.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()], fontWeight: FontWeight.w600)),
    ]),
  );
}

Widget _note(BuildContext context, String s) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(s, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
    );

// ---------------------------------------------------------------- bağlantı

class _LinkProps {
  _LinkProps({required this.ed, required this.l, required this.ro});
  final NetEditor ed;
  final NetLink l;
  final bool ro;

  String k(String f) => 'l.${l.id}.$f';
  NetLink? cur(Network m) => m.link(l.id);

  List<Widget> items(BuildContext context) {
    final t = T.of(context);
    final net = ed.net;
    final kindName = switch (l.kind) {
      LinkKind.pump => t('Pompa', 'Pump'),
      LinkKind.valve => '${t('Vana', 'Valve')} ${l.vtype}',
      _ => t('Boru', 'Pipe'),
    };
    return [
      _header(context, l.isPump ? Icons.settings_input_component_outlined : Icons.linear_scale, l.id,
          '$kindName · ${l.from} → ${l.to}',
          actions: [
            if (!ro)
              IconButton(
                tooltip: t('Yönü çevir', 'Reverse direction'),
                icon: const Icon(Icons.swap_horiz),
                onPressed: () => ed.edit((m) => m.reverseLink(l.id)),
              ),
            if (!ro)
              IconButton(
                tooltip: t('Sil', 'Delete'),
                icon: const Icon(Icons.delete_outline),
                onPressed: ed.deleteSelection,
              ),
          ]),
      _TextField(
        key: ValueKey(k('id')),
        label: t('Kimlik', 'ID'),
        value: l.id,
        ro: ro,
        validate: (s) => _idCheck(t, net, l.id, s),
        onSubmit: (s) {
          ed.edit((m) => m.renameLink(l.id, s));
          ed.select('link', s);
        },
      ),
      ...switch (l.kind) {
        LinkKind.pump => _pump(context, t),
        LinkKind.valve => _valve(context, t),
        _ => _pipe(context, t),
      },
      _TextField(
        key: ValueKey(k('note')),
        label: t('Not', 'Note'),
        value: netText(l.note, t.isTr),
        ro: ro,
        maxLines: 3,
        onSubmit: (s) => ed.edit((m) => cur(m)!.note = s),
      ),
      SectionTitle(t('Çizim görünümü', 'Drawing style')),
      _appearance(context, t),
      ..._results(context, t),
    ];
  }

  static const _swatches = [
    0xFF1D4ED8, 0xFF0F766E, 0xFF15803D, 0xFFB45309, 0xFFB91C1C, 0xFF7C3AED, 0xFF475569,
  ];

  Widget _appearance(BuildContext context, T t) {
    final cs = Theme.of(context).colorScheme;
    Widget dot(int? c, String label) {
      final on = l.color == c;
      return Semantics(
        selected: on,
        button: true,
        label: label,
        child: InkResponse(
          radius: 24,
          onTap: ro ? null : () => ed.edit((m) => cur(m)!.color = c),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c == null ? cs.surface : Color(c),
                  border: Border.all(color: on ? cs.primary : cs.outlineVariant, width: on ? 3 : 1),
                ),
                child: c == null ? Icon(Icons.format_color_reset, size: 16, color: cs.onSurfaceVariant) : null,
              ),
            ),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(children: [
        dot(null, t('Varsayılan renk', 'Default colour')),
        for (final c in _swatches) dot(c, '#${c.toRadixString(16).substring(2).toUpperCase()}'),
      ]),
      const SizedBox(height: 4),
      _seg<double>(
          context,
          [(1, t('İnce', 'Thin')), (1.6, t('Orta', 'Medium')), (2.4, t('Kalın', 'Thick'))],
          const [1.0, 1.6, 2.4].contains(l.width) ? l.width : 1.0,
          ro ? null : (v) => ed.edit((m) => cur(m)!.width = v)),
      _note(context,
          t('Sonuç renklendirmesi açıkken borular sonuç ölçeğiyle boyanır.', 'With result colouring on, pipes use the result scale.')),
    ]);
  }

  /// Veritabanından türetilen et kalınlığı / ağırlık / hacim (salt okunur).
  List<Widget> _derived(BuildContext context, T t) {
    final d = pipeDerived(l, ed.net.fluid);
    return [
      if (d.wall != null) _kv(context, t('Et kalınlığı', 'Wall thickness'), fmtQ(context, 'diameter', d.wall!)),
      if (d.od != null) _kv(context, t('Dış çap', 'Outer diameter'), fmtQ(context, 'diameter', d.od!)),
      _kv(context, t('Akışkan hacmi', 'Fluid volume'), fmtQ(context, 'volume', d.volume)),
      if (d.empty != null)
        _kv(context, d.estimated ? t('Boş ağırlık (tahmini)', 'Empty weight (estimated)') : t('Boş ağırlık', 'Empty weight'),
            fmtQ(context, 'mass', d.empty!)),
      if (d.filled != null) _kv(context, t('Dolu ağırlık', 'Filled weight'), fmtQ(context, 'mass', d.filled!)),
    ];
  }

  List<Widget> _pipe(BuildContext context, T t) {
    final hl = ed.net.options.headloss;
    final isTr = t.isTr;
    return [
      if (!ro)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: OutlinedButton.icon(
            icon: const Icon(Icons.search),
            label: Text(l.size.isEmpty ? t('Katalogdan boru seç', 'Pick pipe from catalog') : '${materialLabel(l, isTr)} ${l.size}',
                overflow: TextOverflow.ellipsis),
            onPressed: () async {
              final r = await showPipePicker(context);
              if (r == null) return;
              ed.edit((m) {
                final x = cur(m)!;
                x.diam = r.size.idMm / 1000;
                x.rough = r.material.roughMm / 1000;
                x.material = r.material.name(isTr);
                x.matRef = r.material.id;
                x.size = r.size.label;
              });
            },
          ),
        ),
      numField(ed, k('L'), 'length', t('Uzunluk', 'Length'), l.length, (m, v) => cur(m)!.length = v,
          ro: ro, exclusive: true),
      numField(ed, k('D'), 'diameter', t('İç çap', 'Inner diameter'), l.diam, (m, v) => setPipeDiam(cur(m)!, v),
          ro: ro, exclusive: true),
      ..._derived(context, t),
      numField(ed, k('e'), 'roughness', t('Mutlak pürüzlülük ε', 'Absolute roughness ε'), l.rough,
          (m, v) => cur(m)!.rough = v,
          ro: ro, helper: hl == HeadlossFormula.dw ? null : t('D-W karşılaştırması için', 'For D-W comparison')),
      if (hl == HeadlossFormula.hw)
        numField(ed, k('C'), '', t('Hazen-Williams C', 'Hazen-Williams C'), l.hwCEff, (m, v) => cur(m)!.hwC = v,
            ro: ro, exclusive: true, helper: l.hwC == null ? t('ε\'dan tahmin', 'estimated from ε') : null),
      if (hl == HeadlossFormula.cm)
        numField(ed, k('n'), '', t('Manning n', 'Manning n'), l.manNEff, (m, v) => cur(m)!.manN = v,
            ro: ro, exclusive: true, helper: l.manN == null ? t('ε\'dan tahmin', 'estimated from ε') : null),
      _seg<String>(
          context,
          [
            (PipeStatus.open, t('Açık', 'Open')),
            (PipeStatus.closed, t('Kapalı', 'Closed')),
            (PipeStatus.cv, t('Çekvalfli', 'Check valve')),
          ],
          l.status,
          ro ? null : (v) => ed.edit((m) => cur(m)!.status = v)),
      SectionTitle(t('Yerel kayıplar', 'Minor losses')),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: numField(ed, k('K'), '', t('Baştaki ek K', 'Extra K at start'), l.minorK, (m, v) => cur(m)!.minorK = v,
              ro: ro),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: numField(ed, k('Ke'), '', t('Sondaki ek K', 'Extra K at end'), l.minorKEnd,
              (m, v) => cur(m)!.minorKEnd = v,
              ro: ro),
        ),
      ]),
      for (var i = 0; i < l.fittings.length; i++) _fittingRow(context, t, i),
      if (!ro)
        Wrap(spacing: 8, children: [
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: Text(t('Bağlantı elemanı', 'Fitting')),
            onPressed: () async {
              final f = await showFittingPicker(context, dMm: l.diam * 1000);
              if (f == null) return;
              final kv = Db.fittingK(f, dMm: l.diam * 1000);
              ed.edit((m) => cur(m)!.fittings.add(NetFitting(name: f.name(isTr), ref: f.id, value: kv.isNaN ? 0 : kv)));
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Kv / Cv'),
            onPressed: () => ed.edit((m) => cur(m)!.fittings.add(NetFitting(kind: 'kv', name: 'Kv', value: 100))),
          ),
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: Text(t('Orifis', 'Orifice')),
            onPressed: () => ed.edit((m) => cur(m)!.fittings.add(
                NetFitting(kind: 'orifice', name: t('Orifis', 'Orifice'), value: (cur(m)!.diam * 0.6)))),
          ),
        ]),
      _kv(context, t('Boru başı K', 'K at pipe start'), t.n(l.kStart, 3)),
      _kv(context, t('Boru sonu K', 'K at pipe end'), t.n(l.kEnd, 3)),
      _kv(context, t('Toplam K (hesaba giren)', 'Total K (used in the run)'), t.n(l.totalK, 3)),
      _note(context,
          t('Hesap motoru borunun tek bir yerel kayıp katsayısını kullanır; baş ve son K toplanarak verilir.',
              'The solver uses one minor-loss coefficient per pipe; the start and end K are summed.')),
    ];
  }

  Widget _fittingRow(BuildContext context, T t, int i) {
    final f = l.fittings[i];
    final qty = switch (f.kind) { 'orifice' => 'diameter', 'kv' => 'flowcoef', 'cv' => 'flowcoef', _ => '' };
    final label = switch (f.kind) {
      'orifice' => t('Orifis çapı', 'Orifice bore'),
      'kv' => 'Kv',
      'cv' => 'Cv',
      _ => f.name.isEmpty ? 'K' : f.name,
    };
    final row = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Checkbox(
        value: f.on,
        onChanged: ro ? null : (v) => ed.edit((m) => cur(m)!.fittings[i].on = v ?? true),
      ),
      Expanded(
        flex: 3,
        child: numField(ed, k('f$i'), qty, label, f.value, (m, v) => cur(m)!.fittings[i].value = v,
            ro: ro, unit: f.kind == 'cv' ? 'Cv' : (f.kind == 'kv' ? 'Kv' : null)),
      ),
      const SizedBox(width: 6),
      SizedBox(
        width: 56,
        child: numField(ed, k('fn$i'), '', '×', f.n.toDouble(), (m, v) => cur(m)!.fittings[i].n = v.round(), ro: ro),
      ),
      Tooltip(
        message: t('Elemanın yeri: boru başı / sonu', 'Fitting location: pipe start / end'),
        child: TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 6)),
          onPressed: ro
              ? null
              : () => ed.edit((m) {
                    final x = cur(m)!.fittings[i];
                    x.pos = x.pos == 'e' ? 's' : 'e';
                  }),
          child: Text(f.pos == 'e' ? t('Son', 'End') : t('Baş', 'Start')),
        ),
      ),
      if (!ro)
        IconButton(
          tooltip: t('Kaldır', 'Remove'),
          icon: const Icon(Icons.close),
          onPressed: () => ed.edit((m) => cur(m)!.fittings.removeAt(i)),
        ),
    ]);
    if (f.kind != 'orifice') return row;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [row, ..._orificeFields(context, t, i)]);
  }

  /// Orifisin kenar biçimi, kenar ölçüsü ve mansap yerleşimi.
  List<Widget> _orificeFields(BuildContext context, T t, int i) {
    final f = l.fittings[i];
    NetFitting fit(Network m) => cur(m)!.fittings[i];
    final place = f.d2 == 0 ? 'same' : (f.d2 < 0 ? 'out' : 'other');
    final w = f.on
        ? orificeIssueText(orificeIssue(f.value, l.diam, edge: f.edge, dim: f.edgeDim, psi: f.bevel, d2: f.d2))
        : null;
    return [
      _drop(
          context,
          t('Orifis kenarı', 'Orifice edge'),
          f.edge,
          [for (final e in OrificeEdge.all) (e, orificeEdgeLabel(t, e))],
          ro
              ? null
              : (v) => ed.edit((m) {
                    final x = fit(m);
                    x.edge = v;
                    x.edgeDim = orificeDefaultDim(v, x.value);
                  })),
      if (f.edge != OrificeEdge.sharp)
        numField(ed, k('fe$i${f.edge}'), 'diameter', orificeDimLabel(t, f.edge), f.edgeDim, (m, v) => fit(m).edgeDim = v,
            ro: ro, exclusive: true),
      if (f.edge == OrificeEdge.bevel)
        numField(ed, k('fp$i'), '', t('Pah açısı ψ', 'Bevel angle ψ'), f.bevel, (m, v) => fit(m).bevel = v,
            ro: ro, exclusive: true, max: 89, unit: '°'),
      _drop(
          context,
          t('Orifis çıkışı', 'Orifice outlet'),
          place,
          [
            ('same', t('Aynı çapta boru', 'Pipe of the same bore')),
            ('other', t('Farklı çapta boru', 'Pipe of another bore')),
            ('out', t('Tanka / atmosfere boşaltma', 'Discharge to tank / atmosphere')),
          ],
          ro
              ? null
              : (v) => ed.edit((m) => fit(m).d2 = switch (v) {
                    'out' => orificeDischarge,
                    'other' => l.diam,
                    _ => 0,
                  })),
      if (place == 'other')
        numField(ed, k('fd$i'), 'diameter', t('Çıkış borusu iç çapı', 'Outlet pipe bore'), f.d2, (m, v) => fit(m).d2 = v,
            ro: ro, exclusive: true),
      if (w != null) _note(context, t(w.$1, w.$2)),
    ];
  }

  List<Widget> _pump(BuildContext context, T t) {
    final net = ed.net;
    return [
      _seg<String>(
          context,
          [
            (PumpModel.curve, t('Eğri', 'Curve')),
            (PumpModel.power, t('Sabit güç', 'Power')),
            (PumpModel.flow, t('Sabit debi', 'Fixed flow')),
            (PumpModel.head, t('Sabit basma', 'Fixed head')),
          ],
          l.pumpModel,
          ro ? null : (v) => ed.edit((m) => cur(m)!.pumpModel = v)),
      ...switch (l.pumpModel) {
        PumpModel.power => [
            numField(ed, k('pw'), 'power', t('Hidrolik güç', 'Hydraulic power'), l.power, (m, v) => cur(m)!.power = v,
                ro: ro, exclusive: true),
          ],
        PumpModel.flow => [
            numField(ed, k('qf'), 'flow', t('Pompa debisi', 'Pump flow'), l.qFix, (m, v) => cur(m)!.qFix = v,
                ro: ro, exclusive: true,
                helper: t('Gereken basma yüksekliği çözümden bulunur.', 'The required head comes from the solution.')),
          ],
        PumpModel.head => [
            numField(ed, k('hf'), 'head', t('Basma artışı', 'Head rise'), l.hFix, (m, v) => cur(m)!.hFix = v,
                ro: ro, exclusive: true),
          ],
        _ => [
            Row(children: [
              Expanded(
                child: _drop(context, t('Pompa eğrisi', 'Pump curve'), l.curve, _curves(t, net, CurveType.pump),
                    ro ? null : (v) => ed.edit((m) => cur(m)!.curve = v)),
              ),
              IconButton(
                tooltip: t('Eğriyi düzenle', 'Edit curve'),
                icon: const Icon(Icons.show_chart),
                onPressed: () => editPumpCurves(context, ed, l.id, readOnly: ro),
              ),
            ]),
          ],
      },
      numField(ed, k('spd'), '', t('Devir oranı n/n₀', 'Relative speed n/n₀'), l.speed, (m, v) => cur(m)!.speed = v,
          ro: ro),
      _drop(context, t('Devir deseni', 'Speed pattern'), l.speedPattern, _patterns(t, net),
          ro ? null : (v) => ed.edit((m) => cur(m)!.speedPattern = v)),
      _drop(context, t('Verim eğrisi', 'Efficiency curve'), l.effCurve, _curves(t, net, CurveType.eff),
          ro ? null : (v) => ed.edit((m) => cur(m)!.effCurve = v)),
      if (l.effCurve.isEmpty)
        numField(ed, k('effx'), 'fraction', t('Sabit verim (0 = bilinmiyor)', 'Fixed efficiency (0 = unknown)'),
            l.effFixed, (m, v) => cur(m)!.effFixed = v,
            ro: ro, max: 1),
      _drop(context, t('NPSHr eğrisi', 'NPSHr curve'), l.npshrCurve, _curves(t, net, CurveType.npshr),
          ro ? null : (v) => ed.edit((m) => cur(m)!.npshrCurve = v)),
      _seg<String>(
          context,
          [(PipeStatus.open, t('Çalışıyor', 'Running')), (PipeStatus.closed, t('Kapalı', 'Off'))],
          l.status == PipeStatus.closed ? PipeStatus.closed : PipeStatus.open,
          ro ? null : (v) => ed.edit((m) => cur(m)!.status = v)),
    ];
  }

  List<Widget> _valve(BuildContext context, T t) {
    final net = ed.net;
    final (qty, label) = switch (l.vtype) {
      ValveType.prv => ('pressure', t('Çıkış basıncı ayarı', 'Outlet pressure setting')),
      ValveType.psv => ('pressure', t('Giriş basıncı ayarı', 'Inlet pressure setting')),
      ValveType.pbv => ('pressure', t('Sabit basınç kaybı', 'Fixed pressure drop')),
      ValveType.fcv => ('flow', t('Debi ayarı', 'Flow setting')),
      ValveType.tcv => ('', t('Kayıp katsayısı K', 'Loss coefficient K')),
      ValveType.pcv => ('', t('Açıklık %', 'Opening %')),
      _ => ('', ''),
    };
    return [
      _drop(
          context,
          t('Vana türü', 'Valve type'),
          l.vtype,
          [
            (ValveType.prv, t('PRV · basınç düşürücü', 'PRV · pressure reducing')),
            (ValveType.psv, t('PSV · basınç sürdürücü (geri basınç)', 'PSV · pressure sustaining (back pressure)')),
            (ValveType.pbv, t('PBV · sabit kayıp', 'PBV · fixed pressure drop')),
            (ValveType.fcv, t('FCV · debi kontrol', 'FCV · flow control')),
            (ValveType.tcv, t('TCV · kısma (K)', 'TCV · throttle (K)')),
            (ValveType.gpv, t('GPV · eğri kayıplı', 'GPV · curve loss')),
            (ValveType.pcv, t('PCV · konum kontrollü', 'PCV · position controlled')),
          ],
          ro ? null : (v) => ed.edit((m) => cur(m)!.vtype = v)),
      numField(ed, k('D'), 'diameter', t('Vana çapı', 'Valve diameter'), l.diam, (m, v) => cur(m)!.diam = v,
          ro: ro, exclusive: true),
      if (l.vtype != ValveType.gpv)
        numField(ed, k('set'), qty, label, l.setting, (m, v) => cur(m)!.setting = v,
            ro: ro,
            min: (l.vtype == ValveType.pbv || l.vtype == ValveType.prv || l.vtype == ValveType.psv) ? null : 0,
            max: l.vtype == ValveType.pcv ? 100 : null,
            pRef: l.vtype == ValveType.prv || l.vtype == ValveType.psv),
      if (l.vtype == ValveType.gpv || l.vtype == ValveType.pcv)
        Row(children: [
          Expanded(
            child: _drop(
                context,
                l.vtype == ValveType.gpv ? t('Debi–kayıp eğrisi', 'Flow–loss curve') : t('Karakteristik eğri', 'Characteristic curve'),
                l.curve,
                _curves(t, net, l.vtype == ValveType.gpv ? CurveType.hloss : CurveType.valve),
                ro ? null : (v) => ed.edit((m) => cur(m)!.curve = v)),
          ),
          IconButton(
            tooltip: t('Eğrileri düzenle', 'Edit curves'),
            icon: const Icon(Icons.show_chart),
            onPressed: () => showCurveManager(context, ed, readOnly: ro),
          ),
        ]),
      numField(ed, k('K'), '', t('Tam açık yerel kayıp K', 'Fully-open minor loss K'), l.minorK,
          (m, v) => cur(m)!.minorK = v,
          ro: ro),
      _seg<String>(
          context,
          [('active', t('Ayarlı', 'Active')), ('open', t('Tam açık', 'Open')), ('closed', t('Kapalı', 'Closed'))],
          l.status,
          ro ? null : (v) => ed.edit((m) => cur(m)!.status = v)),
    ];
  }

  List<Widget> _results(BuildContext context, T t) {
    final r = ed.run?.results;
    if (r == null || !r.ok || r.links[l.id] == null) return const [];
    final st = ed.t;
    final q = r.linkValue(l.id, 'flow', st);
    final hl = r.links[l.id]!.headloss;
    final h = hl.isEmpty ? double.nan : hl[st.clamp(0, hl.length - 1)];
    return [
      SectionTitle(ed.stale ? t('Sonuçlar (eski)', 'Results (out of date)') : t('Sonuçlar', 'Results')),
      _kv(context, t('Debi', 'Flow'), fmtQ(context, 'flow', q)),
      if (l.isPipe) _kv(context, t('Hız', 'Velocity'), fmtQ(context, 'velocity', r.linkValue(l.id, 'velocity', st))),
      if (l.isPump)
        _kv(context, t('Basma yüksekliği', 'Pump head'), fmtQ(context, 'head', -h))
      else
        _kv(context, t('Yük kaybı', 'Head loss'), fmtQ(context, 'head', h.abs())),
      if (l.isPipe) _kv(context, t('Sürtünme katsayısı f', 'Friction factor f'), t.n(r.linkValue(l.id, 'friction', st), 4)),
      if (l.isPipe && !ro && !ed.stale && q.abs() > 1e-9)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton.icon(
            icon: const Icon(Icons.tune),
            label: Text(t('Orifis boyutlandır', 'Size an orifice')),
            onPressed: () => showOrificeSizer(context, ed, l.id),
          ),
        ),
      if (l.isPipe && !ro && !ed.stale && q < -1e-9 && l.status != PipeStatus.cv)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton.icon(
            icon: const Icon(Icons.swap_horiz),
            label: Text(t('Ters akış: yönü onayla ve çevir', 'Reverse flow: confirm and flip direction')),
            onPressed: () => confirmFlip(context, ed, [l.id]),
          ),
        ),
    ];
  }
}

// ---------------------------------------------------------------- çoklu seçim (toplu düzenleme)

class _MultiProps {
  _MultiProps({required this.ed, required this.ro});
  final NetEditor ed;
  final bool ro;

  List<Widget> items(BuildContext context) {
    final t = T.of(context);
    final pipes = [for (final id in ed.selLinks) ed.net.link(id)].whereType<NetLink>().where((l) => l.isPipe).toList();
    final nodes = [for (final id in ed.selNodes) ed.net.node(id)].whereType<NetNode>().toList();
    void all(String key, void Function(NetLink l, double v) f, double v) => ed.set(key, (m) {
          for (final p in pipes) {
            f(m.link(p.id)!, v);
          }
        });
    return [
      _header(context, Icons.select_all, t('${ed.selNodes.length} düğüm, ${ed.selLinks.length} bağlantı', '${ed.selNodes.length} nodes, ${ed.selLinks.length} links'),
          t('Toplu düzenleme: değer tüm seçili öğelere yazılır.', 'Bulk edit: the value is written to every selected item.'),
          actions: [
            if (!ro)
              IconButton(tooltip: t('Sil', 'Delete'), icon: const Icon(Icons.delete_outline), onPressed: ed.deleteSelection),
          ]),
      if (pipes.isNotEmpty) ...[
        SectionTitle(t('${pipes.length} boru', '${pipes.length} pipes')),
        numField(ed, 'bulk.D', 'diameter', t('İç çap', 'Inner diameter'), _same(pipes.map((p) => p.diam)),
            (m, v) => all('bulk.D', setPipeDiam, v),
            ro: ro, exclusive: true),
        numField(ed, 'bulk.e', 'roughness', t('Pürüzlülük', 'Roughness'), _same(pipes.map((p) => p.rough)),
            (m, v) => all('bulk.e', (l, x) => l.rough = x, v),
            ro: ro),
        numField(ed, 'bulk.L', 'length', t('Uzunluk', 'Length'), _same(pipes.map((p) => p.length)),
            (m, v) => all('bulk.L', (l, x) => l.length = x, v),
            ro: ro, exclusive: true),
        if (!ro)
          OutlinedButton.icon(
            icon: const Icon(Icons.straighten),
            label: Text(t('Uzunlukları çizimden al', 'Take lengths from drawing')),
            onPressed: () => ed.edit((m) {
              for (final p in pipes) {
                final a = m.node(p.from)!, b = m.node(p.to)!;
                final d = (Offset(a.x, a.y) - Offset(b.x, b.y)).distance;
                if (d > 0) m.link(p.id)!.length = d;
              }
            }),
          ),
      ],
      if (nodes.isNotEmpty) ...[
        SectionTitle(t('${nodes.length} düğüm', '${nodes.length} nodes')),
        numField(ed, 'bulk.z', 'elevation', t('Kot', 'Elevation'), _same(nodes.map((n) => n.elev)), (m, v) {
          for (final n in nodes) {
            m.node(n.id)!.elev = v;
          }
        }, ro: ro, min: null),
        if (!ro)
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.copy),
              label: Text(t('Kopyala', 'Copy')),
              onPressed: ed.copySelection,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.flip),
              label: Text(t('Yatay aynala', 'Mirror horizontally')),
              onPressed: () => ed.edit((m) => m.mirror({...ed.selNodes})),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.rotate_right),
              label: Text(t('90° döndür', 'Rotate 90°')),
              onPressed: nodes.length < 2 ? null : () => ed.rotateSelection(-90),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.flip, textDirection: TextDirection.rtl),
              label: Text(t('Düşey aynala', 'Mirror vertically')),
              onPressed: () => ed.edit((m) => m.mirror({...ed.selNodes}, horizontal: false)),
            ),
          ]),
      ],
    ];
  }

  double? _same(Iterable<double> v) {
    final l = v.toList();
    if (l.isEmpty) return null;
    return l.every((x) => (x - l.first).abs() < 1e-12) ? l.first : null;
  }
}

// ---------------------------------------------------------------- ağ ayarları

class _NetworkProps {
  _NetworkProps({required this.ed, required this.ro});
  final NetEditor ed;
  final bool ro;

  List<Widget> items(BuildContext context) {
    final t = T.of(context);
    final net = ed.net;
    final o = net.options, lim = net.limits, f = net.fluid;
    return [
      _header(context, Icons.hub_outlined, t('Ağ ayarları', 'Network settings'),
          t('Bir öğeye dokunarak özelliklerini düzenleyin.', 'Tap an element to edit its properties.')),
      _TextField(
        key: const ValueKey('net.title'),
        label: t('Başlık', 'Title'),
        value: netText(net.title, t.isTr),
        ro: ro,
        onSubmit: (s) => ed.edit((m) => m.title = s),
      ),
      SectionTitle(t('Akışkan', 'Fluid')),
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: OutlinedButton.icon(
          icon: const Icon(Icons.water_drop_outlined),
          label: Text(fluidLabel(f, t.isTr, dbName: (ref, tr) => Db.fluidById(ref)?.name(tr)),
              overflow: TextOverflow.ellipsis),
          onPressed: ro
              ? null
              : () async {
                  final r = await showFluidPicker(context, currentId: f.ref.isEmpty ? null : f.ref);
                  if (r == null) return;
                  ed.edit((m) => m.fluid = NetFluid(
                        name: '${r.name(t.isTr)} ${r.tempC.toStringAsFixed(0)} °C',
                        ref: r.id,
                        rho: r.rho,
                        nu: r.nu,
                        pv: r.pvPa ?? 0,
                        tempC: r.tempC,
                      ));
                },
        ),
      ),
      numField(ed, 'net.rho', 'density', t('Yoğunluk', 'Density'), f.rho, (m, v) => m.fluid.rho = v, ro: ro, exclusive: true),
      numField(ed, 'net.nu', 'kinvisc', t('Kinematik viskozite', 'Kinematic viscosity'), f.nu, (m, v) => m.fluid.nu = v,
          ro: ro, exclusive: true),
      numField(ed, 'net.pv', 'pressure', t('Buhar basıncı (mutlak)', 'Vapour pressure (absolute)'), f.pv,
          (m, v) => m.fluid.pv = v,
          ro: ro),
      SectionTitle(t('Hesap', 'Calculation')),
      _seg<String>(
          context,
          [
            (HeadlossFormula.dw, 'Darcy-Weisbach'),
            (HeadlossFormula.hw, 'Hazen-Williams'),
            (HeadlossFormula.cm, 'Manning'),
          ],
          o.headloss,
          ro ? null : (v) => ed.edit((m) => m.options.headloss = v)),
      _seg<String>(
          context,
          [('DDA', t('Talep sabit', 'Demand driven')), ('PDA', t('Basınca bağlı talep', 'Pressure driven'))],
          o.demandModel,
          ro ? null : (v) => ed.edit((m) => m.options.demandModel = v)),
      if (o.demandModel == 'PDA') ...[
        numField(ed, 'net.pdaMin', 'pressure', t('Talebin sıfır olduğu basınç', 'Pressure at zero demand'), o.pdaMin,
            (m, v) => m.options.pdaMin = v,
            ro: ro, pRef: true),
        numField(ed, 'net.pdaReq', 'pressure', t('Tam talep basıncı', 'Pressure for full demand'), o.pdaReq,
            (m, v) => m.options.pdaReq = v,
            ro: ro, exclusive: true, pRef: true),
      ],
      numField(ed, 'net.dmult', '', t('Talep çarpanı', 'Demand multiplier'), o.demandMult, (m, v) => m.options.demandMult = v,
          ro: ro),
      SectionTitle(t('Süreli simülasyon', 'Extended period')),
      numField(ed, 'net.dur', 'time', t('Süre (0 = kararlı hal)', 'Duration (0 = steady state)'), o.duration.toDouble(),
          (m, v) => m.options.duration = v.round(),
          ro: ro, unit: 'h'),
      if (o.isEps) ...[
        numField(ed, 'net.hstep', 'time', t('Hidrolik adım', 'Hydraulic step'), o.hydStep.toDouble(),
            (m, v) => m.options.hydStep = v.round(),
            ro: ro, exclusive: true, unit: 'min'),
        numField(ed, 'net.pstep', 'time', t('Desen adımı', 'Pattern step'), o.patternStep.toDouble(),
            (m, v) => m.options.patternStep = v.round(),
            ro: ro, exclusive: true, unit: 'min'),
        numField(ed, 'net.rstep', 'time', t('Rapor adımı', 'Report step'), o.reportStep.toDouble(),
            (m, v) => m.options.reportStep = v.round(),
            ro: ro, exclusive: true, unit: 'min'),
      ],
      Wrap(spacing: 8, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.timeline),
          label: Text(t('Desenler (${net.patterns.length})', 'Patterns (${net.patterns.length})')),
          onPressed: () => showPatternManager(context, ed, readOnly: ro),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.show_chart),
          label: Text(t('Eğriler (${net.curves.length})', 'Curves (${net.curves.length})')),
          onPressed: () => showCurveManager(context, ed, readOnly: ro),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.rule),
          label: Text(t('Kontroller (${net.controls.length})', 'Controls (${net.controls.length})')),
          onPressed: () => showControlManager(context, ed, readOnly: ro),
        ),
      ]),
      SectionTitle(t('Tasarım sınırları', 'Design limits')),
      numField(ed, 'net.pmin', 'pressure', t('En düşük basınç', 'Minimum pressure'), lim.pMin, (m, v) => m.limits.pMin = v,
          ro: ro, min: null, pRef: true),
      numField(ed, 'net.pmax', 'pressure', t('En yüksek basınç', 'Maximum pressure'), lim.pMax, (m, v) => m.limits.pMax = v,
          ro: ro, pRef: true),
      numField(ed, 'net.vmax', 'velocity', t('En yüksek hız', 'Maximum velocity'), lim.vMax, (m, v) => m.limits.vMax = v,
          ro: ro, exclusive: true),
      numField(ed, 'net.vmin', 'velocity', t('En düşük hız (0 = yok)', 'Minimum velocity (0 = off)'), lim.vMin,
          (m, v) => m.limits.vMin = v,
          ro: ro),
      numField(ed, 'net.npsh', 'fraction', t('NPSH güvenlik payı', 'NPSH safety margin'), lim.npshMargin,
          (m, v) => m.limits.npshMargin = v,
          ro: ro),
      SectionTitle(t('Çizim', 'Drawing')),
      numField(ed, 'net.grid', 'length', t('Izgara aralığı', 'Grid spacing'), net.view.grid, (m, v) => m.view.grid = v,
          ro: ro, exclusive: true),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(t('Izgaraya yasla', 'Snap to grid')),
        value: net.view.snap,
        onChanged: (v) => ed.edit((m) => m.view.snap = v),
      ),
      numField(ed, 'net.defL', 'length', t('Yeni boru uzunluğu (0 = çizimden)', 'New pipe length (0 = from drawing)'),
          net.defaults.pipeLength, (m, v) => m.defaults.pipeLength = v,
          ro: ro),
      numField(ed, 'net.defD', 'diameter', t('Yeni boru çapı', 'New pipe diameter'), net.defaults.pipeDiam,
          (m, v) => m.defaults.pipeDiam = v,
          ro: ro, exclusive: true),
      numField(ed, 'net.defZ', 'elevation', t('Yeni düğüm kotu', 'New node elevation'), net.defaults.elev,
          (m, v) => m.defaults.elev = v,
          ro: ro, min: null),
      _TextField(
        key: const ValueKey('net.notes'),
        label: t('Notlar', 'Notes'),
        value: netText(net.notes, t.isTr),
        ro: ro,
        maxLines: 4,
        onSubmit: (s) => ed.edit((m) => m.notes = s),
      ),
      Text(
        t('${net.nodes.length} düğüm · ${net.pipeCount} boru · ${net.links.length - net.pipeCount} pompa/vana',
            '${net.nodes.length} nodes · ${net.pipeCount} pipes · ${net.links.length - net.pipeCount} pumps/valves'),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ];
  }
}

/// Sayısal girdi biçimlendiricisi (desen çarpanları).
final numListFormatter = FilteringTextInputFormatter.allow(RegExp(r'[0-9.,;\s\-]'));
