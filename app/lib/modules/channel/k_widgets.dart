import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/common.dart';
import '../../ui/unit_field.dart';

/// Kanal ve tank sayfalarının ortak küçük bileşenleri.

/// Boyutsuz sayı girişi (şev z, Cd, n, açı gibi). Geçersizde `onChanged(null)`.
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
    this.minExclusive = false,
    this.enabled = true,
    this.digits = 4,
  });

  final double? value;
  final ValueChanged<double?> onChanged;
  final String label;
  final String? suffix, helper;
  final double? min, max;
  final bool minExclusive, enabled;
  final int digits;

  @override
  State<NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<NumField> {
  final _c = TextEditingController();
  String? _err;
  double? _last;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_init) {
      _init = true;
      _set(widget.value);
    }
  }

  void _set(double? v) {
    _last = v;
    _c.text = v == null || !v.isFinite ? '' : T.of(context).trim(v, widget.digits);
    _err = null;
  }

  @override
  void didUpdateWidget(NumField old) {
    super.didUpdateWidget(old);
    final v = widget.value;
    if ((v == null) != (_last == null) || (v != null && _last != null && (v - _last!).abs() > 1e-12)) {
      if (!(v == null && _err != null)) _set(v);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _on(String s) {
    final t = T.of(context);
    if (s.trim().isEmpty) {
      setState(() => _err = null);
      _last = null;
      widget.onChanged(null);
      return;
    }
    final v = parseNum(s);
    String? err;
    if (v == null || !v.isFinite) {
      err = t('Geçerli bir sayı girin', 'Enter a valid number');
    } else if (widget.min != null &&
        (widget.minExclusive ? v <= widget.min! : v < widget.min!)) {
      final lim = t.trim(widget.min!, widget.digits);
      err = widget.minExclusive
          ? t('$lim değerinden büyük olmalı', 'Must be greater than $lim')
          : t('En az $lim', 'At least $lim');
    } else if (widget.max != null && v > widget.max!) {
      err = t('En çok ${t.trim(widget.max!, widget.digits)}',
          'At most ${t.trim(widget.max!, widget.digits)}');
    }
    setState(() => _err = err);
    _last = err == null ? v : null;
    widget.onChanged(err == null ? v : null);
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        enabled: widget.enabled,
        onChanged: _on,
        textInputAction: TextInputAction.next,
        keyboardType: TextInputType.numberWithOptions(
            decimal: true, signed: widget.min == null || widget.min! < 0),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-+eE ]'))],
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          labelText: widget.label,
          suffixText: widget.suffix,
          helperText: _err == null ? widget.helper : null,
          helperMaxLines: 2,
          errorText: _err,
          errorMaxLines: 2,
        ),
      );
}

/// Sabit sütunlu ızgara: telefon 2, geniş 3 sütun.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children, this.minTile = 160});
  final List<Widget> children;
  final double minTile;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final cols = math.max(1, math.min(4, (c.maxWidth / minTile).floor()));
        const gap = 8.0;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final ch in children) SizedBox(width: w, child: ch),
        ]);
      });
}

/// Başlıklı içerik kartı.
class KCard extends StatelessWidget {
  const KCard({super.key, this.title, required this.child, this.trailing, this.padding});
  final String? title;
  final Widget child;
  final Widget? trailing;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: padding ?? const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                  child: Text(title!,
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700, color: cs.onSurface)),
                ),
                ?trailing,
              ]),
            ),
          child,
        ]),
      ),
    );
  }
}

/// Uyarı / bilgi satırı (tam kenarlıklı, tonlu zemin).
class NoteBox extends StatelessWidget {
  const NoteBox(this.text, {super.key, this.level = ResultLevel.warning, this.icon});
  final String text;
  final ResultLevel level;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = switch (level) {
      ResultLevel.error => cs.error,
      ResultLevel.warning => warningColor(cs),
      ResultLevel.good => cs.tertiary,
      ResultLevel.normal => cs.onSurfaceVariant,
    };
    final ic = icon ??
        switch (level) {
          ResultLevel.error => Icons.error_outline,
          ResultLevel.warning => Icons.warning_amber_rounded,
          ResultLevel.good => Icons.check_circle_outline,
          ResultLevel.normal => Icons.info_outline,
        };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.withValues(alpha: 0.45)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(ic, size: 20, color: c),
        const SizedBox(width: 10),
        Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    color: level == ResultLevel.normal ? cs.onSurfaceVariant : cs.onSurface))),
      ]),
    );
  }
}

/// Seçenek satırı (tek seçim, yatay sarılır). [icons] isteğe bağlı çizim simgeleri.
class ChoiceRow<V> extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.icon,
    this.enabled = true,
  });

  final List<V> values;
  final V selected;
  final String Function(V) label;
  final Widget Function(V, bool selected)? icon;
  final ValueChanged<V> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final v in values)
          ChoiceChip(
            label: Text(label(v)),
            avatar: icon?.call(v, v == selected),
            selected: v == selected,
            onSelected: enabled ? (_) => onSelected(v) : null,
          ),
      ]);
}

/// Süreyi okunur biçimde yazar: `2 dk 01 s`, `1 sa 05 dk`, `3 gün 4 sa`.
String fmtDuration(T t, double? seconds) {
  if (seconds == null || !seconds.isFinite || seconds < 0) return '–';
  final s = seconds.round();
  if (s < 60) return t('$s s', '$s s');
  final m = s ~/ 60, ss = s % 60;
  if (m < 60) return t('$m dk ${ss.toString().padLeft(2, '0')} s', '$m min ${ss.toString().padLeft(2, '0')} s');
  final h = m ~/ 60, mm = m % 60;
  if (h < 48) return t('$h sa ${mm.toString().padLeft(2, '0')} dk', '$h h ${mm.toString().padLeft(2, '0')} min');
  final d = h ~/ 24, hh = h % 24;
  return t('$d gün $hh sa', '$d d $hh h');
}
