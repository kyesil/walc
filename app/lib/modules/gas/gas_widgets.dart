// Lane G — widgets shared by the gas line page and the gas properties tool:
// gas picker sheet (with "My gases" and custom gas entry), option sheets, section header, message box,
// and the equation-comparison bar chart (CustomPainter).
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../data/db/user_db.dart';
import '../../ui/common.dart';
import '../../ui/db_pickers.dart' show showDbSheet;
import '../../ui/unit_field.dart';
import 'gas_core.dart';
import 'gas_mix.dart';
import 'gas_state.dart' show mixMethodText, mixText;
import 'gas_user.dart';

// ---------------------------------------------------------------------------------------------
// Gas picker
// ---------------------------------------------------------------------------------------------

/// Result of [showGasPicker]: a built-in gas id, or 'custom' with the gas in [custom] (its id is the
/// "My gases" id; '' = not saved, used in this project only).
typedef GasChoice = ({String id, UserGas? custom});

/// Bottom sheet (phone) / dialog (≥700 px) listing "My gases" (user-level, shared by every project, with
/// edit and delete), the built-in gases with search, and a custom gas form.
/// [alwaysSave]: a newly defined gas is always stored in "My gases" (no switch).
Future<GasChoice?> showGasPicker(BuildContext context,
    {String? currentId,
    String? currentUid,
    UserGas? custom,
    bool allowCustom = true,
    bool alwaysSave = false}) {
  return showDbSheet<GasChoice>(
      context: context,
      builder: (ctx) => _GasPickerBody(
          currentId: currentId,
          currentUid: currentUid,
          custom: custom,
          allowCustom: allowCustom,
          alwaysSave: alwaysSave));
}

class _GasPickerBody extends StatefulWidget {
  const _GasPickerBody(
      {this.currentId, this.currentUid, this.custom, required this.allowCustom, required this.alwaysSave});
  final String? currentId;
  final String? currentUid;
  final UserGas? custom;
  final bool allowCustom;
  final bool alwaysSave;

  @override
  State<_GasPickerBody> createState() => _GasPickerBodyState();
}

String _fold(String s) => s
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('İ', 'i')
    .replaceAll('ş', 's')
    .replaceAll('ğ', 'g')
    .replaceAll('ü', 'u')
    .replaceAll('ö', 'o')
    .replaceAll('ç', 'c');

/// One-line description of a user gas (M, G, μ, k).
String userGasDetail(BuildContext context, UserGas g) {
  final t = T.of(context);
  return 'M ${t.n(g.molarMass * 1000, 2)} g/mol · G ${t.n(g.sg, 3)} · μ ${fmtQ(context, 'dynvisc', g.viscosity)}'
      '${g.k == null ? '' : ' · k ${t.n(g.k!, 3)}'}'
      '${g.hasCritical ? ' · Tc ${fmtQ(context, 'temperature', g.tcK!)}' : t(' · kritik veri yok', ' · no critical data')}';
}

class _GasPickerBodyState extends State<_GasPickerBody> {
  final _q = TextEditingController();

  /// null = list; otherwise the form, editing [_editing] (null = new gas).
  bool _form = false;
  UserGas? _editing;
  final _db = UserDb.instance;

  @override
  void initState() {
    super.initState();
    // an unsaved per-project custom gas opens its form directly (as before)
    _form = widget.currentId == 'custom' && widget.currentUid == null && widget.allowCustom;
    _db.addListener(_changed);
    _db.load().then((_) => _changed());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _db.removeListener(_changed);
    _q.dispose();
    super.dispose();
  }

