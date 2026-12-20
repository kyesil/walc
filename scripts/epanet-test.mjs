#!/usr/bin/env node
// EPANET 2.3 engine — simulation test suite (runs the shipped WebAssembly through Node).
//
//   node scripts/epanet-test.mjs [--md <file>] [--verbose]
//
// Part A  Reference networks: EPANET's Net1 run vs. the binary output file shipped in the
//         EPANET repository (tests/data/net1.out) + the hard-coded values of EPANET's own
//         output-library unit test (tests/outfile/test_output.cpp).
// Part B  Net1/Net2/Net3 example networks: run + self-consistency (nodal continuity,
//         system flow balance). No reference outputs ship for Net2/Net3.
// Part C  Hand-checkable cases with analytic answers computed here.
// Exit code 0 when every check passes.
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runInp, engineVersion } from './epanet-run.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const engineDir = resolve(here, '..', 'engine');
const examples = join(engineDir, 'third_party', 'epanet', 'example-networks');
const refDir = join(engineDir, 'testdata', 'reference');
const caseDir = join(engineDir, 'testdata', 'cases');

const args = process.argv.slice(2);
const verbose = args.includes('--verbose');
const mdIdx = args.indexOf('--md');
const mdPath = mdIdx >= 0 ? args[mdIdx + 1] : null;

// ---------------------------------------------------------------------------
// tiny harness
// ---------------------------------------------------------------------------
const rows = [];
function check(group, name, pass, detail) {
  rows.push({ group, name, pass: !!pass, detail: detail ?? '' });
  if (verbose || !pass) console.log(`${pass ? 'PASS' : 'FAIL'}  [${group}] ${name}  ${detail ?? ''}`);
}
const fmt = (x, d = 4) => (Number.isFinite(x) ? Number(x.toPrecision(d)).toString() : String(x));
const relErr = (a, b) => Math.abs(a - b) / Math.max(Math.abs(b), 1e-12);
const byId = (arr) => Object.fromEntries(arr.map((e) => [e.id, e]));
function bisect(fn, lo, hi, tol = 1e-12, it = 300) {
  let flo = fn(lo);
  for (let i = 0; i < it; i++) {
    const mid = 0.5 * (lo + hi);
    const fm = fn(mid);
    if (Math.sign(fm) === Math.sign(flo)) { lo = mid; flo = fm; } else hi = mid;
    if (hi - lo < tol) break;
  }
  return 0.5 * (lo + hi);
}

// ---------------------------------------------------------------------------
// hydraulics by hand (SI). EPANET works internally in ft/cfs with g = 32.2 ft/s²
// and ν = 1.1e-5 ft²/s (VISCOSITY 1.0); the same constants are used here.
// ---------------------------------------------------------------------------
const G = 32.2 * 0.3048;                 // 9.81456 m/s²
const NU = 1.1e-5 * 0.3048 * 0.3048;     // 1.0219e-6 m²/s
const area = (D) => Math.PI * D * D / 4;
const reynolds = (Q, D) => (Math.abs(Q) / area(D)) * D / NU;
/** Swamee–Jain (EPANET's D-W friction for Re ≥ 4000). */
function fSwameeJain(Q, D, eps) {
  const Re = reynolds(Q, D);
  if (Re < 2000) return 64 / Re;
  return 0.25 / Math.log10(eps / D / 3.7 + 5.74 / Re ** 0.9) ** 2;
}
/** Colebrook–White, solved by fixed-point iteration. */
function fColebrook(Q, D, eps) {
  const Re = reynolds(Q, D);
  let x = 1 / Math.sqrt(fSwameeJain(Q, D, eps));
  for (let i = 0; i < 100; i++) x = -2 * Math.log10(eps / D / 3.7 + 2.51 * x / Re);
  return 1 / (x * x);
}
/** Darcy–Weisbach head loss (m) for flow Q (m³/s). */
const hfDW = (Q, L, D, eps, f = fSwameeJain) => {
  if (Q === 0) return 0;
  const v = Math.abs(Q) / area(D);
  return f(Q, D, eps) * (L / D) * v * v / (2 * G);
};
/** Flow (m³/s) through a D-W pipe for a given head loss (m). */
const qFromHf = (hf, L, D, eps) => (hf <= 0 ? 0 : bisect((q) => hfDW(q, L, D, eps) - hf, 0, 10));
/** Hazen–Williams head loss (m), EPANET form in US units: h = 4.727 L q^1.852 / (C^1.852 d^4.871). */
function hfHW_epanet(Q, L, D, C) {
  const q = Q / 0.3048 ** 3, Lf = L / 0.3048, d = D / 0.3048;
  return 4.727 * Lf * q ** 1.852 / (C ** 1.852 * d ** 4.871) * 0.3048;
}
/** Hazen–Williams in its common SI form: h = 10.67 L Q^1.852 / (C^1.852 D^4.87). */
const hfHW_SI = (Q, L, D, C) => 10.67 * L * Q ** 1.852 / (C ** 1.852 * D ** 4.87);

const LPS = 1e-3; // L/s → m³/s

