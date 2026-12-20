/// Ağı EPANET 2.3 ile çözer: hesap öncesi kontrol → INP → motor → SI sonuçlar →
/// hesap sonrası kontrol. Arayüz ve testler bu tek giriş noktasını kullanır.
library;

import '../../engine/epanet.dart';
import 'inp_writer.dart';
import 'net_checks.dart';
import 'net_issue.dart';
import 'net_model.dart';
import 'net_results.dart';

/// Bir çözüm denemesinin sonucu.
class NetRun {
  /// Çözülen model (çağrı anındaki kopya).
  final Network net;

  /// Hesap öncesi iletiler.
  final List<NetIssue> pre;

  /// Motor sonucu (hesap öncesi hata varsa veya motor yoksa null).
  final NetResults? results;

  /// Hesap sonrası iletiler (motor uyarıları dahil).
  final List<NetIssue> post;

  /// Motor yüklenemediyse nedeni.
  final String? unavailable;

  /// Üretilen INP metni (dışa aktarma / hata ayıklama).
  final String inp;

  /// Kullanıcı hesabı iptal etti (motor durduruldu; [results] null).
  final bool cancelled;

  const NetRun(this.net, this.pre, this.results, this.post, this.unavailable, this.inp, {this.cancelled = false});

  bool get ok => results?.ok == true;
  bool get blocked => pre.any((i) => i.severity == Severity.error);
  List<NetIssue> get issues => [...pre, ...post];
}

/// [net]'i çözer. [headlossOverride] karşılaştırma çalıştırması için yöntemi değiştirir.
/// [pAtm] yerel atmosfer basıncı (Pa, mutlak; ayarlardan) — NPSHa ve buharlaşma kontrolü.
/// [cancel] iptal edilirse motor durdurulur ve `cancelled == true` olan bir sonuç döner.
Future<NetRun> runNetwork(Network net,
    {String? headlossOverride, double pAtm = pAtmStd, EpanetCancelToken? cancel}) async {
  final model = net.copy();
  if (headlossOverride != null) model.options.headloss = headlossOverride;
  final pre = preChecks(model);
  if (pre.any((i) => i.severity == Severity.error)) {
    return NetRun(model, pre, null, const [], null, '');
  }
  final out = writeInp(model);
  try {
    final engine = await Epanet.instance();
    if (cancel?.isCancelled == true) throw const EpanetCancelled();
    final r = await engine.runWithCancel(out.text, cancel: cancel);
    final res = NetResults.fromRaw(r.raw, model, emulatedDemand: out.emulatedDemand, pAtm: pAtm);
    return NetRun(model, pre, res, postChecks(model, res), null, out.text);
  } on EpanetCancelled {
    return NetRun(model, pre, null, const [], null, out.text, cancelled: true);
  } on EpanetUnavailable catch (e) {
    return NetRun(model, pre, null, const [], e.message, out.text);
  }
}