  Future<void> _delete(UserGas g) async {
    final t = T.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('Gaz silinsin mi?', 'Delete gas?')),
        content: Text(t(
            '“${g.name}” Gazlarım listesinden silinecek. Bu gazı kullanan projeler kendi kopyalarını korur.',
            '“${g.name}” will be removed from My gases. Projects that use it keep their own copy.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('Vazgeç', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('Sil', 'Delete'))),
        ],
      ),
    );
    if (ok == true) await deleteUserGas(_db, g.id);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    if (_form) {
      final e = _editing;
      return _CustomGasForm(
        key: ValueKey('gas-form-${e?.id ?? 'new'}'),
        initial: e ?? widget.custom,
        editing: e,
        alwaysSave: widget.alwaysSave,
        nextName: t('Özel gaz ${userGasesOf(_db).length + 1}', 'Custom gas ${userGasesOf(_db).length + 1}'),
        onBack: () => setState(() {
          _form = false;
          _editing = null;
        }),
      );
    }
    final q = _fold(_q.text.trim());
    bool hit(GasRecord g) =>
        q.isEmpty ||
        _fold(g.tr).contains(q) ||
        _fold(g.en).contains(q) ||
        _fold(g.formula).contains(q) ||
        _fold(g.id).contains(q);
    final mine = [
      for (final g in userGasesOf(_db))
        if (q.isEmpty || _fold(g.name).contains(q)) g
    ];
    final natural = [for (final g in gasTable) if (g.naturalGas && hit(g)) g];
    final pure = [for (final g in gasTable) if (!g.naturalGas && hit(g)) g]
      ..sort((a, b) => a.name(t.isTr).compareTo(b.name(t.isTr)));

    Widget tile(GasRecord g) {
      final sel = g.id == widget.currentId;
      return ListTile(
        minTileHeight: 56,
        selected: sel,
        title: Text(g.name(t.isTr), style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(g.naturalGas
            ? 'G = ${t.n(g.sg ?? g.molarMass / mAir, 2)}'
            : '${g.formula} · M = ${t.n(g.molarMass * 1000, 2)} g/mol'),
        trailing: sel ? Icon(Icons.check, color: cs.primary) : null,
        onTap: () => Navigator.pop<GasChoice>(context, (id: g.id, custom: null)),
      );
    }

    Widget mineTile(UserGas g) {
      final sel = widget.currentId == 'custom' && widget.currentUid == g.id;
      final label = g.name.isEmpty ? t('Özel gaz', 'Custom gas') : g.name;
      return ListTile(
        key: ValueKey('user-gas-${g.id}'),
        minTileHeight: 56,
        selected: sel,
        contentPadding: const EdgeInsets.only(left: 16, right: 4),
        leading: Icon(sel ? Icons.check_circle : Icons.person_outline, color: sel ? cs.primary : null),
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(userGasDetail(context, g)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: t('Düzenle: $label', 'Edit: $label'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => setState(() {
              _editing = g;
              _form = true;
            }),
          ),
          IconButton(
            tooltip: t('Sil: $label', 'Delete: $label'),
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(g),
          ),
        ]),
        onTap: () => Navigator.pop<GasChoice>(context, (id: 'custom', custom: g)),
      );
    }

    Widget header(String s, {String? hint}) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(
              header: true,
              child: Text(s,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
            ),
            if (hint != null)
              Text(hint, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          ]),
        );

    return Column(children: [
      _SheetTitle(title: t('Gaz seç', 'Choose gas')),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: TextField(
          controller: _q,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: t('Ad veya formül ara', 'Search name or formula'),
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      Expanded(
        child: ListView(children: [
          if (widget.allowCustom)
            ListTile(
              minTileHeight: 56,
              leading: Icon(Icons.add_circle_outline, color: cs.primary),
              title: Text(t('Özel gaz tanımla', 'Define a custom gas'),
                  style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary)),
              subtitle: Text(t('Karışımdan (mol %) ya da molar kütle, viskozite, k ve kritik veriyle',
                  'From a mixture (mole %) or by molar mass, viscosity, k and critical data')),
              selected: widget.currentId == 'custom' && widget.currentUid == null,
              onTap: () => setState(() {
                _editing = null;
                _form = true;
              }),
            ),
          if (mine.isNotEmpty)
            header(t('Gazlarım', 'My gases'),
                hint: t('Tüm projelerde ve gaz özellikleri aracında görünür', 'Available in every project and in the gas properties tool')),
          for (final g in mine) mineTile(g),
          if (natural.isNotEmpty) header(t('Doğal gaz', 'Natural gas')),
          for (final g in natural) tile(g),
          if (pure.isNotEmpty) header(t('Saf gazlar ve hava', 'Pure gases and air')),
          for (final g in pure) tile(g),
          if (natural.isEmpty && pure.isEmpty && mine.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(t('Eşleşen gaz yok. Özel gaz tanımlayabilirsiniz.',
                  'No matching gas. You can define a custom gas.'),
                  textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
            ),
          const SizedBox(height: 16),
        ]),
      ),
    ]);
  }
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle({required this.title, this.onBack});
  final String title;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Row(children: [
        if (onBack != null)
          IconButton(
              tooltip: t('Geri', 'Back'), onPressed: onBack, icon: const Icon(Icons.arrow_back))
        else
          const SizedBox(width: 8),
        Expanded(
            child: Text(title,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
        IconButton(
            tooltip: t('Kapat', 'Close'),
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close)),
      ]),
    );
  }
}

class _CustomGasForm extends StatefulWidget {
  const _CustomGasForm(
      {super.key,
      this.initial,
      this.editing,
      required this.alwaysSave,
      required this.nextName,
      required this.onBack});
  final UserGas? initial;

  /// The "My gases" entry being edited (null = a new gas).
  final UserGas? editing;
  final bool alwaysSave;

  /// Name used when a gas is saved without one.
  final String nextName;
  final VoidCallback onBack;

