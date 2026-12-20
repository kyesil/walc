/// Pompa modülü — arayüz yardımcıları: iki dilli uyarı metinleri, grafik
/// verisi/biçimi üretimi, birim kısayolları. (Sayfa, rapor ve kütüphane ortak.)
library;

import 'dart:math' as math;

import '../../core/settings.dart';
import '../../core/units.dart' as u;
import '../../ui/common.dart';
import '../../ui/unit_field.dart';
import 'pump_chart.dart';
import 'pump_core.dart';
import 'pump_doc.dart';
import 'pump_family.dart';
import 'pump_network.dart';

/// Alan birimi: belgede saklı tercih, yoksa ayar varsayılanı.
String unitOf(PumpDoc d, AppSettings s, String field, String quantity) {
  final id = d.units[field];
  if (id != null && u.quantities[quantity]?.find(id) != null) return id;
  return s.unitFor(quantity);
}

/// SI → görüntü çarpanı (ofsetsiz büyüklükler).
double unitFactor(String quantity, String unitId) => u.quantity(quantity).unit(unitId).fromSi(1);

/// Birim sembolü.
String unitSym(String quantity, String unitId) => u.unitSymbol(quantity, unitId);

/// Çalışma noktası uyarısı metni.
String dutyWarningText(T t, DutyWarning w) => switch (w) {
      DutyWarning.noIntersection => t('Pompa ve sistem eğrisi kesişmiyor.',
          'Pump and system curves do not intersect.'),
      DutyWarning.shutoffBelowStatic => t(
          'Kapama basıncı statik yükün altında: pompa bu sisteme su basamaz.',
          'Shut-off head is below the static head: the pump cannot deliver into this system.'),
      DutyWarning.multipleIntersections => t(
          'Eğri birden fazla noktada kesişiyor (düşen eğri); büyük debili kararlı nokta seçildi.',
          'Curves intersect more than once (drooping curve); the stable higher-flow point is used.'),
      DutyWarning.unstableRegion => t(
          'Çalışma noktası eğrinin yükselen (kararsız) bölgesinde.',
          'Operating point is on the rising (unstable) part of the curve.'),
      DutyWarning.belowMinFlow => t('Asgari debi çizgisinin solunda: ısınma, titreşim riski.',
          'Left of the minimum flow line: overheating and vibration risk.'),
      DutyWarning.leftOfPor => t('Tercih edilen çalışma bölgesinin solunda (BEP\'in çok altında).',
          'Left of the preferred operating region (well below BEP).'),
      DutyWarning.rightOfPor => t('Tercih edilen çalışma bölgesinin sağında (BEP\'in üstünde).',
          'Right of the preferred operating region (above BEP).'),
      DutyWarning.runOut => t(
          'Eğrinin son noktasının ötesinde (run-out): değerler uç dışı tahmin; kavitasyon ve motor aşırı yükü riski.',
          'Beyond the last curve point (run-out): extrapolated values; cavitation and motor overload risk.'),
      DutyWarning.headBelowStatic => t('Sabit basma statik yükün altında: akış olmaz.',
          'Fixed head is below the static head: no flow.'),
      DutyWarning.negativeHead => t('Gereken basma negatif: hat pompasız akar.',
          'Required head is negative: the line flows without a pump.'),
      DutyWarning.noEfficiency => t('Verim bilinmiyor: mil gücü hesaplanmadı.',
          'Efficiency unknown: shaft power not calculated.'),
    };

/// Önem: true = hata/kırmızı, false = uyarı/turuncu, null = bilgi.
bool? dutyWarningSevere(DutyWarning w) => switch (w) {
      DutyWarning.noIntersection ||
      DutyWarning.shutoffBelowStatic ||
      DutyWarning.headBelowStatic =>
        true,
      DutyWarning.noEfficiency || DutyWarning.multipleIntersections => null,
      _ => false,
    };

