/// Orifis otomatik boyutlandırma: çözülen debide istenen basınç kaybını veren orifis çapı
/// (F04-18…21, K = K₀/β⁴ boru hızına göre; keskin, yuvarlatılmış, pahlı, kalın kenar), tek
/// motor çalıştırmasıyla doğrulama ve sonuç sayfası.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../ui/common.dart';
import '../../ui/unit_field.dart';
import 'net_checks.dart' show orificeIssueText;
import 'net_curves.dart' show NumField;
import 'net_editor.dart';
import 'net_model.dart';
import 'net_run.dart';

/// Boyutlandırma sonucu.
class OrificeSize {
  /// Orifis çapı [m] ve çap oranı β = d₀/D.
  final double d0, beta;

  /// Gereken K (boru hızına göre) ve borudaki hız [m/s].
  final double kReq, v;

  const OrificeSize(this.d0, this.beta, this.kReq, this.v);
}

/// Aranan β aralığı (keskin kenarlı orifis bağıntısının geçerli olduğu bölge).
const orificeBetaMin = 0.05, orificeBetaMax = 0.95;

/// [diam] iç çaplı boruda [q] debide (m³/s, işaret önemsiz) [dp] Pa basınç kaybı veren
/// orifis. [edge] kenar biçimi, [dim] sabit tutulan kenar ölçüsü (r ya da t, m), [psi] pah
/// açısı (derece). Arama, kenar geometrisinin boruya sığdığı β aralığıyla sınırlıdır; kalın
/// plakada t > 1,4·d₀ çözümleri de verilir ([orificeIssue] `long`). Hedef bu aralıkta elde
/// edilemiyorsa ya da girdi geçersizse null.
OrificeSize? sizeOrifice(
    {required double diam,
    required double q,
    required double dp,
    required double rho,
    String edge = OrificeEdge.sharp,
    double dim = 0,
    double psi = 45}) {
  if (diam <= 0 || rho <= 0 || dp <= 0 || !q.isFinite || q.abs() < 1e-12) return null;
  if (edge != OrificeEdge.sharp && !(dim > 0)) return null;
  if (edge == OrificeEdge.bevel && !(psi > 0 && psi < 90)) return null;
  final v = q.abs() / (math.pi * diam * diam / 4);
  final kReq = 2 * dp / (rho * v * v);
  double k(double b) => orificeK(b * diam, diam, edge: edge, dim: dim, psi: psi);
  final (lo0, hi0) = orificeBetaRange(diam, edge: edge, dim: dim, psi: psi);
  if (lo0 >= hi0 || kReq > k(lo0) || kReq < k(hi0)) return null;
  // K(β) β ile kesin azalır: ikiye bölme
  var lo = lo0, hi = hi0;
  for (var i = 0; i < 80; i++) {
    final m = (lo + hi) / 2;
    if (k(m) > kReq) {
      lo = m;
    } else {
      hi = m;
    }
  }
  final b = (lo + hi) / 2;
  return OrificeSize(b * diam, b, kReq, v);
}

/// Boyutlandırmada aranan β aralığı: [orificeBetaMin]…[orificeBetaMax], yuvarlatılmış/pahlı
/// ağzın boruya sığması (d₀ + ağız ≤ D) ve pah derinliğinin d₀'ı aşmamasıyla daraltılır.
(double, double) orificeBetaRange(double diam, {String edge = OrificeEdge.sharp, double dim = 0, double psi = 45}) {
  final r = dim / diam;
  return switch (edge) {
    OrificeEdge.round => (orificeBetaMin, math.min(orificeBetaMax, 1 - 2 * r)),
    OrificeEdge.bevel => (
        math.max(orificeBetaMin, r),
        math.min(orificeBetaMax, 1 - 2 * r * math.tan(psi * math.pi / 180))
      ),
    _ => (orificeBetaMin, orificeBetaMax),
  };
}

