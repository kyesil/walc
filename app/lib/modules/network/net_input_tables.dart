/// Girdi tabloları: düğüm, boru, pompa, vana, tank verilerini hücrede düzenleme.
/// Birimli hücreler, sıralama, süzme, panodan sütun yapıştırma. Her düzenleme
/// `NetEditor.edit` ile yapılır (çizimle aynı geri alma yığını).
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';
import '../../ui/common.dart';
import '../../ui/unit_field.dart';
import 'net_derived.dart';
import 'net_editor.dart';
import 'net_input.dart';
import 'net_results_view.dart' show LocateFn, naturalCompare;

/// Tablo adı.
String inputTableTitle(T t, NetInputKind k) => switch (k) {
  NetInputKind.nodes => t('Düğümler', 'Nodes'),
  NetInputKind.pipes => t('Borular', 'Pipes'),
  NetInputKind.pumps => t('Pompalar', 'Pumps'),
  NetInputKind.valves => t('Vanalar', 'Valves'),
  NetInputKind.tanks => t('Tanklar', 'Tanks'),
};

class NetInputTables extends StatefulWidget {
  const NetInputTables({super.key, required this.ed, required this.onLocate, this.canEdit = true});
  final NetEditor ed;
  final LocateFn onLocate;
  final bool canEdit;

  @override
  State<NetInputTables> createState() => _NetInputTablesState();
}

class _NetInputTablesState extends State<NetInputTables> {
  NetInputKind _kind = NetInputKind.pipes;
  String _filter = '';
  String? _sortKey;
  bool _asc = true;
  (String, String)? _editing; // (satır, sütun)
  String _editStart = ''; // düzenleme başındaki metin
  final _ctl = TextEditingController();
  final _focus = FocusNode();
  final _hScroll = ScrollController();

