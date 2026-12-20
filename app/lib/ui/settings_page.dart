import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import '../core/units.dart';
import 'common.dart';
import 'pdf_kit.dart';
import 'unit_field.dart';

/// Ayarlar ekranında listelenen hidrolik büyüklükler (sırasıyla).
const settingsQuantities = [
  'flow', 'pressure', 'dp', 'head', 'velocity', 'length', 'diameter', 'roughness',
  'elevation', 'level', 'density', 'dynvisc', 'kinvisc', 'temperature', 'power',
  'massflow', 'stdflow', 'volume', 'area', 'time',
];

/// Standart gaz koşulları (kimlik, TR, EN). Gaz modülü kimliği yorumlar.
const stdConditions = [
  ('15C_101325', '15 °C · 101,325 kPa (standart)', '15 °C · 101.325 kPa (standard)'),
  ('0C_101325', '0 °C · 101,325 kPa (normal)', '0 °C · 101.325 kPa (normal)'),
  ('0C_100000', '0 °C · 100 kPa', '0 °C · 100 kPa'),
  ('20C_101325', '20 °C · 101,325 kPa', '20 °C · 101.325 kPa'),
  ('25C_101325', '25 °C · 101,325 kPa', '25 °C · 101.325 kPa'),
  ('60F_14.696psi', '60 °F · 14,696 psia', '60 °F · 14.696 psia'),
  ('68F_14.696psi', '68 °F · 14,696 psia', '68 °F · 14.696 psia'),
];

