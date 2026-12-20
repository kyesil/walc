import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/pressure_ref.dart';
import '../core/settings.dart';
import '../core/units.dart';
import 'common.dart';
import 'export.dart';

/// Bağlamdaki ayarlar (StoreScope yoksa varsayılanlar). Ayar değişince yeniden çizim için bağımlılık kurar.
AppSettings settingsOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<StoreScope>()?.notifier?.settings ??
    AppSettings();

/// Sayı biçimi: [digits] ondalık; çok küçük değerlerde en az 3 anlamlı basamak,
/// 1e-9 altı / 1e12 üstü bilimsel gösterim. NaN/sonsuz → '–'.
String fmtNum(T t, double v, int digits) {
  if (v.isNaN || v.isInfinite) return '–';
  if (v == 0) return t.n(0, digits);
  final a = v.abs();
  if (a < 1e-9 || a >= 1e12) {
    final s = v.toStringAsExponential(math.max(1, math.min(digits, 4)));
    return t.isTr ? s.replaceAll('.', ',') : s;
  }
  final mag = (math.log(a) / math.ln10).floor(); // 10^mag ≤ a
  final need = mag < 0 ? (-mag + 2) : 0; // en az 3 anlamlı basamak
  return t.n(v, math.min(10, math.max(digits, need)));
}

/// Düzenleme metni: gruplama yok, gereksiz sıfır yok.
String _editText(T t, double v, int digits) {
  if (v.isNaN || v.isInfinite) return '';
  if (v == 0) return '0';
  final a = v.abs();
  if (a < 1e-9 || a >= 1e15) return v.toStringAsExponential(4);
  final mag = (math.log(a) / math.ln10).floor();
  final need = mag < 0 ? (-mag + 3) : 0;
  return t.trim(v, math.min(12, math.max(digits + 2, need)));
}

/// SI değerini ayarlara göre (veya verilen [unit] ile) biçimler: `12,5 m³/h`.
/// [pressureRef] true ve büyüklük `pressure` ise [si] **mutlak Pa** kabul edilir, ayardaki
/// referansa (gösterge/mutlak) çevrilip birime `(g)`/`(a)` eki konur (bkz. `pressure_ref.dart`).
String fmtQ(BuildContext context, String quantity, double si,
    {String? unit, int? digits, bool withUnit = true, bool pressureRef = false}) {
  final t = T.of(context);
  final s = settingsOf(context);
  return fmtSi(t, s, quantity, si,
      unit: unit, digits: digits, withUnit: withUnit, pressureRef: pressureRef);
}

/// [fmtQ]'nun bağlamsız hâli (PDF/CSV üretiminde kullanılır).
String fmtSi(T t, AppSettings s, String quantity, double si,
    {String? unit, int? digits, bool withUnit = true, bool pressureRef = false}) {
  final q = quantities[quantity];
  if (q == null) return fmtNum(t, si, digits ?? 2);
  final u = q.find(unit ?? '') ?? q.unit(s.unitFor(quantity));
  final ref = pressureRef && quantity == 'pressure';
  final txt = fmtNum(t, u.fromSi(ref ? toDisplayPa(si, s) : si), digits ?? s.digitsFor(quantity));
  if (!withUnit) return txt;
  return '$txt ${ref ? pressureUnitLabel(u.symbol, s) : u.symbol}';
}

/// Birim seçici alt sayfası. Seçilen birim kimliğini döndürür (vazgeçilirse null).
/// [units] verilirse yalnız bu kimlikler listelenir.
Future<String?> showUnitPicker(BuildContext context, String quantity, String current,
    {List<String>? units}) {
  final q = _quantityOf(quantity);
  final t = T.of(context);
  final list = [
    for (final u in q.units)
      if (units == null || units.contains(u.id)) u
  ];
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(children: [
                Expanded(
                    child: Text(q.name(t.isTr),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
              ]),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final u in list)
                  ListTile(
                    minTileHeight: 52,
                    selected: u.id == current,
                    selectedTileColor: cs.secondaryContainer.withValues(alpha: 0.5),
                    title: Text(u.symbol,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    subtitle: u.name(t.isTr) == u.symbol ? null : Text(u.name(t.isTr)),
                    trailing: u.id == current ? Icon(Icons.check, color: cs.secondary) : null,
                    onTap: () => Navigator.pop(ctx, u.id),
                  ),
              ]),
            ),
          ]),
        ),
      );
    },
  );
}

