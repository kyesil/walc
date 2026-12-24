import 'package:material_ui/material_ui.dart';

import '../modules/registry.dart';
import 'common.dart';

/// Modül başına kısa kılavuz: (modül kimliği, TR adımlar, EN adımlar).
/// Metinler modüllerin yaptığını anlatır; yeni yetenek eklenince burası da güncellenmeli.
const helpGuides = <(String, List<String>, List<String>)>[
  (
    'friction',
    [
      'Hattı sırayla kurun: boru, dirsek, vana, redüksiyon ve diğer elemanlar.',
      'Akışkanı, sıcaklığı ve debiyi girin; toplam kayıp, hızlar ve pompa basma yüksekliği anında hesaplanır.',
      'İzometrik çizimde hız veya kayıp renklendirmesi ve belirli aralıklarla kayıp işaretleri açılabilir.',
      'Çizim görünümü 3B, şematik veya teknik izometri olabilir; teknik izometride ölçüler, kotlar ve malzeme listesi numaraları yazar.',
      'Hız uyarıları hat rolüne göre (emme, basma, cazibeli) hız bantlarıyla verilir; bantlar ve öneri eşikleri Ayarlar\'dan değiştirilir.',
      'Fazla kayıp önerileri (çap büyütme, vana değişimi vb.) hattı yeniden hesaplayarak gerçek kazancı gösterir.',
      'Basınçlar Ayarlar\'daki referansa göre gösterge veya mutlak girilir ve gösterilir.',
      'Rapor PDF (kâğıt boyu, yazı ölçeği, firma ve logo ayarlardan), CSV ve xlsx olarak alınır; izometrik çizim görüntü olarak kopyalanabilir.',
    ],
    [
      'Build the line in order: pipes, elbows, valves, reducers and other elements.',
      'Enter fluid, temperature and flow; total loss, velocities and pump head are computed immediately.',
      'The isometric view can colour by velocity or loss and mark the loss at fixed intervals.',
      'The drawing can be 3D, schematic or a technical isometric with dimensions, elevations and material list numbers.',
      'Velocity warnings use the velocity band of the line role (suction, discharge, gravity); the bands and advice thresholds are changed in Settings.',
      'Loss-reduction advice (upsizing, valve swaps, etc.) recalculates the line to show the real gain.',
      'Pressures are entered and shown as gauge or absolute according to the reference in Settings.',
      'The report is available as PDF (paper size, font scale, company and logo from Settings), CSV and xlsx; the isometric drawing can be copied as an image.',
    ],
  ),
  (
    'single',
    [
      'Çözülecek bilinmeyeni seçin: basınç kaybı, debi, çap veya uzunluk.',
      'Akışkanı veritabanından seçin ya da yoğunluk ve viskoziteyi elle girin. Kinematik viskozite alanların altında gösterilir: '
          'cSt = cP / (g/cm³ cinsinden yoğunluk); viskozite tablosu cSt veriyorsa yoğunlukla çarparak cP\'ye çevirin.',
      'Darcy-Weisbach (Colebrook) veya Hazen-Williams kullanılır; yerel kayıplar ΣK ile eklenir.',
      'Hız ve kavitasyon gibi mühendislik sınırları sonuçta uyarı olarak gösterilir.',
      'Basınç alanları ve sonuçları Ayarlar\'daki gösterge/mutlak referansını izler.',
      'Sonuçlar PDF, CSV ve xlsx olarak alınır; sonuç alanı görüntü olarak kopyalanabilir.',
    ],
    [
      'Choose the unknown to solve: pressure drop, flow, diameter or length.',
      'Pick the fluid from the database or enter density and viscosity yourself. The kinematic viscosity is shown under the fields: '
          'cSt = cP / (density in g/cm³); if a viscosity table gives cSt, multiply by the density to get cP.',
      'Darcy-Weisbach (Colebrook) or Hazen-Williams is used; minor losses are added with ΣK.',
      'Engineering limits such as velocity and cavitation are shown as warnings in the result.',
      'Pressure fields and results follow the gauge/absolute reference in Settings.',
      'Results are available as PDF, CSV and xlsx; the result area can be copied as an image.',
    ],
  ),
  (
    'gas',
    [
      'Gazı veya doğal gaz bileşimini seçin; standart koşul Ayarlar\'dan gelir.',
      'Kendi gazınızı tanımlayıp "Gazlarım"a kaydedebilirsiniz; kayıtlı gazlar tüm projelerde ve Gaz özellikleri aracında seçilir.',
      'Giriş basıncını, debiyi ve boru bilgisini girin; uygun izotermal akış denklemi seçilebilir.',
      'Hatta bir kısılma (vana / orifis) varsa ağız çapı ve Cd ile tanımlayın; kısılmada boğulma olursa sınır debi bildirilir.',
      'Kontrol vanasını Kv/Cv ve xT ile tanımlayın; debiden gereken Kv/Cv de hesaplanır (IEC 60534-2-1).',
      'Kendi gazınıza kritik sıcaklık ve basınç girerseniz gerçek gaz çarpanı hesaplanır; girmezseniz Z = 1 alınır ve bu ekranda yazılır. Gaz karışımından da doldurabilirsiniz.',
      'Boğulma (ses hızı) ve yüksek hız durumları uyarı olarak işaretlenir.',
      'Basınçlar Ayarlar\'daki referansa (ve atmosfer basıncına) göre gösterge veya mutlak gösterilir.',
      'Sonuçlar PDF, CSV ve xlsx olarak alınır; sonuç alanı görüntü olarak kopyalanabilir.',
    ],
    [
      'Choose the gas or a natural gas composition; the standard condition comes from Settings.',
      'You can define your own gas and save it to "My gases"; saved gases can be picked in every project and in the Gas properties tool.',
      'Enter inlet pressure, flow and pipe data; a suitable isothermal flow equation can be chosen.',
      'If the line has a restriction (valve / orifice), describe it by bore and Cd; if it chokes, the limiting flow is reported.',
      'Describe a control valve by Kv/Cv and xT; the Kv/Cv needed for a flow can be solved too (IEC 60534-2-1).',
      'Give your own gas a critical temperature and pressure to get a real-gas factor; without them Z = 1 is used and the screen says so. You can also fill it from a mixture.',
      'Choked (sonic) flow and high velocity are flagged as warnings.',
      'Pressures are shown as gauge or absolute according to the reference (and atmospheric pressure) in Settings.',
      'Results are available as PDF, CSV and xlsx; the result area can be copied as an image.',
    ],
  ),
  (
    'network',
    [
      'Düğüm, boru, rezervuar, tank, pompa ve vanaları çizin; özellikleri dokununca açılan panelden girin.',
      'Seçili borunun ucundaki tutamağı başka bir düğüme sürükleyerek boruyu o düğüme bağlayın.',
      'Yan panelde Özellikler, Tablolar ve Sonuçlar bölümleri vardır. Tablolar\'da düğüm, boru, pompa ve vana girdileri '
          'hücrede düzenlenir, sıralanır, süzülür; bir sütun toplu değiştirilebilir.',
      'Boru başı ve boru sonu yerel kayıp katsayıları (K) ayrı girilir; boru et kalınlığı, ağırlığı ve akışkan hacmi malzeme verisinden gösterilir.',
      'Hesap öncesi kontroller eksik veya çelişkili verileri listeler.',
      'Çözüm EPANET 2.3 motoruyla yapılır; süreli simülasyon ve basınca bağlı talep desteklenir. Süren hesap İptal ile durdurulabilir.',
      'Sonuç tabloları sıralanabilir ve süzülebilir; ağ hız veya basınca göre renklendirilir. Profil grafiği hidrolik eğim çizgisini '
          '(HGL) ve enerji çizgisini (EGL) birlikte gösterir.',
      'Akışı çizim yönünün tersine olan borular tek tek ya da topluca çevrilebilir; düz borularda sonuçlar geçerli kalır.',
      'Seçili boruda orifis boyutlandırma: hedef debi için gereken orifis çapı bulunur, ağ yeniden çözülerek doğrulanır ve boruya eklenebilir.',
      'Orifis keskin, yuvarlatılmış, pahlı veya kalın plakalı olabilir. Çizim izometrik görünümde de düzenlenir; yeni düğümler seçtiğiniz kotta eklenir.',
      'Basınçlar Ayarlar\'daki gösterge/mutlak referansıyla gösterilir.',
      'EPANET INP dosyaları içe ve dışa aktarılabilir; sonuçlar PDF, CSV ve xlsx olarak alınır, çizim görüntü olarak kopyalanabilir. '
          'Ağ başına tek sıvı akışkan çözülür.',
    ],
    [
      'Draw nodes, pipes, reservoirs, tanks, pumps and valves; edit properties in the panel that opens on tap.',
      'Drag the handle at the end of a selected pipe onto another node to reconnect the pipe to it.',
      'The side panel has Properties, Tables and Results sections. In Tables, node, pipe, pump and valve inputs are '
          'edited in the cells, sorted and filtered; a whole column can be changed at once.',
      'Minor loss coefficients (K) at the pipe start and at the pipe end are entered separately; pipe wall thickness, weight and fluid volume are shown from the material data.',
      'Pre-run checks list missing or conflicting data.',
      'The solution uses the EPANET 2.3 engine; extended-period and pressure-driven demand runs are supported. A running calculation can be stopped with Cancel.',
      'Result tables can be sorted and filtered; the network is coloured by velocity or pressure. The profile chart shows the hydraulic grade line '
          '(HGL) together with the energy grade line (EGL).',
      'Pipes whose flow runs against the drawing direction can be flipped one by one or all at once; for plain pipes the results stay valid.',
      'Orifice sizing on a selected pipe: the orifice bore for a target flow is found, checked by solving the network again, and can be added to the pipe.',
      'An orifice can be sharp, rounded, bevelled or a thick plate. The drawing can be edited in the isometric view too; new nodes are added at the elevation you choose.',
      'Pressures are shown with the gauge/absolute reference from Settings.',
      'EPANET INP files can be imported and exported; results are available as PDF, CSV and xlsx, and the drawing can be copied as an image. '
          'One liquid per network is solved.',
    ],
  ),
  (
    'pump',
    [
      'Pompa eğrisi noktalarını girin, kütüphaneden seçin veya eğri görselinden sayısallaştırın; sayısallaştırıcıda debi ve basma eksenleri logaritmik olabilir.',
      '"Pompalarım" kütüphanesi cihaz düzeyindedir: eklediğiniz pompalar tüm projelerde kullanılabilir. Bir pompa dosya (JSON) olarak '
          'verilip başka bir cihazda içe aktarılabilir.',
      'Sistem eğrisini statik yük ve kayıplarla kurun; çalışma noktası kesişimden bulunur. Sabit debili pompada debi hacimsel veya kütlesel girilebilir.',
      'NPSH, güç ve verim sonuçları çalışma noktasında verilir; emme ve basma ağzı basınçları da gösterilir.',
      'Çark çapı aralığı verilirse grafikte çark zarfı çizilir; eş-verim çizgileri benzerlik yasalarıyla türetilir. Ölçülmüş başka çapların eğrilerini de eklerseniz aradaki çaplar bunlardan hesaplanır.',
      'Sayısallaştırıcı eğik çekilmiş görseli düzeltir, verim ve NPSHr eğrilerini de aynı görselden okur. İsterseniz görsel projede saklanır.',
      'Bir boru ağı projesinin sistem eğrisi de kullanılabilir; ağ çözülür, emme ve basma basınçları aktarılır.',
      'Sonuçlar PDF ve xlsx olarak alınır; her grafik görüntü olarak kopyalanabilir.',
    ],
    [
      'Enter pump curve points, pick one from the library or digitise a curve image; the digitiser can use logarithmic flow and head axes.',
      'The "My pumps" library is device level: pumps you add can be used in every project. A pump can be exported as a file (JSON) '
          'and imported on another device.',
      'Build the system curve from static head and losses; the duty point is the intersection. For a fixed-flow pump the flow can be given as volume or mass flow.',
      'NPSH, power and efficiency are reported at the duty point, together with the suction and discharge port pressures.',
      'With an impeller diameter range the chart draws the impeller envelope; iso-efficiency lines follow from the affinity laws. If you add measured curves for other diameters, the diameters in between are computed from them.',
      'The digitiser corrects a skewed picture and reads the efficiency and NPSHr curves from the same picture. The picture can be kept in the project.',
      'The system curve can also come from a pipe network project: the network is solved and its suction and discharge pressures are used.',
      'Results are available as PDF and xlsx; every chart can be copied as an image.',
    ],
  ),
  (
    'channel',
    [
      'Kesiti seçin: kısmi dolu boru, açık kanal veya savak.',
      'Eğim, pürüzlülük ve derinlik ya da debiyi girin; diğeri hesaplanır.',
      'Ölçekli kesit çizimi ve derinlik–debi eğrisi sonuçla birlikte gösterilir; kesit ve savak çizimi görüntü olarak kopyalanabilir.',
      'Sonuçlar PDF, CSV ve xlsx olarak alınır.',
    ],
    [
      'Choose the section: partially full pipe, open channel or weir.',
      'Enter slope, roughness and depth or flow; the other is computed.',
      'A scaled section drawing and a depth–flow curve accompany the result; the section and weir drawings can be copied as images.',
      'Results are available as PDF, CSV and xlsx.',
    ],
  ),
  (
    'tank',
    [
      'Tank biçimini ve ölçülerini girin; hacim ve kalibrasyon tablosu çıkar.',
      'Doldurma ve boşaltma sürelerini debi veya çıkış ağzına göre hesaplayın.',
      'Isıl genleşme hesabı ayrı bölümdedir; değerler birim çeviriciye gönderilip sonuç geri alınabilir.',
      'Sonuçlar PDF, CSV ve xlsx olarak alınır; tank görünümü görüntü olarak kopyalanabilir.',
    ],
    [
      'Enter the tank shape and dimensions; volume and a calibration table follow.',
      'Compute filling and draining times from flow or from the outlet.',
      'Thermal expansion has its own section; values can be sent to the unit converter and the result taken back.',
      'Results are available as PDF, CSV and xlsx; the tank view can be copied as an image.',
    ],
  ),
  (
    'convert',
    [
      'Kategoriyi seçin, bir değer yazın; tüm birimler birlikte güncellenir.',
      'Kutulara basit işlemler de yazılabilir (ör. 2*3,5); hızlı çarpan düğmeleri ×2, ×3, ×4, ×5, ×10 ve ×1000\'dir.',
      'Kayıt defterindeki her satıra not eklenebilir; kayıt defteri PDF olarak açılır veya yazdırılır.',
    ],
    [
      'Choose a category and type a value; all units update together.',
      'Simple arithmetic can be typed into the boxes too (e.g. 2*3.5); the quick multiplier buttons are ×2, ×3, ×4, ×5, ×10 and ×1000.',
      'Each line of the log can carry a note; the log can be opened as a PDF or printed.',
    ],
  ),
  (
    'gasprops',
    [
      'Gazı, basıncı ve sıcaklığı girin; yoğunluk, viskozite ve sıkıştırılabilirlik çarpanı hesaplanır.',
      '"Gazlarım"a kaydedilen gazlar da seçilebilir ve tüm gazlar tablosunda listelenir; tablolar xlsx olarak alınır.',
    ],
    [
      'Enter gas, pressure and temperature; density, viscosity and compressibility factor are computed.',
      'Gases saved to "My gases" can be picked too and are listed in the all-gases table; the tables export to xlsx.',
    ],
  ),
  (
    'db',
    [
      'Akışkan, boru malzemesi ve ölçüsü, bağlantı parçası ve vana kayıtlarını inceleyin.',
      'Kendi kayıtlarınızı ekleyebilir, JSON olarak dışa ve içe aktarabilirsiniz. Yerleşik kayıtlar değişmez.',
      'Akışkan, boru ve eleman sekmelerinde CSV dışa ve içe aktarma ile CSV şablonu vardır. Hatalı hücresi olan satır '
          'satır/sütun/neden ile bildirilir ve hiç alınmaz.',
      'Eklediğiniz bağlantı parçaları tüm projelerde eleman seçicinin "Benim" grubunda görünür.',
    ],
    [
      'Browse fluid, pipe material and size, fitting and valve records.',
      'Add your own records and export or import them as JSON. Built-in records do not change.',
      'The Fluids, Pipes and Fittings tabs have CSV export and import and a CSV template. A row with an invalid cell '
          'is reported with line/column/reason and is not imported at all.',
      'Fittings you add appear in the "Mine" group of the fitting picker in every project.',
    ],
  ),
];

