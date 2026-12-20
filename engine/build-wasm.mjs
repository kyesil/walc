#!/usr/bin/env node
// Builds the EPANET 2.3 WebAssembly module used by the web app and the Node tools.
//
//   node engine/build-wasm.mjs
//
// Needs the Emscripten SDK in <repo>/.tools/emsdk (installed with
// `emsdk install latest && emsdk activate latest`), or EMSDK pointing elsewhere.
// Output (committed, so Vercel needs no emsdk):
//   app/web/epanet/walc_epanet.js   (MODULARIZE'd factory "WalcEpanet")
//   app/web/epanet/walc_epanet.wasm
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));          // engine
const repo = resolve(here, '..');                               // repo root
const emsdk = process.env.EMSDK && existsSync(process.env.EMSDK)
  ? process.env.EMSDK
  : [join(repo, '.tools', 'emsdk'), join(repo, '..', '.tools', 'emsdk')].find((d) => existsSync(d)) ?? join(repo, '.tools', 'emsdk');
const win = process.platform === 'win32';

if (!existsSync(join(emsdk, 'upstream', 'emscripten'))) {
  console.error(`Emscripten SDK not found at ${emsdk}.\n` +
    'Install it:  git clone https://github.com/emscripten-core/emsdk .tools/emsdk && ' +
    'cd .tools/emsdk && ./emsdk install latest && ./emsdk activate latest');
  process.exit(1);
}

// --- environment equivalent to emsdk_env -----------------------------------
function findTool(sub) {
  const base = join(emsdk, sub);
  if (!existsSync(base)) return null;
  const versions = readdirSync(base).filter((d) => statSync(join(base, d)).isDirectory()).sort();
  return versions.length ? join(base, versions[versions.length - 1]) : null;
}
const nodeDir = findTool('node');
const pyDir = findTool('python');
const emDir = join(emsdk, 'upstream', 'emscripten');
const pathParts = [emsdk, emDir];
if (nodeDir) pathParts.push(join(nodeDir, 'bin'));
if (pyDir) pathParts.push(pyDir);
const env = {
  ...process.env,
  EMSDK: emsdk,
  EM_CONFIG: join(emsdk, '.emscripten'),
  PATH: pathParts.join(win ? ';' : ':') + (win ? ';' : ':') + process.env.PATH,
};
if (nodeDir) env.EMSDK_NODE = join(nodeDir, 'bin', win ? 'node.exe' : 'node');
if (pyDir && win) env.EMSDK_PYTHON = join(pyDir, 'python.exe');

// --- sources -------------------------------------------------------------------
const epanet = join(here, 'third_party', 'epanet');
const srcDir = join(epanet, 'src');
const sources = readdirSync(srcDir).filter((f) => f.endsWith('.c')).sort().map((f) => join(srcDir, f));
sources.unshift(join(here, 'src', 'walc_epanet.c'));

const outDir = join(repo, 'app', 'web', 'epanet');
mkdirSync(outDir, { recursive: true });
const outJs = join(outDir, 'walc_epanet.js');

const args = [
  '-O2', '-DNDEBUG',
  '-I', join(epanet, 'include'), '-I', srcDir, '-I', join(here, 'src'),
  ...sources,
  '-o', outJs,
  '-sMODULARIZE=1',
  '-sEXPORT_NAME=WalcEpanet',
  '-sENVIRONMENT=web,worker,node',
  '-sALLOW_MEMORY_GROWTH=1',
  '-sINITIAL_MEMORY=33554432',
  '-sSTACK_SIZE=1048576',
  '-sFORCE_FILESYSTEM=1',
  '-sEXPORTED_FUNCTIONS=_walc_epanet_run,_walc_free,_walc_epanet_version,_malloc,_free',
  '-sEXPORTED_RUNTIME_METHODS=ccall,cwrap,UTF8ToString,stringToNewUTF8,lengthBytesUTF8,stringToUTF8,FS',
  // upstream EPANET sources are compiled unmodified; silence their known benign warnings
  '-Wno-unused-but-set-variable', '-Wno-deprecated-non-prototype', '-Wno-logical-not-parentheses',
  '-Wno-switch', '-Wno-parentheses',
];

const emcc = win
  ? [join(emDir, 'emcc.exe'), join(emDir, 'emcc.bat')].find((p) => existsSync(p)) ?? join(emDir, 'emcc.bat')
  : join(emDir, 'emcc');
const useShell = win && emcc.endsWith('.bat');
console.log(`> emcc ${sources.length} sources -> ${outJs}`);
const res = spawnSync(emcc, args, { env, stdio: 'inherit', shell: useShell });
if (res.status !== 0) {
  console.error(`emcc failed (exit ${res.status})`);
  process.exit(res.status ?? 1);
}

// --- build stamp ------------------------------------------------------------------
const versionTxt = readFileSync(join(epanet, 'VERSION.txt'), 'utf8').trim().split(/\r?\n/);
const emVersion = (() => {
  const r = spawnSync(emcc, ['--version'], { env, encoding: 'utf8', shell: useShell });
  return (r.stdout || '').split(/\r?\n/)[0].trim();
})();
writeFileSync(join(outDir, 'BUILD-INFO.txt'),
  `walc_epanet.js / walc_epanet.wasm\n` +
  `EPANET: ${versionTxt.join(' | ')}\n` +
  `Compiler: ${emVersion}\n` +
  `Built: ${new Date().toISOString()}\n` +
  `Rebuild: node engine/build-wasm.mjs\n` +
  `EPANET licence (MIT): see engine/third_party/epanet/LICENSE\n`);
const wasm = statSync(join(outDir, 'walc_epanet.wasm')).size;
const js = statSync(outJs).size;
console.log(`OK  walc_epanet.js ${js} B, walc_epanet.wasm ${wasm} B`);