// `quantity` adı UnitField alanıyla çakıştığı için kısa yardımcı.
Quantity _quantityOf(String id) => quantity(id);

/// Birimli sayı girişi: SI girer, SI çıkar. Birim değişince gösterilen sayı dönüşür,
/// saklanan SI değeri değişmez. Boş/geçersiz/aralık dışı girişte `onChanged(null)` çağrılır
/// ve alan altında açıklama gösterilir. [min]/[max] SI biriminde.
/// [pressureRef] true ve büyüklük `pressure` ise [si]/[onChanged] **mutlak Pa** taşır; alan
/// ayardaki referansta (gösterge/mutlak, `AppSettings.gaugePressure`, `atmPa`) gösterir ve
/// birime `(g)`/`(a)` eki koyar. [min]/[max] de mutlak Pa'dır. Varsayılan false: davranış aynen.
class UnitField extends StatefulWidget {
  const UnitField({
    super.key,
    required this.quantity,
    required this.si,
    required this.onChanged,
    this.label,
    this.unit,
    this.onUnitChanged,
    this.enabled = true,
    this.helper,
    this.min,
    this.max,
    this.autofocus = false,
    this.units,
    this.digits,
    this.minExclusive = false,
    this.textInputAction,
    this.pressureRef = false,
  });

  final String quantity;
  final double? si;
  final ValueChanged<double?> onChanged;
  final String? label;

  /// Alan birimi (modül yükünde saklanıyorsa). null → ayarlardaki varsayılan.
  final String? unit;

  /// Birim değişince çağrılır (modül yükünde saklamak için). Verilmese de alan yerel olarak birim değiştirir.
  final ValueChanged<String>? onUnitChanged;
  final bool enabled;
  final String? helper;
  final double? min, max;
  final bool autofocus;

  /// Birim seçicide gösterilecek birim kimlikleri (null = hepsi).
  final List<String>? units;

  /// Düzenleme metninde ondalık (null = ayarlar).
  final int? digits;

  /// true: değer [min]'den büyük olmalı (ör. çap > 0).
  final bool minExclusive;
  final TextInputAction? textInputAction;

  /// Basınç referansını uygula (yalnız `pressure` büyüklüğünde etkili; bkz. sınıf açıklaması).
  final bool pressureRef;

  @override
  State<UnitField> createState() => _UnitFieldState();
}

class _UnitFieldState extends State<UnitField> {
  late final TextEditingController _c = TextEditingController();
  String? _localUnit;
  double? _lastSi;
  String? _error;
  String? _renderedUnit;
  String? _renderedRef;

  Quantity get _q => _quantityOf(widget.quantity);

  bool get _ref => widget.pressureRef && widget.quantity == 'pressure';

  /// Saklanan SI → gösterilen SI (basınç referansı uygulanır).
  double _shown(double si, AppSettings s) => _ref ? toDisplayPa(si, s) : si;

  /// Gösterilen SI → saklanan SI.
  double _stored(double si, AppSettings s) => _ref ? toAbsPa(si, s) : si;

  String _refKey(AppSettings s) => _ref ? '${s.gaugePressure}_${s.atmPa}' : '';

  String _symbol(UnitDef u, AppSettings s) => _ref ? pressureUnitLabel(u.symbol, s) : u.symbol;

  String _unitId(AppSettings s) =>
      _localUnit ?? _q.find(widget.unit ?? '')?.id ?? s.unitFor(widget.quantity);

  int _digits(AppSettings s) => widget.digits ?? s.digitsFor(widget.quantity);

  void _render(T t, AppSettings s) {
    final si = widget.si;
    _lastSi = si;
    _renderedUnit = _unitId(s);
    _renderedRef = _refKey(s);
    _c.text = si == null ? '' : _editText(t, _q.unit(_renderedUnit!).fromSi(_shown(si, s)), _digits(s));
    _error = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // ilk çizim veya ayarlarda birim değişti (ör. metrik → imperial)
    final st = settingsOf(context);
    if (_renderedUnit == null || _renderedUnit != _unitId(st) || _renderedRef != _refKey(st)) {
      _render(T.of(context), st);
    }
  }