/// Genel kullanım ipuçları (TR, EN).
const helpBasics = <(String, String)>[
  (
    'Birimi değiştirmek için alanın veya sonucun yanındaki birime dokunun. Kayıtlı değer değişmez.',
    'Tap the unit next to a field or result to change it. The stored value does not change.',
  ),
  ('Bir sonuca uzun basınca değeri panoya kopyalanır.', 'Long-press a result to copy its value to the clipboard.'),
  (
    'Varsayılan birimler, ondalıklar ve rapor seçenekleri Ayarlar\'dadır.',
    'Default units, decimals and report options are in Settings.',
  ),
  (
    'Basınç referansı (gösterge/mutlak) ve yerel atmosfer basıncı Ayarlar\'dadır; hesaplar mutlak basınçla yapılır, '
        'giriş ve gösterim seçilen referansla olur.',
    'The pressure reference (gauge/absolute) and the local atmospheric pressure are in Settings; calculations use absolute '
        'pressure, entry and display follow the chosen reference.',
  ),
  (
    'Ayarlar\'da tek boru modülünün hız uyarı sınırları ile sürtünme modülünün emme, basma ve cazibeli hat hız bantları ve öneri eşikleri ayrı ayrı düzenlenir.',
    'In Settings, the single pipe module\'s velocity warning limits and the friction module\'s suction, discharge and gravity line velocity bands and advice thresholds are edited separately.',
  ),
  (
    'Kütüphaneye eklediğiniz bağlantı elemanının tanımı projeye kopyalanır. Kütüphanedeki kaydı değiştirmek veya silmek eski projelerin sonucunu değiştirmez.',
    'The definition of a fitting you add to the library is copied into the project. Changing or deleting the library record does not change the results of existing projects.',
  ),
  (
    'Raporlar PDF olarak alınır; tablolar CSV veya xlsx olarak dışa verilebilir. Rapor başlığına logo Ayarlar\'dan eklenir (PNG veya JPEG, en çok 300 KB).',
    'Reports are produced as PDF; tables can be exported as CSV or xlsx. A header logo is added in Settings (PNG or JPEG, at most 300 KB).',
  ),
  (
    'Çizim ve sonuç kartlarındaki görüntü düğmesi kartı resim olarak kopyalar (web) veya paylaşır (telefon).',
    'The image button on drawing and result cards copies the card as a picture (web) or shares it (phone).',
  ),
  (
    'Ayarlar\'daki "Tüm ayarları varsayılana döndür" birimleri, referansı, hız sınırlarını, eşikleri ve rapor seçeneklerini sıfırlar; '
        'projeler etkilenmez, firma, hazırlayan ve logo isteğe bağlı korunur.',
    '"Reset all settings to defaults" in Settings resets units, reference, velocity limits, thresholds and report options; '
        'projects are not affected, and company, author and logo can optionally be kept.',
  ),
  (
    'Uygulama çevrimdışı çalışır. Oturum açılırsa projeler çalışma alanıyla eşitlenir.',
    'The app works offline. When signed in, projects sync with the workspace.',
  ),
];