/// Eğri tablo sorunu metni.
String curveIssueText(T t, CurveIssue i) => switch (i) {
      CurveIssue.tooFewPoints => t('En az iki farklı debide nokta girin (kapama noktası dahil 4–10 önerilir).',
          'Enter points at two or more different flows (4–10 including shut-off recommended).'),
      CurveIssue.negativeValue => t('Negatif değer var.', 'There is a negative value.'),
      CurveIssue.duplicateFlow => t('Aynı debi birden fazla kez girilmiş; ortalaması alındı.',
          'The same flow appears more than once; values were averaged.'),
      CurveIssue.etaOutOfRange => t('Verim %0–100 aralığında olmalı.', 'Efficiency must be 0–100 %.'),
      CurveIssue.risingHead => t('Basma debiyle artıyor (düşen eğri): kararsız çalışma olabilir.',
          'Head rises with flow (drooping curve): operation may be unstable.'),
      CurveIssue.noShutoff => t('Kapama (Q = 0) noktası yok: eğri sıfıra doğru uzatıldı.',
          'No shut-off (Q = 0) point: the curve was extended towards zero.'),
    };

/// Belge sorunu metni.
String pumpIssueText(T t, PumpIssue i) => switch (i) {
      PumpIssue.noCurve => t('Pompa eğrisi yok: kütüphaneden seçin, noktaları yazın ya da görselden alın.',
          'No pump curve yet: pick from the library, type the points or digitise a picture.'),
      PumpIssue.noSystem => t('Sistem eğrisi tanımlı değil.', 'System curve is not defined.'),
      PumpIssue.projectMissing => t(
          'Seçili sürtünme projesi bulunamadı; son kaydedilen sistem eğrisi kullanılıyor.',
          'The selected friction project was not found; the last saved system curve is used.'),
      PumpIssue.designBelowStatic => t('Tasarım basması statik yükten küçük.',
          'Design head is lower than the static head.'),
    };

/// Arama biçimi etiketi.
String searchModeText(T t, SearchMode m) => switch (m) {
      SearchMode.asIs => t('Olduğu gibi', 'As is'),
      SearchMode.speed => t('Devir ayarı', 'Speed change'),
      SearchMode.trim => t('Çark kırpma', 'Impeller trim'),
    };

/// Yöntem etiketi.
String fitText(T t, FitMethod m) => switch (m) {
      FitMethod.auto => t('Otomatik (eğri noktalardan geçer)', 'Automatic (passes through points)'),
      FitMethod.linear => t('Doğrusal', 'Linear'),
      FitMethod.quadratic => t('Parabol (en küçük kareler)', 'Parabola (least squares)'),
      FitMethod.cubic => t('3. derece (en küçük kareler)', 'Cubic (least squares)'),
      FitMethod.spline => t('Kübik spline', 'Cubic spline'),
      FitMethod.pchip => t('Şekil koruyan kübik', 'Shape-preserving cubic'),
    };

/// Grafik eksen biçimi.
ChartFmt chartFmt(T t, AppSettings s, PumpDoc d) {
  final qu = unitOf(d, s, 'cq', 'flow');
  final hu = unitOf(d, s, 'ch', 'head');
  final pu = unitOf(d, s, 'cp', 'power');
  return ChartFmt(
    qk: unitFactor('flow', qu),
    hk: unitFactor('head', hu),
    pk: unitFactor('power', pu),
    qUnit: unitSym('flow', qu),
    hUnit: unitSym('head', hu),
    pUnit: unitSym('power', pu),
    dia: (v) => fmtSi(t, s, 'diameter', v),
    num: (v, dg) => t.n(v, dg),
    labels: [
      t('Debi', 'Flow'),
      t('Basma', 'Head'),
      t('Verim', 'Efficiency'),
      'NPSHr',
      t('Mil gücü', 'Shaft power'),
      t('Sistem', 'System'),
      t('Pompa', 'Pump'),
      'BEP',
      t('Çalışma noktası', 'Operating point'),
      t('Ø maks', 'Ø max'),
      'Ø min',
    ],
  );
}

