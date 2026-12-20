/// Pompa modülü — küçük ortak bileşenler: tablo düzenleyici, sayı alanı,
/// uyarı listesi, bölüm kartı.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/units.dart' as u;
import '../../ui/common.dart';
import '../../ui/unit_field.dart';

/// Tablo sütunu.
class PtCol {
  const PtCol(this.label, this.quantity, this.unit, {this.optional = false, this.onUnit});
  final String label, quantity, unit;
  final bool optional;
  final ValueChanged<String>? onUnit;
}

/// Sayısal satır tablosu (SI değerler; görüntü birimleri sütun başında seçilir).
/// Yapıştır: sekme/noktalı virgül/boşluk ayrılmış satırlar (görüntü biriminde).
class PointsEditor extends StatefulWidget {
  const PointsEditor({
    super.key,
    required this.cols,
    required this.rows,
    required this.onChanged,
    this.enabled = true,
    this.minRows = 0,
  });

  final List<PtCol> cols;
  final List<List<double?>> rows;
  final ValueChanged<List<List<double?>>> onChanged;
  final bool enabled;
  final int minRows;

  @override
  State<PointsEditor> createState() => _PointsEditorState();
}

class _PointsEditorState extends State<PointsEditor> {
  final List<List<TextEditingController>> _c = [];
  List<String> _units = [];

  double _k(int i) => u.quantity(widget.cols[i].quantity).unit(widget.cols[i].unit).fromSi(1);

  String _txt(T t, int col, double? si) => si == null ? '' : t.trim(si * _k(col), 4);

  void _build(T t) {
    for (final r in _c) {
      for (final c in r) {
        c.dispose();
      }
    }
    _c.clear();
    for (final r in widget.rows) {
      _c.add([for (var i = 0; i < widget.cols.length; i++) TextEditingController(text: _txt(t, i, i < r.length ? r[i] : null))]);
    }
    _units = [for (final c in widget.cols) c.unit];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isEmpty && widget.rows.isNotEmpty) _build(T.of(context));
  }

  @override
  void didUpdateWidget(PointsEditor old) {
    super.didUpdateWidget(old);
    final units = [for (final c in widget.cols) c.unit];
    if (units.join('|') != _units.join('|') || widget.rows.length != _c.length) {
      _build(T.of(context));
    }
  }

  @override
  void dispose() {
    for (final r in _c) {
      for (final c in r) {
        c.dispose();
      }
    }
    super.dispose();
  }

  List<List<double?>> _values() => [
        for (final r in _c)
          [
            for (var i = 0; i < r.length; i++)
              () {
                final v = parseNum(r[i].text);
                return v == null ? null : v / _k(i);
              }()
          ]
      ];

  void _emit() => widget.onChanged(_values());

  void _add() {
    final vals = _values();
    setState(() {
      _c.add([for (var i = 0; i < widget.cols.length; i++) TextEditingController()]);
    });
    vals.add(List<double?>.filled(widget.cols.length, null));
    widget.onChanged(vals);
    _units = [for (final c in widget.cols) c.unit];
  }

  void _remove(int i) {
    final vals = _values()..removeAt(i);
    setState(() {
      for (final c in _c[i]) {
        c.dispose();
      }
      _c.removeAt(i);
    });
    widget.onChanged(vals);
  }

  Future<void> _paste() async {
    final t = T.of(context);
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    final rows = <List<double?>>[];
    for (final line in text.split(RegExp(r'[\r\n]+'))) {
      final cells = line.trim().split(RegExp(r'[\t;]+|\s{2,}|\s+(?=[-0-9])'));
      final nums = [for (final c in cells) parseNum(c)];
      if (nums.isEmpty || nums.first == null || nums.length < 2 || nums[1] == null) continue;
      rows.add([
        for (var i = 0; i < widget.cols.length; i++) i < nums.length && nums[i] != null ? nums[i]! / _k(i) : null
      ]);
    }
    if (!mounted) return;
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('Panoda tablo bulunamadı (her satırda en az 2 sayı).',
              'No table on the clipboard (at least 2 numbers per row).'))));
      return;
    }
    widget.onChanged(rows);
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('${rows.length} satır yapıştırıldı.', '${rows.length} rows pasted.'))));
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    if (_c.length != widget.rows.length) _build(t);
    Widget head(int i) {
      final col = widget.cols[i];
      final sym = u.unitSymbol(col.quantity, col.unit);
      return Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(col.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
          SizedBox(
            height: 36,
            child: TextButton(
              style: TextButton.styleFrom(
                  minimumSize: const Size(40, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              onPressed: col.onUnit == null || col.quantity == 'fraction'
                  ? null
                  : () async {
                      final id = await showUnitPicker(context, col.quantity, col.unit);
                      if (id != null) col.onUnit!(id);
                    },
              child: Text(sym, maxLines: 1),
            ),
          ),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const SizedBox(width: 26),
        for (var i = 0; i < widget.cols.length; i++) ...[head(i), const SizedBox(width: 6)],
        const SizedBox(width: 44),
      ]),
      for (var r = 0; r < _c.length; r++)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            SizedBox(
                width: 26,
                child: Text('${r + 1}',
                    style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600))),
            for (var i = 0; i < widget.cols.length; i++) ...[
              Expanded(
                child: TextField(
                  controller: _c[r][i],
                  enabled: widget.enabled,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,eE\-]'))],
                  textInputAction: TextInputAction.next,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: widget.cols[i].optional ? '–' : null,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
                  ),
                  onChanged: (_) => _emit(),
                ),
              ),
              const SizedBox(width: 6),
            ],
            SizedBox(
              width: 44,
              child: IconButton(
                tooltip: t('Satırı sil', 'Delete row'),
                onPressed: widget.enabled && _c.length > widget.minRows ? () => _remove(r) : null,
                icon: const Icon(Icons.close, size: 20),
              ),
            ),
          ]),
        ),
      Wrap(spacing: 8, runSpacing: 4, children: [
        TextButton.icon(
          onPressed: widget.enabled ? _add : null,
          icon: const Icon(Icons.add),
          label: Text(t('Satır ekle', 'Add row')),
        ),
        TextButton.icon(
          onPressed: widget.enabled ? _paste : null,
          icon: const Icon(Icons.content_paste),
          label: Text(t('Tablodan yapıştır', 'Paste table')),
        ),
      ]),
    ]);
  }
}