// ---------------------------------------------------------------------------
// EPANET binary output reader (format: EPANET 2.x output file, little endian)
// prolog: 15 INT4 header, 3×80 title, 2×260 file names, 2×32 chem name/units,
// then IDs; results are located from the epilog at the end of the file.
// ---------------------------------------------------------------------------
function readOut(path) {
  const buf = readFileSync(path);
  const i4 = (o) => buf.readInt32LE(o);
  const f4 = (o) => buf.readFloatLE(o);
  const magic = i4(0);
  const nnodes = i4(8), ntanks = i4(12), nlinks = i4(16), npumps = i4(20);
  const end = buf.length;
  const nper = i4(end - 12), warn = i4(end - 8), magic2 = i4(end - 4);
  const perSize = (4 * nnodes + 8 * nlinks) * 4;
  const resStart = end - 28 - nper * perSize;
  const idOff = 15 * 4 + 3 * 80 + 2 * 260 + 2 * 32;
  const str = (o, n) => buf.toString('latin1', o, o + n).replace(/\0.*$/s, '').trim();
  const nodeIds = [], linkIds = [];
  for (let i = 0; i < nnodes; i++) nodeIds.push(str(idOff + 32 * i, 32));
  for (let i = 0; i < nlinks; i++) linkIds.push(str(idOff + 32 * (nnodes + i), 32));
  const NODE = { demand: 0, head: 1, pressure: 2, quality: 3 };
  const LINK = { flow: 0, velocity: 1, headloss: 2, quality: 3, status: 4, setting: 5, reaction: 6, friction: 7 };
  const node = (period, v, i) => f4(resStart + period * perSize + (NODE[v] * nnodes + i) * 4);
  const link = (period, v, i) =>
    f4(resStart + period * perSize + (4 * nnodes + LINK[v] * nlinks + i) * 4);
  return { magic, magic2, nnodes, ntanks, nlinks, npumps, nper, warn, nodeIds, linkIds, node, link };
}

