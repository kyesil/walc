/// Sürtünme hattının malzeme listesi: aynı cins ve boydaki elemanlar tek satırda toplanır.
/// Teknik izometrideki balon numaraları bu listenin sıra numaralarıdır.
library;

import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/hydraulics.dart';
import '../core/model.dart';
import 'common.dart';
import 'friction_units.dart';

class BomItem {
  final int no;

  /// Adet ya da (borularda) toplam uzunluk, gösterim biriminde.
  final double qty;
  final String unit;
  final String size;
  final String desc;
  final String material;
  final String pclass;
  const BomItem(this.no, this.qty, this.unit, this.size, this.desc, this.material, this.pclass);

  String qtyText(T t) => '${t.trim(qty)} $unit';
}

class Bom {
  final List<BomItem> items;

  /// `CalcResult.rows` sırasıyla malzeme numarası (0: listede yok, ör. depo ağzı).
  final List<int> ofRow;
  const Bom(this.items, this.ofRow);

  static const empty = Bom([], []);
}

String _material(T t, PipeSpec s) =>
    s.isCustom ? t('Özel boru', 'Custom pipe') : seriesById(s.series).name(t.isTr);

Bom buildBom(T t, CalcResult r, FrictionUnits u) {
  final pcs = t('adet', 'pcs');
  // (öncelik, boy, tanım, malzeme, sınıf) -> miktar
  final qty = <(int, String, String, String, String), double>{};
  final keys = <(int, String, String, String, String)?>[];
  for (final x in r.rows) {
    final e = x.el;
    final mat = _material(t, x.spec);
    final key = switch (e.type) {
      'pipe' => (0, x.spec.short, t('Boru', 'Pipe'), mat, ''),
      'elbow' => (1, x.spec.short, '${e.angle}° ${t('dirsek', 'elbow')}, ${elbowKindLabel(t, e.kind)}', mat, ''),
      'tee' => () {
          final br = e.kind == 'branch' ? x.specOut : (x.side?.specOut ?? x.spec);
          final equal = br.short == x.spec.short;
          return (
            2,
            equal ? x.spec.short : '${x.spec.short}×${br.short}',
            equal ? t('Eşit te', 'Equal tee') : t('İnegal te', 'Reducing tee'),
            mat,
            ''
          );
        }(),
      'reducer' => () {
          final (a, b) = x.spec.idMm >= x.specOut.idMm ? (x.spec, x.specOut) : (x.specOut, x.spec);
          return (3, '${a.short}×${b.short}',
            a.short == b.short ? t('Geçiş parçası', 'Adapter') : t('Redüksiyon', 'Reducer'), _material(t, a), '');
        }(),
      'fit' when const {'entrance', 'exit'}.contains(fitById(e.fit).sym) => null,
      _ => (
          e.type == 'fit' && fitById(e.fit).group != 'other' ? 4 : 5,
          x.spec.short,
          [elTitle(t, e, u), if (e.variant.isNotEmpty) e.variant].join(', '),
          '',
          e.pn
        ),
    };
    keys.add(key);
    if (key != null) qty[key] = (qty[key] ?? 0) + (e.type == 'pipe' ? u.v('length', e.len) : 1);
  }
  final order = [
    for (var g = 0; g <= 5; g++)
      for (final k in qty.keys)
        if (k.$1 == g) k
  ];
  return Bom([
    for (final (i, k) in order.indexed)
      BomItem(i + 1, qty[k]!, k.$1 == 0 ? u.sym('length') : pcs, k.$2, k.$3, k.$4, k.$5)
  ], [
    for (final k in keys) k == null ? 0 : order.indexOf(k) + 1
  ]);
}

/// Tablo hâli (ilk satır başlık). [text]: hücreler metin (PDF); değilse sayılar `num` (xlsx).
List<List<Object?>> bomTable(T t, Bom b, {bool text = false}) => [
      [
        t('No', 'No.'),
        t('Miktar', 'Qty'),
        if (!text) t('Birim', 'Unit'),
        t('Çap', 'Size'),
        t('Açıklama', 'Description'),
        t('Malzeme', 'Material'),
        t('Basınç sınıfı', 'Pressure class'),
      ],
      for (final x in b.items)
        [
          text ? '${x.no}' : x.no,
          if (text) x.qtyText(t) else ...[x.qty, x.unit],
          x.size,
          x.desc,
          x.material,
          x.pclass,
        ],
    ];

String bomNote(T t) => t(
    'Flanş, cıvata, conta ve kaynak malzemesi listede yoktur. Boru boyları kesim payı içermez.',
    'Flanges, bolts, gaskets and welding material are not listed. Pipe lengths include no cutting allowance.');

/// Malzeme listesi; dar alanda malzeme ve sınıf açıklamanın altına iner.
class BomView extends StatelessWidget {
  final Bom bom;
  const BomView(this.bom, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, c) {
      final narrow = c.maxWidth < 620;
      final small = TextStyle(fontSize: 12, color: cs.onSurfaceVariant);
      const body = TextStyle(fontSize: 13.5, fontFeatures: [FontFeature.tabularFigures()]);
      Widget cell(Widget w, {bool end = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Align(alignment: end ? Alignment.centerRight : Alignment.centerLeft, child: w));
      Widget h(String s, {bool end = false}) =>
          cell(Text(s, style: small.copyWith(fontWeight: FontWeight.w700)), end: end);
      return Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: {
          0: const FixedColumnWidth(44),
          1: const IntrinsicColumnWidth(),
          2: const IntrinsicColumnWidth(),
          3: const FlexColumnWidth(3),
          if (!narrow) 4: const FlexColumnWidth(2),
          if (!narrow) 5: const FlexColumnWidth(1.2),
        },
        border: TableBorder(horizontalInside: BorderSide(color: cs.outlineVariant)),
        children: [
          TableRow(children: [
            h(t('No', 'No.')),
            h(t('Miktar', 'Qty'), end: true),
            h(t('Çap', 'Size')),
            h(t('Açıklama', 'Description')),
            if (!narrow) h(t('Malzeme', 'Material')),
            if (!narrow) h(t('Basınç sınıfı', 'Pressure class')),
          ]),
          for (final x in bom.items)
            TableRow(children: [
              cell(Text('${x.no}', style: body.copyWith(fontWeight: FontWeight.w700))),
              cell(Text(x.qtyText(t), style: body), end: true),
              cell(Text(x.size, style: body)),
              cell(Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.desc, style: body),
                if (narrow && (x.material.isNotEmpty || x.pclass.isNotEmpty))
                  Text([x.material, x.pclass].where((s) => s.isNotEmpty).join(' · '), style: small),
              ])),
              if (!narrow) cell(Text(x.material, style: body)),
              if (!narrow) cell(Text(x.pclass, style: body)),
            ]),
        ],
      );
    });
  }
}

/// Düzenleyicide malzeme listesini alt pencerede gösterir.
Future<void> showBomSheet(BuildContext context, Bom bom) {
  final t = T.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 820),
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Text(t('Malzeme listesi', 'Material list'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
          BomView(bom),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
            child: Text(bomNote(t),
                style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        ]),
      ),
    ),
  );
}