/// Hesap sonucundan grafik verisi. [backdrop]: altta soldurulmuş görsel
/// (yalnız eğri modunda ve tek pompada çizilir).
PumpChartData chartData(PumpCalc c, {int n = 90, ChartBackdrop? backdrop}) {
  final qMax = c.qAxisMax;
  final st = c.state;
  final sys = c.system;
  final d = c.duty;
  List<(double, double)> sample(double Function(double) f, double to) =>
      [for (var i = 0; i <= n; i++) (to * i / n, f(to * i / n))];
  final pumpTo = st?.qLimit ?? 0;
  List<(double, double)>? opt(double? Function(double) f, double to) {
    if (st == null || to <= 0) return null;
    final out = <(double, double)>[];
    for (var i = 0; i <= n; i++) {
      final q = to * i / n;
      final v = f(q);
      if (v != null) out.add((q, v));
    }
    return out.isEmpty ? null : out;
  }

  final combined = c.combined;
  final fixed = c.doc.kind != 'curve';
  final env = c.envelope;
  return PumpChartData(
    qMax: qMax,
    envUpper: env?.upper,
    envLower: env?.lower,
    iso: [for (final l in c.isoLines) (l.eta, l.points)],
    backdrop: c.doc.kind == 'curve' && combined == null ? backdrop : null,
    pump: st == null ? const [] : sample(st.headAt, pumpTo),
    base: st != null && (st.ratio - 1).abs() > 1e-6
        ? sample(st.curve.headAt, st.curve.qMax)
        : null,
    members: combined == null
        ? const []
        : [
            for (final p in {...combined.pumps}) sample(p.headAt, p.qLimit),
          ],
    combined: combined == null ? null : sample(combined.headAt, combined.qLimit),
    system: sys == null ? null : sample(sys.headAt, qMax),
    eta: combined == null ? opt((q) => st!.etaAt(q), st?.qEnd ?? 0) : null,
    npshr: combined == null ? opt((q) => st!.npshrAt(q), st?.qEnd ?? 0) : null,
    power: combined == null ? opt((q) => st!.shaftPowerAt(q, c.doc.rho), st?.qEnd ?? 0) : null,
    op: d != null && d.ok ? (d.q, d.h) : null,
    bep: combined == null && st?.bepQ != null ? (st!.bepQ!, st.headAt(st.bepQ!)) : null,
    por: combined == null ? d?.porRange : null,
    minFlow: combined == null && !fixed ? d?.minFlow : null,
    raw: c.rawCurve == null || combined != null ? null : sample(c.rawCurve!.headAt, c.rawCurve!.qMax),
    family: c.family == null || combined != null
        ? const []
        : [
            for (final m in c.family!.members)
              () {
                final f = c.family!.stateAt(m.diameterM, speedRatio: c.doc.speedRatio);
                return (m.diameterM, sample(f.headAt, f.qEnd));
              }()
          ],
    // ara değer eğrisinin noktaları ölçüm değildir: işaretlenmez
    marks: st == null || combined != null || c.diaMethod == DiameterMethod.interpolated
        ? const []
        : [for (final p in st.curve.points) (p.q * st.ratio, p.h * st.ratio * st.ratio)],
    headAt: combined != null
        ? (q) => q <= combined.qLimit ? combined.headAt(q) : null
        : st == null
            ? null
            : (q) => q <= st.qLimit ? st.headAt(q) : null,
    sysAt: sys?.headAt,
    etaAt: st == null || combined != null ? null : (q) => q <= st.qEnd ? st.etaAt(q) : null,
    npshrAt: st == null || combined != null ? null : (q) => q <= st.qLimit ? st.npshrAt(q) : null,
    powerAt: st == null || combined != null
        ? null
        : (q) => q <= st.qLimit ? st.shaftPowerAt(q, c.doc.rho) : null,
  );
}

/// Tek satır özet (ana sayfa kartı / başlık şeridi).
String dutyLine(T t, AppSettings s, PumpCalc c) {
  final d = c.duty;
  if (d == null || !d.ok) return '';
  final parts = [
    fmtSi(t, s, 'flow', d.q),
    fmtSi(t, s, 'head', d.h),
    if (d.eta != null) 'η ${t.n(d.eta! * 100, 1)} %',
    if (d.shaftPowerW != null) fmtSi(t, s, 'power', d.shaftPowerW!),
  ];
  return parts.join(' · ');
}