/// Merkezî ayarlar ekranı (AG-214, TB-082).
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final s = store.settings;
    final cs = Theme.of(context).colorScheme;

    void upd(void Function(AppSettings s) f) => store.updateSettings(f);

    Widget card(List<Widget> children) => Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        );

    Widget pad(Widget w) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: w);

    final digitItems = [
      DropdownMenuItem<int?>(value: null, child: Text(t('Oto', 'Auto'))),
      for (var i = 0; i <= 8; i++) DropdownMenuItem<int?>(value: i, child: Text('$i')),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(t('Ayarlar', 'Settings'))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
              // ---------- birim sistemi ----------
              SectionTitle(t('Birim sistemi', 'Unit system')),
              card([
                pad(SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'metric', label: Text(t('Metrik (SI)', 'Metric (SI)'))),
                    ButtonSegment(value: 'imperial', label: Text(t('İngiliz (US)', 'Imperial (US)'))),
                  ],
                  selected: {s.system},
                  style: SegmentedButton.styleFrom(minimumSize: const Size(0, 48)),
                  onSelectionChanged: (v) => upd((x) => x.setSystem(v.first)),
                )),
                pad(Text(
                    t('Sistemi değiştirmek tüm alanların varsayılan birimini değiştirir ve aşağıdaki tek tek seçimleri sıfırlar. Kayıtlı değerler değişmez.',
                        'Switching the system changes the default unit of every field and clears the individual choices below. Saved values do not change.'),
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.35))),
              ]),

              // ---------- birimler + ondalıklar ----------
              SectionTitle(t('Birimler ve ondalık basamak', 'Units and decimals')),
              card([
                pad(Row(children: [
                  Expanded(
                      child: Text(t('Tüm büyüklükler için ondalık', 'Decimals for all quantities'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                  DropdownButton<int?>(
                    value: s.globalDecimals,
                    items: digitItems,
                    onChanged: (v) => upd((x) {
                      x.globalDecimals = v;
                      x.decimals.clear();
                    }),
                  ),
                ])),
                const Divider(),
                for (final id in settingsQuantities)
                  if (quantities[id] != null) _QuantityRow(id: id, digitItems: digitItems),
                pad(Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: s.units.isEmpty && s.decimals.isEmpty
                        ? null
                        : () => upd((x) {
                              x.units.clear();
                              x.decimals.clear();
                            }),
                    icon: const Icon(Icons.restart_alt),
                    label: Text(t('Sistem varsayılanlarına dön', 'Reset to system defaults')),
                  ),
                )),
              ]),

              // ---------- basınç ----------
              SectionTitle(t('Basınç referansı', 'Pressure reference')),
              card([
                pad(SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: true, label: Text(t('Efektif (gösterge)', 'Gauge'))),
                    ButtonSegment(value: false, label: Text(t('Mutlak', 'Absolute'))),
                  ],
                  selected: {s.gaugePressure},
                  style: SegmentedButton.styleFrom(minimumSize: const Size(0, 48)),
                  onSelectionChanged: (v) => upd((x) => x.gaugePressure = v.first),
                )),
                pad(UnitField(
                  quantity: 'pressure',
                  si: s.atmPa,
                  unit: 'kPa',
                  label: t('Yerel atmosfer basıncı', 'Local atmospheric pressure'),
                  helper: t('Mutlak = efektif + atmosfer. Deniz seviyesi 101,325 kPa.',
                      'Absolute = gauge + atmospheric. Sea level 101.325 kPa.'),
                  min: 30000,
                  max: 120000,
                  onChanged: (v) {
                    if (v != null) upd((x) => x.atmPa = v);
                  },
                )),
              ]),

              // ---------- hız sınırları ----------
              SectionTitle(t('Tek boru: hız uyarı sınırları', 'Single pipe: velocity warning limits')),
              card([
                pad(Row(children: [
                  Expanded(
                    child: UnitField(
                      quantity: 'velocity',
                      si: s.vMin,
                      label: t('En düşük', 'Minimum'),
                      min: 0,
                      max: s.vMax,
                      onChanged: (v) {
                        if (v != null && v < s.vMax) upd((x) => x.vMin = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: UnitField(
                      quantity: 'velocity',
                      si: s.vMax,
                      label: t('En yüksek', 'Maximum'),
                      min: s.vMin,
                      minExclusive: true,
                      onChanged: (v) {
                        if (v != null && v > s.vMin) upd((x) => x.vMax = v);
                      },
                    ),
                  ),
                ])),
                pad(Text(
                    t('Tek boru hesabında bu aralığın dışındaki hız sonuçlarda ve raporda uyarı verir; hız için çap önerisi de üst sınırı kullanır.',
                        'In the single pipe calculation a velocity outside this range gives a warning in the results and the report; the pipe size suggested for velocity also uses the upper limit.'),
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant))),
                pad(Text(
                    t('Diğer modüller bu sınırları kullanmaz. Sürtünme kaybı, hat rolüne göre aşağıdaki hız bantlarını uygular; boru ağının sınırları kendi ayarlarındadır.',
                        'Other modules do not use these limits. Friction loss applies the per-role velocity bands below; the pipe network has its own limits in its settings.'),
                    key: const ValueKey('settings-vlimits-friction-note'),
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant))),
              ]),

              // ---------- sürtünme kaybı: hız bantları + danışman ----------
              SectionTitle(t('Sürtünme kaybı: önerilen hızlar', 'Friction loss: recommended velocities')),
              card([
                _BandRow(role: 'suction', label: t('Emme hattı', 'Suction line')),
                _BandRow(role: 'discharge', label: t('Basma hattı', 'Discharge line')),
                _BandRow(role: 'gravity', label: t('Cazibeli hat', 'Gravity line')),
                pad(Text(
                    t('Su için bantlardır; 2 cSt üzerindeki akışkanlarda iki sınır da viskoziteye göre otomatik düşürülür.',
                        'Bands are for water; for fluids above 2 cSt both limits are reduced automatically with viscosity.'),
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant))),
              ]),
              SectionTitle(t('Sürtünme kaybı: iyileştirme önerisi eşikleri', 'Friction loss: improvement advice thresholds')),
              card([
                pad(Row(children: [
                  Expanded(
                    child: _NumSetting(
                      label: t('Birim kayıp uyarısı', 'Unit loss warning'),
                      suffix: 'm/100 m',
                      value: s.friction.unitWarn,
                      min: 0,
                      minExclusive: true,
                      max: s.friction.unitStrong,
                      onChanged: (v) => upd((x) => x.friction.unitWarn = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _NumSetting(
                      label: t('Birim kayıp, güçlü', 'Unit loss, strong'),
                      suffix: 'm/100 m',
                      value: s.friction.unitStrong,
                      min: s.friction.unitWarn,
                      onChanged: (v) => upd((x) => x.friction.unitStrong = v),
                    ),
                  ),
                ])),
                pad(_NumSetting(
                  label: t('Tek bağlantı elemanının kayıp payı', 'Share of loss from a single fitting'),
                  suffix: '%',
                  value: s.friction.fittingShare * 100,
                  min: 0,
                  minExclusive: true,
                  max: 100,
                  onChanged: (v) => upd((x) => x.friction.fittingShare = v / 100),
                )),
                pad(_NumSetting(
                  label: t('Yerel kayıpların toplam kayıptaki payı', 'Share of minor losses in total loss'),
                  suffix: '%',
                  value: s.friction.minorShare * 100,
                  min: 0,
                  minExclusive: true,
                  max: 100,
                  onChanged: (v) => upd((x) => x.friction.minorShare = v / 100),
                )),
                pad(_NumSetting(
                  label: t('Sürtünme kaybının basma yüksekliğindeki payı', 'Share of friction loss in pump head'),
                  suffix: '%',
                  value: s.friction.hmShare * 100,
                  min: 0,
                  minExclusive: true,
                  max: 100,
                  onChanged: (v) => upd((x) => x.friction.hmShare = v / 100),
                )),
                pad(Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: s.friction.isDefault ? null : () => upd((x) => x.friction = FrictionPrefs()),
                    icon: const Icon(Icons.restart_alt),
                    label: Text(t('Hız ve eşikleri varsayılana döndür', 'Reset velocities and thresholds')),
                  ),
                )),
              ]),

              // ---------- sonuç yazı boyutu ----------
              SectionTitle(t('Sonuç yazı boyutu', 'Result text size')),
              card([
                Semantics(
                  label: t('Sonuç yazı boyutu', 'Result text size'),
                  child: Slider(
                    value: s.resultScale.clamp(0.8, 1.6),
                    min: 0.8,
                    max: 1.6,
                    divisions: 8,
                    label: '${(s.resultScale * 100).round()}%',
                    onChanged: (v) {
                      s.resultScale = v;
                      store.saveSettings();
                    },
                  ),
                ),
                pad(ResultTile(
                  label: t('Örnek sonuç: basma yüksekliği', 'Sample result: pump head'),
                  quantity: 'head',
                  si: 23.47,
                  emphasis: true,
                )),
              ]),

              // ---------- gaz ----------
              SectionTitle(t('Gaz standart koşulu', 'Gas standard condition')),
              card([
                RadioGroup<String>(
                  groupValue: s.stdCondition,
                  onChanged: (v) {
                    if (v != null) upd((x) => x.stdCondition = v);
                  },
                  child: Column(children: [
                    for (final (id, tr, en) in stdConditions)
                      RadioListTile<String>(value: id, title: Text(t(tr, en))),
                  ]),
                ),
              ]),

              // ---------- rapor ----------
              SectionTitle(t('PDF rapor', 'PDF report')),
              card([
                pad(_TextSetting(
                  label: t('Firma adı', 'Company name'),
                  value: s.report.company,
                  onChanged: (v) {
                    s.report.company = v;
                    store.saveSettings();
                  },
                )),
                pad(_TextSetting(
                  label: t('Hazırlayan', 'Prepared by'),
                  value: s.report.author,
                  onChanged: (v) {
                    s.report.author = v;
                    store.saveSettings();
                  },
                )),
                const _LogoSetting(),
                pad(Row(children: [
                  Expanded(
                      child: Text(t('Kağıt', 'Paper'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'A4', label: Text('A4')),
                      ButtonSegment(value: 'Letter', label: Text('Letter')),
                    ],
                    selected: {s.report.paper},
                    style: SegmentedButton.styleFrom(minimumSize: const Size(0, 48)),
                    onSelectionChanged: (v) => upd((x) => x.report.paper = v.first),
                  ),
                ])),
                pad(Row(children: [
                  Expanded(
                      child: Text(t('Rapor yazı boyutu', 'Report text size'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                  Text('${(s.report.fontScale * 100).round()}%'),
                ])),
                Semantics(
                  label: t('Rapor yazı boyutu', 'Report text size'),
                  child: Slider(
                    value: s.report.fontScale.clamp(0.8, 1.3),
                    min: 0.8,
                    max: 1.3,
                    divisions: 5,
                    label: '${(s.report.fontScale * 100).round()}%',
                    onChanged: (v) {
                      s.report.fontScale = v;
                      store.saveSettings();
                    },
                  ),
                ),
                if (s.report.hidden.isNotEmpty)
                  pad(Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => upd((x) => x.report.hidden.clear()),
                      icon: const Icon(Icons.restart_alt),
                      label: Text(t('Gizlenen rapor bölümlerini geri aç (${s.report.hidden.length})',
                          'Show hidden report sections again (${s.report.hidden.length})')),
                    ),
                  )),
                pad(Text(
                    t('Rapor başlığında logo, firma adı, hazırlayan ve tarih yer alır. Bölümler her raporda ayrıca seçilebilir.',
                        'The report header shows the logo, company, author and date. Sections can be chosen for each report.'),
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant))),
              ]),

              // ---------- sıfırla ----------
              SectionTitle(t('Sıfırla', 'Reset')),
              card([
                pad(Text(
                    t('Birimler, ondalıklar, basınç referansı, hız sınırları, eşikler ve rapor seçenekleri ilk hâline döner. Projeler etkilenmez.',
                        'Units, decimals, pressure reference, velocity limits, thresholds and report options return to their defaults. Projects are not affected.'),
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.35))),
                pad(Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52), foregroundColor: cs.error),
                    onPressed: () => confirmResetSettings(context),
                    icon: const Icon(Icons.settings_backup_restore),
                    label: Text(t('Tüm ayarları varsayılana döndür', 'Reset all settings to defaults')),
                  ),
                )),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _QuantityRow extends StatelessWidget {
  final String id;
  final List<DropdownMenuItem<int?>> digitItems;
  const _QuantityRow({required this.id, required this.digitItems});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final s = store.settings;
    final q = quantities[id]!;
    final unit = q.unit(s.unitFor(id));
    final cs = Theme.of(context).colorScheme;
    final custom = s.units.containsKey(id);
    return InkWell(
      onTap: () async {
        final u = await showUnitPicker(context, id, unit.id);
        if (u != null) store.updateSettings((x) => x.units[id] = u);
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(children: [
          Expanded(
            child: Text(q.name(t.isTr), style: const TextStyle(fontSize: 15)),
          ),
          Semantics(
            button: true,
            label: t('${q.name(true)} birimi ${unit.symbol}. Değiştir', '${q.name(false)} unit ${unit.symbol}. Change'),
            child: Container(
              constraints: const BoxConstraints(minWidth: 72, minHeight: 48),
              alignment: Alignment.centerRight,
              child: Text(unit.symbol,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: custom ? cs.secondary : cs.onSurface)),
            ),
          ),
          const SizedBox(width: 12),
          Tooltip(
            message: t('Ondalık basamak', 'Decimal places'),
            child: DropdownButton<int?>(
              value: s.decimals[id],
              items: [
                DropdownMenuItem<int?>(value: null, child: Text('${s.globalDecimals ?? q.digits}', style: TextStyle(color: cs.onSurfaceVariant))),
                ...digitItems.skip(1),
              ],
              onChanged: (v) => store.updateSettings((x) => v == null ? x.decimals.remove(id) : x.decimals[id] = v),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Yazdıkça kaydeden metin alanı.
class _TextSetting extends StatefulWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  const _TextSetting({required this.label, required this.value, required this.onChanged});

  @override
  State<_TextSetting> createState() => _TextSettingState();
}

class _TextSettingState extends State<_TextSetting> {
  late final TextEditingController _c = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(_TextSetting old) {
    super.didUpdateWidget(old);
    // dışarıdan değişti (ör. sıfırlama)
    if (widget.value != _c.text && widget.value != old.value) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        decoration: InputDecoration(labelText: widget.label),
        textInputAction: TextInputAction.done,
        onChanged: widget.onChanged,
      );
}

/// "Tüm ayarları sıfırla" onayı (firma bilgisini koruma seçeneğiyle). Onaylanırsa true.
Future<bool> confirmResetSettings(BuildContext context) async {
  final t = T.of(context);
  final store = StoreScope.read(context);
  var keep = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(t('Ayarlar sıfırlansın mı?', 'Reset settings?')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('Tüm ayarlar varsayılan değerlerine döner. Bu işlem geri alınamaz.',
              'All settings return to their default values. This cannot be undone.')),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: keep,
            onChanged: (v) => setS(() => keep = v ?? true),
            title: Text(t('Firma adı, hazırlayan ve logo korunsun', 'Keep company, author and logo')),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('Vazgeç', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('Sıfırla', 'Reset'))),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  store.updateSettings((x) => x.resetToDefaults(keepReportIdentity: keep));
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t('Ayarlar varsayılana döndü', 'Settings reset to defaults'))));
  }
  return true;
}

