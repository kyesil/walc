// The <head> of the page. at(name, english, turkish) writes an attribute in both languages.
export const head = (at) => `<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title data-tr="Walculator: akışkan ve boru hesap uygulaması, ücretsiz ve açık kaynak">Walculator: free, open-source fluid and pipe calculation app</title>
<meta name="description" ${at('content', 'Pipe friction, looped networks on EPANET 2.3.5, pumps, gas lines, channels and tanks in one free app for building services, pump sales, irrigation and plant crews.', 'Boru sürtünmesi, EPANET 2.3.5 ile halka şebeke, pompa, gaz hattı, kanal ve tank hesapları tek ücretsiz uygulamada: tesisat büroları, pompa satıcıları, sulama ve bakım ekipleri için.')}>
<meta property="og:type" content="website">
<meta property="og:title" content="Walculator: free, open-source fluid and pipe calculation app">
<meta property="og:description" content="Size a line, solve a looped network, check a pump. Open source under GPL-3.0.">
<meta property="og:image" content="https://walc.yesil.dev/share.jpg">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="apple-touch-icon.png">
<meta name="theme-color" content="#f8fafc" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#0b1220" media="(prefers-color-scheme: dark)">
<link rel="canonical" href="https://walc.yesil.dev/">
<meta name="site-kind" content="software">
<meta name="page-type" content="software">
<script>/* the language before the first paint: ?lang=, the visitor's choice, the browser */
(function(){var q=new URLSearchParams(location.search).get('lang'),s=null;try{s=localStorage.getItem('walc-lang')}catch(e){}
var l=q||s||navigator.language||'en';if(/^tr/i.test(l)){var h=document.documentElement;h.lang='tr';h.classList.add('i18n-wait');setTimeout(function(){h.classList.remove('i18n-wait')},3000)}})()</script>
<link rel="preload" href="assets/fonts/geist-latin-wght-normal.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="assets/system.css">
<link rel="stylesheet" href="assets/ui/cards.css">
<link rel="stylesheet" href="assets/motion/motion.css">
<link rel="stylesheet" href="assets/backgrounds/backgrounds.css">
<link rel="stylesheet" href="assets/layout/layout.css">
<link rel="stylesheet" href="assets/icons/icon.css">
<link rel="stylesheet" href="assets/ui/base.css">
<link rel="stylesheet" href="assets/ui/code/fragment.css">
<style>
.nav__logo .walc-logo { width: 150px; height: 30px; flex: none; }
@media (max-width: 480px) { .nav__logo .walc-logo { width: 115px; height: 23px; } }
@font-face { font-family: "Geist"; font-style: normal; font-weight: 100 900; font-display: swap; src: url(assets/fonts/geist-latin-ext-wght-normal.woff2) format("woff2"); unicode-range: U+0100-02BA,U+02BD-02C5,U+02C7-02CC,U+02CE-02D7,U+02DD-02FF,U+0304,U+0308,U+0329,U+1D00-1DBF,U+1E00-1E9F,U+1EF2-1EFF,U+2020,U+20A0-20AB,U+20AD-20C0,U+2113,U+2C60-2C7F,U+A720-A7FF; }
@font-face { font-family: "Geist"; font-style: normal; font-weight: 100 900; font-display: swap; src: url(assets/fonts/geist-latin-wght-normal.woff2) format("woff2"); unicode-range: U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+0304,U+0308,U+0329,U+2000-206F,U+20AC,U+2122,U+2191,U+2193,U+2212,U+2215,U+FEFF,U+FFFD; }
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
.i18n-wait body { visibility: hidden; }
</style>
<script>document.documentElement.classList.add('m-enter');setTimeout(()=>document.documentElement.classList.add('m-enter-done'),700)</script>
<script src="assets/backgrounds/backgrounds.js"></script>
<script>document.documentElement.classList.add('mo-js');setTimeout(()=>document.documentElement.classList.add('mo-safe'),2500)</script>
<link rel="modulepreload" href="assets/moments/moments.js">
<link rel="modulepreload" href="assets/moments/lib.js">
<link rel="modulepreload" href="assets/moments/word-highlight/moment.js">
<link rel="modulepreload" href="assets/moments/iris-opens/moment.js">
<link rel="stylesheet" href="assets/demo/page.css">
<script type="application/ld+json">{"@context":"https://schema.org","@type":"SoftwareApplication","name":"Walculator","applicationCategory":"EngineeringApplication","operatingSystem":"Web browser","inLanguage":["tr","en"],"license":"https://www.gnu.org/licenses/gpl-3.0.html","offers":{"@type":"Offer","price":"0","priceCurrency":"USD"},"author":{"@type":"Organization","name":"yesil.dev","url":"https://yesil.dev"}}</script>
</head>`;
