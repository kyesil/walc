# Ağ analizi modülü (lane N)

Boru şebekesi çizimi ve EPANET 2.3 (lane E motoru) ile çözümü. Saf Dart çekirdek, SI birimleri.
Ayrı bir Dart şebeke çözücüsü yoktur: her hesap `lib/engine/epanet.dart` üzerinden EPANET'te yapılır.

## Dosyalar

| Dosya | Görev |
|---|---|
| `net_model.dart` | Ağ modeli (`Project.ext['network']`), JSON, düzenleme işlemleri (böl, birleştir, araya ekle, kopyala, aynala) |
| `inp_writer.dart` | Model → INP (her zaman `UNITS LPS`, `PRESSURE METERS`); öykünmeler |
| `inp_reader.dart` | INP → model (tüm birim sistemleri, bilinmeyen bölümler uyarıyla atlanır) |
| `net_checks.dart` | Hesap öncesi/sonrası kontroller, sağlık raporu |
| `net_results.dart` | Motor JSON'u → SI sonuçlar, satırlar, özet, tablo sütunları, motor iletileri TR/EN |
| `net_run.dart` | Tek giriş: kontrol → INP → motor → sonuç → kontrol |
| `net_samples.dart` | 11 özgün örnek (`buildFor(isTr)`: hazır metinler arayüz dilinde) |
| `net_issue.dart` | İleti tipi (önem, kod, TR/EN, öğe kimliği) |
| `net_editor.dart` | Düzenleyici durumu (ChangeNotifier): seçim, araç, geri al/yinele (JSON anlık görüntü), hesap/iptal, taban karşılaştırma, renk aralığı, HGL yolu |
| `net_canvas.dart` | CustomPainter tuval + dokunmatik etkileşim (kaydır/yakınlaştır, araçlar, sürükle, kutu seçimi), mini harita, renk ölçeği |
| `net_hover.dart` | Fare balonu: öğe kimliği, ana girdiler, sonuçlar (yalnız fare; dokunmatikte panel) |
| `orifice_loss.dart` | Orifis kayıp bağıntıları (F04-17…21): keskin, yuvarlatılmış, pahlı, kalın; düz boru / farklı çıkış çapı / boşaltma |
| `net_orifice.dart` | Orifis boyutlandırma (her kenar türü), tek çalıştırmayla doğrulama, boyutlandırma sayfası |
| `net_pdf_drawing.dart` | Rapor çizimi: vektör çizgi, sembol ve seçilebilir metin (raster yok) |
| `net_props.dart` | Özellik paneli: düğüm, bağlantı, çoklu seçim (toplu düzenleme), ağ ayarları |
| `net_curves.dart` | Eğri / desen / kontrol düzenleyicileri, XY grafik çizici, birimsiz sayı alanı |
| `net_results_view.dart` | Lejant, zaman çubuğu, iletiler, sıralanır/süzülür tablolar, grafikler (HGL, pompa noktası, zaman serisi), senaryo karşılaştırma |
| `net_report.dart` | Tablo biçimlendirme (arayüz/CSV/PDF ortak), sonuç ve zaman serisi CSV, PDF rapor (bölüm kimlikleri `network.*`) |
| `network_page.dart` | Sayfa: telefonda tuval + araç çubuğu + sürüklenir alt panel; ≥700 px yan panel; ≥1100 px geniş panel |

## Araştırma kavramı → EPANET eşlemesi

