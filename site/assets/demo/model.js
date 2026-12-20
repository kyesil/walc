// The demo network, shared by the page (browser worker) and site/tools (Node runner), so both
// solve the same EPANET input. No result is computed here: pressures, flows, velocities, losses
// and pump power are read from the engine's JSON (contract: walc/engine/README.md).

/** Main pipe: black steel, EN 10255 medium, inside diameter in mm (OD - 2 x wall). */
export const MAINS = { 50: 53.1, 65: 68.9, 80: 80.9, 100: 105.3 };
export const MAIN_LENGTH = 180;        // m
export const ROUGHNESS = 0.045;        // mm, new steel
export const HOURS = 4000;             // pump hours a year
export const EFFICIENCY = 60;          // %, pump and motor together
export const TARGET = 20.4;            // m of water at the farthest tap = 2.0 bar
export const CRITICAL = 'D';           // the farthest, highest tap
export const BASE = { dn: 80, demand: 1, mode: 'auto', speed: 1 };
export const DEMANDS = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];
export const SPEEDS = [0.6, 0.65, 0.7, 0.75, 0.8, 0.85, 0.9, 0.95, 1, 1.05, 1.1];
export const MAX_SPEED = 1.1;
export const M_TO_BAR = 0.0980665;     // 1 m of water (1000 kg/m3) in bar

export const NODES = [                 // id, ground level m, demand L/s
  ['P', 0, 0], ['A', 6, 1.0], ['B', 8, 1.0], ['C', 9, 0.8], ['D', 12, 1.2],
];
export const PIPES = [                 // id, from, to, length m, inside diameter mm
  ['M', 'P', 'A', MAIN_LENGTH, null],
  ['AB', 'A', 'B', 60, 53.1], ['AC', 'A', 'C', 70, 53.1],
  ['BD', 'B', 'D', 50, 41.9], ['CD', 'C', 'D', 55, 41.9],
];

/** The EPANET input file for one setting. speed: 1 = rated. */
export function buildInp({ dn, demand, speed }) {
  return `[TITLE]
Walculator demo
[JUNCTIONS]
${NODES.map(([id, z, q]) => `${id} ${z} ${q}`).join('\n')}
[RESERVOIRS]
R 2
[PIPES]
${PIPES.map(([id, a, b, len, d]) => `${id} ${a} ${b} ${len} ${d ?? MAINS[dn]} ${ROUGHNESS} 0 Open`).join('\n')}
[PUMPS]
PU R P HEAD C1 SPEED ${speed}
[CURVES]
C1 0 58
C1 4 50
C1 9 26
[ENERGY]
Global Efficiency ${EFFICIENCY}
[TIMES]
Duration 0
[OPTIONS]
Units LPS
Headloss D-W
Viscosity 1.0
Specific Gravity 1.0
Demand Multiplier ${demand}
Accuracy 0.00001
Trials 200
[END]
`;
}

/** Engine JSON -> the few values the page shows. */
export function read(json, { dn, demand, speed }) {
  if (!json.ok) throw new Error(json.errors?.[0]?.msg ?? `EPANET error ${json.errorCode}`);
  const n = Object.fromEntries(json.nodes.map((x) => [x.id, x]));
  const l = Object.fromEntries(json.links.map((x) => [x.id, x]));
  const kw = l.PU.energy[0];
  return {
    dn, demand, speed,
    p: Object.fromEntries(NODES.map(([id]) => [id, n[id].pressure[0]])),
    q: Object.fromEntries(PIPES.map(([id]) => [id, l[id].flow[0]])),
    v: Object.fromEntries(PIPES.map(([id]) => [id, l[id].velocity[0]])),
    h: Object.fromEntries(PIPES.map(([id]) => [id, l[id].headloss[0]])),
    f: l.M.frictionFactor[0],
    pumpQ: l.PU.flow[0],
    pumpH: -l.PU.headloss[0],
    kw,
    kwh: kw * HOURS,
  };
}

/**
 * Solves one setting. In 'auto' mode the pump speed is searched (secant steps, every step an
 * engine run) until the farthest tap has TARGET; capped at MAX_SPEED.
 * run: (inp) => Promise<engine JSON>.
 */
export async function solve(run, { dn, demand, mode, speed = 1 }) {
  let runs = 0;
  const at = async (s) => {
    runs++;
    return read(await run(buildInp({ dn, demand, speed: s })), { dn, demand, speed: s });
  };
  if (mode !== 'auto') return { ...(await at(speed)), mode, runs, short: false };
  let a = await at(MAX_SPEED);
  if (a.p[CRITICAL] < TARGET) return { ...a, mode, runs, short: true };
  let b = await at(0.8);
  for (let i = 0; i < 12 && Math.abs(b.p[CRITICAL] - TARGET) > 0.005; i++) {
    const k = (b.speed - a.speed) / (b.p[CRITICAL] - a.p[CRITICAL]);
    const next = Math.min(MAX_SPEED, Math.max(0.3, b.speed + (TARGET - b.p[CRITICAL]) * k));
    a = b;
    b = await at(+next.toFixed(5));
  }
  return { ...b, mode, runs, short: false };
}

export const keyOf = ({ dn, demand, mode, speed }) =>
  `${dn}|${demand}|${mode === 'auto' ? 'auto' : speed}`;
