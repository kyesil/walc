// The <head> of one language's page: its own title, description, canonical and share card.
const ROOT = 'https://walc.yesil.dev/';
const TEXT = {
  en: {
    url: ROOT, locale: 'en_US', share: 'share.jpg',
    title: 'Walculator: pipe pressure drop and pump head calculator',
    description: 'Calculate pipe friction loss, required pump head and pump duty points, and solve water networks with EPANET 2.3.5. Free, open source, in your browser.',
    alt: 'Walculator with a pipe line in 3D and its required pump head',
    features: ['Pipe friction loss with tee branches', 'Technical piping isometric with a material list', 'Water networks with EPANET 2.3.5', 'Pump head and duty point', 'Single pipe: pressure drop, flow, diameter or length', 'Gas line', 'Open channels and tanks', 'Unit converter', 'PDF, Excel and CSV reports'],
  },
  tr: {
    url: `${ROOT}tr/`, locale: 'tr_TR', share: 'share-tr.jpg',
    title: 'Walculator: boru basınç kaybı hesaplama ve pompa hesabı',
    description: 'Boru basınç kaybını, pompa basma yüksekliğini ve çalışma noktasını hesaplayın, su şebekelerini EPANET 2.3.5 ile çözün. Ücretsiz, açık kaynak, tarayıcıda.',
    alt: 'Walculator: üç boyutlu boru hattı ve gereken pompa basma yüksekliği',
    features: ['Te kollarıyla boru sürtünme kaybı', 'Malzeme listeli teknik boru izometrisi', 'EPANET 2.3.5 ile su şebekesi', 'Pompa basma yüksekliği ve çalışma noktası', 'Tek boru: basınç kaybı, debi, çap veya uzunluk', 'Gaz hattı', 'Açık kanal ve tank', 'Birim çevirici', 'PDF, Excel ve CSV raporlar'],
  },
};

const jsonLd = (lang, x) => JSON.stringify({
  '@context': 'https://schema.org',
  '@graph': [
    { '@type': 'WebSite', '@id': `${ROOT}#website`, url: ROOT, name: 'Walculator', inLanguage: ['en', 'tr'] },
    { '@type': 'WebPage', '@id': `${x.url}#webpage`, url: x.url, name: x.title, description: x.description, inLanguage: lang, isPartOf: { '@id': `${ROOT}#website` }, mainEntity: { '@id': `${ROOT}#software` } },
    {
      '@type': 'SoftwareApplication', '@id': `${ROOT}#software`, name: 'Walculator', url: ROOT, description: x.description,
      applicationCategory: 'UtilitiesApplication', operatingSystem: 'Web browser, iOS, iPadOS, Android', inLanguage: ['en', 'tr'], isAccessibleForFree: true,
      license: 'https://www.gnu.org/licenses/gpl-3.0.html', featureList: x.features,
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD', url: `${ROOT}app/` },
      sameAs: ['https://apps.apple.com/app/walculator/id6849903152', 'https://play.google.com/store/apps/details?id=dev.yesil.walc'],
      installUrl: ['https://apps.apple.com/app/walculator/id6849903152', 'https://play.google.com/store/apps/details?id=dev.yesil.walc'],
      author: { '@type': 'Organization', name: 'yesil.dev', url: 'https://yesil.dev' },
    },
  ],
}).replaceAll('<', '\\u003c');

// "/" only: a first visit from a Turkish browser goes to /tr/; a choice made with the TR/EN link wins.
// Crawlers ask in English or with no language, so both pages stay reachable.
const toTurkish = `<script>(function(){var q=new URLSearchParams(location.search).get('lang'),s=null;try{s=localStorage.getItem('walc-lang')}catch(e){}
if(/^tr/i.test(q||s||navigator.language||'en'))location.replace('/tr/'+location.hash)})()</script>
`;

