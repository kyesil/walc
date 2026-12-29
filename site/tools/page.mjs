// The page as a template: every sentence in English and Turkish, every demo number a value from the
// engine run (tools/data.mjs). tools/build.mjs writes site/index.html (English) and site/tr/index.html
// (Turkish): one static page per language, so both can be indexed. Edit here, never in the output.
import { logo } from './logo.mjs';
import { BANDS, band, drawNetwork, num } from '../assets/demo/view.js';
import { DEMANDS, M_TO_BAR, MAINS, SPEEDS } from '../assets/demo/model.js';

const esc = (s) => s.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

/** the marks on the link badges: the app's own icon and GitHub's mark (the stores use their official badge files) */
const MARKS = {
  web: '<img src="/favicon.svg" width="28" height="28" alt="">',
  github: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12"/></svg>',
};

/** pipe sizes: outside diameter in mm (EN 10255), for the drawing to scale */
const OUTSIDE = { 50: 60.3, 65: 76.1, 80: 88.9, 100: 114.3 };

export function page(d, head, lang = 'en') {
  const pick = (en, tr) => (lang === 'tr' ? tr : en);
  /** an element in the page's language; en and tr may hold inline markup */
  const t = (tag, attrs, en, tr) => `<${tag}${attrs ? ` ${attrs}` : ''}>${pick(en, tr)}</${tag}>`;
  /** an attribute in the page's language */
  const at = (name, en, tr) => `${name}="${esc(pick(en, tr))}"`;
  const n = (x, k) => [num(x, k, 'en'), num(x, k, 'tr')];
  /** a value, written the way each language writes numbers */
  const v = (x, k, unit = '') => { const [e, r] = n(x, k); return t('span', '', `${e}${unit}`, `${r}${unit}`); };
  const st = d.story;
  const [diffEn, diffTr] = n(d.diff.kwh, 0);
  const [pctEn, pctTr] = n(d.diff.pct, 0);
  const more = n(st[80].kwh - st[100].kwh, 0);
  const part = n(((st[50].kwh - st[65].kwh) / (st[50].kwh - st[80].kwh)) * 100, 0);
  const APP = '/app/', SRC = 'https://github.com/kyesil/walc';
  const IOS = `https://apps.apple.com/${lang === 'tr' ? 'tr/' : ''}app/walculator/id6849903152`;
  const PLAY = `https://play.google.com/store/apps/details?id=dev.yesil.walc${lang === 'tr' ? '&amp;hl=tr' : ''}`;

  /** the film: its on-screen text is Turkish, so only the Turkish page has it */
  const chapters = [[0, '0:00', 'Sürtünme kaybı'], [18, '0:18', 'Çapı büyütmenin kazancı'], [24, '0:24', 'Boru şebekesi'], [31.5, '0:31', 'Pompa ve yıllık enerji'], [40, '0:40', 'Boru, akışkan ve vana verileri'], [45, '0:45', 'EPANET ile karşılaştırma']];
  const film = lang !== 'tr' ? '' : `
  <section class="section" id="film" aria-labelledby="film-h">
    <div class="wrap grid grid--top film">
      <div class="span-5">
        <div class="section-head">
          <h2 id="film-h">Bir dakikada Walculator</h2>
          <p>Bir hidrofor hattı parça parça kuruluyor, ardından şebeke ve pompa hesabı geliyor. Video müziklidir, konuşma yoktur.</p>
        </div>
        <ul class="film__list">
          ${chapters.map(([at, time, name]) => `<li><button type="button" class="film__ch" data-at="${at}"><span class="film__time">${time}</span>${name}</button></li>`).join('\n          ')}
        </ul>
        <p class="film__credits"><a href="assets/film/credits.txt">Müzik ve ses künyesi</a></p>
      </div>
      <div class="span-6 start-7 film__stage">
        <div class="film__frame"><video class="film__video" controls playsinline preload="none" width="720" height="1280" poster="assets/film/poster.webp" src="assets/film/walculator-tr.mp4" aria-label="Walculator tanıtım videosu, 1 dakika"></video>
        <button type="button" class="film__play" aria-label="Videoyu oynat" hidden><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M8 5.2v13.6L19 12z" fill="currentColor"/></svg></button></div>
      </div>
    </div>
  </section>
`;

  /** one screenshot, light and dark, in the page's language */
  const shot = (name, w, h, alt, altTr, extra = '') => `<picture>
              <source media="(prefers-color-scheme: dark)" srcset="assets/screens/${name}-${lang}-${name === 'card-report' ? 'light' : 'dark'}.webp">
              <img src="assets/screens/${name}-${lang}-light.webp" width="${w}" height="${h}" ${alt ? at('alt', alt, altTr) : 'alt=""'}${extra}>
            </picture>`;
  /** a hero piece: the small file on a phone, big (a file ending) above it */
  const piece = (name, w, h, big, extra) => `<picture>
              <source media="(max-width: 639px) and (prefers-color-scheme: dark)" srcset="assets/screens/${name}-${lang}-dark-s.webp">
              <source media="(max-width: 639px)" srcset="assets/screens/${name}-${lang}-light-s.webp">
              <source media="(prefers-color-scheme: dark)" srcset="assets/screens/${name}-${lang}-dark${big}.webp">
              <img src="assets/screens/${name}-${lang}-light${big}.webp" width="${w}" height="${h}" alt=""${extra}>
            </picture>`;
  const screen = (name, alt, altTr) => `<picture>
            <source media="(max-width: 639px) and (prefers-color-scheme: dark)" srcset="assets/screens/${name}-phone-${lang}-dark.webp" width="390" height="720">
            <source media="(max-width: 639px)" srcset="assets/screens/${name}-phone-${lang}-light.webp" width="390" height="720">
            <source media="(prefers-color-scheme: dark)" srcset="assets/screens/${name}-desk-${lang}-dark.webp">
            <img src="assets/screens/${name}-desk-${lang}-light.webp" width="1280" height="800" ${at('alt', alt, altTr)} loading="lazy">
          </picture>`;
  const arrow = '<svg class="m-arrow" viewBox="0 0 12 12" aria-hidden="true"><path class="m-arrow__stem" d="M1 6h8"/><path class="m-arrow__head" d="M4.5 2.5 8 6l-3.5 3.5"/></svg>';
  const open = (cls) => `<a class="btn btn--primary${cls}" href="${APP}">${t('span', '', 'Open the app', 'Uygulamayı aç')}${cls.includes('xl') ? arrow : ''}</a>`;

  /** a link badge: mark, small line, name */
  const badge = (mark, href, en, tr, name, nameTr = name) => `<a class="badge" href="${href}"${href.startsWith('http') ? ' rel="noopener"' : ''}>${MARKS[mark]}<span class="badge__t">${t('span', 'class="badge__s"', en, tr)} ${t('span', 'class="badge__n"', name, nameTr)}</span></a>`;
  const official = (cls, href, file, w, h, en, tr) => `<a class="store ${cls}" href="${href}" rel="noopener"><img src="assets/badges/${file}" width="${w}" height="${h}" ${at('alt', en, tr)}></a>`;
  const stores = `${official('store--ios', IOS, `app-store-${lang}.svg`, lang === 'tr' ? 151 : 120, 40, 'Download on the App Store', 'App Store\'dan indirin')}
        ${official('store--play', PLAY, `google-play-${lang}.png`, 646, 250, 'Get it on Google Play', 'Google Play\'den indirin')}`;

  const b = d.base;
  const base = {
    duty: `${n(b.pumpQ * 3.6, 1)[lang === 'tr' ? 1 : 0]} m³/h, ${n(b.pumpH, 1)[lang === 'tr' ? 1 : 0]} m`,
    v: `${n(b.v.M, 2)[lang === 'tr' ? 1 : 0]} m/s`, loss: `${n(b.h.M, 2)[lang === 'tr' ? 1 : 0]} m`, tap: `${n(b.p.D * M_TO_BAR, 1)[lang === 'tr' ? 1 : 0]} bar`,
    kw: `${n(b.kw, 2)[lang === 'tr' ? 1 : 0]} kW`, kwh: `${n(b.kwh, 0)[lang === 'tr' ? 1 : 0]} kWh`,
  };
  const out = (k, en, tr) => `<li>${t('span', 'class="rows__name"', en, tr)}<output class="rows__value" data-out="${k}">${base[k]}</output></li>`;

  const tabs = [
    ['friction', 'Friction', 'Sürtünme',
      'Build a line piece by piece. The app draws it in 3D, adds up pipe and fitting losses, and lists changes with the head each one saves. A tee can continue from both outlets, and each end gets its own flow and pressure.',
      'Hattı parça parça kurun. Uygulama hattı üç boyutlu çizer, boru ve ekipman kayıplarını toplar, her değişikliğin kaç metre kazandırdığını yazar. Te\'nin iki çıkışından da devam edebilir, her ucun debisini ve basıncını ayrı görürsünüz.',
      'A booster line in 3D with its part list, required pump head and suggestions', 'Bir hidrofor hattı: üç boyutlu çizim, parça listesi, gereken basma yüksekliği ve öneriler'],
    ['network', 'Network', 'Şebeke',
      'Draw pipes, pumps, valves, tanks and four orifice types in plan or isometric view. EPANET solves them for one moment or a whole day. INP files open and save.',
      'Boruları, pompaları, vanaları, tankları ve dört tip orifisi planda veya izometrik görünümde çizin. EPANET tek an veya bütün gün için çözer. INP dosyaları açılır ve kaydedilir.',
      'A looped network with nine demand nodes, solved, coloured by pressure and velocity', 'Dokuz talep noktalı halka şebeke: çözülmüş, basınca ve hıza göre renklendirilmiş'],
    ['pump', 'Pump', 'Pompa',
      'Put a pump curve on the system curve and read the duty point, efficiency, NPSH and power. Add measured curves for several impeller diameters, or take the system curve from a network project.',
      'Pompa eğrisini sistem eğrisinin üstüne koyun; çalışma noktasını, verimi, NPSH ve gücü okuyun. Birden çok çark çapının ölçülmüş eğrisini ekleyin, sistem eğrisini şebeke projesinden alın.',
      'Pump curves with the duty point, efficiency, NPSH and shaft power', 'Çalışma noktası, verim, NPSH ve mil gücüyle pompa eğrileri'],
    ['single', 'Single pipe', 'Tek boru',
      'Give any three of pressure drop, flow, diameter and length; the fourth is solved, with Reynolds number and friction factor on view.',
      'Basınç kaybı, debi, çap ve uzunluktan üçünü verin, dördüncüsü çözülsün. Reynolds sayısı ve sürtünme katsayısı da görünür.',
      'Pressure drop in one steel pipe with its energy line', 'Tek çelik boruda basınç kaybı ve enerji çizgisi'],
    ['gas', 'Gas line', 'Gaz hattı',
      'One line at constant temperature: seven flow equations, gas mixtures, control valve sizing (Kv, Cv) and a warning when the flow chokes.',
      'Sabit sıcaklıkta tek hat: yedi akış denklemi, gaz karışımları, kontrol vanası boyutlandırma (Kv, Cv) ve akış boğulduğunda uyarı.',
      'Outlet pressure of a natural gas line with velocities and Mach number', 'Doğal gaz hattında çıkış basıncı, hızlar ve Mach sayısı'],
    ['channel', 'Channel, tank', 'Kanal, tank',
      'Open channels and part-full pipes by Manning, weirs, and tank volumes with filling and draining times.',
      'Manning ile açık kanal ve kısmi dolu boru, savaklar, tank hacmi, dolma ve boşalma süreleri.',
      'A rectangular channel drawn to scale with its flow and critical depth', 'Ölçekli çizilmiş dikdörtgen kanal, debisi ve kritik derinliği'],
  ];

  const worst = st[50].h;
  const row = (en, tr, value) => `<li>${t('span', 'class="rows__name"', en, tr)}<span class="rows__value">${value}</span></li>`;
  const sizes = Object.keys(MAINS).map((dn) => {
    const s = st[dn], k = 1.5, tall = (s.h / worst) * 168;
    return `<article class="span-3 sz${dn === '80' ? ' is-pick' : ''}">
          <svg class="sz__pic" viewBox="0 0 296 204" role="img" ${at('aria-label', `DN${dn} pipe cut across, with a water column as tall as its friction loss`, `DN${dn} borunun kesiti, yanında sürtünme kaybı kadar yüksek su sütunu`)}>
            <circle class="sz__wall" cx="112" cy="102" r="${((OUTSIDE[dn] / 2) * k).toFixed(1)}"/><circle class="sz__bore nw-${band(s.v)}" cx="112" cy="102" r="${((MAINS[dn] / 2) * k).toFixed(1)}"/>
            <path class="sz__tube" d="M232 18V186H262V18"/><rect class="sz__loss" x="233.5" y="${(184.5 - tall).toFixed(1)}" width="27" height="${tall.toFixed(1)}"/>
          </svg>
          <h3 class="t-card">DN${dn}</h3>
          <ul class="rows rows--spec">
            ${row('Velocity', 'Hız', v(s.v, 2, ' m/s'))}
            ${row('Loss', 'Kayıp', v(s.h, 2, ' m'))}
            ${row('Pump head', 'Basma', v(s.pumpH, 1, ' m'))}
            ${row('Energy', 'Enerji', v(s.kwh, 0, ' kWh'))}
          </ul>
        </article>`;
  }).join('\n        ');

  const kinds = [
    ['Walculator', 'Walculator', 'Free', 'Ücretsiz',
      'Pipes, looped networks, pumps, gas lines, channels and tanks in one app, in Turkish and English.',
      'Boru, halka şebeke, pompa, gaz hattı, kanal ve tank tek uygulamada, Türkçe ve İngilizce.',
      'Preliminary design; the limits are listed below.', 'Ön tasarım; sınırları aşağıda yazılı.'],
    ['Professional desktop packages', 'Profesyonel masaüstü paketleri', 'About USD 6,000 to 10,000 a year', 'Yılda yaklaşık 6.000-10.000 dolar',
      'Large plants and utilities, with vendor support.', 'Büyük tesisler ve altyapı idareleri, üretici desteğiyle.',
      'Gas networks, water hammer, two-phase flow, calibration and GIS.', 'Gaz şebekesi, su darbesi, iki fazlı akış, kalibrasyon ve CBS.'],
    ['Browser network editors', 'Tarayıcıda şebeke editörleri', 'Free tier, or USD 790 to 950 a year', 'Ücretsiz katman veya yılda 790-950 dolar',
      'Water networks on the EPANET engine.', 'EPANET motoruyla su şebekeleri.',
      'Calibration and GIS work on large water networks.', 'Büyük su şebekelerinde kalibrasyon ve CBS işleri.'],
    ['Phone calculators', 'Telefon hesaplayıcıları', 'About USD 3 to 5', 'Yaklaşık 3-5 dolar',
      'Usually one formula and one pipe at a time.', 'Çoğunlukla bir seferde tek formül, tek boru.',
      'A quick answer from a few inputs.', 'Az girdiyle hızlı cevap.'],
    ['Free web calculators', 'Ücretsiz web hesaplayıcıları', 'Free', 'Ücretsiz',
      'A single pipe, a unit or a table value.', 'Tek boru, birim çevirme veya tablo değeri.',
      'A one-off question with nothing to set up.', 'Kurulum istemeyen tek seferlik soru.'],
  ];
  const compare = kinds.map(([en, tr, , , ue, ut, se, sT]) => `<tr>
            ${t('th', 'scope="row"', en, tr)}
            <td>${t('span', 'class="cmp__k" aria-hidden="true"', 'Covers', 'Kapsamı')}${t('span', '', ue, ut)}</td>
            <td>${t('span', 'class="cmp__k" aria-hidden="true"', 'Best for', 'En uygun')}${t('span', '', se, sT)}</td>
          </tr>`).join('\n          ');
  // list prices in USD: from, to (the figures given for the page, 2026); the bars share one scale
  const PRICE = [[0, 0], [6000, 10000], [790, 950], [3, 5], [0, 0]];
  const top = 10000;
  const prices = kinds.map(([en, tr, pe, pt], i) => `<div class="pr${i ? '' : ' is-own'}">
            ${t('span', 'class="pr__n"', en, tr)}
            <span class="pr__b"><i style="width:${((PRICE[i][0] / top) * 100).toFixed(2)}%"></i><i class="pr__to" style="width:${(((PRICE[i][1] - PRICE[i][0]) / top) * 100).toFixed(2)}%"></i></span>
            ${t('span', 'class="pr__v"', pe, pt)}
          </div>`).join('\n          ');

  const bandName = { slow: ['under 0.5 m/s', '0,5 m/s altı'], good: ['0.5 to 1.5', '0,5-1,5'], high: ['1.5 to 2', '1,5-2'], over: ['over 2', '2 üstü'] };
  const nav = [['demo', 'Demo', 'Demo'], ['modules', 'Modules', 'Modüller'], ['compare', 'Compare', 'Karşılaştırma'], ['checks', 'Checks', 'Doğrulama'], ['source', 'Source', 'Kaynak kodu']];
  const pieces = {
    line: ['friction', [566, 560], [388, 122]], net: ['network', [600, 460], [308, 156]], pump: ['pump', [544, 500], [544, 102]],
  };
  const cards = [
    ['report', 'PDF, Excel and CSV reports', 'PDF, Excel ve CSV raporlar', 'Inputs, results, drawing, material list and suggestions, with your company logo.', 'Girdiler, sonuçlar, çizim, malzeme listesi ve öneriler, şirket logonuzla.', 520, 460, 'A report page with the 3D drawing and the suggestions', 'Üç boyutlu çizim ve önerilerle bir rapor sayfası'],
    ['db', '66 fluids, 1,848 pipe sizes', '66 akışkan, 1.848 boru ölçüsü', 'With 146 fittings and valves. Add your own records beside them.', 'Yanında 146 bağlantı elemanı ve vana. Kendi kayıtlarınızı da ekleyebilirsiniz.', 440, 460, 'The fluid database', 'Akışkan veritabanı'],
    ['convert', 'A converter for 24 quantities', '24 büyüklük için birim çevirici', 'Type a value or a sum such as 3*25.4 and read every unit at once.', 'Bir değer veya 3*25,4 gibi bir işlem yazın, bütün birimleri bir arada okuyun.', 620, 460, 'The unit converter on pressure', 'Basınç için birim çevirici'],
  ];

  const s50 = n(st[50].h, 2), s80 = n(st[80].h, 2), flow = n(d.flowH, 1);
  // answers that stand on their own: method, inputs, result, limits (sources: hydraulics.dart, docs/VALIDATION.md, README)
  const faq = [
    ['How is pipe pressure drop calculated?', 'Boru basınç kaybı nasıl hesaplanır?',
      'Walculator calculates friction in straight pipe with the Darcy-Weisbach equation. In turbulent flow the friction factor comes from Colebrook-White. Losses in elbows, valves and other fittings are calculated separately and added to the total.',
      'Walculator düz borudaki sürtünme kaybını Darcy-Weisbach denklemiyle hesaplar. Türbülanslı akışta sürtünme katsayısı Colebrook-White denkleminden gelir. Dirsek, vana ve diğer bağlantı elemanlarının kayıpları ayrıca hesaplanıp toplama eklenir.'],
    ['How is the required pump head calculated?', 'Pompa basma yüksekliği nasıl hesaplanır?',
      'The required head is the elevation difference, plus the pressure difference in metres, plus the total loss in the line. The pump module then lays the pump curve over the system curve and shows the duty point, efficiency, NPSH and power.',
      'Gereken basma yüksekliği, kot farkı, metre cinsinden basınç farkı ve hattaki toplam kaybın toplamıdır. Pompa modülü ardından pompa eğrisini sistem eğrisinin üstüne koyar; çalışma noktasını, verimi, NPSH ve gücü gösterir.'],
    ['How much does a larger pipe reduce friction loss?', 'Boru çapı büyüyünce sürtünme kaybı ne kadar azalır?',
      `In the example on this page, a 180 m main carries ${flow[0]} m³/h. Its friction loss is ${s50[0]} m with DN50 and ${s80[0]} m with DN80. The figures hold for this pipe and these conditions.`,
      `Bu sayfadaki örnekte 180 m ana borudan ${flow[1]} m³/h su geçer. Sürtünme kaybı DN50 boruda ${s50[1]} m, DN80 boruda ${s80[1]} m olur. Değerler bu boru ve bu koşullar için geçerlidir.`],
    ['Does Walculator open EPANET INP files?', 'Walculator EPANET INP dosyalarını açar mı?',
      'Yes. Water networks with pipes, pumps, valves and tanks are solved with EPANET 2.3.5, for one moment or for 24 hours. INP files can be opened and saved.',
      'Evet. Boru, pompa, vana ve tank içeren su şebekeleri EPANET 2.3.5 ile tek an veya 24 saat için çözülür. INP dosyaları açılır ve kaydedilir.'],
    ['Is Walculator free, and does it need an account?', 'Walculator ücretsiz mi, hesap açmak gerekir mi?',
      'It is free under GPL-3.0 and needs no account. Calculations run on your device and work offline once the app is installed. An account only serves to share projects with a team.',
      'GPL-3.0 lisansıyla ücretsizdir ve hesap istemez. Hesaplar cihazınızda yapılır, uygulama kurulduktan sonra çevrimdışı da çalışır. Hesap yalnızca projeleri ekiple paylaşmak içindir.'],
    ['What does Walculator not calculate?', 'Walculator neleri hesaplamaz?',
      'Gas networks, water hammer, two-phase flow and fire-code compliance are outside its scope. Results are for preliminary design, and an engineer must verify designs that affect life or property.',
      'Gaz şebekeleri, su darbesi, iki fazlı akış ve yangın yönetmeliğine uygunluk kapsam dışıdır. Sonuçlar ön tasarım içindir; can ve mal güvenliğini etkileyen tasarımları bir mühendis doğrulamalıdır.'],
  ];

  const html = `<!doctype html>
<!-- Written by site/tools/build.mjs from site/tools/page.mjs: edit there. -->
<html lang="${lang}" data-type="software" data-radius="soft" data-ground="sky" data-buttons="tonal" data-motion>
${head(lang)}
<body>
<!-- type: software. The palette is the product's own navy on cool white, the colours of its app.
     deal: hero triptych, nav nav-centre, close close-type, footer footer-dark, rhythm surface-pairs,
     buttons tonal, mark stack, ground sky, grounds paper; type geist (self-hosted), radius soft
     moments: word-highlight in #cost, iris-opens in #checks -->
<header class="nav nav--centre">
  <div class="wrap nav__bar">
    ${t('a', 'class="skip-link" href="#top"', 'Skip to content', 'İçeriğe geç')}
    <a class="nav__logo" href="#top">${logo('walc-logo')}</a>
    <nav class="nav__links" ${at('aria-label', 'Main', 'Ana menü')}>
      ${nav.map(([id, en, tr]) => `<div class="nav__item">${t('a', `class="nav__link" href="#${id}"`, en, tr)}</div>`).join('\n      ')}
    </nav>
    <div class="nav__actions">
      <a class="nav__link lang" href="${pick('/tr/', '/')}" hreflang="${pick('tr', 'en')}" lang="${pick('tr', 'en')}" data-lang-to="${pick('tr', 'en')}" aria-label="${pick('Türkçe', 'English')}">${pick('TR', 'EN')}</a>
      ${open('')}
    </div>
    <button class="nav__toggle" type="button" aria-expanded="false" ${at('aria-label', 'Menu', 'Menü')}>
      <svg width="18" height="18" viewBox="0 0 18 18" aria-hidden="true"><path d="M2 5h14M2 13h14" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/></svg>
    </button>
  </div>
</header>

<main id="top">
  <section class="hero hero--triptych" data-enter aria-labelledby="hero-h">
    <div class="wrap"><div class="hero-text grid hero__grid">
      <div class="span-3">
        ${t('h1', 'id="hero-h"', 'Pipe friction and pump calculator', 'Boru basınç kaybı ve pompa hesabı')}
        ${t('p', 'class="hero__lead"', 'For building-services offices, pump sellers, irrigation and plant crews, and students. Water networks run on EPANET 2.3.5. Free and open source.', 'Tesisat büroları, pompa satıcıları, sulama ve bakım ekipleri, öğrenciler için. Su şebekeleri EPANET 2.3.5 ile çözülür. Ücretsiz ve açık kaynak.')}
      </div>
      <div class="ly-collage span-6 start-4" role="img" ${at('aria-label', 'Screens of the app: a pipe line in 3D, a solved network and a pump curve', 'Uygulamadan ekranlar: üç boyutlu bir hat, çözülmüş bir şebeke ve bir pompa eğrisi')}>
        ${Object.entries(pieces).map(([k, [phone, a, r]], i) => `<div class="ly-collage__set${i ? '' : ' is-on'}"${i ? ' aria-hidden="true"' : ''}>
          <div class="ly-piece hp-main">${piece(`hero-${k}`, ...a, '', i ? ' loading="lazy"' : ' fetchpriority="high"')}</div>
          <div class="ly-piece hp-phone">${piece(`${phone}-phone`, 390, 720, '-m', i ? ' loading="lazy"' : '')}</div>
          <div class="ly-piece hp-result">${piece(`hero-${k}-result`, ...r, '', i ? ' loading="lazy"' : '')}</div>
        </div>`).join('\n        ')}
      </div>
      <div class="span-3 start-10 hero__cta"><div class="badges">
        ${badge('web', APP, 'Open in the browser', 'Tarayıcıda açın', 'Web app', 'Web uygulaması')}
        ${stores}
      </div></div>
    </div></div>
  </section>
${film}
  <section class="section" id="demo" style="--hm: 2" data-engine="/app/epanet/" aria-labelledby="demo-h">
    <div class="wrap">
      <div class="section-head">
        ${t('h2', 'id="demo-h"', 'Solve a small pipe network', 'Küçük bir boru şebekesini çözün')}
        ${t('p', '', 'A pump feeds four taps through a 180 m main. Change the pipe, the demand or the pump and EPANET solves it again.', 'Bir pompa, 180 m ana boruyla dört kullanım noktasını besliyor. Boruyu, talebi veya pompayı değiştirin, EPANET yeniden çözsün.')}
      </div>
      <div class="grid grid--top demo">
        <div class="span-5 demo__form" role="group" ${at('aria-label', 'Demo settings', 'Demo ayarları')}>
          <fieldset>
            ${t('legend', '', 'Main pipe', 'Ana boru')}
            <div class="seg">${Object.keys(MAINS).map((dn) => `<label><input type="radio" name="demo-dn" value="${dn}"${dn === '80' ? ' checked' : ''}><span>DN${dn}</span></label>`).join('')}</div>
          </fieldset>
          <label class="sl" for="demo-demand"><span class="sl__t">${t('span', '', 'Water demand', 'Su talebi')}<output data-demand-out>${pick('100 %', '%100')}</output></span>
            <input type="range" id="demo-demand" name="demo-demand" min="${DEMANDS[0]}" max="${DEMANDS.at(-1)}" step="0.25" value="1" style="--at:33.3%"></label>
          <fieldset>
            ${t('legend', '', 'Pump', 'Pompa')}
            <div class="seg">
              <label><input type="radio" name="demo-pump" value="auto" checked>${t('span', '', 'Hold 2.0 bar', '2,0 bar tut')}</label>
              <label><input type="radio" name="demo-pump" value="manual">${t('span', '', 'Set speed', 'Devri seç')}</label>
              <label><input type="radio" name="demo-pump" value="off">${t('span', '', 'Off', 'Kapalı')}</label>
            </div>
          </fieldset>
          <label class="sl" for="demo-speed"><span class="sl__t">${t('span', '', 'Pump speed', 'Pompa devri')}<output data-out="speed">${pick(`${n(b.speed * 100, 0)[0]} %`, `%${n(b.speed * 100, 0)[1]}`)}</output></span>
            <input type="range" id="demo-speed" name="demo-speed" min="${SPEEDS[0]}" max="${SPEEDS.at(-1)}" step="0.01" value="${b.speed.toFixed(2)}" disabled style="--at:${(((b.speed - SPEEDS[0]) / (SPEEDS.at(-1) - SPEEDS[0])) * 100).toFixed(1)}%"></label>
          <ul class="rows rows--spec demo__out">
            ${out('duty', 'Pump duty', 'Pompa çalışma noktası')}
            ${out('v', 'Velocity in the main', 'Ana boruda hız')}
            ${out('loss', 'Friction loss in the main', 'Ana boruda sürtünme')}
            ${out('tap', 'Pressure at tap D', 'D noktasında basınç')}
            ${out('kw', 'Pump power', 'Pompa gücü')}
            ${out('kwh', 'Pumping energy a year', 'Yıllık pompa enerjisi')}
          </ul>
        </div>
        <div class="span-7 demo__view">
          <p class="demo__note" data-note data-kind="ok" role="status">${pick('Every tap has 2.0 bar or more.', 'Her noktada 2,0 bar veya daha fazlası var.')}</p>
          <div class="demo__net" data-net>${drawNetwork({ ...b, dn: 80 }, { lang })}</div>
          <ul class="demo__legend" ${at('aria-label', 'Water velocity', 'Su hızı')}>${BANDS.map(([k]) => `<li class="lg-${k}">${t('span', '', ...bandName[k])}</li>`).join('')}</ul>
          <div class="demo__foot">
            <p data-status data-kind="first">${pick('Precomputed with EPANET 2.3.5', 'EPANET 2.3.5 ile önceden hesaplandı')}</p>
            ${t('p', '', `Yearly energy assumes ${num(d.hours, 0, 'en')} pump hours and ${d.eff} % pump and motor efficiency.`, `Yıllık enerji için ${num(d.hours, 0, 'tr')} saat çalışma ve %${d.eff} pompa-motor verimi varsayıldı.`)}
          </div>
          <button class="loop-pause" type="button" aria-pressed="false" ${at('aria-label', 'Pause the flow', 'Akışı durdur')}><svg class="i-pause" viewBox="0 0 14 14" aria-hidden="true"><path d="M3.5 2.5h2.4v9H3.5zM8.1 2.5h2.4v9H8.1z"/></svg><svg class="i-play" viewBox="0 0 14 14" aria-hidden="true"><path d="M4 2.2l7.4 4.8L4 11.8z"/></svg></button>
        </div>
      </div>
    </div>
  </section>

  <section class="section statement" id="cost" data-moment="word-highlight" ${at('aria-label', 'The cost of a small pipe', 'Küçük borunun maliyeti')}>
    <div class="wrap">
      ${t('p', 'class="t-label"', 'The cost of a small pipe', 'Küçük borunun maliyeti')}
      ${t('p', 'class="mo-wh__text"', `At ${num(d.flowH, 1, 'en')} m³/h, a DN50 main takes <strong>${diffEn} kWh more</strong> pumping energy a year than a DN80 main. The length, the taps and the pressure are the same.`, `${num(d.flowH, 1, 'tr')} m³/h debide DN50 ana boru, DN80 boruya göre yılda <strong>${diffTr} kWh daha fazla</strong> pompa enerjisi harcar. Uzunluk, kullanım noktaları ve basınç aynıdır.`)}
    </div>
  </section>

  <section class="section" id="sizes" style="--hm: 2" aria-labelledby="sizes-h">
    <div class="wrap">
      <div class="section-head">
        ${t('h2', 'id="sizes-h"', 'Four pipe sizes for one 180 m main', 'Aynı 180 m ana boru için dört çap')}
        ${t('p', '', `The demo network at full demand, with the pump holding 2.0 bar at the farthest tap. The water column beside each pipe is its friction loss. Energy is for one year.`, `Demo şebekesi tam talepte, pompa en uzak noktada 2,0 bar tutuyor. Borunun yanındaki su sütunu sürtünme kaybıdır. Enerji bir yıl içindir.`)}
      </div>
      <div class="grid sizes">
        ${sizes}
      </div>
      ${t('p', 'class="sizes__end t-lead"', `DN50 uses ${pctEn} % more energy than DN80. DN65 already saves ${part[0]} % of the difference, and DN100 saves another ${more[0]} kWh a year.`, `DN50, DN80'den %${pctTr} fazla enerji harcar. DN65 bu farkın yüzde ${part[1]} kadarını kapatır, DN100 yılda ${more[1]} kWh daha kazandırır.`)}
    </div>
  </section>

  <section class="section" id="modules" aria-labelledby="modules-h">
    <div class="wrap">
      <div class="section-head">
        ${t('h2', 'id="modules-h"', 'Six calculation modules', 'Altı hesap modülü')}
      </div>
      <div class="tabs" role="tablist" ${at('aria-label', 'Modules', 'Modüller')}>
        ${tabs.map(([id, en, tr], i) => `<button class="tab" type="button" role="tab" id="tab-${id}" aria-controls="panel-${id}" aria-selected="${!i}"${i ? ' tabindex="-1"' : ''}>${pick(en, tr)}</button>`).join('\n        ')}
      </div>
      ${tabs.map(([id, , , en, tr, alt, altTr], i) => `<div class="fill mod" role="tabpanel" id="panel-${id}" aria-labelledby="tab-${id}"${i ? ' hidden' : ''}>
        ${t('p', 'class="t-lead"', en, tr)}
        <div class="mod__shot">
          ${screen(id, alt, altTr)}
        </div>
      </div>`).join('\n      ')}
    </div>
  </section>

  <section class="section" id="drawing" style="--hm: 2" aria-labelledby="drawing-h">
    <div class="wrap grid grid--top">
      <div class="span-4">
        <div class="section-head">
          ${t('h2', 'id="drawing-h"', 'Isometric drawing with a material list', 'Malzeme listeli izometrik çizim')}
          ${t('p', '', 'Set the drawing view to Technical and the line you calculated becomes a single-line isometric.', 'Çizim görünümünü Teknik yapın, hesapladığınız hat tek çizgili bir izometriye dönüşsün.')}
        </div>
        <ul class="rows">
          <li>${t('span', 'class="rows__name"', 'On the drawing', 'Çizimde')}${t('p', '', 'Pipe lengths, part symbols and a north arrow. Elevation, flow and size at each end.', 'Boru boyları, vana ve ekipman sembolleri, kuzey oku, her uçta kot, debi ve çap.')}</li>
          <li>${t('span', 'class="rows__name"', 'In the list', 'Listede')}${t('p', '', 'Total pipe length and part counts by size, under the numbers used on the drawing. Flanges, bolts and gaskets are not counted.', 'Çapa göre toplam boru boyu ve parça adetleri, çizimdeki numaralarla. Flanş, cıvata ve conta sayılmaz.')}</li>
          <li>${t('span', 'class="rows__name"', 'To hand over', 'Teslim için')}${t('p', '', 'A PNG sheet with a title block, or a section of the PDF report. The list also goes to Excel. The drawing is not to scale.', 'Başlık alanı olan PNG pafta veya PDF raporun bir bölümü. Liste Excel\'e de aktarılır. Çizim ölçeksizdir.')}</li>
        </ul>
      </div>
      <div class="span-8 start-5 sheet">
        <picture>
          <source media="(max-width: 639px)" srcset="assets/screens/drawing-phone-${lang}-light.webp" width="740" height="${pick(2130, 2096)}">
          <img src="assets/screens/drawing-desk-${lang}-light.webp" width="1300" height="1436" ${at('alt', 'A technical isometric of a pipe line with a tee branch, its dimensions, numbered material list and title block', 'Te ile ayrılan bir boru hattının teknik izometrisi: ölçüler, numaralı malzeme listesi ve başlık alanı')} loading="lazy">
        </picture>
      </div>
    </div>
  </section>

  <section class="section" id="tools" style="--hm: 2" aria-labelledby="tools-h">
    <div class="wrap">
      <div class="section-head">
        ${t('h2', 'id="tools-h"', 'Reports, pipe and fluid data, units', 'Raporlar, boru ve akışkan verileri, birimler')}
        ${t('p', '', 'The values you look up before the calculation and the document you hand over after it.', 'Hesaptan önce baktığınız değerler ve sonra teslim ettiğiniz belge.')}
      </div>
      <div class="grid tools">
        ${cards.map(([id, en, tr, pe, pt, w, h, alt, altTr]) => `<article class="card span-4">
          ${t('h3', 'class="t-card"', en, tr)}
          ${t('p', '', pe, pt)}
          <div class="panel"><div class="crop" style="width:${w}px">${shot(`card-${id}`, w, h, alt, altTr, ' loading="lazy"')}</div></div>
        </article>`).join('\n        ')}
      </div>
    </div>
  </section>

  <section class="section" id="compare" style="--hm: 2" aria-labelledby="compare-h">
    <div class="wrap">
      <div class="section-head">
        ${t('h2', 'id="compare-h"', 'Compared with other kinds of tools', 'Diğer araç türleriyle karşılaştırma')}
      </div>
      <div class="prices" role="img" ${at('aria-label', `List prices. ${kinds.map((k) => `${k[0]}: ${k[2]}`).join('. ')}.`, `Liste fiyatları. ${kinds.map((k) => `${k[1]}: ${k[3]}`).join('. ')}.`)}>
          ${prices}
      </div>
      <table class="cmp">
        <tbody>
          ${compare}
        </tbody>
      </table>
    </div>
  </section>

  <section class="section ground-surface" id="checks" style="--hm: 2" data-moment="iris-opens" data-moment-opts='{"from":"base"}' aria-labelledby="checks-h">
    <div class="wrap">
      <div class="section-head">
        ${t('h2', 'id="checks-h"', '52 of 52 engine checks pass', '52 motor testinin tamamı geçiyor')}
        ${t('p', '', 'Results are compared with EPANET\'s own reference file, hand calculations and published worked examples.', 'Sonuçlar EPANET\'in kendi referans dosyasıyla, elle hesaplarla ve yayımlanmış çözümlü örneklerle karşılaştırılır.')}
      </div>
      <div class="grid grid--top">
        <div class="span-5">
          ${t('h3', '', 'Deviation from the examples', 'Örneklerden sapma')}
          <ul class="rows">
            <li>${t('span', 'class="rows__name"', 'Largest of the first 16 published cases', 'Yayımlanmış ilk 16 örnekte en büyüğü')}${t('span', 'class="rows__value"', '1.70 %', '%1,70')}${t('p', '', 'The inlet pressure of a 15 km petrol line. The others are typically within 0.75 %.', '15 km\'lik bir benzin hattının giriş basıncı. Diğerleri genelde %0,75\'in içinde.')}</li>
            <li>${t('span', 'class="rows__name"', 'Thirteen more cases, and five in part', 'On üç örnek daha, beşi de kısmen')}${t('span', 'class="rows__value"', 'mostly under 1.5 %', 'çoğu %1,5\'in altında')}${t('p', '', 'A few printed values differ more: up to 3 % in flow, 9 % in friction factor and 25 % in one roughly given Reynolds number.', 'Birkaç basılı değer daha çok ayrılıyor: debide en çok %3, sürtünme katsayısında %9, kabaca verilmiş bir Reynolds sayısında %25.')}</li>
            <li>${t('span', 'class="rows__name"', 'Our friction core against EPANET, the largest', 'Kendi sürtünme hesabımız ve EPANET, en büyüğü')}${t('span', 'class="rows__value"', '1.26 %', '%1,26')}${t('p', '', 'Turbulent flow. The two use different friction-factor equations.', 'Türbülanslı akış. İkisi farklı sürtünme katsayısı denklemi kullanır.')}</li>
            <li>${t('span', 'class="rows__name"', 'One hydrogen gas example', 'Bir hidrojen gazı örneği')}${t('span', 'class="rows__value"', '5 to 6 %', '%5-6')}${t('p', '', 'The published inputs contradict each other, so it stays on record as a known deviation.', 'Yayımlanan girdiler birbiriyle çelişiyor. Bilinen sapma olarak kayıtlı.')}</li>
            <li>${t('span', 'class="rows__name"', 'Valve sizing and gas mixtures', 'Vana seçimi ve gaz karışımları')}${t('span', 'class="rows__value"', 'hand calculations only', 'yalnız elle hesap')}</li>
          </ul>
        </div>
        <div class="span-7 start-6">
          ${t('h3', '', 'What Walculator leaves out', 'Walculator neleri kapsamaz')}
          <ul class="rows limits">
            ${[['Gas networks', 'Gaz şebekeleri'], ['Water hammer', 'Su darbesi'], ['Two-phase flow', 'İki fazlı akış'], ['Fire-code compliance checks', 'Yangın yönetmeliğine uygunluk denetimi']].map(([en, tr]) => `<li>${t('span', 'class="rows__name"', en, tr)}</li>`).join('\n            ')}
          </ul>
          ${t('p', 'class="limits__end"', 'The results are for preliminary design. A responsible engineer must verify any design that affects life or property.', 'Sonuçlar ön tasarım içindir. Can ve mal güvenliğini etkileyen her tasarımı sorumlu bir mühendis doğrulamalıdır.')}
        </div>
      </div>
    </div>
  </section>

  <section class="section" id="faq" style="--hm: 2" aria-labelledby="faq-h">
    <div class="wrap">
      <div class="section-head">
        ${t('h2', 'id="faq-h"', 'Questions about the calculations', 'Hesaplarla ilgili sorular')}
      </div>
      <div class="grid faq">
        ${faq.map(([qe, qt, ae, atr]) => `<article class="span-6">
          ${t('h3', 'class="t-card"', qe, qt)}
          ${t('p', '', ae, atr)}
        </article>`).join('\n        ')}
      </div>
    </div>
  </section>

  <section class="section" id="source" aria-labelledby="source-h">
    <div class="wrap grid grid--top">
      <div class="span-5">
        <div class="section-head">
          ${t('h2', 'id="source-h"', 'Open source under GPL-3.0', 'GPL-3.0 ile açık kaynak')}
          ${t('p', '', 'Read the formulas, change them, send them back. A wrong result is the most useful report: give the inputs, the value you expected and its source.', 'Formülleri okuyun, değiştirin, geri gönderin. En değerli bildirim yanlış bir sonuçtur: girdileri, beklediğiniz değeri ve kaynağını yazın.')}
        </div>
        <div class="btn-row">
          ${t('a', 'class="btn btn--primary" href="/donate?from=site"', 'Support the project', 'Projeye destek ol')}
          ${badge('github', SRC, 'Source code on', 'Kaynak kodu', 'GitHub')}
        </div>
        <p class="src__report">${t('a', `class="link" href="${SRC}/issues"`, 'Report a problem on GitHub', 'GitHub\'da sorun bildirin')}</p>
      </div>
      <div class="span-7 start-6 src">
        <ul class="rows">
          <li>${t('span', 'class="rows__name"', 'Where it runs', 'Nerede çalışır')}${t('span', 'class="rows__value"', 'Browser, iPhone, iPad, Android', 'Tarayıcı, iPhone, iPad, Android')}${t('p', '', 'App Store for iPhone and iPad, Google Play for Android phones and tablets.', 'iPhone ve iPad için App Store, Android telefon ve tablet için Google Play.')}</li>
          <li>${t('span', 'class="rows__name"', 'Offline', 'Çevrimdışı')}${t('span', 'class="rows__value"', 'Yes, once installed', 'Evet, kurulduktan sonra')}</li>
          <li>${t('span', 'class="rows__name"', 'Your data', 'Verileriniz')}${t('span', 'class="rows__value"', 'On your device', 'Cihazınızda')}${t('p', '', 'No ads and no trackers. An account is optional, for sharing projects with a team.', 'Reklam ve izleme kodu yok. Hesap isteğe bağlıdır, projeleri ekiple paylaşmak içindir.')}</li>
        </ul>
      </div>
    </div>
  </section>
</main>

<footer class="footer closing footer--dark ground-inverse" id="contact" aria-labelledby="close-h">
  <div class="wrap">
    <div class="closing__cta close--type">
      <div class="section-head">
        ${t('h2', 'id="close-h"', 'Start with your own line', 'Kendi hattınızla başlayın')}
        ${t('p', '', 'It runs in the browser and on phones, free, with no account.', 'Tarayıcıda ve telefonda çalışır, ücretsizdir, hesap açmanız gerekmez.')}
      </div>
      ${open(' btn--xl btn--wide')}
      <div class="badges closing__stores">${stores}</div>
    </div>
    <div class="closing__links">
      <div class="grid">
        <div class="span-4 stack-4">
          <a class="nav__logo" href="#top">${logo('walc-logo')}</a>
          ${t('p', 'class="footer__lede"', 'Pipe, pump, gas, channel and tank calculations.', 'Boru, pompa, gaz, kanal ve tank hesapları.')}
        </div>
        <div class="span-2 start-7 footer__col">${t('h3', '', 'App', 'Uygulama')}<ul><li>${t('a', 'href="#demo"', 'Demo', 'Demo')}</li><li>${t('a', 'href="#modules"', 'Modules', 'Modüller')}</li><li>${t('a', 'href="#checks"', 'Checks', 'Doğrulama')}</li><li>${t('a', 'href="#faq"', 'Questions', 'Sorular')}</li><li><a href="${IOS}" rel="noopener">App Store</a></li><li><a href="${PLAY}" rel="noopener">Google Play</a></li></ul></div>
        <div class="span-2 footer__col">${t('h3', '', 'Project', 'Proje')}<ul><li><a href="${SRC}">GitHub</a></li><li>${t('a', `href="${SRC}/blob/main/LICENSE"`, 'Licence', 'Lisans')}</li><li>${t('a', 'href="/donate?from=site"', 'Support', 'Destek')}</li></ul></div>
        <div class="span-2 footer__col">${t('h3', '', 'Developer', 'Geliştirici')}<ul><li><a href="https://yesil.dev">yesil.dev</a></li><li>${t('a', 'href="/privacy/"', 'Privacy', 'Gizlilik')}</li></ul></div>
      </div>
      <div class="footer__legal">
        <span>&copy; 2026 yesil.dev</span>
        ${t('span', '', 'GPL-3.0. EPANET is used under the MIT licence.', 'GPL-3.0. EPANET, MIT lisansıyla kullanılır.')}
      </div>
    </div>
  </div>
</footer>

<script src="assets/demo/nav.js"></script>
<script type="module" src="assets/system.js"></script>
<script type="module" src="assets/motion/motion.js"></script>
<script type="module" src="assets/layout/layout.js"></script>
<script type="module" src="assets/demo/demo.js"></script>${film && '\n<script src="assets/demo/film.js" defer></script>'}
</body>
</html>
`;
  // a number keeps its unit on its line; tags, styles and scripts are left alone
  // root-relative files: the same markup is served from / and /tr/
  return html.replace(/(src|href|srcset|poster)="assets\//g, '$1="/assets/').replace(/(?<=\d) (?=(?:kWh|kW|m\/s|m³\/h|bar|mm|km|ms|m|%)(?![\p{L}\d]))/gu, '\u00a0');
}