// ---------------------------------------------------------------------------
// Part A — Net1 vs. EPANET's shipped reference output
// ---------------------------------------------------------------------------
async function partA() {
  const g = 'A Net1 reference';
  const out = readOut(join(refDir, 'net1.out'));
  check(g, 'net1.out readable (magic numbers, 25 periods)',
    out.magic === 516114521 && out.magic2 === 516114521 && out.nper === 25,
    `nodes ${out.nnodes}, links ${out.nlinks}, periods ${out.nper}`);

  // 1) validate the reader against the literal values of EPANET's own unit test
  //    (tests/outfile/test_output.cpp, file example1.out = same simulation).
  const refPress2 = [119.25731, 120.45029, 121.19854, 122.00622, 122.37414, 122.8122, 122.82034,
    122.90379, 123.40434, 123.81807];
  const refFlow2 = [1234.2072, 1220.4274, 1164.4, 1154.8175, 1100.0635, 1094.759, 1041.7854,
    1040.7617, 1087.556, 1082.5011];
  const refQual1 = [1.0, 0.44407997, 0.43766347, 0.42827705, 0.41342604, 0.42804748, 0.44152543,
    0.40502965, 0.38635802, 1.0, 0.96745253];
  const refFlowP1 = [1848.5812, 1220.4274, 130.11162, 187.6893, 119.8884, 40.464489, -748.58112,
    478.15378, 191.73459, 30.111609, 140.46449, 59.535515, 1848.5812];
  let worst = 0;
  refPress2.forEach((v, k) => { worst = Math.max(worst, relErr(out.node(k, 'pressure', 1), v)); });
  refFlow2.forEach((v, k) => { worst = Math.max(worst, relErr(out.link(k, 'flow', 1), v)); });
  refQual1.forEach((v, i) => { worst = Math.max(worst, relErr(out.node(1, 'quality', i), v)); });
  refFlowP1.forEach((v, i) => { worst = Math.max(worst, relErr(out.link(1, 'flow', i), v)); });
  check(g, 'reader reproduces test_output.cpp literals (40 values)', worst < 1e-6, `max rel err ${fmt(worst)}`);

  // 2) run Net1 (tests/data/net1.inp) with water quality and compare every period
  const inp = readFileSync(join(refDir, 'net1.inp'), 'utf8');
  const r = await runInp(inp, { quality: true });
  check(g, 'Net1 runs ok, version 2.3', r.ok && r.version >= 20300 && r.version < 20400,
    `version ${r.version}, ${r.times.length} periods, warnings ${r.warnings.length}`);
  const sameIds = JSON.stringify(r.nodes.map((n) => n.id)) === JSON.stringify(out.nodeIds) &&
    JSON.stringify(r.links.map((l) => l.id)) === JSON.stringify(out.linkIds);
  check(g, 'node/link IDs and order identical to reference', sameIds);
  check(g, 'report times identical (0..24 h, 1 h)', r.times.length === out.nper &&
    r.times.every((t, k) => t === k * 3600));

  const fields = [
    ['node', 'pressure', 'pressure', 0.01, 'psi'],
    ['node', 'head', 'head', 0.01, 'ft'],
    ['node', 'demand', 'demand', 0.01, 'gpm'],
    ['node', 'quality', 'quality', 0.01, 'mg/L'],
    ['link', 'flow', 'flow', 0.05, 'gpm'],
    ['link', 'velocity', 'velocity', 0.001, 'ft/s'],
    ['link', 'unitHeadloss', 'headloss', 0.01, 'ft/kft'],
    ['link', 'status', 'status', 0, '-'],
  ];
  for (const [kind, ours, theirs, absTol, unit] of fields) {
    let maxAbs = 0, maxRel = 0, where = '', bad = 0, count = 0, sumAbs = 0;
    const list = kind === 'node' ? r.nodes : r.links;
    for (let k = 0; k < out.nper; k++) {
      list.forEach((e, i) => {
        let a = e[ours][k];
        let b = kind === 'node' ? out.node(k, theirs, i) : out.link(k, theirs, i);
        if (ours === 'status') {
          // binary file stores EPANET's internal status codes (0..8); map to closed/open
          b = b <= 2 ? 0 : 1; a = a === 0 ? 0 : 1;
        }
        const d = Math.abs(a - b);
        count++;
        sumAbs += d;
        if (d > maxAbs) { maxAbs = d; where = `${e.id}@${k}h ours ${fmt(a, 7)} ref ${fmt(b, 7)}`; }
        if (Math.abs(b) > 1) maxRel = Math.max(maxRel, d / Math.abs(b));
        if (!(d <= absTol || d / Math.max(Math.abs(b), 1e-12) <= 1e-4)) bad++;
      });
    }
    if (ours === 'quality') {
      // net1.out was written by EPANET 2.0.12 (version field 20012); EPANET 2.2 re-wrote the whole
      // water-quality engine (ReleaseNotes2_2: node-ordered Lagrangian transport). Values agree
      // except near concentration fronts, so quality is checked statistically.
      const share = 1 - bad / count;
      check(g, `node quality: ${count} values vs net1.out (2.0.12 quality engine) — ≥ 90 % within ${absTol} mg/L, mean |Δ| ≤ 0.01`,
        share >= 0.9 && sumAbs / count <= 0.01,
        `${fmt(100 * share, 3)} % within tol, mean |Δ| ${fmt(sumAbs / count)} mg/L, max ${fmt(maxAbs)} (front at ${where})`);
      continue;
    }
    check(g, `${kind} ${ours}: all ${list.length}×${out.nper} values vs net1.out`, bad === 0,
      `max |Δ| ${fmt(maxAbs)} ${unit} (tol ${absTol} or 1e-4 rel), max rel ${fmt(maxRel)}; worst ${where}`);
  }
  const pe = r.energy.pumps[0];
  check(g, 'pump 9 energy report = test_output.cpp (57.712959 %, 75 %, 880.41583, 96.254318, 96.707115 kW)',
    relErr(pe.utilization, 57.712959) < 1e-5 && relErr(pe.avgEfficiency, 75) < 1e-6 &&
    relErr(pe.kwhPerFlow, 880.41583) < 1e-5 && relErr(pe.avgKw, 96.254318) < 1e-5 &&
    relErr(pe.peakKw, 96.707115) < 1e-5,
    `${fmt(pe.utilization, 8)} %, ${fmt(pe.avgEfficiency)} %, ${fmt(pe.kwhPerFlow, 8)} kWh/MG, ` +
    `${fmt(pe.avgKw, 8)} kW avg, ${fmt(pe.peakKw, 8)} kW peak`);
}

// ---------------------------------------------------------------------------
// Part B — example networks, self-consistency
// ---------------------------------------------------------------------------
function continuity(r) {
  // For every junction and period: Σ inflow − Σ outflow = demand.
  const nodes = byId(r.nodes);
  let worst = 0, where = '';
  for (let k = 0; k < r.times.length; k++) {
    const bal = Object.fromEntries(r.nodes.map((n) => [n.id, 0]));
    for (const l of r.links) {
      bal[l.from] -= l.flow[k];
      bal[l.to] += l.flow[k];
    }
    for (const n of r.nodes) {
      if (n.type !== 'junction') continue;
      const d = Math.abs(bal[n.id] - nodes[n.id].demand[k]);
      const scale = Math.max(1, Math.abs(nodes[n.id].demand[k]));
      if (d / scale > worst) { worst = d / scale; where = `${n.id}@${r.times[k] / 3600}h`; }
    }
  }
  return { worst, where };
}