export const head = (lang) => {
  const x = TEXT[lang], other = TEXT[lang === 'tr' ? 'en' : 'tr'];
  return `<head>
<meta charset="utf-8">
${lang === 'en' ? toTurkish : ''}<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>${x.title}</title>
<meta name="description" content="${x.description}">
<link rel="canonical" href="${x.url}">
<link rel="alternate" hreflang="en" href="${TEXT.en.url}">
<link rel="alternate" hreflang="tr" href="${TEXT.tr.url}">
<link rel="alternate" hreflang="x-default" href="${ROOT}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Walculator">
<meta property="og:url" content="${x.url}">
<meta property="og:locale" content="${x.locale}">
<meta property="og:locale:alternate" content="${other.locale}">
<meta property="og:title" content="${x.title}">
<meta property="og:description" content="${x.description}">
<meta property="og:image" content="${ROOT}${x.share}">
<meta property="og:image:width" content="1440">
<meta property="og:image:height" content="900">
<meta property="og:image:alt" content="${x.alt}">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<meta name="theme-color" content="#f8fafc" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#0b1220" media="(prefers-color-scheme: dark)">
<meta name="site-kind" content="software">
<meta name="page-type" content="software">
<link rel="preload" href="/assets/fonts/geist-latin-wght-normal.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="/assets/system.css">
<link rel="stylesheet" href="/assets/ui/cards.css">
<link rel="stylesheet" href="/assets/motion/motion.css">
<link rel="stylesheet" href="/assets/backgrounds/backgrounds.css">
<link rel="stylesheet" href="/assets/layout/layout.css">
<link rel="stylesheet" href="/assets/icons/icon.css">
<link rel="stylesheet" href="/assets/ui/base.css">
<style>
.nav__logo .walc-logo { width: 150px; height: 30px; flex: none; }
@media (max-width: 480px) { .nav__logo .walc-logo { width: 115px; height: 23px; } }
@font-face { font-family: "Geist"; font-style: normal; font-weight: 100 900; font-display: swap; src: url(/assets/fonts/geist-latin-ext-wght-normal.woff2) format("woff2"); unicode-range: U+0100-02BA,U+02BD-02C5,U+02C7-02CC,U+02CE-02D7,U+02DD-02FF,U+0304,U+0308,U+0329,U+1D00-1DBF,U+1E00-1E9F,U+1EF2-1EFF,U+2020,U+20A0-20AB,U+20AD-20C0,U+2113,U+2C60-2C7F,U+A720-A7FF; }
@font-face { font-family: "Geist"; font-style: normal; font-weight: 100 900; font-display: swap; src: url(/assets/fonts/geist-latin-wght-normal.woff2) format("woff2"); unicode-range: U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+0304,U+0308,U+0329,U+2000-206F,U+20AC,U+2122,U+2191,U+2193,U+2212,U+2215,U+FEFF,U+FFFD; }
:root {
  --p-bg:#f8fafc; --p-surface:#ebedf0; --p-ink:#0f172a; --p-muted:#5d6574;
  --p-accent:#1e3a5f; --p-accent-ink:#f8fafc; --p-action:#1e3a5f; --p-action-ink:#f8fafc;
  --p-inv-bg:#0f172a; --p-inv-surface:#1c2437; --p-inv-ink:#f8fafc; --p-inv-muted:#969ba6;
  --p-inv-accent:#f8fafc; --p-inv-accent-ink:#0f172a; --p-inv-action:#f8fafc; --p-inv-action-ink:#0f172a;
  --font-display:"Geist", system-ui, sans-serif; --font-text:"Geist", system-ui, sans-serif;
  --display-weight:500; --display-tracking:-0.035em; --display-tracking-xl:-0.045em;
  --t-h2:clamp(28px, 1.2vw + 23px, 40px);   /* under the hero's h1 at every width */
  --ly-scale:.86;   /* Geist runs wide: three lines of h1 in the hero's narrow column */
  color-scheme: light dark;
  /* water velocity, the demo's four bands */
  --v-slow:#6d9ed6; --v-good:#17996a; --v-high:#d88a06; --v-over:#d13c3c; --v-still:#9aa3b0;
}
@media (prefers-color-scheme: dark) {
  :root {
    --p-bg:#0b1220; --p-surface:#141b29; --p-ink:#e8eef6; --p-muted:#8d95a1;
    --p-accent:#9cc2f5; --p-accent-ink:#0b1220; --p-action:#9cc2f5; --p-action-ink:#0b1220;
    --p-inv-bg:#060b15; --p-inv-surface:#141b29; --p-inv-ink:#e8eef6; --p-inv-muted:#8d95a1;
    --p-inv-accent:#9cc2f5; --p-inv-accent-ink:#0b1220; --p-inv-action:#9cc2f5; --p-inv-action-ink:#0b1220;
    --v-slow:#5f93d0; --v-good:#2bb685; --v-high:#e6a129; --v-over:#ef6a62; --v-still:#5b6575;
  }
  html[data-ground="sky"] { --ground-bg:#1b2a3e; --ground-surface:#22344b; --ground-ink:#e8eef6; --ground-muted:#a7b4c6; --ground-accent:#2f5d8f; }
}
</style>
<script>document.documentElement.classList.add('m-enter');setTimeout(()=>document.documentElement.classList.add('m-enter-done'),700)</script>
<script src="/assets/backgrounds/backgrounds.js"></script>
<script>document.documentElement.classList.add('mo-js');setTimeout(()=>document.documentElement.classList.add('mo-safe'),2500)</script>
<link rel="modulepreload" href="/assets/moments/moments.js">
<link rel="modulepreload" href="/assets/moments/lib.js">
<link rel="modulepreload" href="/assets/moments/word-highlight/moment.js">
<link rel="modulepreload" href="/assets/moments/iris-opens/moment.js">
<link rel="stylesheet" href="/assets/demo/page.css">
<script type="application/ld+json">${jsonLd(lang, x)}</script>
</head>`;
};