/// Kenar biçiminin adı.
String orificeEdgeLabel(T t, String edge) => switch (edge) {
      OrificeEdge.round => t('Yuvarlatılmış (lüle)', 'Rounded (nozzle)'),
      OrificeEdge.bevel => t('Pahlı', 'Bevelled'),
      OrificeEdge.thick => t('Kalın plaka', 'Thick plate'),
      _ => t('Keskin kenarlı', 'Sharp-edged'),
    };

/// Kenar ölçüsü alanının adı (keskinde boş).
String orificeDimLabel(T t, String edge) => switch (edge) {
      OrificeEdge.round => t('Yuvarlatma yarıçapı r', 'Edge radius r'),
      OrificeEdge.bevel => t('Pah derinliği t', 'Bevel depth t'),
      OrificeEdge.thick => t('Plaka kalınlığı t', 'Plate thickness t'),
      _ => '',
    };

/// [d0] çaplı delik için makul başlangıç kenar ölçüsü (m).
double orificeDefaultDim(String edge, double d0) => switch (edge) {
      OrificeEdge.round => 0.1 * d0,
      OrificeEdge.bevel => 0.1 * d0,
      OrificeEdge.thick => 0.5 * d0,
      _ => 0,
    };

/// Doğrulama: orifis eklenmiş kopya bir kez çözülür.
class OrificeCheck {
  final double qBefore, qAfter;

  /// Orifisin yeni debideki basınç kaybı [Pa] (K·ρ·v²/2).
  final double dpAfter;
  final String? error;

  const OrificeCheck(this.qBefore, this.qAfter, this.dpAfter, {this.error});
}

/// [linkId] borusuna [d0] çaplı orifis ekleyip ağı bir kez çözer. Kenar biçimi [edge],
/// kenar ölçüsü [dim] (m) ve pah açısı [psi] (derece).
Future<OrificeCheck> verifyOrifice(Network net, String linkId, double d0, double qBefore,
    {double pAtm = pAtmStd,
    int t = 0,
    Future<NetRun> Function(Network n)? runner,
    String edge = OrificeEdge.sharp,
    double dim = 0,
    double psi = 45}) async {
  final copy = net.copy();
  final l = copy.link(linkId);
  if (l == null) return OrificeCheck(qBefore, double.nan, double.nan, error: 'link');
  final fit = NetFitting(kind: 'orifice', name: 'Orifis', value: d0, edge: edge, edgeDim: dim, bevel: psi);
  l.fittings = [...l.fittings, fit];
  final run = await (runner ?? (n) => runNetwork(n, pAtm: pAtm))(copy);
  final r = run.results;
  if (r == null || !r.ok) {
    return OrificeCheck(qBefore, double.nan, double.nan, error: run.unavailable ?? 'run');
  }
  final q = r.linkValue(linkId, 'flow', t.clamp(0, math.max(0, r.periods - 1)));
  final v = q.abs() / (math.pi * l.diam * l.diam / 4);
  final dp = fit.kFor(l.diam) * net.fluid.rho * v * v / 2;
  return OrificeCheck(qBefore, q, dp);
}

/// Boyutlandırma sayfası (seçili boru, güncel sonuç).
Future<void> showOrificeSizer(BuildContext context, NetEditor ed, String linkId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
      child: _OrificeSheet(ed: ed, linkId: linkId),
    ),
  );
}

class _OrificeSheet extends StatefulWidget {
  const _OrificeSheet({required this.ed, required this.linkId});
  final NetEditor ed;
  final String linkId;

  @override
  State<_OrificeSheet> createState() => _OrificeSheetState();
}

class _OrificeSheetState extends State<_OrificeSheet> {
  double? _dp = 0.5e5;
  String _edge = OrificeEdge.sharp;
  double? _dim = 0;
  double _psi = 45;
  OrificeSize? _size;
  OrificeCheck? _check;
  bool _busy = false;
  bool _tried = false;

  NetEditor get ed => widget.ed;

  double get _q => ed.run?.results?.linkValue(widget.linkId, 'flow', ed.t) ?? double.nan;