  @override
  State<_CustomGasForm> createState() => _CustomGasFormState();
}

class _CustomGasFormState extends State<_CustomGasForm> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _m = TextEditingController();
  late final _sg = TextEditingController();
  late final _k = TextEditingController();
  late final _omega = TextEditingController();
  late final _suth = TextEditingController();
  double? _mu, _tc, _pc, _muT;

  /// Composition the values came from; [_mixEdited]: a value was changed by hand afterwards (the
  /// composition then only seeds the builder and is not stored with the gas).
  List<MixPart>? _mix;
  bool _mixEdited = false;
  bool _init = false;
  bool _save = true;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final g = widget.initial ?? const UserGas(name: '', molarMass: 0.6 * mAir, viscosity: 1.1e-5, k: 1.3);
    _mix = g.mix;
    _fill(g);
  }

  /// Writes the gas's values into the fields.
  void _fill(UserGas g) {
    final t = T.of(context);
    String opt(double? v, int digits) => v == null ? '' : t.trim(v, digits);
    _m.text = t.trim(g.molarMass * 1000, 4);
    _sg.text = t.trim(g.sg, 4);
    _k.text = opt(g.k, 4);
    _omega.text = opt(g.omega, 4);
    _suth.text = opt(g.sutherlandK, 2);
    _mu = g.viscosity;
    _tc = g.tcK;
    _pc = g.pcPa;
    _muT = g.muRefK;
  }

  @override
  void dispose() {
    _name.dispose();
    _m.dispose();
    _sg.dispose();
    _k.dispose();
    _omega.dispose();
    _suth.dispose();
    super.dispose();
  }

  double? get _mVal {
    final v = parseNum(_m.text);
    return v == null || v <= 0 ? null : v / 1000;
  }

  /// Optional number: null when empty, NaN when not a number or [ok] rejects it.
  static double? _opt(TextEditingController c, bool Function(double) ok) {
    if (c.text.trim().isEmpty) return null;
    final v = parseNum(c.text);
    return v == null || !v.isFinite || !ok(v) ? double.nan : v;
  }

  double? get _kVal => _opt(_k, (v) => v > 1);
  double? get _omegaVal => _opt(_omega, (v) => v > -1 && v < 2);
  double? get _suthVal => _opt(_suth, (v) => v >= 0);

  bool get _editing => widget.editing != null;
  bool get _saving => _editing || widget.alwaysSave || _save;

  /// A property was changed by hand.
  void _edited([VoidCallback? f]) => setState(() {
        f?.call();
        _mixEdited = true;
      });

  Future<void> _fromMixture() async {
    final mix = await showGasMixer(context, initial: _mix);
    if (mix == null || !mounted) return;
    setState(() {
      _mix = mix.parts;
      _mixEdited = false;
      _fill(UserGas(
        name: '',
        molarMass: mix.molarMass,
        viscosity: mix.viscosity,
        k: mix.k,
        tcK: mix.tcK,
        pcPa: mix.pcPa,
        omega: mix.omega,
        muRefK: mixReferenceK,
        sutherlandK: mix.sutherlandK,
      ));
    });
  }

  Future<void> _submit(UserGas g) async {
    final t = T.of(context);
    if (!_saving) {
      Navigator.pop<GasChoice>(context, (id: 'custom', custom: g));
      return;
    }
    setState(() => _busy = true);
    try {
      final saved = await saveUserGas(UserDb.instance, g.name.isEmpty ? g.copyWith(name: widget.nextName) : g);
      if (!mounted) return;
      if (_editing) {
        widget.onBack();
      } else {
        Navigator.pop<GasChoice>(context, (id: 'custom', custom: saved));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
          content: Text(t('Gaz kaydedilemedi.', 'The gas could not be saved.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final m = _mVal;
    final k = _kVal, omega = _omegaVal, suth = _suthVal;
    final note = TextStyle(color: cs.onSurfaceVariant, height: 1.4, fontSize: 13.5);
    final critHalf = (_tc == null) != (_pc == null) || (omega != null && _tc == null);
    final suthHalf = (_muT == null) != (suth == null);
    final gas = m == null || _mu == null || critHalf || suthHalf
        ? null
        : UserGas(
            id: widget.editing?.id ?? '',
            name: _name.text.trim(),
            molarMass: m,
            viscosity: _mu!,
            k: k,
            tcK: _tc,
            pcPa: _pc,
            omega: omega,
            muRefK: _muT,
            sutherlandK: suth,
            mix: _mixEdited ? null : _mix,
          );
    final ok = gas != null && gas.valid && !_busy;

    Widget numField(TextEditingController c, {required String label, String? helper, String? error, String? suffix, Key? key}) =>
        TextField(
          key: key,
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          onChanged: (_) => _edited(),
          decoration: InputDecoration(
            labelText: label,
            helperText: helper,
            helperMaxLines: 2,
            errorText: error,
            errorMaxLines: 2,
            suffixText: suffix,
            border: const OutlineInputBorder(),
          ),
        );

    return Column(children: [
      _SheetTitle(
          title: _editing ? t('Gazı düzenle', 'Edit gas') : t('Özel gaz', 'Custom gas'), onBack: widget.onBack),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
          TextField(
            controller: _name,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                labelText: _saving ? t('Ad', 'Name') : t('Ad (isteğe bağlı)', 'Name (optional)'),
                hintText: _saving ? widget.nextName : null,
                border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            key: const ValueKey('gas-mix-open'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
            onPressed: _fromMixture,
            icon: const Icon(Icons.pie_chart_outline),
            label: Text(_mix == null ? t('Karışımdan doldur (mol %)', 'Fill from a mixture (mole %)') : t('Karışımı düzenle', 'Edit the mixture')),
          ),
          if (_mix != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(
                  _mixEdited
                      ? t('Değerler karışımdan sonra elle değiştirildi; bileşim gazla kaydedilmez.',
                          'Values were changed by hand after mixing; the composition is not stored with the gas.')
                      : mixText(t, _mix!),
                  style: note),
            ),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: TextField(
                controller: _m,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (s) => _edited(() {
                  final v = parseNum(s);
                  if (v != null && v > 0) _sg.text = t.trim(v / 1000 / mAir, 4);
                }),
                decoration: InputDecoration(
                  labelText: t('Molar kütle', 'Molar mass'),
                  suffixText: 'g/mol',
                  errorText: m == null ? t('Pozitif bir sayı girin', 'Enter a positive number') : null,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _sg,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (s) => _edited(() {
                  final v = parseNum(s);
                  if (v != null && v > 0) _m.text = t.trim(v * mAir * 1000, 4);
                }),
                decoration: InputDecoration(
                  labelText: t('Özgül ağırlık G', 'Specific gravity G'),
                  helperText: t('havaya göre', 'relative to air'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          UnitField(
            quantity: 'dynvisc',
            si: _mu,
            label: t('Dinamik viskozite', 'Dynamic viscosity'),
            helper: _muT == null && suth == null
                ? t('Sabit kabul edilir (sıcaklıkla değişmez)', 'Taken as constant (no temperature change)')
                : t('Referans sıcaklığındaki değer', 'Value at the reference temperature'),
            min: 0,
            minExclusive: true,
            onChanged: (v) => _edited(() => _mu = v),
          ),
          const SizedBox(height: 14),
          numField(
            _k,
            label: t('Özgül ısı oranı k = cp/cv', 'Specific heat ratio k = cp/cv'),
            helper: t('Boş bırakılırsa Mach sayısı ve kısılma hesaplanmaz',
                'Leave empty to skip the Mach number and the restriction'),
            error: (k?.isNaN ?? false) ? t('1’den büyük olmalı', 'Must be greater than 1') : null,
          ),
          GasSection(t('Kritik nokta (isteğe bağlı)', 'Critical point (optional)')),
          Text(
              t('Verilirse Z, gazın kendi kritik noktasıyla hesaplanır (Peng-Robinson için ω de gerekir). Boşsa Z ideal gazdır ya da doğal gaz korelasyonu kullanılır.',
                  'When given, Z uses the gas’s own critical point (Peng-Robinson also needs ω). When empty, Z is ideal gas or a natural-gas correlation.'),
              style: note),
          const SizedBox(height: 10),
          _pair(
            UnitField(
              key: const ValueKey('gas-tc'),
              quantity: 'temperature',
              si: _tc,
              label: t('Kritik sıcaklık Tc', 'Critical temperature Tc'),
              min: 0,
              minExclusive: true,
              onChanged: (v) => _edited(() => _tc = v),
            ),
            UnitField(
              key: const ValueKey('gas-pc'),
              quantity: 'pressure',
              si: _pc,
              label: t('Kritik basınç Pc (mutlak)', 'Critical pressure Pc (abs.)'),
              min: 0,
              minExclusive: true,
              onChanged: (v) => _edited(() => _pc = v),
            ),
          ),
          const SizedBox(height: 14),
          numField(
            _omega,
            key: const ValueKey('gas-omega'),
            label: t('Asentrik faktör ω', 'Acentric factor ω'),
            error: (omega?.isNaN ?? false) ? t('−1 ile 2 arasında olmalı', 'Must be between −1 and 2') : null,
          ),
          if (critHalf) _half(t('Tc ve Pc birlikte girilmeli (ω yalnız onlarla kullanılır).',
              'Enter Tc and Pc together (ω is only used with them).')),
          GasSection(t('Viskozitenin sıcaklıkla değişimi (isteğe bağlı)', 'Viscosity change with temperature (optional)')),
          _pair(
            UnitField(
              key: const ValueKey('gas-mut'),
              quantity: 'temperature',
              si: _muT,
              label: t('Referans sıcaklığı', 'Reference temperature'),
              min: 0,
              minExclusive: true,
              onChanged: (v) => _edited(() => _muT = v),
            ),
            numField(
              _suth,
              key: const ValueKey('gas-suth'),
              label: t('Sutherland sabiti S', 'Sutherland constant S'),
              suffix: 'K',
              error: (suth?.isNaN ?? false) ? t('0 veya daha büyük olmalı', 'Must be 0 or greater') : null,
            ),
          ),
          if (suthHalf) _half(t('Referans sıcaklığı ve Sutherland sabiti birlikte girilmeli.',
              'Enter the reference temperature and the Sutherland constant together.')),
          if (!_editing && !widget.alwaysSave) ...[
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: Text(t('Gazlarıma kaydet', 'Save to My gases')),
              subtitle: Text(t('Tüm projelerde ve gaz özellikleri aracında kullanılabilir',
                  'Usable in every project and in the gas properties tool')),
              value: _save,
              onChanged: (v) => setState(() => _save = v),
            ),
          ],
          const SizedBox(height: 8),
        ]),
      ),
      // always visible: the form is longer than a phone screen
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            onPressed: ok ? () => _submit(gas) : null,
            icon: Icon(_editing ? Icons.save_outlined : Icons.check),
            label: Text(_editing
                ? t('Kaydet', 'Save')
                : (_saving ? t('Kaydet ve kullan', 'Save and use') : t('Bu gazı kullan', 'Use this gas'))),
          ),
        ),
      ),
    ]);
  }

  /// Two fields side by side, or stacked on a phone where their labels would be cut.
  Widget _pair(Widget a, Widget b) => LayoutBuilder(
        builder: (context, box) => box.maxWidth < 480
            ? Column(children: [a, const SizedBox(height: 14), b])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: a),
                const SizedBox(width: 12),
                Expanded(child: b),
              ]),
      );

  Widget _half(String text) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: MessageBox(kind: MessageKind.warning, lines: [text]),
      );
}