async function partB() {
  const g = 'B Example networks';
  for (const [name, quality] of [['Net1.inp', true], ['Net2.inp', true], ['Net3.inp', true]]) {
    const inp = readFileSync(join(examples, name), 'utf8');
    const t0 = Date.now();
    const r = await runInp(inp, { quality });
    const ms = Date.now() - t0;
    check(g, `${name} runs ok (${r.nodes.length} nodes, ${r.links.length} links, ${r.times.length} periods)`,
      r.ok && r.errors.length === 0, `${ms} ms, quality ${r.quality.type}/${r.quality.ran}, warnings ` +
      (r.warnings.map((w) => w.code).join(',') || 'none'));
    const c = continuity(r);
    check(g, `${name} nodal continuity Σq_in − Σq_out = demand (all junctions, all periods)`,
      c.worst < 1e-3, `max rel residual ${fmt(c.worst)} at ${c.where}`);
    check(g, `${name} system flow balance ratio ≈ 1`, Math.abs(r.balance.ratio - 1) < 0.01,
      `ratio ${fmt(r.balance.ratio, 7)}`);
    if (r.quality.ran) {
      check(g, `${name} water quality mass balance ≈ 1`, Math.abs(r.balance.massBalance - 1) < 0.05,
        `mass balance ${fmt(r.balance.massBalance, 6)}`);
    }
  }
}

// ---------------------------------------------------------------------------
// Part C — hand-checkable cases
// ---------------------------------------------------------------------------
const header = (title, opts = {}) => `[TITLE]
${title}
[OPTIONS]
 UNITS LPS
 HEADLOSS ${opts.headloss ?? 'D-W'}
 ${opts.quality ? `QUALITY ${opts.quality}` : ''}
[TIMES]
 DURATION ${opts.duration ?? '0'}
 HYDRAULIC TIMESTEP ${opts.hstep ?? '1:00'}
 REPORT TIMESTEP ${opts.rstep ?? '1:00'}
[REPORT]
 STATUS NO
`;
const save = (name, text) => { writeFileSync(join(caseDir, name), text); return text; };