/// Özgül hız metni (bilgi).
String? specificSpeedText(T t, PumpCalc c) {
  final d = c.duty, st = c.state;
  if (d == null || !d.ok || st == null || st.effectiveSpeed <= 0 || c.combined != null) return null;
  final bq = st.bepQ ?? d.q;
  final nq = specificSpeed(st.effectiveSpeed, bq, st.headAt(bq));
  if (!nq.isFinite) return null;
  final kind = nq < 25
      ? t('yavaş (radyal)', 'low (radial)')
      : nq < 60
          ? t('orta (radyal/karışık)', 'medium (radial/mixed)')
          : nq < 150
              ? t('hızlı (karışık akışlı)', 'high (mixed flow)')
              : t('eksenel', 'axial');
  return t('Özgül hız nq ≈ ${t.n(nq, 0)} — $kind', 'Specific speed nq ≈ ${t.n(nq, 0)} — $kind');
}

/// Kesir → yüzde metni.
String pct(T t, double f, [int dg = 1]) => '${t.n(f * 100, dg)} %';

/// Güvenli maksimum.
double maxOf(Iterable<double> v) => v.isEmpty ? 0 : v.reduce(math.max);

/// Geçerli çaptaki eğrinin nasıl bulunduğu (ekran, PDF ve xlsx).
String diaMethodText(T t, AppSettings s, PumpCalc c) {
  String f(double m) => 'Ø ${fmtSi(t, s, 'diameter', m)}';
  final d = c.doc;
  final now = d.dia > 0 ? f(d.dia * d.diaRatio) : '${t('Çap', 'Diameter')} ${t.n(d.diaRatio * 100, 1)} %';
  final (lo, hi) = c.diaBracket ?? (d.dia, d.dia);
  final trim = d.etaTrim > 0 && d.diaRatio < 1
      ? t(' Kırpma verim kaybı: çapın her %10 küçülmesinde ${t.n(d.etaTrim * 100, 1)} puan.',
          ' Trim efficiency loss: ${t.n(d.etaTrim * 100, 1)} points per 10 % diameter reduction.')
      : '';
  return switch (c.diaMethod) {
    DiameterMethod.reference => t('Yöntem: girilen eğri, çap değişikliği yok.', 'Method: entered curve, no diameter change.'),
    DiameterMethod.measured => t('Yöntem: $now çapında ölçülmüş eğri.', 'Method: curve measured at $now.'),
    DiameterMethod.interpolated => t('Yöntem: $now, ölçülmüş ${f(lo)} ve ${f(hi)} eğrileri arasında ara değer.',
        'Method: $now, interpolated between the curves measured at ${f(lo)} and ${f(hi)}.'),
    DiameterMethod.affinityNearest => t(
        'Yöntem: $now ölçülmüş çap aralığının dışında; en yakın ölçümden (${f(lo)}) benzeşim yasasıyla.$trim',
        'Method: $now is outside the measured diameters; affinity laws from the nearest measurement (${f(lo)}).$trim'),
    DiameterMethod.affinity => t('Yöntem: $now, tek eğriden benzeşim yasasıyla (yaklaşık).$trim',
        'Method: $now, affinity laws from a single curve (approximate).$trim'),
  };
}

/// Uygulanan eğri ayarı metni (ayar yoksa boş).
String adjustText(T t, AppSettings s, PumpDoc d) => !d.hasAdjust
    ? ''
    : t('Eğri ayarı: kaydırma ${d.adjH > 0 ? '+' : ''}${fmtSi(t, s, 'head', d.adjH)}, eğrilik ${t.n(d.adjK * 100, 1)} %',
        'Curve adjustment: shift ${d.adjH > 0 ? '+' : ''}${fmtSi(t, s, 'head', d.adjH)}, curvature ${t.n(d.adjK * 100, 1)} %');

/// Ağ okuma hatası metni.
String netPumpErrorText(T t, NetPumpError e) => switch (e) {
      NetPumpError.pumpMissing => t('Seçili pompa bu ağda yok.', 'The selected pump is not in this network.'),
      NetPumpError.blocked => t('Ağ hesaplanamıyor: Boru ağı modülünde hataları giderin.',
          'The network cannot be calculated: fix its errors in the Pipe network module.'),
      NetPumpError.unavailable => t('Ağ hesap motoru bu cihazda açılamadı.', 'The network engine could not be started on this device.'),
      NetPumpError.failed => t('Ağ çözülemedi.', 'The network could not be solved.'),
      NetPumpError.noFlow => t('Bu pompa ağ çözümünde kapalı ya da debi vermiyor.',
          'This pump is closed or delivers no flow in the network solution.'),
    };