  NetEditor get ed => widget.ed;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _editing != null) _commit();
    });
  }

  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    _hScroll.dispose();
    super.dispose();
  }

  double _width(InputColumn c) => switch (c.key) {
    'id' || 'from' || 'to' => 84,
    'note' => 160,
    'size' || 'kind' || 'model' || 'status' => 118,
    _ => 104,
  };

  List<String> _rows(List<InputColumn> cols) {
    var ids = inputIds(ed.net, _kind);
    ids = filterIds(ed.net, ids, cols, _filter);
    final sc = _sortKey == null ? null : cols.where((c) => c.key == _sortKey).firstOrNull;
    if (sc != null) ids = sortIds(ed.net, ids, sc, asc: _asc, textCmp: naturalCompare);
    return ids;
  }

  String _text(T t, AppSettings s, InputColumn c, String id) {
    final v = c.get(ed.net, id);
    if (v == null) return '';
    if (c.type == InputType.choice) {
      final o = c.options.where((o) => o.$1 == v).firstOrNull;
      return o == null ? '$v' : (t.isTr ? o.$2 : o.$3);
    }
    if (v is String) return v;
    if (v is num) {
      final (q, pr) = cellQty(ed.net, _kind, c, id);
      final d = toDisplay(s, q, pr, v.toDouble());
      return fmtNum(t, d, q.isEmpty ? c.digits : s.digitsFor(q).clamp(c.digits, 6));
    }
    return '$v';
  }

  void _startEdit(T t, AppSettings s, InputColumn c, String id) {
    if (!widget.canEdit || !c.editable || c.get(ed.net, id) == null) return;
    if (_editing != null) _commit();
    final v = c.get(ed.net, id);
    if (v is num) {
      final (q, pr) = cellQty(ed.net, _kind, c, id);
      _ctl.text = cellEditText(toDisplay(s, q, pr, v.toDouble()), tr: t.isTr);
    } else {
      _ctl.text = '$v';
    }
    _editStart = _ctl.text;
    _ctl.selection = TextSelection(baseOffset: 0, extentOffset: _ctl.text.length);
    setState(() => _editing = (id, c.key));
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _commit() {
    final e = _editing;
    if (e == null) return;
    _editing = null;
    final cols = inputColumns(_kind);
    final c = cols.where((c) => c.key == e.$2).firstOrNull;
    if (c == null || !mounted) return;
    final s = settingsOf(context);
    Object? v;
    // metne dokunulmadıysa hiçbir şey yazılmaz (birim yuvarlaması adım/etiket silmesin)
    if (_ctl.text == _editStart) {
      setState(() {});
      return;
    }
    if (c.type == InputType.number) {
      final x = parseCellNum(_ctl.text);
      if (x == null) {
        _snack(T.of(context)('Geçerli bir sayı girin.', 'Enter a valid number.'));
        setState(() {});
        return;
      }
      final (q, pr) = cellQty(ed.net, _kind, c, e.$1);
      v = fromDisplay(s, q, pr, x);
    } else {
      v = _ctl.text;
    }
    final old = c.get(ed.net, e.$1);
    if (sameCellValue(old, v)) {
      setState(() {});
      return;
    }
    // önce kopyada dene: geçersizse geri alma yığınına adım eklenmez
    final probe = ed.net.copy();
    final val = v;
    if (c.set!(probe, e.$1, val)) {
      ed.edit((m) => c.set!(m, e.$1, val));
    } else {
      _snack(T.of(context)('Değer uygulanamadı.', 'The value could not be applied.'));
    }
    setState(() {});
  }

  void _snack(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pasteColumn(InputColumn c, List<String> ids) async {
    final t = T.of(context);
    final s = settingsOf(context);
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (!mounted) return;
    if (text.trim().isEmpty) {
      _snack(t('Pano boş.', 'The clipboard is empty.'));
      return;
    }
    final List<Object?> vals;
    if (c.type == InputType.number) {
      final nums = parseNumberList(text);
      vals = [
        for (var i = 0; i < nums.length && i < ids.length; i++)
          if (nums[i] == null)
            null
          else
            () {
              final (q, pr) = cellQty(ed.net, _kind, c, ids[i]);
              return fromDisplay(s, q, pr, nums[i]!);
            }(),
      ];
    } else {
      vals = [
        for (final l in text.split(RegExp(r'\r?\n')))
          if (l.trim().isNotEmpty) l.trim(),
      ];
    }
    final probe = ed.net.copy();
    final n = applyColumn(probe, c, ids, vals);
    if (n == 0) {
      _snack(t('Yapıştırılacak geçerli değer yok.', 'No valid values to paste.'));
      return;
    }
    ed.edit((m) => applyColumn(m, c, ids, vals));
    _snack(t('$n hücre güncellendi (${vals.length} değer).', '$n cell(s) updated (${vals.length} values).'));
  }

  Future<void> _pickChoice(InputColumn c, String id) async {
    if (!widget.canEdit || !c.editable) return;
    final t = T.of(context);
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final o in c.options)
              ListTile(
                title: Text(t.isTr ? o.$2 : o.$3),
                selected: c.get(ed.net, id) == o.$1,
                onTap: () => Navigator.pop(ctx, o.$1),
              ),
          ],
        ),
      ),
    );
    if (v == null || v == c.get(ed.net, id)) return;
    ed.edit((m) => c.set!(m, id, v));
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final s = settingsOf(context);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: ed,
      builder: (context, _) {
        final cols = inputColumns(_kind);
        final ids = _rows(cols);
        final width = cols.fold(0.0, (a, c) => a + _width(c)) + 8;
        final totals = _kind == NetInputKind.pipes ? pipeDerivedAll(ed.net) : null;

        Widget header(InputColumn c) {
          final sorted = _sortKey == c.key;
          final unit = c.type == InputType.number
              ? (_kind == NetInputKind.valves && c.key == 'set' ? '' : unitLabel(s, c.q, c.pRef))
              : '';
          return SizedBox(
            width: _width(c),
            child: PopupMenuButton<String>(
              tooltip: c.label(t.isTr),
              onSelected: (a) {
                switch (a) {
                  case 'asc':
                  case 'desc':
                    setState(() {
                      _sortKey = c.key;
                      _asc = a == 'asc';
                    });
                  case 'none':
                    setState(() => _sortKey = null);
                  case 'paste':
                    _pasteColumn(c, ids);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'asc', child: Text(t('Artan sırala', 'Sort ascending'))),
                PopupMenuItem(value: 'desc', child: Text(t('Azalan sırala', 'Sort descending'))),
                if (sorted) PopupMenuItem(value: 'none', child: Text(t('Sıralamayı kaldır', 'Clear sort'))),
                if (widget.canEdit && c.editable && c.type != InputType.choice && c.key != 'id')
                  PopupMenuItem(
                    value: 'paste',
                    child: Text(
                      t('Sütunu panodan yapıştır (görünen sırayla)', 'Paste column from clipboard (visible order)'),
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            c.label(t.isTr),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: tt.labelMedium?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (sorted) Icon(_asc ? Icons.arrow_upward : Icons.arrow_downward, size: 14),
                      ],
                    ),
                    Text(
                      unit.isEmpty
                          ? (c.editable && widget.canEdit ? '✎' : ' ')
                          : '[$unit]${c.editable && widget.canEdit ? ' ✎' : ''}',
                      style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        Widget cell(InputColumn c, String id) {
          final editing = _editing == (id, c.key);
          final w = _width(c);
          final num = c.type == InputType.number;
          if (editing) {
            return SizedBox(
              width: w,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: TextField(
                  controller: _ctl,
                  focusNode: _focus,
                  autofocus: true,
                  textAlign: num ? TextAlign.end : TextAlign.start,
                  keyboardType: num
                      ? const TextInputType.numberWithOptions(decimal: true, signed: true)
                      : TextInputType.text,
                  style: tt.bodySmall,
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  ),
                  onSubmitted: (_) => _commit(),
                ),
              ),
            );
          }
          final txt = _text(t, s, c, id);
          final applies = c.get(ed.net, id) != null;
          final canTap = widget.canEdit && c.editable && applies;
          return InkWell(
            onTap: c.key == 'id' && !canTap
                ? () =>
                      widget.onLocate(_kind == NetInputKind.nodes || _kind == NetInputKind.tanks ? 'node' : 'link', id)
                : canTap
                ? () => c.type == InputType.choice ? _pickChoice(c, id) : _startEdit(t, s, c, id)
                : null,
            onLongPress: c.key == 'id'
                ? () =>
                      widget.onLocate(_kind == NetInputKind.nodes || _kind == NetInputKind.tanks ? 'node' : 'link', id)
                : null,
            child: Container(
              width: w,
              constraints: const BoxConstraints(minHeight: 40),
              alignment: num ? Alignment.centerRight : Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              color: canTap ? null : cs.surfaceContainerHighest.withValues(alpha: 0.35),
              child: Text(
                applies ? txt : '–',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.bodySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
          );
        }

        Widget totalRow() {
          final tot = totals!;
          String fq(String q, double v, {int d = 2}) => fmtNum(t, toDisplay(s, q, false, v), d);
          return Container(
            color: cs.secondaryContainer.withValues(alpha: 0.5),
            child: Row(
              children: [
                for (final c in cols)
                  Container(
                    width: _width(c),
                    constraints: const BoxConstraints(minHeight: 40),
                    alignment: c.key == 'id' ? Alignment.centerLeft : Alignment.centerRight,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(switch (c.key) {
                      'id' => t('Toplam', 'Total'),
                      'L' => fq('length', tot.length, d: 1),
                      'vol' => fq('volume', tot.volume, d: 3),
                      'mEmpty' => tot.empty > 0 ? fq('mass', tot.empty, d: 1) : '–',
                      'mFull' => tot.filled > 0 ? fq('mass', tot.filled, d: 1) : '–',
                      _ => '',
                    }, style: tt.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
          );
        }

        // kısa panelde (telefon alt sayfası): açıklamalar gizlenir; çok kısaysa en az 240 px
        // yükseklikle dışta kaydırılır (taşma yok)
        return LayoutBuilder(
          builder: (context, box) {
            final compact = !box.maxHeight.isFinite || box.maxHeight < 420;
            return SingleChildScrollView(
              physics: box.maxHeight >= 240 ? const NeverScrollableScrollPhysics() : null,
              child: SizedBox(
                height: box.maxHeight.isFinite ? math.max(box.maxHeight, 240.0) : 520,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.fromLTRB(12, compact ? 2 : 8, 12, compact ? 0 : 4),
                      child: Row(
                        children: [
                          for (final k in NetInputKind.values)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text('${inputTableTitle(t, k)} (${inputIds(ed.net, k).length})'),
                                selected: _kind == k,
                                onSelected: (_) => setState(() {
                                  if (_editing != null) _commit();
                                  _kind = k;
                                  _sortKey = null;
                                }),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      child: TextField(
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.filter_list),
                          hintText: t('Süz (kimlik, not, ölçü…)', 'Filter (ID, note, size…)'),
                        ),
                        onChanged: (v) => setState(() => _filter = v),
                      ),
                    ),
                    if (!compact)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                        child: Text(
                          widget.canEdit
                              ? t(
                                  'Hücreye dokunup düzenleyin; sütun başlığı: sıralama ve panodan yapıştırma. Gri hücreler salt okunurdur.',
                                  'Tap a cell to edit; column header: sort and paste from clipboard. Grey cells are read-only.',
                                )
                              : t('Model salt okunur.', 'The model is read-only.'),
                          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                    if (!compact &&
                        _kind == NetInputKind.pipes &&
                        totals != null &&
                        (totals.estimated > 0 || totals.unknownWeight > 0))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                        child: Text(
                          [
                            if (totals.estimated > 0)
                              t(
                                '${totals.estimated} borunun ağırlığı çap ve malzeme yoğunluğundan tahmin edildi.',
                                'The weight of ${totals.estimated} pipe(s) is estimated from the diameters and material density.',
                              ),
                            if (totals.unknownWeight > 0)
                              t(
                                '${totals.unknownWeight} borunun ağırlığı bilinmiyor (katalogdan seçilmemiş); toplama girmez.',
                                'The weight of ${totals.unknownWeight} pipe(s) is unknown (not picked from the catalogue) and is left out of the total.',
                              ),
                          ].join(' '),
                          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                    Expanded(
                      child: Scrollbar(
                        controller: _hScroll,
                        child: SingleChildScrollView(
                          controller: _hScroll,
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: width,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  color: cs.surfaceContainerHigh,
                                  child: Row(children: [for (final c in cols) header(c)]),
                                ),
                                Expanded(
                                  child: ids.isEmpty
                                      ? Padding(
                                          padding: const EdgeInsets.all(16),
                                          child: Text(t('Bu tabloda satır yok.', 'This table has no rows.')),
                                        )
                                      : ListView.builder(
                                          itemCount: ids.length + (totals != null ? 1 : 0),
                                          itemBuilder: (context, i) {
                                            if (i == ids.length) return totalRow();
                                            final id = ids[i];
                                            final sel = ed.selNodes.contains(id) || ed.selLinks.contains(id);
                                            return Container(
                                              decoration: BoxDecoration(
                                                color: sel ? cs.primaryContainer.withValues(alpha: 0.4) : null,
                                                border: Border(
                                                  bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)),
                                                ),
                                              ),
                                              child: Row(children: [for (final c in cols) cell(c, id)]),
                                            );
                                          },
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