async function partC() {
  const g = 'C Hand-checked cases';

  // C1 single pipe, Darcy–Weisbach -------------------------------------------------------
  {
    const L = 1000, D = 0.2, eps = 0.1e-3, Q = 30 * LPS, H = 100;
    const r = await runInp(save('c01_single_pipe_dw.inp', header('C1 single pipe D-W') + `
[RESERVOIRS]
 R1 ${H}
[JUNCTIONS]
 J1 0 30
[PIPES]
 P1 R1 J1 ${L} ${D * 1000} 0.1 0 OPEN
[END]
`));
    const n = byId(r.nodes).J1, p = byId(r.links).P1;
    const hSJ = hfDW(Q, L, D, eps), hCB = hfDW(Q, L, D, eps, fColebrook);
    check(g, 'C1 D-W single pipe: head loss = Swamee–Jain hand calc', r.ok && Math.abs(p.headloss[0] - hSJ) < 1e-3,
      `EPANET ${fmt(p.headloss[0], 6)} m, hand ${fmt(hSJ, 6)} m, Re ${fmt(reynolds(Q, D))}`);
    check(g, 'C1 D-W single pipe: within 2 % of Colebrook–White (EPANET uses Swamee–Jain)',
      relErr(p.headloss[0], hCB) < 0.02, `Colebrook ${fmt(hCB, 6)} m, diff ${fmt(100 * relErr(p.headloss[0], hCB), 3)} %`);
    check(g, 'C1 pressure J1 = H − hf, friction factor reported', Math.abs(n.pressure[0] - (H - hSJ)) < 1e-3 &&
      relErr(p.frictionFactor[0], fSwameeJain(Q, D, eps)) < 1e-3,
      `p ${fmt(n.pressure[0], 6)} m, f ${fmt(p.frictionFactor[0], 5)} vs ${fmt(fSwameeJain(Q, D, eps), 5)}`);
    check(g, 'C1 velocity and unit head loss', relErr(p.velocity[0], Q / area(D)) < 1e-4 &&
      relErr(p.unitHeadloss[0], 1000 * hSJ / L) < 1e-3, `v ${fmt(p.velocity[0], 5)} m/s, ${fmt(p.unitHeadloss[0], 5)} m/km`);
  }

  // C2 two parallel pipes ---------------------------------------------------------------------
  {
    const [L1, D1, L2, D2, eps, Qt] = [500, 0.15, 800, 0.1, 0.1e-3, 40 * LPS];
    const r = await runInp(save('c02_parallel.inp', header('C2 parallel pipes') + `
[RESERVOIRS]
 R1 50
[JUNCTIONS]
 J1 0 40
[PIPES]
 P1 R1 J1 ${L1} ${D1 * 1000} 0.1 0 OPEN
 P2 R1 J1 ${L2} ${D2 * 1000} 0.1 0 OPEN
[END]
`));
    const l = byId(r.links);
    const q1 = bisect((q) => hfDW(q, L1, D1, eps) - hfDW(Qt - q, L2, D2, eps), 1e-6, Qt - 1e-6);
    check(g, 'C2 parallel: equal head loss, flows add up to demand', r.ok &&
      Math.abs(l.P1.headloss[0] - l.P2.headloss[0]) < 2e-3 && Math.abs(l.P1.flow[0] + l.P2.flow[0] - 40) < 1e-3,
      `hl ${fmt(l.P1.headloss[0], 6)} / ${fmt(l.P2.headloss[0], 6)} m, Q ${fmt(l.P1.flow[0], 6)} + ${fmt(l.P2.flow[0], 6)} L/s`);
    check(g, 'C2 parallel: flow split = hand solution', relErr(l.P1.flow[0], q1 / LPS) < 2e-3,
      `P1 EPANET ${fmt(l.P1.flow[0], 6)} L/s, hand ${fmt(q1 / LPS, 6)} L/s`);
  }

  // C3 three-reservoir problem --------------------------------------------------------------
  {
    const P = [[1000, 0.3], [800, 0.2], [1200, 0.25]], eps = 0.1e-3, Hr = [100, 80, 50];
    const r = await runInp(save('c03_three_reservoirs.inp', header('C3 three reservoirs') + `
[RESERVOIRS]
 R1 100
 R2 80
 R3 50
[JUNCTIONS]
 J 0 0
[PIPES]
 P1 R1 J ${P[0][0]} ${P[0][1] * 1000} 0.1 0 OPEN
 P2 J R2 ${P[1][0]} ${P[1][1] * 1000} 0.1 0 OPEN
 P3 J R3 ${P[2][0]} ${P[2][1] * 1000} 0.1 0 OPEN
[END]
`));
    const q = (i, h) => Math.sign(h) * qFromHf(Math.abs(h), P[i][0], P[i][1], eps);
    const net = (H) => q(0, Hr[0] - H) - q(1, H - Hr[1]) - q(2, H - Hr[2]);
    const H = bisect(net, Hr[2], Hr[0]);
    const l = byId(r.links), hJ = byId(r.nodes).J.head[0];
    check(g, 'C3 three reservoirs: junction head = hand solution', r.ok && Math.abs(hJ - H) < 0.02,
      `EPANET ${fmt(hJ, 6)} m, hand ${fmt(H, 6)} m`);
    const hand = [q(0, Hr[0] - H), q(1, H - Hr[1]), q(2, H - Hr[2])].map((x) => x / LPS);
    const worst = Math.max(...['P1', 'P2', 'P3'].map((id, i) => relErr(l[id].flow[0], hand[i])));
    check(g, 'C3 three reservoirs: pipe flows = hand solution, continuity at J', worst < 5e-3 &&
      Math.abs(l.P1.flow[0] - l.P2.flow[0] - l.P3.flow[0]) < 1e-3,
      `EPANET ${['P1', 'P2', 'P3'].map((id) => fmt(l[id].flow[0], 5)).join(' / ')} L/s, ` +
      `hand ${hand.map((x) => fmt(x, 5)).join(' / ')}`);
  }

  // C4 pump with a 3-point curve against a static lift ------------------------------------------
  {
    const [L, D, eps] = [300, 0.2, 0.1e-3];
    const r = await runInp(save('c04_pump_3pt.inp', header('C4 pump 3-point curve') + `
[RESERVOIRS]
 R1 10
 R2 40
[JUNCTIONS]
 J1 0 0
[PUMPS]
 PU1 R1 J1 HEAD C1
[CURVES]
 C1 0 50
 C1 40 45
 C1 80 30
[PIPES]
 P1 J1 R2 ${L} ${D * 1000} 0.1 0 OPEN
[END]
`));
    // EPANET fits h = A − B·q^C through the 3 points: A = 50, C = ln(20/5)/ln 2 = 2, B = 5/40²
    const A = 50, C = Math.log(20 / 5) / Math.log(2), B = 5 / 40 ** C;
    const pumpH = (qLps) => A - B * qLps ** C;
    const Qop = bisect((qL) => 10 + pumpH(qL) - 40 - hfDW(qL * LPS, L, D, eps), 0, 89);
    const pu = byId(r.links).PU1;
    check(g, 'C4 pump operating point = curve ∩ system curve (hand)', r.ok && relErr(pu.flow[0], Qop) < 2e-3,
      `EPANET ${fmt(pu.flow[0], 6)} L/s, hand ${fmt(Qop, 6)} L/s (h = ${A} − ${fmt(B, 4)}·Q^${C})`);
    check(g, 'C4 pump head gain = curve head at operating flow', Math.abs(-pu.headloss[0] - pumpH(pu.flow[0])) < 0.02,
      `gain ${fmt(-pu.headloss[0], 6)} m, curve ${fmt(pumpH(pu.flow[0]), 6)} m, state ${pu.pumpState[0]}`);
  }

  // C5 PRV holds its setting ---------------------------------------------------------------------
  {
    const r = await runInp(save('c05_prv.inp', header('C5 PRV') + `
[RESERVOIRS]
 R1 100
[JUNCTIONS]
 J1 0 0
 J2 0 0
 J3 0 20
[PIPES]
 P1 R1 J1 200 200 0.1 0 OPEN
 P2 J2 J3 200 150 0.1 0 OPEN
[VALVES]
 V1 J1 J2 200 PRV 30 0
[END]
`));
    const n = byId(r.nodes), v = byId(r.links).V1;
    const hf2 = hfDW(20 * LPS, 200, 0.15, 0.1e-3);
    check(g, 'C5 PRV: downstream pressure = setting 30 m, status active', r.ok &&
      Math.abs(n.J2.pressure[0] - 30) < 0.01 && v.status[0] === 2 && n.J1.pressure[0] > 30,
      `J1 ${fmt(n.J1.pressure[0], 6)} m, J2 ${fmt(n.J2.pressure[0], 6)} m, status ${v.status[0]}`);
    check(g, 'C5 PRV: J3 = 30 − hf(P2) (hand)', Math.abs(n.J3.pressure[0] - (30 - hf2)) < 0.01,
      `EPANET ${fmt(n.J3.pressure[0], 6)} m, hand ${fmt(30 - hf2, 6)} m`);
  }

  // C6 FCV limits the flow ------------------------------------------------------------------------
  {
    const r = await runInp(save('c06_fcv.inp', header('C6 FCV') + `
[RESERVOIRS]
 R1 60
 R2 0
[JUNCTIONS]
 J1 0 0
 J2 0 0
[PIPES]
 P1 R1 J1 100 200 0.1 0 OPEN
 P2 J2 R2 100 200 0.1 0 OPEN
[VALVES]
 V1 J1 J2 200 FCV 15 0
[END]
`));
    const l = byId(r.links), n = byId(r.nodes);
    const unrestricted = qFromHf(60, 200, 0.2, 0.1e-3) / LPS;
    check(g, 'C6 FCV: flow limited to setting 15 L/s, status active', r.ok &&
      Math.abs(l.V1.flow[0] - 15) < 1e-3 && Math.abs(l.P1.flow[0] - 15) < 1e-3 && l.V1.status[0] === 2,
      `V1 ${fmt(l.V1.flow[0], 6)} L/s (open pipe would carry ${fmt(unrestricted, 4)} L/s), status ${l.V1.status[0]}`);
    check(g, 'C6 FCV: J2 head = hf(P2, 15 L/s) (hand)',
      Math.abs(n.J2.head[0] - hfDW(15 * LPS, 100, 0.2, 0.1e-3)) < 1e-3,
      `EPANET ${fmt(n.J2.head[0], 6)} m, hand ${fmt(hfDW(15 * LPS, 100, 0.2, 0.1e-3), 6)} m`);
  }

  // C7 tank filling over an extended period ---------------------------------------------------------
  {
    const Dt = 8, Atank = area(Dt);
    const r = await runInp(save('c07_tank_fill_eps.inp', header('C7 tank filling', { duration: '6:00' }) + `
[RESERVOIRS]
 R1 30
[TANKS]
 T1 0 2 0 25 ${Dt} 0
[PIPES]
 P1 R1 T1 500 150 0.1 0 OPEN
[END]
`));
    const t = byId(r.nodes).T1, p = byId(r.links).P1;
    let worstVol = 0, worstLvl = 0;
    for (let k = 0; k + 1 < r.times.length; k++) {
      const dV = t.tankVolume[k + 1] - t.tankVolume[k];
      const inflow = p.flow[k] * LPS * 3600;          // Euler step used by EPANET (1 h hydraulic step)
      worstVol = Math.max(worstVol, relErr(dV, inflow));
    }
    for (let k = 0; k < r.times.length; k++) worstLvl = Math.max(worstLvl, relErr(t.tankVolume[k], t.tankLevel[k] * Atank));
    check(g, 'C7 tank EPS: ΔV per step = inflow × Δt (volume balance, 6 steps)', r.ok && r.times.length === 7 &&
      worstVol < 1e-3, `max rel err ${fmt(worstVol)}; level ${fmt(t.tankLevel[0], 4)} → ${fmt(t.tankLevel[6], 5)} m`);
    check(g, 'C7 tank EPS: V = level × π D²/4, inflow decreasing as tank fills',
      worstLvl < 1e-4 && p.flow.every((q, k) => k === 0 || q < p.flow[k - 1]),
      `Q ${fmt(p.flow[0], 5)} → ${fmt(p.flow[6], 5)} L/s`);
    const hHand = hfDW(p.flow[0] * LPS, 500, 0.15, 0.1e-3);
    check(g, 'C7 tank EPS: t=0 flow satisfies 30 − 2 = hf(Q) (hand)', Math.abs(hHand - 28) < 0.01,
      `hf(Q0) ${fmt(hHand, 6)} m`);
  }

  // C8 emitter Q = K·p^0.5 ---------------------------------------------------------------------------
  {
    const K = 2.0;
    const r = await runInp(save('c08_emitter.inp', header('C8 emitter') + `
[RESERVOIRS]
 R1 40
[JUNCTIONS]
 J1 0 0
[PIPES]
 P1 R1 J1 100 100 0.1 0 OPEN
[EMITTERS]
 J1 ${K}
[END]
`));
    const n = byId(r.nodes).J1, p = byId(r.links).P1;
    const qHand = bisect((qL) => 40 - hfDW(qL * LPS, 100, 0.1, 0.1e-3) - (qL / K) ** 2, 0, 100);
    check(g, 'C8 emitter: Q = K·√p at the node', r.ok && n.emitterFlow.length === 1 &&
      relErr(n.emitterFlow[0], K * Math.sqrt(n.pressure[0])) < 2e-3,
      `Qe ${fmt(n.emitterFlow[0], 6)} L/s, K√p ${fmt(K * Math.sqrt(n.pressure[0]), 6)} L/s, p ${fmt(n.pressure[0], 5)} m`);
    check(g, 'C8 emitter: pipe flow = hand solution of 40 − hf(Q) = (Q/K)²', relErr(p.flow[0], qHand) < 2e-3,
      `EPANET ${fmt(p.flow[0], 6)} L/s, hand ${fmt(qHand, 6)} L/s`);
  }

  // C9 Hazen–Williams --------------------------------------------------------------------------------
  {
    const [L, D, C, Q] = [1000, 0.2, 120, 30 * LPS];
    const r = await runInp(save('c09_single_pipe_hw.inp', header('C9 H-W', { headloss: 'H-W' }) + `
[RESERVOIRS]
 R1 100
[JUNCTIONS]
 J1 0 30
[PIPES]
 P1 R1 J1 ${L} ${D * 1000} ${C} 0 OPEN
[END]
`));
    const p = byId(r.links).P1;
    const hE = hfHW_epanet(Q, L, D, C), hS = hfHW_SI(Q, L, D, C);
    check(g, 'C9 H-W: head loss = 4.727·L·q^1.852/(C^1.852·d^4.871) (EPANET form)', r.ok &&
      r.headloss === 'H-W' && Math.abs(p.headloss[0] - hE) < 1e-3, `EPANET ${fmt(p.headloss[0], 6)} m, hand ${fmt(hE, 6)} m`);
    check(g, 'C9 H-W: within 1 % of SI form 10.67·L·Q^1.852/(C^1.852·D^4.87)', relErr(p.headloss[0], hS) < 0.01,
      `SI form ${fmt(hS, 6)} m (${fmt(100 * relErr(p.headloss[0], hS), 3)} %)`);
  }

  // C10 check valve prevents reverse flow ---------------------------------------------------------------
  {
    const r = await runInp(save('c10_check_valve.inp', header('C10 check valve') + `
[RESERVOIRS]
 R1 50
 R2 80
[JUNCTIONS]
 J1 0 10
[PIPES]
 P1 R1 J1 500 150 0.1 0 CV
 P2 R2 J1 500 150 0.1 0 OPEN
[END]
`));
    const l = byId(r.links), n = byId(r.nodes);
    check(g, 'C10 check valve: no reverse flow into the low reservoir', r.ok && l.P1.type === 'cvpipe' &&
      Math.abs(l.P1.flow[0]) < 1e-3 && l.P1.status[0] === 0 && Math.abs(l.P2.flow[0] - 10) < 1e-3 && n.J1.head[0] > 50,
      `P1 ${fmt(l.P1.flow[0], 3)} L/s status ${l.P1.status[0]}, P2 ${fmt(l.P2.flow[0], 6)} L/s, J1 head ${fmt(n.J1.head[0], 5)} m`);
  }

  // C11 error handling: unconnected node ---------------------------------------------------------------
  {
    const r = await runInp(save('c11_unconnected.inp', header('C11 unconnected node') + `
[RESERVOIRS]
 R1 50
[JUNCTIONS]
 J1 0 10
 J2 0 5
[PIPES]
 P1 R1 J1 100 150 0.1 0 OPEN
[END]
`));
    // EPANET 2.3: 233 "network has unconnected nodes" + 234 "... unconnected node with ID: J2"
    const named = r.errors.some((e) => (e.code === 233 || e.code === 234) && /\bJ2\b/.test(e.msg));
    check(g, 'C11 unconnected node → ok:false + error 233/234 naming the node', !r.ok && r.errorCode === 233 && named,
      `errorCode ${r.errorCode}; ${r.errors.map((e) => `${e.code}: ${e.msg}`).join(' | ')}`);
  }

  // C12 input syntax error ---------------------------------------------------------------------------------
  {
    const r = await runInp(save('c12_bad_input.inp', header('C12 bad input') + `
[RESERVOIRS]
 R1 50
[JUNCTIONS]
 J1 0 abc
[PIPES]
 P1 R1 J1 100 150 0.1 0 OPEN
[END]
`));
    check(g, 'C12 invalid number in [JUNCTIONS] → ok:false + 2xx error line', !r.ok && r.errorCode === 200 &&
      r.errors.some((e) => e.code > 200 && e.code < 300),
      `${r.errors.map((e) => `${e.code}: ${e.msg}`).join(' | ')}`);
  }

  // C13 negative pressures → warning 6 ----------------------------------------------------------------------
  {
    const r = await runInp(save('c13_negative_pressure.inp', header('C13 negative pressure') + `
[RESERVOIRS]
 R1 10
[JUNCTIONS]
 J1 5 5
[PIPES]
 P1 R1 J1 1000 50 0.1 0 OPEN
[END]
`));
    const p = byId(r.nodes).J1.pressure[0];
    check(g, 'C13 negative pressure → ok:true + warning code 6', r.ok && p < 0 && r.warnings.some((w) => w.code === 6),
      `J1 ${fmt(p, 5)} m; warnings ${r.warnings.map((w) => `${w.code}@${w.t}s`).join(',')}`);
  }

  // C14 pressure-driven analysis (EPANET 2.2+): deficit reported -----------------------------------------------
  {
    const r = await runInp(save('c14_pda.inp', header('C14 PDA') + `
[OPTIONS]
 DEMAND MODEL PDA
 MINIMUM PRESSURE 0
 REQUIRED PRESSURE 20
 PRESSURE EXPONENT 0.5
[RESERVOIRS]
 R1 15
[JUNCTIONS]
 J1 0 10
[PIPES]
 P1 R1 J1 100 150 0.1 0 OPEN
[END]
`));
    const n = byId(r.nodes).J1;
    // PDA: delivered = full·(p/20)^0.5 with p = 15 − hf(delivered)
    const qd = bisect((q) => q - 10 * Math.sqrt(Math.max(0, 15 - hfDW(q * LPS, 100, 0.15, 0.1e-3)) / 20), 0, 10);
    check(g, 'C14 PDA: delivered demand = full·(p/Preq)^0.5, deficit = full − delivered', r.ok &&
      relErr(n.demand[0], qd) < 2e-3 && Math.abs(n.deficit[0] - (10 - n.demand[0])) < 1e-3,
      `delivered ${fmt(n.demand[0], 6)} L/s (hand ${fmt(qd, 6)}), deficit ${fmt(n.deficit[0], 5)} L/s`);
  }
}