/// Sürtünme modülü hız bandı satırı (rol: suction | discharge | gravity).
class _BandRow extends StatelessWidget {
  final String role;
  final String label;
  const _BandRow({required this.role, required this.label});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final (lo, hi) = store.settings.friction.band(role);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: UnitField(
              quantity: 'velocity',
              si: lo,
              label: t('En düşük', 'Minimum'),
              min: 0,
              max: hi,
              onChanged: (v) {
                if (v != null && v < hi) store.updateSettings((x) => x.friction.setBand(role, v, hi));
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: UnitField(
              quantity: 'velocity',
              si: hi,
              label: t('En yüksek', 'Maximum'),
              min: lo,
              minExclusive: true,
              onChanged: (v) {
                if (v != null && v > lo) store.updateSettings((x) => x.friction.setBand(role, lo, v));
              },
            ),
          ),
        ]),
      ]),
    );
  }
}

/// Sonekli sayı alanı (birimsiz ayarlar: m/100 m, %). Geçerli değerde [onChanged] çağrılır.
class _NumSetting extends StatefulWidget {
  final String label;
  final String suffix;
  final double value;
  final double? min, max;
  final bool minExclusive;
  final ValueChanged<double> onChanged;
  const _NumSetting({
    required this.label,
    required this.suffix,
    required this.value,
    required this.onChanged,
    this.min,
    this.max,
    this.minExclusive = false,
  });

