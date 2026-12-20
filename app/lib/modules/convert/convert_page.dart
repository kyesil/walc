import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/units.dart';
import '../../ui/common.dart';
import '../../ui/export.dart';
import '../../ui/module_scaffold.dart';
import '../../ui/unit_field.dart';
import 'convert_log.dart';
import 'convert_log_pdf.dart';
import 'expr.dart';

/// Kategori simgeleri (birim çevirici).
IconData categoryIcon(String id) => switch (id) {
  'acceleration' => Icons.speed,
  'angle' => Icons.architecture,
  'area' => Icons.crop_square,
  'circular' => Icons.rotate_right,
  'density' => Icons.scale_outlined,
  'energy' => Icons.bolt,
  'flow' => Icons.water_drop_outlined,
  'massflow' => Icons.conveyor_belt,
  'force' => Icons.fitness_center,
  'frequency' => Icons.graphic_eq,
  'fuel' => Icons.local_gas_station_outlined,
  'length' => Icons.straighten,
  'lighting' => Icons.light_mode_outlined,
  'liquid' => Icons.local_drink_outlined,
  'mass' => Icons.monitor_weight_outlined,
  'power' => Icons.electric_bolt_outlined,
  'pressure' => Icons.compress,
  'torque' => Icons.settings_backup_restore,
  'temperature' => Icons.thermostat,
  'time' => Icons.schedule,
  'velocity' => Icons.air,
  'dynvisc' => Icons.opacity,
  'kinvisc' => Icons.waves,
  'volume' => Icons.view_in_ar_outlined,
  _ => Icons.swap_horiz,
};

const _prefKey = 'tool.convert';
const _logKey = 'tool.convert.log';

/// Başka bir modülün çeviriciyi hazır değerle açma isteği (ör. tank ısıl genleşme sonucu).
///
/// Değer, kategorinin SI birimiyle verilir; [unit] kaynak birim olarak seçilir (kategoride
/// yoksa kategorinin metrik varsayılanı). Çevirici "geri dön" düğmesiyle [ConvertReturn] döndürür.
class ConvertPrefill {
  const ConvertPrefill({
    required this.category,
    required this.siValue,
    this.unit,
    this.source = '',
    this.backLabel = '',
  });

  /// `converterCategories` içinden kategori kimliği (ör. `volume`, `length`).
  final String category;

  /// Değer, kategorinin SI birimiyle.
  final double siValue;

  /// Tercih edilen kaynak birim kimliği veya simgesi.
  final String? unit;

  /// Değerin kaynağı, ör. "Tank · net genleşme" (çağıranın dilinde).
  final String source;

  /// Geri dönüş düğmesi metni, ör. "Tanka dön" ('' = varsayılan).
  final String backLabel;
}

/// Çeviriciden geri dönen sonuç: hedef birimdeki değer.
class ConvertReturn {
  const ConvertReturn({
    required this.category,
    required this.value,
    required this.unitId,
    required this.unitSymbol,
    required this.text,
  });
  final String category, unitId, unitSymbol;

  /// Hedef birimdeki sayı.
  final double value;

  /// Gösterim metni, ör. `12,5 L`.
  final String text;
}

/// Birim çevirici aracı (BC-001…BC-018): 24 kategori, anında sonuç, tüm birimler tablosu,
/// çarpan kısayolları, ifade girişi (ör. `3*25,4`), dönüşüm günlüğü.
class ConvertPage extends StatefulWidget {
  const ConvertPage({super.key, this.prefill});

  /// Başka bir modülden gelen hazır değer (null = serbest kullanım).
  final ConvertPrefill? prefill;

  @override
  State<ConvertPage> createState() => _ConvertPageState();
}

class _ConvertPageState extends State<ConvertPage> {
  final _input = TextEditingController(text: '1');
  final _focus = FocusNode();
  String _cat = 'pressure';
  final Map<String, (String, String)> _pair = {}; // kategori → (from, to)
  List<String> _recentCats = [];
  int _digits = 6;
  List<ConvertLogEntry> _log = [];
  bool _loaded = false;