// ---------------------------------------------------------------------------
async function main() {
  const v = await engineVersion();
  console.log(`EPANET engine version ${v} (wasm, ${join('walc', 'app', 'web', 'epanet')})`);
  await partA();
  await partB();
  await partC();

  const failed = rows.filter((r) => !r.pass);
  const w = Math.max(...rows.map((r) => r.name.length));
  console.log('\n' + 'RESULT'.padEnd(6) + '  ' + 'GROUP'.padEnd(20) + '  CHECK');
  for (const r of rows) {
    console.log(`${r.pass ? 'PASS ' : 'FAIL '}   ${r.group.padEnd(20)}  ${r.name.padEnd(w)}  ${r.detail}`);
  }
  console.log(`\n${rows.length - failed.length}/${rows.length} checks passed` + (failed.length ? `, ${failed.length} FAILED` : ''));

  if (mdPath) {
    const esc = (s) => String(s).replace(/\|/g, '\\|');
    const md = [`# EPANET simulation tests — results`, '',
      `Engine: EPANET ${v} (WebAssembly build in app/web/epanet), run with \`node scripts/epanet-test.mjs\` on ${new Date().toISOString().slice(0, 10)}.`, '',
      `**${rows.length - failed.length}/${rows.length} checks passed.**`, '',
      '## References used', '',
      '- **A (Net1 reference)**: `engine/testdata/reference/net1.inp` + `net1.out`, copied from the EPANET repository',
      '  (`tests/data/`, tag v2.3.5). `net1.out` is EPANET\'s binary output file written by EPANET 2.0.12 (version field 20012).',
      '  The reader is validated against the literal values in EPANET\'s own unit test `tests/outfile/test_output.cpp`.',
      '  Hydraulics are compared value by value (tolerance 0.01 psi / ft / gpm or 1e-4 relative). Water quality is compared',
      '  statistically (≥ 90 % within 0.01 mg/L, mean |Δ| ≤ 0.01 mg/L) because EPANET 2.2 rewrote the quality engine',
      '  (ReleaseNotes2_2.md); differences concentrate at the arrival of concentration fronts.',
      '  Pump energy is compared with the literal values of `test_output.cpp`.',
      '- **B (Net1–3)**: no reference outputs ship for Net2/Net3 in the repository; checks are self-consistency only',
      '  (nodal continuity for every junction and period, EPANET flow balance ratio, quality mass balance).',
      '- **C (hand-checked)**: analytic answers computed in the test with EPANET\'s constants (g = 32.2 ft/s², ν = 1.1e-5 ft²/s):',
      '  Swamee–Jain (EPANET\'s D-W form) for tight checks, Colebrook–White (±2 %) and SI Hazen–Williams 10.67 form (±1 %)',
      '  for engineering cross-checks; nonlinear systems solved by bisection. INP files: `engine/testdata/cases/`.', '',
      '| Result | Group | Check | Detail |', '|---|---|---|---|',
      ...rows.map((r) => `| ${r.pass ? 'PASS' : '**FAIL**'} | ${esc(r.group)} | ${esc(r.name)} | ${esc(r.detail)} |`), ''];
    writeFileSync(mdPath, md.join('\n'));
    console.log(`results written to ${mdPath}`);
  }
  process.exitCode = failed.length ? 1 : 0;
}

main().catch((e) => { console.error(e); process.exitCode = 2; });
