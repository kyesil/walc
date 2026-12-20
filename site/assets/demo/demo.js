// The live demo: asks the EPANET worker of the app for every result and draws what comes back.
// Engine folder: data-engine on #demo (default /app/epanet/), or ?engine=/path/ for a test.
// No engine: the same cases, solved beforehand with the same engine, from precomputed.json.
import { BASE, M_TO_BAR, SPEEDS, TARGET, keyOf, solve } from './model.js';
import { band, drawNetwork, num } from './view.js';

const root = document.getElementById('demo');
const $ = (s) => root.querySelector(s);
const lang = () => (document.documentElement.lang === 'tr' ? 'tr' : 'en');
const state = { ...BASE, off: false };
const tallQuery = matchMedia('(max-width: 639px)');

const SAY = {
  en: {
    loading: 'Loading the engine', solving: 'Solving',
    live: (n, ms) => `Solved in your browser by EPANET 2.3.5: ${n} ${n === 1 ? 'run' : 'runs'}, ${ms} ms`,
    saved: 'Precomputed with EPANET 2.3.5. The live engine did not load.',
    first: 'Precomputed with EPANET 2.3.5',
    failed: 'Check the connection and load the page again.',
    none: 'No result for these settings.',
    stopped: 'The pump is off. No flow, no pressure at the taps.',
    ok: 'Every tap has 2.0 bar or more.',
    short: (b) => `The pump cannot hold 2.0 bar with this main, even at 110 % speed. Tap D gets ${b} bar.`,
    low: (b) => `Tap D gets ${b} bar, under the 2.0 bar target.`,
    negative: 'Negative pressure: this network cannot deliver the demand asked of it.',
    pause: 'Pause the flow', play: 'Play the flow',
  },
  tr: {
    loading: 'Motor yükleniyor', solving: 'Çözülüyor',
    live: (n, ms) => `Tarayıcınızda EPANET 2.3.5 ile çözüldü: ${n} çözüm, ${ms} ms`,
    saved: 'EPANET 2.3.5 ile önceden hesaplandı. Canlı motor yüklenemedi.',
    first: 'EPANET 2.3.5 ile önceden hesaplandı',
    failed: 'Bağlantıyı denetleyip sayfayı yeniden yükleyin.',
    none: 'Bu ayarlar için sonuç yok.',
    stopped: 'Pompa kapalı. Akış yok, kullanım noktalarında basınç yok.',
    ok: 'Her noktada 2,0 bar veya daha fazlası var.',
    short: (b) => `Bu ana boruyla pompa %110 devirde bile 2,0 bar tutamıyor. D noktasına ${b} bar ulaşıyor.`,
    low: (b) => `D noktasında ${b} bar var, hedef 2,0 bar.`,
    negative: 'Negatif basınç: bu şebeke istenen debiyi veremez.',
    pause: 'Akışı durdur', play: 'Akışı oynat',
  },
};

/* ---------------------------------------------------------------- the engine */
const engineBase = () => {
  const asked = new URLSearchParams(location.search).get('engine') || root.dataset.engine || '/app/epanet/';
  const url = new URL(asked.endsWith('/') ? asked : `${asked}/`, location.href);
  return url.origin === location.origin ? url.href : new URL('/app/epanet/', location.href).href;
};
let worker = null, engine = null, next = 0;
const waiting = new Map();
const call = (msg) => new Promise((resolve, reject) => {
  const id = ++next;
  waiting.set(id, { resolve, reject });
  worker.postMessage({ id, ...msg });
});
function startEngine() {
  engine ??= new Promise((resolve, reject) => {
    const give = setTimeout(() => reject(new Error('engine timeout')), 15000);
    const fail = (e) => {
      clearTimeout(give);
      reject(new Error(e?.message || 'engine not found'));
      waiting.forEach((w) => w.reject(new Error('engine stopped')));
      waiting.clear();
    };
    try { worker = new Worker(`${engineBase()}walc_epanet_worker.js`); } catch (e) { fail(e); return; }
    worker.onerror = fail;
    worker.onmessage = ({ data }) => {
      const w = waiting.get(data.id);
      waiting.delete(data.id);
      if (data.ok) w?.resolve(data); else w?.reject(new Error(data.error));
    };
    call({ cmd: 'version' }).then(() => { clearTimeout(give); resolve(); }, fail);
  });
  return engine;
}
const runInp = async (inp) => JSON.parse((await call({ cmd: 'run', inp, flags: 0 })).json);

let saved = null;
const precomputed = () => (saved ??= fetch(new URL('./precomputed.json', import.meta.url)).then((r) => {
  if (!r.ok) throw new Error(`precomputed ${r.status}`);
  return r.json();
}).catch((e) => { saved = null; throw e; }));

