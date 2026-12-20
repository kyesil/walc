// Every number on the page: solves the demo network with the real EPANET engine (Node runner)
// and writes the JSON files the page and the template read. Nothing here is typed by hand.
//   node walc/site/tools/data.mjs        (tools/build.mjs runs it too)
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { engineVersion, runInp } from '../../scripts/epanet-run.mjs';
import * as M from '../assets/demo/model.js';

const here = dirname(fileURLToPath(import.meta.url));
const out = join(here, '..', 'assets', 'demo');
const run = (inp) => runInp(inp, { report: false });
const round = (x, d) => +x.toFixed(d);
const slim = (o, d) => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, round(v, d)]));

export async function makeData() {
  mkdirSync(out, { recursive: true });
  const engine = await engineVersion(); // 20305 = 2.3.5

  // the fallback grid: every position the controls can take
  const results = {};
  for (const dn of Object.keys(M.MAINS).map(Number)) {
    for (const demand of M.DEMANDS) {
      for (const c of [{ mode: 'auto' }, ...M.SPEEDS.map((speed) => ({ mode: 'manual', speed }))]) {
        const r = await M.solve(run, { dn, demand, ...c });
        results[M.keyOf({ dn, demand, ...c })] = {
          speed: round(r.speed, 4), short: r.short,
          p: slim(r.p, 3), q: slim(r.q, 4), v: slim(r.v, 4), h: slim(r.h, 4),
          f: round(r.f, 5), pumpQ: round(r.pumpQ, 3), pumpH: round(r.pumpH, 3), kw: round(r.kw, 4), kwh: round(r.kwh, 1),
        };
      }
    }
  }
  writeFileSync(join(out, 'precomputed.json'), JSON.stringify({ engine, results }));

  // the story: the same line, the same taps, the same pressure, four pipe sizes
  const story = {};
  for (const dn of Object.keys(M.MAINS).map(Number)) {
    const r = await M.solve(run, { dn, demand: 1, mode: 'auto' });
    story[dn] = { v: r.v.M, h: r.h.M, pumpH: r.pumpH, kw: r.kw, kwh: r.kwh, speed: r.speed };
  }
  const [s, b] = [story[50], story[80]];
  const data = {
    engine, length: M.MAIN_LENGTH, hours: M.HOURS, eff: M.EFFICIENCY, flow: 4, flowH: 14.4,
    story, diff: { kwh: s.kwh - b.kwh, pct: ((s.kwh - b.kwh) / b.kwh) * 100, times: s.h / b.h },
    base: await M.solve(run, M.BASE),
  };
  writeFileSync(join(out, 'story.json'), JSON.stringify(data, null, 1));
  return data;
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const d = await makeData();
  console.log(JSON.stringify(d, null, 1));
}