// ---------------------------------------------------------------------------------------------
// Mixture builder
// ---------------------------------------------------------------------------------------------

/// Sheet that mixes listed gases by mole per cent; returns the computed mixture (null = cancelled).
Future<GasMixture?> showGasMixer(BuildContext context, {List<MixPart>? initial}) =>
    showDbSheet<GasMixture>(context: context, builder: (ctx) => _MixerBody(initial: initial));

class _MixRow {
  _MixRow(this.id, String text) : c = TextEditingController(text: text);
  final String id;
  final TextEditingController c;

  /// Mole per cent; null when empty or not a non-negative number.
  double? get percent {
    final v = parseNum(c.text);
    return v == null || !v.isFinite || v < 0 ? null : v;
  }
}

class _MixerBody extends StatefulWidget {
  const _MixerBody({this.initial});
  final List<MixPart>? initial;

  @override
  State<_MixerBody> createState() => _MixerBodyState();
}

class _MixerBodyState extends State<_MixerBody> {
  final _rows = <_MixRow>[];
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final t = T.of(context);
    for (final p in widget.initial ?? const <MixPart>[(id: 'methane', y: 0.6), (id: 'co2', y: 0.4)]) {
      if (mixableGases.any((g) => g.id == p.id)) _rows.add(_MixRow(p.id, t.trim(p.y * 100, 4)));
    }
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.c.dispose();
    }
    super.dispose();
  }

  double get _total => _rows.fold(0.0, (a, r) => a + (r.percent ?? 0));

  Future<void> _add() async {
    final t = T.of(context);
    final used = {for (final r in _rows) r.id};
    final list = [for (final g in mixableGases) if (!used.contains(g.id)) g]
      ..sort((a, b) => a.name(t.isTr).compareTo(b.name(t.isTr)));
    final id = await showOptionSheet<String>(context, title: t('Bileşen ekle', 'Add component'), options: [
      for (final g in list)
        (
          value: g.id,
          title: g.name(t.isTr),
          subtitle: '${g.formula} · M = ${t.n(g.molarMass * 1000, 2)} g/mol',
          dim: false,
        ),
    ]);
    if (id == null || !mounted) return;
    final rest = 100 - _total;
    setState(() => _rows.add(_MixRow(id, rest > 0.005 ? t.trim(rest, 2) : '')));
  }

  /// Scales the entered fractions to 100 %.
  void _normalise() {
    final t = T.of(context);
    final total = _total;
    if (!(total > 0)) return;
    setState(() {
      for (final r in _rows) {
        final p = r.percent;
        if (p != null) r.c.text = t.trim(p / total * 100, 4);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final total = _total;
    final bad = _rows.any((r) => r.percent == null);
    final full = (total - 100).abs() <= 0.05;
    final mix = bad || !full ? null : mixGases([for (final r in _rows) (id: r.id, y: r.percent! / 100)]);
    final note = TextStyle(color: cs.onSurfaceVariant, height: 1.4, fontSize: 13.5);
    return Column(children: [
      _SheetTitle(title: t('Gaz karışımı', 'Gas mixture')),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
          Text(t('Bileşenlerin mol yüzdesini girin (ideal gazda hacim yüzdesiyle aynıdır).',
              'Enter the mole per cent of each component (equal to volume per cent for an ideal gas).'), style: note),
          const SizedBox(height: 12),
          for (final r in _rows)
            Padding(
              key: ValueKey('mix-row-${r.id}'),
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                Expanded(
                  flex: 3,
                  child: Text(gasById(r.id)!.name(t.isTr),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: ValueKey('mix-pct-${r.id}'),
                    controller: r.c,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'mol %',
                      errorText: r.percent == null ? t('Sayı girin', 'Enter a number') : null,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: t('Çıkar: ${gasById(r.id)!.tr}', 'Remove: ${gasById(r.id)!.en}'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() {
                    _rows.remove(r);
                    WidgetsBinding.instance.addPostFrameCallback((_) => r.c.dispose());
                  }),
                ),
              ]),
            ),
          Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            OutlinedButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: Text(t('Bileşen ekle', 'Add component')),
            ),
            if (!full && total > 0)
              OutlinedButton(onPressed: _normalise, child: Text(t('%100’e tamamla', 'Scale to 100 %'))),
            Text(t('Toplam: %${t.trim(total, 2)}', 'Total: ${t.trim(total, 2)} %'),
                style: TextStyle(fontWeight: FontWeight.w700, color: full ? cs.onSurface : cs.error)),
          ]),
          const SizedBox(height: 14),
          if (mix == null)
            MessageBox(kind: MessageKind.info, lines: [
              t('Toplam %100 olunca karışımın özellikleri gösterilir.',
                  'The mixture’s properties appear when the total is 100 %.'),
            ])
          else ...[
            TileGrid(children: [
              ResultTile(label: t('Molar kütle', 'Molar mass'), quantity: '', si: mix.molarMass * 1000, digits: 3, unitText: 'g/mol'),
              ResultTile(label: t('Özgül ağırlık G', 'Specific gravity G'), quantity: '', si: mix.molarMass / mAir, digits: 4),
              ResultTile(label: t('Sözde kritik sıcaklık', 'Pseudo-critical temperature'), quantity: 'temperature', si: mix.tcK),
              ResultTile(label: t('Sözde kritik basınç (mutlak)', 'Pseudo-critical pressure (abs.)'), quantity: 'pressure', si: mix.pcPa),
              ResultTile(label: t('Asentrik faktör ω', 'Acentric factor ω'), quantity: '', si: mix.omega, digits: 4),
              ResultTile(label: t('k (15 °C)', 'k (15 °C)'), quantity: '', si: mix.k, digits: 4),
              ResultTile(label: t('Viskozite (15 °C)', 'Viscosity (15 °C)'), quantity: 'dynvisc', si: mix.viscosity),
              ResultTile(label: t('Sutherland sabiti', 'Sutherland constant'), quantity: '', si: mix.sutherlandK, digits: 1, unitText: 'K'),
            ]),
            if (mix.kayDoubtful.isNotEmpty) ...[
              const SizedBox(height: 10),
              MessageBox(kind: MessageKind.warning, lines: [
                t(
                    'Kay kuralı bu bileşen(ler) için zayıftır (Tc veya Pc karışımınkinin yarısından küçük ya da iki katından büyük): '
                        '${[for (final id in mix.kayDoubtful) gasById(id)!.tr].join(', ')}. Yüksek basınçta Z yaklaşıktır.',
                    'Kay’s rule is weak for (Tc or Pc below half or above twice the mixture value): '
                        '${[for (final id in mix.kayDoubtful) gasById(id)!.en].join(', ')}. Z is approximate at high pressure.'),
              ]),
            ],
          ],
          const SizedBox(height: 12),
          Text('${t('Yöntem', 'Method')}: ${mixMethodText(t)}', style: note),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey('gas-mix-apply'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            onPressed: mix == null ? null : () => Navigator.pop<GasMixture>(context, mix),
            icon: const Icon(Icons.check),
            label: Text(t('Karışımı kullan', 'Use this mixture')),
          ),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------------------------
// Option sheet (equation, Z method, standard condition, …)
// ---------------------------------------------------------------------------------------------

/// One option of [showOptionSheet].
typedef SheetOption<V> = ({V value, String title, String? subtitle, bool dim});

/// Lists options with an explanatory subtitle each; returns the chosen value (null = cancelled).
Future<V?> showOptionSheet<V>(BuildContext context,
    {required String title, required List<SheetOption<V>> options, V? current}) {
  return showDbSheet<V>(
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return Column(children: [
        _SheetTitle(title: title),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
            for (final o in options)
              ListTile(
                minTileHeight: 60,
                selected: o.value == current,
                title: Text(o.title,
                    style: TextStyle(
                        fontWeight: FontWeight.w700, color: o.dim ? cs.onSurfaceVariant : null)),
                subtitle: o.subtitle == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(o.subtitle!, style: const TextStyle(height: 1.35)),
                      ),
                trailing: o.value == current ? Icon(Icons.check, color: cs.primary) : null,
                onTap: () => Navigator.pop<V>(ctx, o.value),
              ),
          ]),
        ),
      ]);
    },
  );
}