/// Birimsiz sayı alanı (üs, adet, para birimi başına tarife…).
class NumField extends StatefulWidget {
  const NumField({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    this.suffix,
    this.helper,
    this.min,
    this.max,
    this.enabled = true,
    this.digits = 3,
  });

  final double? value;
  final ValueChanged<double?> onChanged;
  final String label;
  final String? suffix, helper;
  final double? min, max;
  final bool enabled;
  final int digits;

  @override
  State<NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<NumField> {
  final _c = TextEditingController();
  double? _last;
  String? _err;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_init) {
      _init = true;
      _set();
    }
  }

  void _set() {
    _last = widget.value;
    _c.text = widget.value == null ? '' : T.of(context).trim(widget.value!, widget.digits);
  }

  @override
  void didUpdateWidget(NumField old) {
    super.didUpdateWidget(old);
    final v = widget.value;
    if (v != _last && !(v == null && _err != null)) _set();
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
      keyboardType: TextInputType.numberWithOptions(decimal: true, signed: (widget.min ?? -1) < 0),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,eE\-]'))],
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: widget.label,
        suffixText: widget.suffix,
        helperText: _err == null ? widget.helper : null,
        helperMaxLines: 2,
        errorText: _err,
      ),
      onChanged: (s) {
        final v = parseNum(s);
        String? e;
        if (s.trim().isNotEmpty && v == null) e = t('Geçerli bir sayı girin', 'Enter a valid number');
        if (v != null && widget.min != null && v < widget.min!) {
          e = t('En az ${t.trim(widget.min!)}', 'At least ${t.trim(widget.min!)}');
        }
        if (v != null && widget.max != null && v > widget.max!) {
          e = t('En çok ${t.trim(widget.max!)}', 'At most ${t.trim(widget.max!)}');
        }
        setState(() => _err = e);
        _last = e == null ? v : null;
        widget.onChanged(e == null ? v : null);
      },
    );
  }
}

/// Uyarı satırları (önem: true hata, false uyarı, null bilgi).
class NoticeList extends StatelessWidget {
  const NoticeList(this.items, {super.key});
  final List<(String, bool?)> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final it in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: (it.$2 == true
                        ? cs.error
                        : it.$2 == false
                            ? warningColor(cs)
                            : cs.secondary)
                    .withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(
                    it.$2 == true
                        ? Icons.error_outline
                        : it.$2 == false
                            ? Icons.warning_amber_rounded
                            : Icons.info_outline,
                    size: 20,
                    color: it.$2 == true
                        ? cs.error
                        : it.$2 == false
                            ? warningColor(cs)
                            : cs.secondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(it.$1, style: const TextStyle(height: 1.35))),
                ]),
              ),
            ),
          ),
      ],
    );
  }
}

/// Başlıklı kart.
class PCard extends StatelessWidget {
  const PCard({super.key, this.title, required this.children, this.trailing});
  final String? title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(children: [
                  Expanded(
                    child: Text(title!,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: cs.onSurface)),
                  ),
                  ?trailing,
                ]),
              ),
            ...children,
          ]),
        ),
      ),
    );
  }
}

/// Alanlar arası standart boşluk.
const gap12 = SizedBox(height: 12);

/// İki sütunlu (yeterli genişlikte) alan düzeni.
class FieldRow extends StatelessWidget {
  const FieldRow(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < 420 || children.length < 2) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) gap12, children[i]],
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: children[i]),
          ],
        ]);
      });
}

/// Sonuç kutuları ızgarası.
class ResultGrid extends StatelessWidget {
  const ResultGrid(this.children, {super.key, this.minTile = 150});
  final List<Widget> children;
  final double minTile;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final n = (c.maxWidth / minTile).floor().clamp(1, 4);
        final w = (c.maxWidth - (n - 1) * 8) / n;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final ch in children) SizedBox(width: w, child: ch),
        ]);
      });
}