/// Doğrulama özeti (ayrıntı: docs/VALIDATION.md).
const helpValidation = <(String, String, String, String)>[
  (
    'Şebeke motoru',
    'EPANET 2.3.5 motor testi 52/52 geçti: motorun kendi Net1 referans çıktısıyla değer değer karşılaştırma '
        '(en büyük fark 0,00003 ft), Net1–3 süreklilik ve kütle dengesi, elle hesaplanan 14 vaka '
        '(tek boru, paralel, üç rezervuar, pompa çalışma noktası, basınç düşürücü ve debi kontrol vanası, tank, çekvalf vb.).',
    'Network engine',
    'EPANET 2.3.5 engine test passed 52/52: value-by-value comparison with the engine\'s own Net1 reference output '
        '(largest difference 0.00003 ft), Net1–3 continuity and mass balance, 14 hand-calculated cases '
        '(single pipe, parallel, three reservoirs, pump duty point, pressure-reducing and flow-control valves, tank, check valve, etc.).',
  ),
  (
    'Şebeke doğrulama vakaları',
    'Araştırmadaki 57 sıvı şebeke vakasından 13\'ü ve 2 tek boru vakası motorla yeniden kuruldu. En kötü sapma %1,70 '
        '(15 km benzin hattı, gereken giriş basıncı); diğerleri %0,72 ve altında. Fark, motorun Colebrook-White yerine '
        'Swamee-Jain yaklaşımını ve 32,2 ft/s² yerçekimini kullanmasından gelir. Tolerans türbülanslı akışta %2, laminerde %1.',
    'Network validation cases',
    '13 of the 57 liquid network cases in the research and 2 single-pipe cases were rebuilt with the engine. Worst deviation '
        '1.70% (15 km gasoline line, required inlet pressure); the others 0.72% or less. The difference comes from the engine using '
        'the Swamee-Jain approximation instead of Colebrook-White and 32.2 ft/s² gravity. Tolerance 2% turbulent, 1% laminar.',
  ),
  (
    'Tek boru ve şebeke uyumu',
    'Tek boru çekirdeği ile şebeke motoru türbülanslı akışta en çok %1,26 ayrışır (sınır %2). INP içe aktar → dışa aktar → çöz '
        'gidiş-dönüşünde Net1 ve Net2\'de yük farkı 1e-4 m\'nin altında, Net3\'te 1,45e-4 m ve debide en çok %0,11.',
    'Single pipe and network agreement',
    'The single-pipe core and the network engine differ by at most 1.26% in turbulent flow (limit 2%). In the INP import → export → solve '
        'round trip, head differences are below 1e-4 m for Net1 and Net2, 1.45e-4 m for Net3, and at most 0.11% in flow.',
  ),
  (
    'Gaz',
    'Hidrojen vakasında yaklaşık %5–6 sapma vardır: kayıttaki sonuçlar yaklaşık 0,018 sürtünme katsayısı gerektirir, kayıtlı '
        '0,05 mm pürüzlülük ise 0,0202 verir (0,03 mm kayıttaki sonucu verir); yani kaynak girdileri tutarsızdır, test sapmayı belgeler. '
        'Bir vakadaki %0,3–2 fark, kaynaktaki yazılım koşusunun kayıtta yazandan farklı bir standart koşul (25 °C) kullanmasından gelir; '
        'o koşulla aynı denklemler 30 değerin 28\'ini 0,5 psi, kalan ikisini 0,9 psi içinde verir. Grafikten okunan değerlere tolerans %1,2\'dir. Gaz şebekesi gerektiren vakalar uygulanmadı.',
    'Gas',
    'The hydrogen case deviates by about 5–6%: the recorded results need a friction factor of about 0.018 while the recorded '
        '0.05 mm roughness gives 0.0202 (0.03 mm reproduces the record), so the source inputs are inconsistent; the test documents the deviation. '
        'The 0.3–2% difference in another case comes from the source\'s software run using a different standard condition (25 °C) than recorded; '
        'with that base the same equations reproduce 28 of the 30 values within 0.5 psi and the other two within 0.9 psi. Values read from a graph are held to 1.2%. Cases that need a gas network are not implemented.',
  ),
  (
    'Diğer çekirdekler',
    'Tek boru, pompa, açık kanal ve tank çekirdekleri yayımlanmış doğrulama vakaları ve çözümlü örneklerle test edilir; '
        'girdileri yeniden kurulamayan birkaç tek boru vakası atlandı.',
    'Other cores',
    'The single pipe, pump, open channel and tank cores are tested against published validation cases and worked examples; '
        'a few single-pipe cases whose inputs could not be rebuilt were skipped.',
  ),
  (
    'Doğrulanmayanlar',
    'Uygulama gerçek telefon ve tablette denenmedi; mobil platformlardan biri için derleme hiç yapılmadı. Su darbesi, iki fazlı akış ve gaz şebekesi '
        'motor sınırları gereği doğrulanamaz. Sonuçlar ön tasarım içindir; kesin seçimde üretici verisi ve emniyet payı kullanın.',
    'Not verified',
    'The app has not been tried on real phones and tablets; one of the mobile platforms has never been built. Water hammer, two-phase flow and gas networks '
        'cannot be validated because of engine limits. Results are for preliminary design; use manufacturer data and safety margins for final selection.',
  ),
];