/// A tappable row that shows a current choice and opens a sheet (48+ px tall).
class ChoiceRow extends StatelessWidget {
  const ChoiceRow(
      {super.key, required this.label, required this.value, this.detail, required this.onTap, this.icon});
  final String label;
  final String value;
  final String? detail;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
            suffixIcon: const Icon(Icons.expand_more),
            prefixIcon: icon == null ? null : Icon(icon),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            if (detail != null)
              Text(detail!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          ]),
        ),
      ),
    );
  }
}

/// Small section heading inside the input/result columns.
class GasSection extends StatelessWidget {
  const GasSection(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 20, 2, 8),
      child: Row(children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
          ),
        ),
        ?trailing,
      ]),
    );
  }
}

enum MessageKind { info, warning, error }

/// Bordered message box (info / warning / error) with an icon and a list of lines.
class MessageBox extends StatelessWidget {
  const MessageBox({super.key, required this.kind, required this.lines, this.title});
  final MessageKind kind;
  final List<String> lines;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = switch (kind) {
      MessageKind.info => cs.primary,
      MessageKind.warning => warningColor(cs),
      MessageKind.error => cs.error,
    };
    final icon = switch (kind) {
      MessageKind.info => Icons.info_outline,
      MessageKind.warning => Icons.warning_amber_rounded,
      MessageKind.error => Icons.error_outline,
    };
    return Semantics(
      liveRegion: kind != MessageKind.info,
      child: Container(
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(title!,
                      style: TextStyle(fontWeight: FontWeight.w700, color: cs.onSurface)),
                ),
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(l, style: TextStyle(height: 1.35, color: cs.onSurface)),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Compare chart
// ---------------------------------------------------------------------------------------------

/// One bar of [CompareBarsPainter]: label, value (display units; NaN = no result), selected flag.
typedef CompareBar = ({String label, double value, String text, bool selected, bool dim});

/// Horizontal bar chart comparing the seven equations' answers for the same unknown.
class CompareBars extends StatelessWidget {
  const CompareBars({super.key, required this.bars, required this.color, this.semantic});
  final List<CompareBar> bars;
  final Color color;
  final String? semantic;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final h = bars.length * 34.0 + 8;
    return Semantics(
      label: semantic ?? [for (final b in bars) '${b.label} ${b.text}'].join(', '),
      image: true,
      excludeSemantics: true,
      child: SizedBox(
        height: h,
        width: double.infinity,
        child: CustomPaint(
          painter: CompareBarsPainter(
            bars: bars,
            color: color,
            muted: cs.outlineVariant,
            text: cs.onSurface,
            subtle: cs.onSurfaceVariant,
            textScale: MediaQuery.textScalerOf(context).scale(1),
          ),
        ),
      ),
    );
  }
}

class CompareBarsPainter extends CustomPainter {
  CompareBarsPainter({
    required this.bars,
    required this.color,
    required this.muted,
    required this.text,
    required this.subtle,
    this.textScale = 1,
  });

