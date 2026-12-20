/// Ağ modülü iletileri: hesap öncesi/sonrası kontroller, içe aktarma uyarıları.
/// Saf Dart; metin TR + EN birlikte taşınır, arayüz dile göre seçer.
library;

/// İleti önemi.
enum Severity {
  /// Hesap yapılamaz (çözüm öncesi engel ya da çözüm geçersiz).
  error,

  /// Sonuç alınır ama mühendislik sınırı / şüpheli durum.
  warning,

  /// Bilgi / öneri.
  info,
}

/// Tek bir ileti; [ref] sorunlu öğenin kimliği (düğüm, bağlantı, eğri, desen) — çizimde
/// vurgulamak için. [kind]: `node` | `link` | `curve` | `pattern` | `` (genel).
class NetIssue {
  final Severity severity;
  final String code;
  final String tr;
  final String en;
  final String ref;
  final String kind;

  /// EPS'de iletinin ait olduğu zaman (s); -1 zaman bağımsız.
  final int t;

  const NetIssue(this.severity, this.code, this.tr, this.en,
      {this.ref = '', this.kind = '', this.t = -1});

  String text(bool isTr) => isTr ? tr : en;

  @override
  String toString() => '[${severity.name}] $code ${ref.isEmpty ? '' : '($ref) '}$en';
}
