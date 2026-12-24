# Walculator

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/brand/logo-dark.svg">
  <img src="docs/brand/logo.svg" width="360" alt="Walculator logo">
</picture>

Boru, pompa, gaz hattı, kanal ve tank için ücretsiz, açık kaynak akışkan hesapları. Tarayıcıda ve Android'de çalışır (iOS kodu var, henüz derlenmedi). Hesaplar cihazınızda yapılır; kurulu uygulama internet istemez. Reklam ve izleme yok. Türkçe ve İngilizce.

**[Tanıtım ve canlı demo](https://walc.yesil.dev)** · **[Uygulamayı aç](https://walc.yesil.dev/app/)** · **[Destek ol](https://walc.yesil.dev/donate?from=site)** · [English](README.md)

<p>
  <img src="site/assets/screens/friction-desk-tr-light.webp" width="400" alt="Sürtünme kaybı modülü">
  <img src="site/assets/screens/network-desk-tr-light.webp" width="400" alt="EPANET ile çözülen boru ağı">
</p>

## Ne yapar

| Modül | Amacı |
| --- | --- |
| Sürtünme kaybı | Hattı parça parça kurun: kayıplar, hızlar, pompa basma yüksekliği, te kolları, 3B veya teknik izometrik çizim, malzeme listesi, gerçek kazancı gösteren öneriler |
| Boru ağı | Ağı çizin, EPANET 2.3.5 ile çözün: pompa, vana, tank, 24 saatlik simülasyon, INP içe ve dışa aktarma |
| Pompa | Çalışma noktası, NPSH, devir ve çark değişimi, seri ve paralel pompalar, eğriyi resimden okuma |
| Tek boru | Basınç kaybı, debi, çap veya uzunluğu bulur |
| Gaz hattı | Yedi denklemle izotermal gaz akışı, gerçek gaz çarpanı, boğulma |
| Kanal ve tank | Manning, savaklar, tank hacmi, dolma ve boşalma süresi |
| Araçlar | Birim çevirici, gaz özellikleri, akışkan, boru, bağlantı elemanı ve vana veritabanları |

Raporlar PDF, Excel ve CSV olarak alınır.

## Ne yapmaz

Döngülü gaz ağı, su darbesi, iki fazlı akış ve yangın yönetmeliğine uygunluk kontrolü yok. Sonuçlar ön tasarım içindir; can ve mal güvenliğini etkileyen her tasarımı yetkili bir mühendis doğrulamalıdır. Sonuçların nasıl sınandığı ve bilinen sapmalar: [docs/VALIDATION.md](docs/VALIDATION.md). Planlananlar: [docs/ROADMAP.md](docs/ROADMAP.md).

## Çalıştırma

[Flutter](https://docs.flutter.dev/get-started/install) (Dart 3.14 veya üzeri) ve Node 20 veya üzeri gerekir.

```
npm install
npm run build      # tanıtım sayfası, uygulama ve yönetim paneli -> dist/
npm run dev        # http://localhost:3000, uygulama /app/, panel /panel/
```

Telefon: `cd app && flutter run`. Dağıtım, mimari ve imzalama: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md). Katkı: [CONTRIBUTING.md](CONTRIBUTING.md).

## Lisans

[GPL-3.0](LICENSE). `engine/third_party/epanet` altındaki EPANET motoru MIT lisanslıdır. Diğer bileşenler: [THIRD_PARTY.md](THIRD_PARTY.md).

Geliştiren: [yesil.dev](https://yesil.dev), Claude ile birlikte.