  @override
  void didUpdateWidget(UnitField old) {
    super.didUpdateWidget(old);
    final si = widget.si;
    final changed = (si == null) != (_lastSi == null) ||
        (si != null && _lastSi != null && (si - _lastSi!).abs() > 1e-12 * math.max(1, si.abs()));
    if (old.unit != widget.unit || old.quantity != widget.quantity) _localUnit = null;
    if (changed ||
        old.unit != widget.unit ||
        old.quantity != widget.quantity ||
        old.pressureRef != widget.pressureRef) {
      // dışarıdan gelen değişiklik (kullanıcının yazdığı değer değilse)
      if (!(si == null && _error != null)) _render(T.of(context), settingsOf(context));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _onText(String s) {
    final t = T.of(context);
    final st = settingsOf(context);
    final u = _q.unit(_unitId(st));
    // boş veya yazılmakta olan işaret: hata gösterme, değer yok
    if (s.trim().isEmpty || const ['-', '+', '.', ','].contains(s.trim())) {
      setState(() => _error = null);
      _lastSi = null;
      widget.onChanged(null);
      return;
    }
    final v = parseNum(s);
    if (v == null || v.isNaN || v.isInfinite) {
      setState(() => _error = t('Geçerli bir sayı girin', 'Enter a valid number'));
      _lastSi = null;
      widget.onChanged(null);
      return;
    }
    final si = _stored(u.toSi(v), st);
    final sym = _symbol(u, st);
    String? err;
    final min = widget.min, max = widget.max;
    if (min != null && (widget.minExclusive ? si <= min : si < min)) {
      final lim = fmtNum(t, u.fromSi(_shown(min, st)), _digits(st));
      err = widget.minExclusive
          ? t('$lim $sym değerinden büyük olmalı', 'Must be greater than $lim $sym')
          : t('En az $lim $sym', 'At least $lim $sym');
    } else if (max != null && si > max) {
      final lim = fmtNum(t, u.fromSi(_shown(max, st)), _digits(st));
      err = t('En çok $lim $sym', 'At most $lim $sym');
    }
    setState(() => _error = err);
    _lastSi = err == null ? si : null;
    widget.onChanged(err == null ? si : null);
  }

  Future<void> _pickUnit() async {
    final st = settingsOf(context);
    final cur = _unitId(st);
    final id = await showUnitPicker(context, widget.quantity, cur, units: widget.units);
    if (id == null || id == cur || !mounted) return;
    // gösterilen sayıyı yeni birime çevir; SI değişmez
    final t = T.of(context);
    final txtSi = _error == null ? (parseNum(_c.text) == null ? null : _q.unit(cur).toSi(parseNum(_c.text)!)) : null;
    setState(() {
      _localUnit = id;
      _renderedUnit = id;
      if (txtSi != null) {
        _c.text = _editText(t, _q.unit(id).fromSi(txtSi), _digits(st));
      }
    });
    widget.onUnitChanged?.call(id);
  }

  @override
  Widget build(BuildContext context) {
    final st = settingsOf(context);
    final t = T.of(context);
    final u = _q.unit(_unitId(st));
    final sym = _symbol(u, st);
    final signed = widget.min == null || widget.min! < 0 || (_ref && st.gaugePressure);
    return TextField(
      controller: _c,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      textInputAction: widget.textInputAction ?? TextInputAction.next,
      keyboardType: TextInputType.numberWithOptions(decimal: true, signed: signed),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-+eE ]'))],
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      onChanged: _onText,
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: _error == null ? widget.helper : null,
        errorText: _error,
        errorMaxLines: 2,
        helperMaxLines: 2,
        contentPadding: const EdgeInsets.fromLTRB(16, 15, 4, 15),
        suffixIcon: Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Semantics(
            button: true,
            enabled: widget.enabled,
            excludeSemantics: true,
            label: t('Birim: $sym. Değiştir', 'Unit: $sym. Change'),
            onTap: widget.enabled ? _pickUnit : null,
            child: TextButton(
              onPressed: widget.enabled ? _pickUnit : null,
              style: TextButton.styleFrom(
                minimumSize: const Size(56, 48),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(sym),
                const Icon(Icons.arrow_drop_down, size: 20),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sonuç önemi (renk).
enum ResultLevel { normal, good, warning, error }

/// Uyarı rengi (tema bağımsız turuncu).
Color warningColor(ColorScheme cs) =>
    cs.brightness == Brightness.dark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);

/// Sonuç kutusu: etiket, büyük değer, birim. Birime dokununca birim seçilir (AG-160, TB-071);
/// değere uzun basınca kopyalanır. [quantity] '' ise boyutsuz sayı ([unitText] isteğe bağlı).
/// [pressureRef] true ve büyüklük `pressure` ise [si] mutlak Pa'dır; ayardaki referansta
/// gösterilir ve birime `(g)`/`(a)` eki konur. Varsayılan false: davranış aynen.
class ResultTile extends StatefulWidget {
  const ResultTile({
    super.key,
    required this.label,
    required this.quantity,
    required this.si,
    this.unit,
    this.onUnitChanged,
    this.digits,
    this.level = ResultLevel.normal,
    this.helper,
    this.unitText,
    this.emphasis = false,
    this.pressureRef = false,
  });

  final String label;
  final String quantity;
  final double? si;
  final String? unit;
  final ValueChanged<String>? onUnitChanged;
  final int? digits;
  final ResultLevel level;

  /// Değerin altında küçük açıklama / uyarı metni.
  final String? helper;

  /// Boyutsuz sonuçlarda gösterilecek birim metni.
  final String? unitText;

  /// Ana sonuç (daha büyük yazı).
  final bool emphasis;

  /// Basınç referansını uygula (yalnız `pressure` büyüklüğünde etkili).
  final bool pressureRef;

  @override
  State<ResultTile> createState() => _ResultTileState();
}

class _ResultTileState extends State<ResultTile> {
  String? _localUnit;

  @override
  void didUpdateWidget(ResultTile old) {
    super.didUpdateWidget(old);
    // dışarıdan gelen birim değişince (mod geçişi, başka proje) yerel seçim düşer
    if (old.unit != widget.unit || old.quantity != widget.quantity) _localUnit = null;
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final st = settingsOf(context);
    final q = quantities[widget.quantity];
    final unitId = q == null
        ? null
        : (_localUnit ?? q.find(widget.unit ?? '')?.id ?? st.unitFor(widget.quantity));
    final u = unitId == null ? null : q!.unit(unitId);
    final si = widget.si;
    final valid = si != null && !si.isNaN && !si.isInfinite;
    final digits = widget.digits ?? (q == null ? 3 : st.digitsFor(widget.quantity));
    final ref = widget.pressureRef && widget.quantity == 'pressure';
    final shown = !valid ? 0.0 : (ref ? toDisplayPa(si, st) : si);
    final text = !valid ? '–' : fmtNum(t, u == null ? shown : u.fromSi(shown), digits);
    final sym = u == null ? null : (ref ? pressureUnitLabel(u.symbol, st) : u.symbol);
    final unitLabel = sym ?? widget.unitText ?? '';
    final color = switch (widget.level) {
      ResultLevel.good => cs.tertiary,
      ResultLevel.warning => warningColor(cs),
      ResultLevel.error => cs.error,
      ResultLevel.normal => cs.onSurface,
    };
    final scale = st.resultScale;
    final size = (widget.emphasis ? 30.0 : 22.0) * scale;

    Future<void> pick() async {
      final id = await showUnitPicker(context, widget.quantity, unitId!);
      if (id == null || !mounted) return;
      setState(() => _localUnit = id);
      widget.onUnitChanged?.call(id);
    }

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onLongPress: valid ? () => copyText(context, '${widget.label}: $text $unitLabel'.trim()) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13 * math.min(scale, 1.3), color: cs.onSurfaceVariant)),
            const SizedBox(height: 2),
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(text,
                      semanticsLabel: '${widget.label}: $text $unitLabel',
                      style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: color)),
                ),
              ),
              const SizedBox(width: 4),
              if (u != null)
                Semantics(
                  button: true,
                  excludeSemantics: true,
                  label: t('Birim: $sym. Değiştir', 'Unit: $sym. Change'),
                  onTap: pick,
                  child: TextButton(
                    onPressed: pick,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      foregroundColor: cs.onSurfaceVariant,
                      textStyle: TextStyle(fontSize: 15 * math.min(scale, 1.3), fontWeight: FontWeight.w600),
                    ),
                    child: Text(sym!),
                  ),
                )
              else if (unitLabel.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                  child: Text(unitLabel,
                      style: TextStyle(fontSize: 15 * math.min(scale, 1.3), color: cs.onSurfaceVariant)),
                ),
            ]),
            if (widget.helper != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(widget.helper!,
                    style: TextStyle(
                        fontSize: 12.5,
                        color: widget.level == ResultLevel.normal ? cs.onSurfaceVariant : color)),
              ),
          ]),
        ),
      ),
    );
  }
}