  final List<CompareBar> bars;
  final Color color, muted, text, subtle;
  final double textScale;

  TextPainter _tp(String s, Color c, {bool bold = false, double size = 13}) => TextPainter(
        text: TextSpan(
            text: s,
            style: TextStyle(
                color: c, fontSize: size * textScale, fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      );

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final labelW = math.min(110.0 * textScale, size.width * 0.32);
    final valueW = math.min(96.0 * textScale, size.width * 0.3);
    final barX = labelW + 8;
    final barW = math.max(10.0, size.width - barX - valueW - 8);
    final finite = [for (final b in bars) if (b.value.isFinite && b.value > 0) b.value];
    final maxV = finite.isEmpty ? 1.0 : finite.reduce(math.max);
    const rowH = 34.0;
    for (var i = 0; i < bars.length; i++) {
      final b = bars[i];
      final y = 4 + i * rowH;
      final lp = _tp(b.label, b.dim ? subtle : text, bold: b.selected)..layout(maxWidth: labelW);
      lp.paint(canvas, Offset(0, y + (rowH - lp.height) / 2 - 2));
      final track = RRect.fromLTRBR(barX, y + 8, barX + barW, y + rowH - 10, const Radius.circular(4));
      canvas.drawRRect(track, Paint()..color = muted.withValues(alpha: 0.35));
      if (b.value.isFinite && b.value > 0) {
        final w = barW * (b.value / maxV);
        final paint = Paint()
          ..color = b.selected ? color : color.withValues(alpha: b.dim ? 0.3 : 0.55);
        canvas.drawRRect(
            RRect.fromLTRBR(barX, y + 8, barX + w, y + rowH - 10, const Radius.circular(4)), paint);
      }
      final vp = _tp(b.text, b.dim ? subtle : text, bold: b.selected)..layout(maxWidth: valueW);
      vp.paint(canvas, Offset(size.width - vp.width, y + (rowH - vp.height) / 2 - 2));
    }
  }

  @override
  bool shouldRepaint(CompareBarsPainter old) =>
      old.bars != bars || old.color != color || old.text != text || old.textScale != textScale;
}

// ---------------------------------------------------------------------------------------------
// Dimensionless number field
// ---------------------------------------------------------------------------------------------

/// Numeric field for dimensionless values (Z, f, K, Df): emits the value or null when empty/invalid/out of range.
class PlainNumField extends StatefulWidget {
  const PlainNumField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min,
    this.max,
    this.minExclusive = false,
    this.helper,
    this.digits = 4,
  });