  Quantity get _q => quantity(_cat);
  String get _from => _pair[_cat]?.$1 ?? _q.metric;
  String get _to {
    final p = _pair[_cat];
    if (p != null) return p.$2;
    final other = _q.imperial != _q.metric
        ? _q.imperial
        : _q.units.firstWhere((u) => u.id != _q.metric).id;
    return other;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final store = StoreScope.read(context);
    final j = store.getPref(_prefKey);
    if (j is Map) {
      final cat = j['cat'];
      if (cat is String &&
          quantities.containsKey(cat) &&
          converterCategories.contains(cat)) {
        _cat = cat;
      }
      final d = j['digits'];
      if (d is num) _digits = d.toInt().clamp(0, 10);
      final pairs = j['pairs'];
      if (pairs is Map) {
        for (final e in pairs.entries) {
          final q = quantities['${e.key}'];
          final v = e.value;
          if (q != null &&
              v is List &&
              v.length == 2 &&
              q.find('${v[0]}') != null &&
              q.find('${v[1]}') != null) {
            _pair['${e.key}'] = ('${v[0]}', '${v[1]}');
          }
        }
      }
      final rc = j['recent'];
      if (rc is List) {
        _recentCats = [
          for (final c in rc)
            if (converterCategories.contains(c)) '$c',
        ];
      }
    }
    _log = parseConvertLog(store.getPref(_logKey));
    final pre = widget.prefill;
    if (pre != null) _applyPrefill(pre);
  }

  /// [ConvertPrefill]'i uygula: kategori, kaynak/hedef birim ve değer (kayıtlı tercihleri bozmaz).
  void _applyPrefill(ConvertPrefill pre) {
    if (!converterCategories.contains(pre.category)) return;
    final q = quantity(pre.category);
    final from = q.find(pre.unit ?? '') ?? q.unit(q.metric);
    String? to;
    final saved = _pair[pre.category]?.$2;
    if (saved != null && saved != from.id && q.find(saved) != null) to = saved;
    to ??= [q.imperial, q.metric, for (final u in q.units) u.id].firstWhere(
      (id) => id != from.id && q.find(id) != null,
      orElse: () => from.id,
    );
    _cat = pre.category;
    _pair[pre.category] = (from.id, to);
    _recentCats
      ..remove(pre.category)
      ..insert(0, pre.category);
    if (_recentCats.length > 5) _recentCats = _recentCats.sublist(0, 5);
    final v = from.fromSi(pre.siValue);
    _input.text = v.isFinite ? _editText(T.of(context), v) : '';
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    StoreScope.read(context).setPref(_prefKey, {
      'cat': _cat,
      'digits': _digits,
      'pairs': {
        for (final e in _pair.entries) e.key: [e.value.$1, e.value.$2],
      },
      'recent': _recentCats,
    });
  }

  void _saveLog() =>
      StoreScope.read(context).setPref(_logKey, encodeConvertLog(_log));

  void _setCat(String c) {
    setState(() {
      _cat = c;
      _recentCats
        ..remove(c)
        ..insert(0, c);
      if (_recentCats.length > 5) _recentCats = _recentCats.sublist(0, 5);
    });
    _save();
  }

  void _setPair(String from, String to) {
    setState(() => _pair[_cat] = (from, to));
    _save();
  }

  double? get _value => evalExpr(_input.text);

  double? _convert(String toUnit) {
    final v = _value;
    if (v == null) return null;
    final out = _q.unit(toUnit).fromSi(_q.unit(_from).toSi(v));
    return out.isFinite ? out : null;
  }

  String _fmt(T t, double? v) => v == null ? '–' : fmtNum(t, v, _digits);

  /// Düzenleme metni (yerel ondalık ayırıcı, gereksiz sıfırsız).
  String _editText(T t, double v) {
    if (!v.isFinite) return '';
    final a = v.abs();
    if (a != 0 && (a < 1e-9 || a >= 1e15)) return v.toStringAsExponential(6);
    return t.trim(v, 10);
  }

  void _applyOp(double Function(double) f) {
    final v = _value;
    if (v == null) return;
    final r = f(v);
    if (!r.isFinite) return;
    setState(() => _input.text = _editText(T.of(context), r));
  }

