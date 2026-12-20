// Ağ modülü testleri için ortak yardımcılar (test değil; `_test` soneki yok).
import 'package:walc/modules/network/net_issue.dart';
import 'package:walc/modules/network/net_run.dart';

/// Motoru gerçekten çalıştırır; hesap öncesi hata ya da motor yoksa açıklayıcı hata atar.
Future<NetRun> mustRun(NetRun r) async {
  if (r.unavailable != null) throw StateError('EPANET unavailable: ${r.unavailable}');
  if (r.blocked) {
    throw StateError('pre-check errors: ${r.pre.where((i) => i.severity == Severity.error).join('; ')}');
  }
  return r;
}

/// Göreli fark (b ≠ 0).
double rel(double a, double b) => ((a - b) / b).abs();
