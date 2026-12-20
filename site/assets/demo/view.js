// Draws the demo network as an SVG string. Pure: the build script renders the first picture with
// it (so the page shows the base case with no script), the page renders every later one.
import { M_TO_BAR, MAX_SPEED, NODES, PIPES, TARGET } from './model.js';

export const WORDS = {
  en: {
    title: 'Pumped water network: a tank, a pump, a main pipe and a loop with four taps',
    tank: 'Tank', pump: 'Pump', off: 'off', main: 'Main', bar: 'bar', ms: 'm/s', lmin: 'L/min',
  },
  tr: {
    title: 'Pompalı su şebekesi: bir depo, bir pompa, ana boru ve dört kullanım noktalı bir halka',
    tank: 'Depo', pump: 'Pompa', off: 'kapalı', main: 'Ana boru', bar: 'bar', ms: 'm/s', lmin: 'L/dk',
  },
};

/** Velocity bands: class, upper limit in m/s. */
export const BANDS = [['slow', 0.5], ['good', 1.5], ['high', 2], ['over', Infinity]];
export const band = (v) => BANDS.find(([, max]) => Math.abs(v) < max)[0];
export const num = (x, d, lang) => new Intl.NumberFormat(lang === 'tr' ? 'tr-TR' : 'en-US', { minimumFractionDigits: d, maximumFractionDigits: d }).format(x);

// two drawings: wide from 560 px, tall for a phone. Text is drawn at true size in both.
const WIDE = {
  w: 704, h: 404,
  at: { R: [44, 320], PU: [134, 320], P: [178, 320], A: [346, 228], B: [490, 88], C: [490, 332], D: [642, 182] },
  label: { A: [-14, -46, 'end'], B: [0, -34, 'middle'], C: [0, 46, 'middle'], D: [0, -34, 'middle'] },
  pipe: { M: [0.5, 0, -50], AB: [0.5, -16, -14, 'end'], AC: [0.5, -16, 26, 'end'], BD: [0.5, -12, 22, 'end'], CD: [0.5, 14, 24, 'start'] },
};
const TALL = {
  w: 342, h: 420,
  at: { R: [40, 372], PU: [116, 372], P: [152, 372], A: [152, 226], B: [92, 108], C: [270, 190], D: [232, 62] },
  label: { A: [-18, 6, 'end'], B: [-14, -30, 'middle'], C: [22, 42, 'middle'], D: [44, -26, 'middle'] },
  pipe: { M: [0.5, 16, -4, 'start'], AB: [0.5, 12, 16, 'start'], AC: [0.5, -8, 30, 'middle'], BD: [0.5, 4, -16, 'middle'], CD: [0.5, 14, 4, 'start'] },
};
const WEIGHT = { 50: 7, 65: 9, 80: 11, 100: 14 };

export function drawNetwork(r, { lang = 'en', tall = false, off = false, blank = false } = {}) {
  // blank: no result to show, so the still drawing without a figure
  off ||= blank;
  const L = tall ? TALL : WIDE;
  const W = WORDS[lang];
  const at = L.at;
  const out = [];
  const pt = (a, b, t) => [at[a][0] + (at[b][0] - at[a][0]) * t, at[a][1] + (at[b][1] - at[a][1]) * t];

  // suction line, then every pipe: the wall, the colour, the moving dashes, an arrow
  out.push(`<path class="nw-suction" d="M${at.R.join(' ')}L${at.P.join(' ')}"/>`);
  for (const [id, a, b] of PIPES) {
    const v = off ? 0 : r.v[id];
    const back = !off && r.q[id] < 0;
    const [from, to] = back ? [b, a] : [a, b];
    const d = `M${at[from].join(' ')}L${at[to].join(' ')}`;
    const w = id === 'M' ? WEIGHT[r.dn] : 6;
    out.push(`<path class="nw-pipe nw-${off ? 'still' : band(v)}" stroke-width="${w}" d="${d}"/>`);
    if (!off) {
      // 18 px of dash pattern; faster water, shorter turn
      out.push(`<path class="nw-flow" style="animation-duration:${Math.max(0.28, 0.9 / Math.max(0.12, Math.abs(v))).toFixed(2)}s" stroke-width="${Math.max(2, w * 0.34).toFixed(1)}" d="${d}"/>`);
      const [x, y] = pt(from, to, 0.5);
      const deg = (Math.atan2(at[to][1] - at[from][1], at[to][0] - at[from][0]) * 180) / Math.PI;
      out.push(`<path class="nw-arrow" transform="translate(${x.toFixed(1)} ${y.toFixed(1)}) rotate(${deg.toFixed(1)})" d="M-8 -6L11 0L-8 6Z"/>`);
    }
  }
  for (const [id, a, b] of PIPES) {
    const [t, dx, dy, anchor = 'middle'] = L.pipe[id];
    const [x, y] = pt(a, b, t);
    const text = blank ? '–' : off ? `0 ${W.ms}` : `${num(Math.abs(r.v[id]), 2, lang)} ${W.ms}`;
    const first = id === 'M' ? `<tspan class="nw-name">${W.main} DN${r.dn}</tspan><tspan x="${(x + dx).toFixed(1)}" dy="1.2em">${text}</tspan>` : text;
    out.push(`<text class="nw-v" text-anchor="${anchor}" x="${(x + dx).toFixed(1)}" y="${(y + dy).toFixed(1)}">${first}</text>`);
  }

  // tank
  const [rx, ry] = at.R;
  out.push(`<path class="nw-tank" d="M${rx - 26} ${ry - 30}V${ry + 22}H${rx + 26}V${ry - 30}"/><path class="nw-water" d="M${rx - 24} ${ry - 14}H${rx + 24}V${ry + 20}H${rx - 24}Z"/>`);
  out.push(`<text class="nw-name" text-anchor="middle" x="${rx}" y="${ry + 42}">${W.tank}</text>`);
  // pump
  const [px, py] = at.PU;
  const pct = num(r.speed * 100, 0, lang);
  const pumpText = blank ? '' : off ? W.off : lang === 'tr' ? `%${pct}` : `${pct} %`;
  out.push(`<circle class="nw-pump${off ? ' is-off' : ''}" cx="${px}" cy="${py}" r="19"/><path class="nw-blade" d="M${px - 7} ${py - 11}L${px + 12} ${py}L${px - 7} ${py + 11}Z"/>`);
  out.push(`<text class="nw-name" text-anchor="middle" x="${px}" y="${py + 42}">${W.pump} ${pumpText}</text>`);

  // taps
  for (const [id] of NODES) {
    if (id === 'P') continue;
    const [x, y] = at[id];
    const bar = off ? null : r.p[id] * M_TO_BAR;
    const low = !off && r.p[id] < TARGET - 0.05;
    const [dx, dy, anchor] = L.label[id];
    out.push(`<circle class="nw-node${low ? ' is-low' : ''}" cx="${x}" cy="${y}" r="8"/>`);
    out.push(`<text class="nw-p${low ? ' is-low' : ''}" text-anchor="${anchor}" x="${x + dx}" y="${y + dy}"><tspan class="nw-name">${id}</tspan> ${bar === null ? '–' : `${num(bar, 1, lang)} ${W.bar}`}</text>`);
  }
  return `<svg class="nw" viewBox="0 0 ${L.w} ${L.h}" role="img" aria-label="${W.title}" data-max="${MAX_SPEED}">${out.join('')}</svg>`;
}