  @override
  State<_NumSetting> createState() => _NumSettingState();
}

class _NumSettingState extends State<_NumSetting> {
  late final TextEditingController _c = TextEditingController();
  String? _error;
  double? _shown;

  void _render() {
    _shown = widget.value;
    _c.text = T.of(context).trim(widget.value, 3);
    _error = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shown == null) _render();
  }

  @override
  void didUpdateWidget(_NumSetting old) {
    super.didUpdateWidget(old);
    if ((widget.value - (_shown ?? double.nan)).abs() > 1e-9) _render();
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
    if (v == null || !v.isFinite) {
      err = t('Geçerli bir sayı girin', 'Enter a valid number');
    } else if (widget.min != null && (widget.minExclusive ? v <= widget.min! : v < widget.min!)) {
      final lim = t.trim(widget.min!, 3);
      err = widget.minExclusive
          ? t('$lim değerinden büyük olmalı', 'Must be greater than $lim')
          : t('En az $lim', 'At least $lim');
    } else if (widget.max != null && v > widget.max!) {
      err = t('En çok ${t.trim(widget.max!, 3)}', 'At most ${t.trim(widget.max!, 3)}');
    }
    setState(() => _error = err);
    if (err == null) {
      _shown = v;
      widget.onChanged(v!);
    }
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        onChanged: _onText,
        decoration: InputDecoration(
          labelText: widget.label,
          suffixText: widget.suffix,
          errorText: _error,
          errorMaxLines: 2,
        ),
      );
}

