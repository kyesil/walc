#!/usr/bin/env node
// Runs an EPANET 2.3 simulation with the same WebAssembly engine the web app uses.
//
//   node scripts/epanet-run.mjs [file.inp] [--quality] [--no-report] [--pretty]
//   cat net.inp | node scripts/epanet-run.mjs
//
// Prints the result JSON (contract: engine/README.md) on stdout.
// Exit code is 0 even when the model has errors (ok:false); 2 if the engine cannot be loaded,
// 1 for usage errors.
//
// Also importable: `import { loadEpanet, runInp } from './epanet-run.mjs'`.
import { createRequire } from 'node:module';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
export const wasmDir = resolve(here, '..', 'app', 'web', 'epanet');

export const FLAG_QUALITY = 1;
export const FLAG_NO_REPORT = 2;

let modulePromise = null;

/** Loads (once) the emscripten module from app/web/epanet. */
export function loadEpanet() {
  if (!modulePromise) {
    const js = join(wasmDir, 'walc_epanet.js');
    if (!existsSync(js)) {
      return Promise.reject(new Error(`EPANET wasm not built: ${js} missing (run node engine/build-wasm.mjs)`));
    }
    // walc/package.json declares "type":"module", so `require(js)` would treat the classic
    // emscripten script as ESM. Evaluate it as a CommonJS script instead.
    const require = createRequire(import.meta.url);
    const mod = { exports: {} };
    // eslint-disable-next-line no-new-func
    new Function('module', 'exports', 'require', '__dirname', '__filename', readFileSync(js, 'utf8'))(
      mod, mod.exports, require, wasmDir, js);
    const factory = mod.exports.default ?? mod.exports;
    modulePromise = factory({
      locateFile: (p) => join(wasmDir, p),
      print: () => {},
      printErr: () => {},
    });
  }
  return modulePromise;
}

/** Runs one simulation; returns the JSON string produced by walc_epanet_run. */
export async function runInpRaw(inp, flags = 0) {
  const M = await loadEpanet();
  const pInp = M.stringToNewUTF8(inp);
  const pDir = M.stringToNewUTF8('/tmp');
  try {
    const pOut = M._walc_epanet_run(pInp, pDir, flags);
    const json = M.UTF8ToString(pOut);
    M._walc_free(pOut);
    return json;
  } finally {
    M._free(pInp);
    M._free(pDir);
  }
}

/** Runs one simulation; returns the parsed result object. */
export async function runInp(inp, { quality = false, report = true } = {}) {
  const flags = (quality ? FLAG_QUALITY : 0) | (report ? 0 : FLAG_NO_REPORT);
  return JSON.parse(await runInpRaw(inp, flags));
}

export async function engineVersion() {
  const M = await loadEpanet();
  return M._walc_epanet_version();
}

async function readStdin() {
  const chunks = [];
  for await (const c of process.stdin) chunks.push(c);
  return Buffer.concat(chunks).toString('utf8');
}

async function main(argv) {
  const opts = { quality: false, report: true, pretty: false, version: false };
  let file = null;
  for (const a of argv) {
    if (a === '--quality') opts.quality = true;
    else if (a === '--no-report') opts.report = false;
    else if (a === '--pretty') opts.pretty = true;
    else if (a === '--version') opts.version = true;
    else if (a === '-h' || a === '--help') {
      console.log('usage: node epanet-run.mjs [file.inp|-] [--quality] [--no-report] [--pretty] [--version]');
      return 0;
    } else if (a.startsWith('--')) {
      console.error(`unknown option ${a}`);
      return 1;
    } else file = a;
  }
  try {
    await loadEpanet();
  } catch (e) {
    console.error(String(e?.message ?? e));
    return 2;
  }
  if (opts.version) {
    process.stdout.write(String(await engineVersion()) + '\n');
    return 0;
  }
  const inp = file && file !== '-' ? readFileSync(file, 'utf8') : await readStdin();
  const flags = (opts.quality ? FLAG_QUALITY : 0) | (opts.report ? 0 : FLAG_NO_REPORT);
  const json = await runInpRaw(inp, flags);
  const out = opts.pretty ? JSON.stringify(JSON.parse(json), null, 2) : json;
  await new Promise((res) => process.stdout.write(out + '\n', res));
  return 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  main(process.argv.slice(2)).then((code) => { process.exitCode = code; });
}