/* ---------------------------------------------------------------- drawing */
let shown = null;    // last result on screen
let lost = false;    // neither the engine nor the saved results answered: no figure may stay
let status = { kind: 'first' };
const picture = $('[data-net]');
function paint() {
  const l = lang(), S = SAY[l];
  if (lost) {
    picture.innerHTML = drawNetwork({ dn: state.dn, speed: state.speed }, { lang: l, tall: tallQuery.matches, off: state.off, blank: !state.off });
    root.querySelectorAll('[data-out]').forEach((o) => { o.textContent = '–'; });
    $('[data-out="v"]').dataset.band = '';
    $('[name="demo-speed"]').disabled = state.off || state.mode !== 'manual';
    $('[data-note]').dataset.kind = 'off';
    $('[data-note]').textContent = state.off ? S.stopped : S.none;
  } else if (shown) {
    const r = shown, off = state.off;
    picture.innerHTML = drawNetwork(r, { lang: l, tall: tallQuery.matches, off });
    const bar = r.p.D * M_TO_BAR;
    const set = (k, v) => { $(`[data-out="${k}"]`).textContent = v; };
    const dash = '–';
    set('duty', off ? dash : `${num(r.pumpQ * 3.6, 1, l)} m³/h, ${num(r.pumpH, 1, l)} m`);
    const speed = $('[name="demo-speed"]');
    speed.disabled = off || state.mode !== 'manual';
    if (speed.disabled) speed.value = r.speed;
    const pct = num((speed.disabled ? r.speed : state.speed) * 100, 0, l);
    set('speed', off ? dash : l === 'tr' ? `%${pct}` : `${pct} %`);
    set('loss', off ? dash : `${num(r.h.M, 2, l)} m`);
    set('v', off ? dash : `${num(r.v.M, 2, l)} m/s`);
    set('tap', off ? dash : `${num(bar, 1, l)} bar`);
    set('kw', off ? dash : `${num(r.kw, 2, l)} kW`);
    set('kwh', off ? dash : `${num(r.kwh, 0, l)} kWh`);
    $('[data-out="v"]').dataset.band = off ? '' : band(r.v.M);
    const note = $('[data-note]');
    const bad = !off && r.p.D < TARGET - 0.05;
    note.dataset.kind = off ? 'off' : bad ? 'bad' : 'ok';
    note.textContent = off ? S.stopped : Math.min(...Object.values(r.p)) < 0 ? S.negative : !bad ? S.ok : r.short ? S.short(num(bar, 1, l)) : S.low(num(bar, 1, l));
  }
  const line = $('[data-status]');
  line.dataset.kind = status.kind;
  line.textContent = status.kind === 'live' ? S.live(status.runs, status.ms) : S[status.kind];
  root.toggleAttribute('data-busy', status.kind === 'loading' || status.kind === 'solving');
  const d = $('[data-demand-out]');
  d.textContent = l === 'tr' ? `%${num(state.demand * 100, 0, l)}` : `${num(state.demand * 100, 0, l)} %`;
  root.querySelectorAll('input[type=range]').forEach((i) => i.style.setProperty('--at', `${((i.value - i.min) / (i.max - i.min)) * 100}%`));
  const p = $('.loop-pause');
  const paused = picture.classList.contains('is-paused');
  p.setAttribute('aria-label', paused ? S.play : S.pause);
  p.title = paused ? S.play : S.pause;
}

/* ---------------------------------------------------------------- solving: the last setting wins */
let turn = 0, timer = 0;
async function update() {
  const mine = ++turn;
  const ask = { dn: state.dn, demand: state.demand, mode: state.mode, speed: state.speed };
  if (state.off) { if (shown) shown = { ...shown, dn: ask.dn }; paint(); return; }
  const slow = setTimeout(() => { if (mine === turn) { status = { kind: worker ? 'solving' : 'loading' }; paint(); } }, 60);
  try {
    const t = performance.now();
    await startEngine();
    const t1 = performance.now();
    const r = await solve(runInp, ask);
    if (mine !== turn) return;
    shown = r;
    lost = false;
    status = { kind: 'live', runs: r.runs, ms: Math.max(1, Math.round(performance.now() - Math.max(t, t1))) };
  } catch (e) {
    if (mine !== turn) return;
    console.info('demo: precomputed results in use,', e.message);
    try {
      const all = await precomputed();
      if (mine !== turn) return;
      shown = { ...all.results[keyOf(ask)], dn: ask.dn, demand: ask.demand };
      lost = false;
      status = { kind: 'saved' };
    } catch {
      if (mine !== turn) return;
      lost = true;
      status = { kind: 'failed' };
    }
  } finally {
    clearTimeout(slow);
    if (mine === turn) paint();
  }
}
const later = () => { clearTimeout(timer); timer = setTimeout(update, 140); paint(); };

/* ---------------------------------------------------------------- controls */
root.addEventListener('input', (e) => {
  const t = e.target;
  if (t.name === 'demo-dn') state.dn = +t.value;
  else if (t.name === 'demo-demand') state.demand = +t.value;
  else if (t.name === 'demo-pump') {
    state.off = t.value === 'off';
    if (!state.off) state.mode = t.value;
    if (t.value === 'manual' && shown) {
      // start the hand setting from the speed on screen
      state.speed = SPEEDS.reduce((a, b) => (Math.abs(b - shown.speed) < Math.abs(a - shown.speed) ? b : a));
      $('[name="demo-speed"]').value = state.speed;
    }
  } else if (t.name === 'demo-speed') state.speed = +(+t.value).toFixed(2);
  else return;
  later();
});
$('.loop-pause').addEventListener('click', (e) => {
  const paused = picture.classList.toggle('is-paused');
  e.currentTarget.setAttribute('aria-pressed', String(paused));
  paint();
});
tallQuery.addEventListener('change', paint);
document.addEventListener('langchange', paint);

// the base case is in the page already; the engine loads when the demo comes near
precomputed().then((all) => { if (!shown) { shown = { ...all.results[keyOf(BASE)], dn: BASE.dn, demand: 1 }; paint(); } }, () => {});
new IntersectionObserver((seen, io) => {
  if (!seen.some((s) => s.isIntersecting)) return;
  io.disconnect();
  update();
}, { rootMargin: '600px 0px' }).observe(root);
new IntersectionObserver(([s]) => picture.classList.toggle('is-away', !s.isIntersecting)).observe(picture);