/// Uygulama içi yardım: genel ipuçları, modül kılavuzları ve doğrulama özeti.
/// [initialModule] verilirse o modülün kılavuzu açık başlar ve görünür olacak şekilde kaydırılır
/// (ör. `HelpPage(initialModule: 'pump')`).
class HelpPage extends StatefulWidget {
  const HelpPage({super.key, this.initialModule});

  final String? initialModule;

  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  final _initialKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.initialModule != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _initialKey.currentContext;
        if (c != null && c.mounted) Scrollable.ensureVisible(c, alignment: 0.05);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final initialModule = widget.initialModule;
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final known = {for (final m in modules) m.id: m};
    final body = TextStyle(fontSize: 15, height: 1.4, color: cs.onSurface);

    Widget bullet(String s) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8, right: 10),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: cs.secondary, shape: BoxShape.circle),
            ),
          ),
          Expanded(child: Text(s, style: body)),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(t('Yardım ve doğrulama', 'Help and validation'))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            // kısa, sabit içerik: hepsi bir kerede kurulur, böylece açık başlayan kılavuza kaydırılabilir
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionTitle(t('Başlarken', 'Getting started')),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [for (final (tr, en) in helpBasics) bullet(t(tr, en))],
                      ),
                    ),
                  ),
                  SectionTitle(t('Modüller', 'Modules')),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (final (id, tr, en) in helpGuides)
                          if (known[id] != null)
                            ExpansionTile(
                              key: id == initialModule ? _initialKey : PageStorageKey('help-$id'),
                              initiallyExpanded: id == initialModule,
                              minTileHeight: 56,
                              leading: Icon(known[id]!.icon, color: known[id]!.accent(cs)),
                              title: Text(
                                known[id]!.title(t),
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(known[id]!.desc(t), maxLines: 2, overflow: TextOverflow.ellipsis),
                              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              expandedCrossAxisAlignment: CrossAxisAlignment.start,
                              children: [for (final s in (t.isTr ? tr : en)) bullet(s)],
                            ),
                      ],
                    ),
                  ),
                  SectionTitle(t('Doğrulama', 'Validation')),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      t(
                        'Hesapların neye karşı denendiğinin özeti. Sayılar otomatik testlerin son koşusundan alınmıştır.',
                        'Summary of what the calculations are checked against. Figures come from the latest run of the automated tests.',
                      ),
                      style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant, height: 1.35),
                    ),
                  ),
                  for (final (trH, trB, enH, enB) in helpValidation)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t(trH, enH), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 6),
                            Text(t(trB, enB), style: body),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