  void _insert(String s) {
    final sel = _input.selection;
    final text = _input.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final nt = text.replaceRange(start, end, s);
    setState(() {
      _input.value = TextEditingValue(
        text: nt,
        selection: TextSelection.collapsed(offset: start + s.length),
      );
    });
  }

  String _line(T t, String toUnit) {
    final v = _value;
    final out = _convert(toUnit);
    if (v == null || out == null) return '';
    return '${fmtNum(t, v, _digits)} ${_q.unit(_from).symbol} = ${_fmt(t, out)} ${_q.unit(toUnit).symbol}';
  }

  void _addLog() {
    final line = _line(T.of(context), _to);
    if (line.isEmpty) return;
    setState(() {
      _log.insert(0, ConvertLogEntry(line));
      if (_log.length > convertLogMax) _log = _log.sublist(0, convertLogMax);
    });
    _saveLog();
  }

  /// Günlük satırına not yaz / düzenle (boş = notu sil).
  Future<void> _editNote(ConvertLogEntry e) async {
    final r = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(entry: e),
    );
    if (r == null || !mounted) return;
    setState(() => e.note = cleanConvertNote(r));
    _saveLog();
  }

  /// Hazır değerle açıldıysa: hedef birimdeki sonucu çağırana döndürür.
  void _returnToCaller() {
    final to = _q.unit(_to);
    final out = _convert(_to);
    final t = T.of(context);
    Navigator.pop(
      context,
      out == null
          ? null
          : ConvertReturn(
              category: _cat,
              value: out,
              unitId: to.id,
              unitSymbol: to.symbol,
              text: '${_fmt(t, out)} ${to.symbol}',
            ),
    );
  }

  Future<void> _pickCategory() async {
    final t = T.of(context);
    final c = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  t('Kategori', 'Category'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Flexible(
                child: LayoutBuilder(
                  builder: (ctx, c) {
                    final cols = math.max(2, (c.maxWidth / 220).floor());
                    return GridView.count(
                      shrinkWrap: true,
                      crossAxisCount: cols,
                      childAspectRatio: (c.maxWidth / cols) / 56,
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                      children: [
                        for (final id in _sortedCats(t))
                          _CatTile(
                            id: id,
                            selected: id == _cat,
                            onTap: () => Navigator.pop(ctx, id),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (c != null) _setCat(c);
  }

  /// Kategoriler: seçili dilde alfabetik.
  List<String> _sortedCats(T t) => [...converterCategories]
    ..sort(
      (a, b) => quantity(a).name(t.isTr).compareTo(quantity(b).name(t.isTr)),
    );

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        final size = sizeClassOf(c.maxWidth);
        final converter = _converter(
          context,
          showCategory: size != SizeClass.wide,
        );
        final table = _allUnits(context);
        final log = _logCard(context);
        Widget body;
        switch (size) {
          case SizeClass.wide:
            body = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 260,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    children: [
                      for (final id in _sortedCats(t))
                        _CatTile(
                          id: id,
                          selected: id == _cat,
                          onTap: () => _setCat(id),
                        ),
                    ],
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [converter, log],
                  ),
                ),
                const VerticalDivider(width: 1),
                SizedBox(
                  width: 380,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [table],
                  ),
                ),
              ],
            );
          case SizeClass.tablet:
            body = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 6,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 32),
                    children: [converter, log],
                  ),
                ),
                Expanded(
                  flex: 5,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(8, 8, 16, 32),
                    children: [table],
                  ),
                ),
              ],
            );
          case SizeClass.phone:
            body = ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [converter, table, log],
            );
        }
        return Scaffold(
          appBar: AppBar(title: Text(t('Birim çevirici', 'Unit converter'))),
          body: SafeArea(child: body),
        );
      },
    );
  }

  Widget _converter(BuildContext context, {required bool showCategory}) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final from = _q.unit(_from), to = _q.unit(_to);
    final value = _value;
    final out = _convert(_to);
    final invalid = _input.text.trim().isNotEmpty && value == null;

    Widget unitButton(UnitDef u, String semantic, VoidCallback onTap) =>
        Semantics(
          button: true,
          label: semantic,
          child: OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 56),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.centerLeft,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        u.symbol,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (u.name(t.isTr) != u.symbol)
                        Text(
                          u.name(t.isTr),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        );

    Widget op(String label, String semantic, VoidCallback onTap) => Semantics(
      button: true,
      label: semantic,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(56, 48),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        child: Text(label),
      ),
    );

    final pre = widget.prefill;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pre != null) ...[
          const SizedBox(height: 8),
          Card(
            color: cs.secondaryContainer.withValues(alpha: 0.5),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Row(
                children: [
                  Icon(Icons.link, color: cs.onSecondaryContainer),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      pre.source.isEmpty
                          ? t(
                              'Değer başka bir ekrandan alındı',
                              'Value taken from another screen',
                            )
                          : t('Kaynak: ${pre.source}', 'Source: ${pre.source}'),
                      style: TextStyle(
                        fontSize: 14,
                        color: cs.onSecondaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    key: const ValueKey('convert.back'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: _returnToCaller,
                    icon: const Icon(Icons.undo),
                    label: Text(
                      pre.backLabel.isEmpty
                          ? t('Geri dön', 'Go back')
                          : pre.backLabel,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (showCategory) ...[
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              minTileHeight: 60,
              leading: Icon(categoryIcon(_cat), color: cs.secondary),
              title: Text(
                _q.name(t.isTr),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                t(
                  'Kategori · ${_q.units.length} birim',
                  'Category · ${_q.units.length} units',
                ),
              ),
              trailing: const Icon(Icons.expand_more),
              onTap: _pickCategory,
            ),
          ),
          if (_recentCats.where((c) => c != _cat).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in _recentCats.where((c) => c != _cat).take(4))
                    ActionChip(
                      avatar: Icon(categoryIcon(c), size: 18),
                      label: Text(quantity(c).name(t.isTr)),
                      onPressed: () => _setCat(c),
                    ),
                ],
              ),
            ),
        ] else
          SectionTitle(_q.name(t.isTr)),
        const SizedBox(height: 12),
        TextField(
          controller: _input,
          focusNode: _focus,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: t(
              'Değer veya işlem (ör. 3*25,4)',
              'Value or expression (e.g. 3*25.4)',
            ),
            errorText: invalid
                ? t('İfade anlaşılamadı', 'Could not read the expression')
                : null,
            suffixIcon: _input.text.isEmpty
                ? null
                : IconButton(
                    tooltip: t('Temizle', 'Clear'),
                    icon: const Icon(Icons.clear),
                    onPressed: () => setState(() => _input.clear()),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        // hesap makinesi işleçleri (sayısal klavyede olmayanlar)
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (s, sem) in [
              ('+', t('artı', 'plus')),
              ('−', t('eksi', 'minus')),
              ('×', t('çarpı', 'times')),
              ('÷', t('bölü', 'divided by')),
              ('(', t('parantez aç', 'open parenthesis')),
              (')', t('parantez kapat', 'close parenthesis')),
              ('^', t('üs', 'power')),
            ])
              op(s, sem, () => _insert(s)),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: unitButton(
                from,
                t('Kaynak birim: ${from.symbol}', 'From unit: ${from.symbol}'),
                () async {
                  final id = await showUnitPicker(context, _cat, _from);
                  if (id != null) _setPair(id, _to);
                },
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: t('Birimleri değiştir', 'Swap units'),
              icon: const Icon(Icons.swap_horiz),
              onPressed: () {
                final o = _convert(_to);
                _setPair(_to, _from);
                if (o != null) setState(() => _input.text = _editText(t, o));
              },
            ),
            const SizedBox(width: 4),
            Expanded(
              child: unitButton(
                to,
                t('Hedef birim: ${to.symbol}', 'To unit: ${to.symbol}'),
                () async {
                  final id = await showUnitPicker(context, _cat, _to);
                  if (id != null) _setPair(_from, id);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          color: cs.surfaceContainer,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: _fmt(t, out),
                                style: TextStyle(
                                  fontSize:
                                      30 * settingsOf(context).resultScale,
                                  fontWeight: FontWeight.w800,
                                  color: cs.onSurface,
                                ),
                              ),
                              TextSpan(
                                text: '  ${to.symbol}',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value == null
                            ? t('Bir değer girin', 'Enter a value')
                            : '1 ${from.symbol} = ${_fmtFactor(t, from, to)} ${to.symbol}',
                        style: TextStyle(
                          fontSize: 13,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: t('Sonucu kopyala', 'Copy result'),
                  icon: const Icon(Icons.copy),
                  onPressed: out == null
                      ? null
                      : () => copyText(context, _fmt(t, out)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            op(
              '×10',
              t('on ile çarp', 'multiply by 10'),
              () => _applyOp((v) => v * 10),
            ),
            op(
              '÷10',
              t('ona böl', 'divide by 10'),
              () => _applyOp((v) => v / 10),
            ),
            op(
              '×1000',
              t('bin ile çarp', 'multiply by 1000'),
              () => _applyOp((v) => v * 1000),
            ),
            op(
              '÷1000',
              t('bine böl', 'divide by 1000'),
              () => _applyOp((v) => v / 1000),
            ),
            op(
              '×2',
              t('iki ile çarp', 'multiply by 2'),
              () => _applyOp((v) => v * 2),
            ),
            op(
              '÷2',
              t('ikiye böl', 'divide by 2'),
              () => _applyOp((v) => v / 2),
            ),
            op(
              '×3',
              t('üç ile çarp', 'multiply by 3'),
              () => _applyOp((v) => v * 3),
            ),
            op(
              '×4',
              t('dört ile çarp', 'multiply by 4'),
              () => _applyOp((v) => v * 4),
            ),
            op(
              '×5',
              t('beş ile çarp', 'multiply by 5'),
              () => _applyOp((v) => v * 5),
            ),
            op(
              '1/x',
              t('tersini al', 'reciprocal'),
              () => _applyOp((v) => 1 / v),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t('Ondalık', 'Decimals'),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: t('Bir basamak azalt', 'One digit less'),
                  icon: const Icon(Icons.remove),
                  onPressed: _digits <= 0
                      ? null
                      : () {
                          setState(() => _digits--);
                          _save();
                        },
                ),
                SizedBox(
                  width: 28,
                  child: Text(
                    '$_digits',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: t('Bir basamak artır', 'One digit more'),
                  icon: const Icon(Icons.add),
                  onPressed: _digits >= 10
                      ? null
                      : () {
                          setState(() => _digits++);
                          _save();
                        },
                ),
              ],
            ),
            FilledButton.tonalIcon(
              onPressed: out == null ? null : _addLog,
              icon: const Icon(Icons.playlist_add),
              label: Text(t('Günlüğe ekle', 'Add to log')),
            ),
          ],
        ),
      ],
    );
  }

  String _fmtFactor(T t, UnitDef from, UnitDef to) {
    final f = to.fromSi(from.toSi(1));
    return fmtNum(t, f, math.max(_digits, 4));
  }

  Widget _allUnits(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final value = _value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          value == null
              ? t('Tüm birimler', 'All units')
              : t(
                  'Tüm birimler · ${fmtNum(t, value, _digits)} ${_q.unit(_from).symbol}',
                  'All units · ${fmtNum(t, value, _digits)} ${_q.unit(_from).symbol}',
                ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, u) in _q.units.indexed) ...[
                if (i > 0) const Divider(height: 1),
                InkWell(
                  onTap: () => _setPair(_from, u.id),
                  onLongPress: _convert(u.id) == null
                      ? null
                      : () => copyText(
                          context,
                          '${_fmt(t, _convert(u.id))} ${u.symbol}',
                        ),
                  child: Container(
                    color: u.id == _to
                        ? cs.secondaryContainer.withValues(alpha: 0.45)
                        : null,
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                u.symbol,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (u.name(t.isTr) != u.symbol)
                                Text(
                                  u.name(t.isTr),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 6,
                          child: Text(
                            _fmt(t, _convert(u.id)),
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: u.id == _from
                                  ? FontWeight.w400
                                  : FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            t(
              'Dokun: hedef birim yap · Uzun bas: kopyala',
              'Tap: set as target · Long-press: copy',
            ),
            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  Widget _logCard(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SectionTitle(t('Dönüşüm günlüğü', 'Conversion log')),
            ),
            if (_log.isNotEmpty) ...[
              IconButton(
                tooltip: t('Tümünü kopyala', 'Copy all'),
                icon: const Icon(Icons.copy_all),
                onPressed: () => copyText(context, convertLogText(_log)),
              ),
              IconButton(
                tooltip: t('Dosya olarak kaydet', 'Save as file'),
                icon: const Icon(Icons.file_download_outlined),
                onPressed: () => saveText(
                  context,
                  'walc-donusumler.txt',
                  convertLogText(_log, eol: '\r\n'),
                ),
              ),
              PopupMenuButton<String>(
                key: const ValueKey('convert.logPrint'),
                tooltip: t('PDF aç / yazdır', 'Open PDF / print'),
                icon: const Icon(Icons.print_outlined),
                onSelected: (v) => v == 'print'
                    ? printConvertLog(context, _log)
                    : openConvertLogPdf(context, _log),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'pdf',
                    child: ListTile(
                      leading: const Icon(Icons.picture_as_pdf_outlined),
                      title: Text(
                        t('PDF olarak aç / kaydet', 'Open / save as PDF'),
                      ),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'print',
                    child: ListTile(
                      leading: const Icon(Icons.print_outlined),
                      title: Text(t('Yazdır', 'Print')),
                    ),
                  ),
                ],
              ),
              IconButton(
                tooltip: t('Günlüğü temizle', 'Clear log'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  final old = [..._log];
                  setState(() => _log.clear());
                  _saveLog();
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(t('Günlük temizlendi', 'Log cleared')),
                        action: SnackBarAction(
                          label: t('Geri al', 'Undo'),
                          onPressed: () {
                            setState(() => _log = old);
                            _saveLog();
                          },
                        ),
                      ),
                    );
                },
              ),
            ],
          ],
        ),
        if (_log.isEmpty)
          Text(
            t(
              'Sonuçları "Günlüğe ekle" ile burada toplayın.',
              'Collect results here with "Add to log".',
            ),
            style: TextStyle(color: cs.onSurfaceVariant),
          )
        else
          Card(
            child: Column(
              children: [
                for (final (i, e) in _log.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    minTileHeight: 48,
                    title: Text(e.text, style: const TextStyle(fontSize: 14.5)),
                    subtitle: e.note.isEmpty
                        ? null
                        : Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.sticky_note_2_outlined,
                                  size: 15,
                                  color: cs.primary,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    e.note,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: cs.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: ValueKey('convert.note.$i'),
                          tooltip: e.note.isEmpty
                              ? t('Not ekle', 'Add note')
                              : t('Notu düzenle', 'Edit note'),
                          icon: Icon(
                            e.note.isEmpty
                                ? Icons.note_add_outlined
                                : Icons.edit_note,
                            size: 22,
                          ),
                          onPressed: () => _editNote(e),
                        ),
                        IconButton(
                          tooltip: t('Satırı kopyala', 'Copy line'),
                          icon: const Icon(Icons.copy, size: 20),
                          onPressed: () => copyText(context, e.toLine()),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// Günlük satırı not penceresi (denetleyiciyi kendi yaşam döngüsünde tutar).
class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.entry});
  final ConvertLogEntry entry;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final TextEditingController _ctl = TextEditingController(
    text: widget.entry.note,
  );

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return AlertDialog(
      title: Text(t('Not', 'Note')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.entry.text,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('convert.noteField'),
              controller: _ctl,
              autofocus: true,
              maxLength: convertNoteMax,
              maxLines: 3,
              minLines: 1,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: t(
                  'Not (ör. hangi hat, hangi parça)',
                  'Note (e.g. which line, which part)',
                ),
              ),
              onSubmitted: (v) => Navigator.pop(context, v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Vazgeç', 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _ctl.text),
          child: Text(t('Kaydet', 'Save')),
        ),
      ],
    );
  }
}

class _CatTile extends StatelessWidget {
  final String id;
  final bool selected;
  final VoidCallback onTap;
  const _CatTile({
    required this.id,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      minTileHeight: 52,
      selected: selected,
      selectedColor: cs.onSecondaryContainer,
      selectedTileColor: cs.secondaryContainer.withValues(alpha: 0.6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      leading: Icon(categoryIcon(id), size: 22),
      title: Text(
        quantity(id).name(t.isTr),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 15),
      ),
      onTap: onTap,
    );
  }
}