| Araştırma kavramı | EPANET karşılığı | Not |
|---|---|---|
| Tank/rezervuar (seviye + yüzey basıncı) | `[RESERVOIRS]`, yük = z + seviye + p/(ρg) | F05-4 |
| Uç basınç düğümü | `[RESERVOIRS]`, yük = z + p/(ρg) | |
| Seviyesi değişen tank | `[TANKS]` (süreli simülasyon) | |
| Düğüm talebi, çıkış (+) / giriş (−) | `[DEMANDS]` (negatif talep = dış besleme) | |
| Boru çekvalfi (AG-059) | boru durumu `CV` | |
| Kapalı boru | `Closed` | |
| Bağlantı elemanları, K / Cv / Kv / orifis bileşenleri | borunun toplam yerel kayıp K'sı | F04-14: K = 2.592e9·A²/Kv², Kv = 0.865·Cv; orifis K = K₀/β⁴ (F04-17…21, `orifice_loss.dart`) |
| Boru başı / boru sonu K (`K`, `Ke`; elemanlarda `pos`) | ikisinin toplamı `totalK` = kStart + kEnd, `[PIPES]` MinorLoss | ayrı girilir, saklanır, gösterilir; yön çevirmede yer değiştirir. Aynı çaplı boruda ikisi de boru hızıyla çarpıldığından toplam tam eşdeğerdir |
| Sabit kayıplı bileşen | `PBV` | |
| Eğri kayıplı bileşen | `GPV` + kayıp eğrisi | |
| Sprinkler K | düğüm emitter katsayısı | K_SI [m³/s/√Pa] → C = K_SI·√(ρg)·1000 [L/s/√m] |
| Pompa: eğri | `HEAD` eğrisi (1, 3 veya çok noktalı) | |
| Pompa: sabit güç | `POWER` (kW) | |
| Pompa: sabit debi | KAPALI kısa boru + uç birleşimlerde ±Q talebi; gereken basma = H_basma − H_emme | F06-1; uçlar birleşim olmalı |
| Pompa: sabit basma artışı | iki noktalı neredeyse düz eğri (0; 1.0001H), (100 m³/s; 0.99H) | debi 100 m³/s'i aşamaz |
| Sabit verim | iki noktalı düz verim eğrisi | |
| Vanalar | PRV / PSV (geri basınç) / PBV / FCV / TCV / GPV / PCV | |
| Yük kaybı yöntemi | D-W (varsayılan) / H-W / C-M | ε saklanır; C ve n boru başına girilir ya da ε'dan tahmin edilir |
| Pürüzsüz boru (ε = 0) | D-W pürüzlülüğü 1e-6 mm yazılır | EPANET ε ≤ 0'ı reddeder (hata 202); 1e-6 mm sonucu etkilemez |
| Akışkan | `VISCOSITY` (≤1e-3 ise gerçek m²/s), `SPECIFIC GRAVITY` = ρ/1000 | ağ başına tek akışkan |
| NPSHa | (p_atm + p_emme − p_v)/(ρg) | F06-7; EPANET yükü enerji yükü olduğundan v²/2g ayrıca eklenmez |

EPANET'te karşılığı olmayanlar: akışkan bölgeleri (AG-112), gaz şebekeleri, sıcaklığa bağlı özellik değişimi.
Boru başı ve sonu K'ları modelde ayrıdır; EPANET'e boru başına tek yerel kayıp olarak (toplam) yazılır,
bu yüzden sonuçlarda başta ve sonda ayrı yük kaybı görülmez (toplam kayıp doğrudur).
Motorun "friction factor" çıktısı toplam kayıptan geri hesaplandığı için yerel kaybı da içerir; `net_results.dart`
bu payı (ΣK·D/L) düşer, tablodaki f yalnız boru sürtünmesidir.

## Orifis türleri

| Kenar | Bağıntı | Ölçü | Sınır (dışında uyarı) |
|---|---|---|---|
| Keskin | F04-18 | – | 0 < d₀ < D |
| Yuvarlatılmış (lüle) | F04-19 | yarıçap r | d₀ + 2r ≤ D |
| Pahlı | F04-20 | derinlik t, açı ψ | d₀ + 2t·tanψ ≤ D, t ≤ d₀ |
| Kalın plaka | F04-21 | kalınlık t | t > 1,4·d₀: K₀ t/d₀ = 1,4 değerinde tutulur, delik sürtünmesi eklenmez |

