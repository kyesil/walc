/// Tuvalde fare üzerine gelince gösterilen bilgi balonu: kimlik, ana girdiler, sonuçlar.
/// Yalnız fare içindir; dokunmatikte aynı bilgi özellik panelindedir.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';
import '../../ui/common.dart';
import '../../ui/unit_field.dart';
import 'net_canvas.dart' show NetHit;
import 'net_editor.dart';
import 'net_model.dart';
import 'net_report.dart' show fmtNetP, textValue;

/// Balon içeriği. [inputs] ve [results] (ad, değer) satırlarıdır; sonuç yoksa boş.
class NetHoverInfo {
  final String title;
  final List<(String, String)> inputs, results;

  /// Sonuçlar modelin eski hâline ait.
  final bool stale;
  const NetHoverInfo(this.title, this.inputs, this.results, {this.stale = false});
}

/// [hit] öğesinin balon içeriği; öğe yoksa null.
NetHoverInfo? netHoverInfo(T t, AppSettings s, NetEditor ed, NetHit hit) {
  String q(String qty, double v, {int? d}) => v.isNaN ? '–' : fmtSi(t, s, qty, v, digits: d);
  final res = ed.hasResults ? ed.run!.results! : null;
  final ti = ed.t;
  String head(String kind, String id, String name) => '${textValue(t, kind)} $id${name.isEmpty ? '' : ' · $name'}';

  if (hit.kind == 'node') {
    final n = ed.net.node(hit.id);
    if (n == null) return null;
    return NetHoverInfo(
      head(n.kind, n.id, n.name),
      [
        (t('Kot', 'Elevation'), q('length', n.elev)),
        if (n.isJunction && n.baseDemand != 0) (t('Talep', 'Demand'), q('flow', n.baseDemand)),
        if (n.kind == NodeKind.reservoir) (t('Seviye', 'Level'), q('length', n.level)),
        if (n.kind == NodeKind.pnode || (n.kind == NodeKind.reservoir && n.pSurf != 0))
          (t('Yüzey / uç basıncı', 'Surface / end pressure'), fmtNetP(t, s, n.pSurf)),
        if (n.isTank) (t('Başlangıç seviyesi', 'Initial level'), q('length', n.tInit)),
      ],
      [
        if (res != null && res.nodes[n.id] != null) ...[
          if (n.isJunction) (t('Basınç', 'Pressure'), fmtNetP(t, s, res.nodeValue(n.id, 'pressure', ti))),
          (t('Hidrolik yük', 'Head'), q('head', res.nodeValue(n.id, 'head', ti))),
          if (n.isTank) (t('Seviye', 'Level'), q('length', res.nodeValue(n.id, 'level', ti))),
          if (n.isFixedHead || n.emitK > 0) (t('Net akış', 'Net flow'), q('flow', res.nodeValue(n.id, 'demand', ti))),
        ],
      ],
      stale: ed.stale,
    );
  }

  final l = ed.net.link(hit.id);
  if (l == null) return null;
  double v(String k) => res!.linkValue(l.id, k, ti);
  return NetHoverInfo(
    head(l.kind, l.id, l.name),
    [
      (t('Uçlar', 'Ends'), '${l.from} → ${l.to}'),
      if (l.isPipe) (t('Uzunluk', 'Length'), q('length', l.length)),
      if (!l.isPump) (t('İç çap', 'Inner diameter'), q('diameter', l.diam)),
      if (l.isPipe && l.totalK > 0) (t('Toplam K', 'Total K'), t.n(l.totalK, 2)),
      if (l.isPump) (t('Model', 'Model'), textValue(t, l.pumpModel)),
      if (l.isValve) (t('Vana türü', 'Valve type'), l.vtype),
      if (l.status != PipeStatus.open) (t('Durum', 'Status'), textValue(t, l.status)),
    ],
    [
      if (res != null && res.links[l.id] != null) ...[
        (t('Debi', 'Flow'), q('flow', v('flow'))),
        if (l.isPipe) (t('Hız', 'Velocity'), q('velocity', v('velocity'))),
        if (l.isPump)
          (t('Basma yüksekliği', 'Pump head'), q('head', v('headloss')))
        else
          (t('Yük kaybı', 'Head loss'), q('head', v('headloss'))),
      ],
    ],
    stale: ed.stale,
  );
}

/// Balon kartı. İşaretçiyi engellemez; ekran okuyucuya kapalıdır (panel aynı bilgiyi verir).
class NetHoverCard extends StatelessWidget {
  const NetHoverCard({super.key, required this.info});
  final NetHoverInfo info;

  static const width = 240.0;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    Widget row((String, String) r) => Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(r.$1, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant))),
            const SizedBox(width: 8),
            Flexible(
              child: Text(r.$2,
                  textAlign: TextAlign.end, style: tt.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
            ),
          ]),
        );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Material(
          elevation: 3,
          color: cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(info.title, style: tt.labelLarge),
              for (final r in info.inputs) row(r),
              if (info.results.isNotEmpty) ...[
                const Divider(height: 10),
                if (info.stale)
                  Text(t('Sonuçlar eski', 'Results out of date'), style: tt.bodySmall?.copyWith(color: cs.error)),
                for (final r in info.results) row(r),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Balonu işaretçinin yanına, tuvalin içinde kalacak biçimde yerleştirir.
class NetHoverLayout extends SingleChildLayoutDelegate {
  const NetHoverLayout(this.anchor);
  final Offset anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final w = constraints.maxWidth < NetHoverCard.width ? constraints.maxWidth : NetHoverCard.width;
    return BoxConstraints(minWidth: w, maxWidth: w, maxHeight: constraints.maxHeight);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    var x = anchor.dx + 16, y = anchor.dy + 16;
    if (x + childSize.width > size.width) x = anchor.dx - 16 - childSize.width;
    if (y + childSize.height > size.height) y = anchor.dy - 16 - childSize.height;
    double fit(double v, double room) => room <= 0 ? 0 : v.clamp(0.0, room).toDouble();
    return Offset(fit(x, size.width - childSize.width), fit(y, size.height - childSize.height));
  }

  @override
  bool shouldRelayout(NetHoverLayout old) => old.anchor != anchor;
}