  final String label;
  final double? value;
  final ValueChanged<double?> onChanged;
  final double? min, max;
  final bool minExclusive;
  final String? helper;
  final int digits;

  @override
  State<PlainNumField> createState() => _PlainNumFieldState();
}

class _PlainNumFieldState extends State<PlainNumField> {
  final _c = TextEditingController();
  String? _error;
  double? _last;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_init) {
      _init = true;
      _render();
    }
  }

  void _render() {
    final v = widget.value;
    _last = v;
    _c.text = v == null ? '' : T.of(context).trim(v, widget.digits);
  }

  @override
  void didUpdateWidget(PlainNumField old) {
    super.didUpdateWidget(old);
    final v = widget.value;
    if (v != _last && !(v == null && _error != null)) {
      _render();
      _error = null;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _onText(String s) {
    final t = T.of(context);
    final v = parseNum(s);
    String? err;
    if (s.trim().isEmpty) {
      err = null;
    } else if (v == null || !v.isFinite) {
      err = t('Geçerli bir sayı girin', 'Enter a valid number');
    } else if (widget.min != null && (widget.minExclusive ? v <= widget.min! : v < widget.min!)) {
      err = widget.minExclusive
          ? t('${t.trim(widget.min!)} değerinden büyük olmalı', 'Must be greater than ${t.trim(widget.min!)}')
          : t('En az ${t.trim(widget.min!)}', 'At least ${t.trim(widget.min!)}');
    } else if (widget.max != null && v > widget.max!) {
      err = t('En çok ${t.trim(widget.max!)}', 'At most ${t.trim(widget.max!)}');
    }
    setState(() => _error = err);
    final out = (err == null && v != null && s.trim().isNotEmpty) ? v : null;
    _last = out;
    widget.onChanged(out);
  }

  @override
  Widget build(BuildContext context) {
    final signed = widget.min == null || widget.min! < 0;
    return TextField(
      controller: _c,
      onChanged: _onText,
      textInputAction: TextInputAction.next,
      keyboardType: TextInputType.numberWithOptions(decimal: true, signed: signed),
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: _error == null ? widget.helper : null,
        helperMaxLines: 2,
        errorText: _error,
        errorMaxLines: 2,
        contentPadding: const EdgeInsets.fromLTRB(16, 15, 12, 15),
      ),
    );
  }
}

/// Responsive 2/3-column grid of result tiles; tiles in one row share the row's height.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 560 ? 3 : 2;
        const gap = 8.0;
        return Column(children: [
          for (var i = 0; i < children.length; i += cols) ...[
            if (i > 0) const SizedBox(height: gap),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var j = 0; j < cols; j++) ...[
                  if (j > 0) const SizedBox(width: gap),
                  Expanded(child: i + j < children.length ? children[i + j] : const SizedBox()),
                ],
              ]),
            ),
          ],
        ]);
      });
}