JSON'da kenar alanları (`eg`, `ed`, `psi`, `d2`) yalnız varsayılandan farklıysa yazılır; eski kayıtlar keskin
kenarlı açılır. Yuvarlatma ve pah sınırları, kaynak tabloda değer verilmeyen hücrelerden çıkarılmıştır.

## Doğrulama kaydı

- Motorun yerel kayıp sabiti 0.02517'dir: yerel kayıp, g = 9,80665 ile elle hesaptan %0,094 küçük çıkar.
- `test/v4_n_valid_test.dart`: kalan 41 sıvı vakasından 13'ü tam, 5'i kısmen kuruldu, 23'ü girdi eksikliğinden
  kurulamadı (testte `skip` ve nedeni). Yuvarlama bandı dışındaki her değer "bilinen sapma" olarak kilitlidir.
- Orifis verisi `test/v4_n_orifice_data.dart` içindedir; sapma sütunu ayrı bir hesapla üretilmiştir.

## Birimler

INP her zaman L/s, m, mm (çap ve D-W pürüzlülüğü), basınç ayarları m sıvı sütunudur. Model SI'dır
(m³/s, m, Pa). Basınç Pa = m·ρ·g (akışkanın gerçek yoğunluğuyla). İçe aktarmada ABD birimleri
(CFS/GPM/MGD/IMGD/AFD, psi, ft, in) SI'ya çevrilir.

## Arayüz notları

- Dokunma: tek parmak boşlukta kaydırır, düğümde (Seç aracı) taşır; iki parmak yakınlaştırır; uzun basma /
  sağ tık bağlam menüsü (özellikler, yön çevir, böl, pompa/vana ekle, kopyala/yapıştır, sil). Fare tekerleği yakınlaştırır.
- Tuval yalnız `paintTick` ile yeniden çizilir (kaydırma/sürükleme sayfayı yeniden kurmaz); 545 borulu ızgara
  testte ~4 ms/kare kayıt süresi (N-PAGE-07).
- Düzenleme sonuçları geçersiz kılar: lejantta ve panelde "eski" uyarısı gösterilir (AG-149).
- İzometrik görünüm kotları düşey eksende gösterir ve düzenlenebilir. Bir ekran noktası izdüşümde bir doğruya
  karşılık gelir; dokunuş, seçilen "çizim kotu" düzleminde yorumlanır (`NetEditor.isoPlane`, sol alttaki düğme;
  oturum durumu, kaydedilmez). Yeni düğüm bu kota eklenir. Taşıma kotu değiştirmez (öteleme düzlemden bağımsız
  çözülür); kot özellik panelinden değişir. Boru bölme, borunun ekrandaki en yakın noktasını kullanır. Ekranda üst
  üste düşen ama kotları farklı düğümler birleştirilmez. Serbest etiketlerin kotu yoktur (z = 0).
- Fare balonu basma, kaydırma ve yakınlaştırmada gizlenir.
- Hesap iptali (`NetEditor.cancelRun` → `EpanetCancelToken`, `runNetwork(cancel:)`): web'de motor Worker'ı
  sonlandırılıp yenisi açılır; masaüstü/test Node çalıştırıcısında süreç öldürülür; Android/iOS'ta (FFI, ayrı
  isolate) yerel çağrı kesilemez: kullanıcı hemen serbest kalır, arka plandaki çağrı biter, belleğini bırakır ve
  sonucu ayrıştırılmadan atılır. Ana iş parçacığı yedeği (Worker açılamazsa) durdurulamaz. İptalde önceki sonuç kalır.

## Eksikler / sınırlar

- Kural tabanlı kontroller (`[RULES]`) ham metin olarak taşınır; birimleri dosyanınkidir.
- Su kalitesi, sızıntı, `[TAGS]`, `[BACKDROP]` içe aktarılmaz (uyarı verilir).