/// Rapor logosu: seç (PNG/JPEG, en çok [maxLogoBytes]), önizle, kaldır.
class _LogoSetting extends StatelessWidget {
  const _LogoSetting();

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final bytes = reportLogoBytes(store.settings.report);
    final kb = maxLogoBytes ~/ 1024;

    void snack(String m) => ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));

    Future<void> pick() async {
      PlatformFile? f;
      try {
        f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['png', 'jpg', 'jpeg']);
      } catch (e) {
        snack(t('Dosya seçilemedi: $e', 'Could not pick the file: $e'));
        return;
      }
      if (f == null) return;
      final b = await f.readAsBytes();
      final err = await logoFileError(t, b);
      if (err != null) {
        snack(err);
        return;
      }
      store.updateSettings((x) => x.report.logoB64 = base64Encode(b));
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t('Logo', 'Logo'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Row(children: [
          Container(
            width: 120,
            height: 56,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white, // rapor kâğıdı beyaz; önizleme de beyaz zeminde
              border: Border.all(color: cs.outlineVariant),
              borderRadius: BorderRadius.circular(8),
            ),
            child: bytes == null
                ? Text(t('Logo yok', 'No logo'), style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)))
                : Image.memory(bytes,
                    fit: BoxFit.contain,
                    semanticLabel: t('Rapor logosu önizlemesi', 'Report logo preview'),
                    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Color(0xFF64748B))),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: pick,
                icon: const Icon(Icons.image_outlined),
                label: Text(bytes == null ? t('Logo seç', 'Choose logo') : t('Değiştir', 'Change')),
              ),
              if (store.settings.report.logoB64.isNotEmpty)
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: () => store.updateSettings((x) => x.report.logoB64 = ''),
                  icon: const Icon(Icons.delete_outline),
                  label: Text(t('Kaldır', 'Remove')),
                ),
            ]),
          ),
        ]),
        const SizedBox(height: 6),
        Text(t('PNG veya JPEG, en çok $kb KB. Rapor başlığının solunda görünür.',
                'PNG or JPEG, up to $kb KB. Shown at the left of the report header.'),
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
      ]),
    );
  }
}

/// Seçilen logo dosyasının hatası (geçerliyse null): boyut ve biçim denetimi.
String? logoPickError(T t, List<int> bytes) {
  final kb = maxLogoBytes ~/ 1024;
  if (bytes.length > maxLogoBytes) {
    return t('Logo $kb KB\'tan büyük; küçültüp yeniden deneyin.',
        'The logo is larger than $kb KB; shrink it and try again.');
  }
  if (reportLogoKind(bytes) == null) {
    return t('Yalnız PNG veya JPEG görsel seçilebilir.', 'Only PNG or JPEG images can be used.');
  }
  return null;
}

/// [logoPickError] + tam çözme denetimi: görsel rapora gerçekten çizilebiliyor mu
/// ([reportLogoRenders]). Başlığı sağlam ama içi bozuk (yarım inmiş) dosyalar burada elenir.
Future<String?> logoFileError(T t, List<int> bytes) async {
  final err = logoPickError(t, bytes);
  if (err != null) return err;
  if (!await reportLogoRenders(bytes)) {
    return t('Görsel okunamadı; dosya bozuk ya da eksik olabilir.',
        'The image could not be read; the file may be damaged or incomplete.');
  }
  return null;
}