  /// Girdi değişti: eski sonucu sil.
  void _reset(VoidCallback f) => setState(() {
        f();
        _size = null;
        _check = null;
        _tried = false;
      });

  bool get _ready =>
      _dp != null && (_edge == OrificeEdge.sharp || (_dim ?? 0) > 0) && (_edge != OrificeEdge.bevel || (_psi > 0 && _psi < 90));

  Future<void> _compute() async {
    final l = ed.net.link(widget.linkId);
    if (l == null || !_ready) return;
    final dim = _dim ?? 0;
    final s = sizeOrifice(diam: l.diam, q: _q, dp: _dp!, rho: ed.net.fluid.rho, edge: _edge, dim: dim, psi: _psi);
    setState(() {
      _tried = true;
      _size = s;
      _check = null;
      _busy = s != null;
    });
    if (s == null) return;
    final ch = await verifyOrifice(ed.net, widget.linkId, s.d0, _q,
        pAtm: ed.atmPa, t: ed.t, edge: _edge, dim: dim, psi: _psi);
    if (!mounted || !identical(_size, s)) return;
    setState(() {
      _check = ch;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final tt = Theme.of(context).textTheme;
    final l = ed.net.link(widget.linkId);
    if (l == null) return const SizedBox.shrink();
    Widget kv(String a, String b) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [Expanded(child: Text(a)), Text(b, style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600))]),
        );
    final s = _size, ch = _check;
    final range = orificeBetaRange(l.diam, edge: _edge, dim: _dim ?? 0, psi: _psi);
    final issue = s == null
        ? null
        : orificeIssueText(orificeIssue(s.d0, l.diam, edge: _edge, dim: _dim ?? 0, psi: _psi));
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(t('Orifis boyutlandırma · ${l.id}', 'Orifice sizing · ${l.id}'), style: tt.titleMedium),
          const SizedBox(height: 4),
          Text(
              t('Çözülen debide istenen basınç kaybını veren orifis çapı (K = K₀/β⁴). Sonuç bir hesap çalıştırmasıyla doğrulanır.',
                  'Orifice diameter that gives the target pressure drop at the solved flow (K = K₀/β⁴). The result is checked with one solver run.'),
              style: tt.bodySmall),
          const SizedBox(height: 12),
          kv(t('Çözülen debi', 'Solved flow'), fmtQ(context, 'flow', _q.abs())),
          kv(t('Boru iç çapı', 'Pipe inner diameter'), fmtQ(context, 'diameter', l.diam)),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const ValueKey('orifice.edge'),
            initialValue: _edge,
            isExpanded: true,
            decoration: InputDecoration(labelText: t('Kenar biçimi', 'Edge type'), border: const OutlineInputBorder()),
            items: [for (final e in OrificeEdge.all) DropdownMenuItem(value: e, child: Text(orificeEdgeLabel(t, e)))],
            onChanged: _busy
                ? null
                : (v) => _reset(() {
                      _edge = v ?? OrificeEdge.sharp;
                      _dim = orificeDefaultDim(_edge, l.diam * 0.5);
                    }),
          ),
          const SizedBox(height: 10),
          if (_edge != OrificeEdge.sharp) ...[
            UnitField(
              key: ValueKey('orifice.dim.$_edge'),
              quantity: 'diameter',
              si: _dim,
              label: orificeDimLabel(t, _edge),
              min: 0,
              minExclusive: true,
              enabled: !_busy,
              onChanged: (v) => _reset(() => _dim = v),
            ),
            const SizedBox(height: 10),
          ],
          if (_edge == OrificeEdge.bevel) ...[
            NumField(
              key: const ValueKey('orifice.psi'),
              value: _psi,
              label: t('Pah açısı ψ', 'Bevel angle ψ'),
              suffix: '°',
              min: 0,
              max: 89,
              minExclusive: true,
              enabled: !_busy,
              onChanged: (v) => _reset(() => _psi = v),
            ),
            const SizedBox(height: 10),
          ],
          UnitField(
            quantity: 'pressure',
            si: _dp,
            label: t('Hedef basınç kaybı (fark)', 'Target pressure drop (difference)'),
            min: 0,
            minExclusive: true,
            enabled: !_busy,
            onChanged: (v) => _reset(() => _dp = v),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.calculate_outlined),
            label: Text(t('Hesapla ve doğrula', 'Compute and verify')),
            onPressed: _busy || !_ready ? null : _compute,
          ),
          if (_tried && s == null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                range.$1 >= range.$2
                    ? t('Bu kenar ölçüsü bu boruya sığmıyor; ölçüyü küçültün.',
                        'This edge dimension does not fit in this pipe; reduce it.')
                    : t('Bu hedef, β = ${t.n(range.$1, 2)}…${t.n(range.$2, 2)} aralığındaki bir orifisle elde edilemiyor (ya da borudan akış geçmiyor).',
                        'This target cannot be reached with an orifice in β = ${t.n(range.$1, 2)}…${t.n(range.$2, 2)} (or there is no flow in the pipe).'),
                style: tt.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (s != null) ...[
            const SizedBox(height: 12),
            SectionTitle(t('Sonuç', 'Result')),
            kv(t('Orifis çapı d₀', 'Orifice diameter d₀'), fmtQ(context, 'diameter', s.d0)),
            kv(t('Çap oranı β', 'Diameter ratio β'), t.n(s.beta, 4)),
            kv(t('Gereken K (boru hızına göre)', 'Required K (pipe velocity)'), t.n(s.kReq, 3)),
            kv(t('Borudaki hız', 'Pipe velocity'), fmtQ(context, 'velocity', s.v)),
            if (issue != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${t('Uyarı', 'Warning')}: ${t(issue.$1, issue.$2)}', style: tt.bodySmall),
              ),
          ],
          if (ch != null) ...[
            const SizedBox(height: 8),
            SectionTitle(t('Doğrulama çalıştırması', 'Verification run')),
            if (ch.error != null)
              Text(t('Hesap çalıştırılamadı.', 'The solver run failed.'))
            else ...[
              kv(t('Orifisli debi', 'Flow with orifice'), fmtQ(context, 'flow', ch.qAfter.abs())),
              kv(t('Debi değişimi', 'Flow change'),
                  '${t.n((ch.qAfter.abs() / ch.qBefore.abs() - 1) * 100, 1)} %'),
              kv(t('Orifis kaybı (yeni debide)', 'Orifice drop (at the new flow)'), fmtQ(context, 'pressure', ch.dpAfter)),
              kv(t('Hedeften sapma', 'Deviation from target'),
                  _dp == null ? '–' : '${t.n((ch.dpAfter / _dp! - 1) * 100, 1)} %'),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  t('Orifis eklendiğinde debi azalabilir (sabit debili pompa/talep yoksa); bu yüzden yeni debideki kayıp hedeften farklı olabilir. Gerekirse sonucu uygulayıp yeniden boyutlandırın.',
                      'Adding the orifice can reduce the flow (unless a fixed-flow pump or demand sets it), so the drop at the new flow can differ from the target. Apply and size again if needed.'),
                  style: tt.bodySmall,
                ),
              ),
            ],
          ],
          if (s != null && ch != null && ch.error == null) ...[
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: () {
                ed.edit((m) {
                  final x = m.link(widget.linkId);
                  if (x == null) return;
                  x.fittings = [
                    ...x.fittings,
                    NetFitting(
                        kind: 'orifice',
                        name: t('Orifis', 'Orifice'),
                        value: s.d0,
                        edge: _edge,
                        edgeDim: _edge == OrificeEdge.sharp ? 0 : _dim ?? 0,
                        bevel: _psi)
                  ];
                });
                Navigator.pop(context);
              },
              child: Text(t('Orifisi boruya ekle', 'Add the orifice to the pipe')),
            ),
          ],
        ]),
      ),
    );
  }
}
