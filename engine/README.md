# engine — EPANET 2.3 simulation engine

Walculator runs pipe-network simulations with **OWA-EPANET 2.3.5** (`EN_getversion` = 20305).
The same C sources are compiled to WebAssembly for the web app / Node tools and to a native
library for Android and iOS. Dart API: `app/lib/engine/epanet.dart`.

```
engine/
  third_party/epanet/      vendored OWA-EPANET v2.3.5 (src/, include/, LICENSE, AUTHORS, example-networks/, VERSION.txt)
  src/walc_epanet.c|.h     our shim: one call = full simulation, results as JSON
  build-wasm.mjs|.sh       rebuilds app/web/epanet/walc_epanet.js + .wasm
  testdata/reference/      EPANET's reference run (net1.inp + binary output net1.out, from the EPANET repo tests)
  testdata/cases/          INP files of the hand-checked cases (written by scripts/epanet-test.mjs)
app/web/epanet/       prebuilt wasm (committed) + walc_epanet_worker.js (Web Worker) + BUILD-INFO.txt
app/hook/build.dart   Dart build hook: compiles the same sources for Android/iOS (no-op elsewhere)
scripts/epanet-run.mjs   node runner: INP (file/stdin) → JSON (stdout)
scripts/epanet-test.mjs  simulation test suite
```

## Licence
EPANET is MIT licensed — see `third_party/epanet/LICENSE` and `AUTHORS` (author e-mail addresses
were removed from the vendored AUTHORS file; names are kept). The licence text is registered in the
app's licence page by `registerEpanetLicense()` (`lib/engine/epanet_license.dart`, called by
`Epanet.instance()`). The shim (`src/`) is Walculator code, GPL-3.0 like the rest of the repository.

The vendored EPANET sources are **unmodified** (only README/release notes were not copied).
The shim reads three internal fields of the EPANET `Project` struct (temp file names, pump energy
statistics, flow balance) — re-check `walc_epanet.c` when upgrading EPANET.

## Rebuild

### WebAssembly (web app + Node tools)
```sh
# once: Emscripten SDK in <repo>/.tools/emsdk
git clone https://github.com/emscripten-core/emsdk .tools/emsdk
cd .tools/emsdk && ./emsdk install latest && ./emsdk activate latest && cd ../..
# build (re-runnable; uses .tools/emsdk or $EMSDK)
node engine/build-wasm.mjs
```
Built with emsdk 7.0.4: `-O2`, `MODULARIZE` (factory `WalcEpanet`), `ENVIRONMENT=web,worker,node`,
`ALLOW_MEMORY_GROWTH`, MEMFS for the temporary files. Output ≈ 62 KB JS + 220 KB wasm.
The web app loads `epanet/walc_epanet_worker.js` (resolved against `document.baseURI`, i.e. Flutter's
`<base href>`), which `importScripts('walc_epanet.js')`; nothing has to be added to `index.html`.

### Android / iOS
Nothing to do: `hook/build.dart` (packages `hooks` + `native_toolchain_c`, native assets are enabled by
default in Flutter 3.50) compiles `src/walc_epanet.c` + `third_party/epanet/src/*.c` into the code asset
`package:walc/engine/epanet_native.dart` whenever the target OS is Android (NDK from the Android SDK)
or iOS (Xcode clang). For every other target (web, Windows/macOS/Linux desktop, `flutter test`) the hook
does nothing, so machines without a C compiler can still build and test.

### Upgrading EPANET
1. Replace `third_party/epanet/src`, `include`, `LICENSE`, `AUTHORS`, `example-networks` from the new tag, update `VERSION.txt`.
2. Check the internal fields used by `walc_epanet.c` (`TmpHydFname/TmpOutFname/TmpStatFname`,
   `Pump[].Energy`, `hydraul.FlowBalance`, `hydraul.Emax/Dcost`, `Link[].Len/Diam/N1/N2`, `LinkFlow`, `NodeHead`).
3. `node engine/build-wasm.mjs && node scripts/epanet-test.mjs` and `flutter test test/e_epanet_test.dart`.

## C API
```c
char* walc_epanet_run(const char* inp_text, const char* tmp_dir, int flags); // malloc'ed JSON, never NULL
void  walc_free(char* p);
int   walc_epanet_version(void);                                             // 20305
// flags: 1 = also run water quality, 2 = omit the status report text
```
Each call: writes the INP to `<tmp_dir>/walc_<unique>.inp`, `EN_createproject`, redirects EPANET's own
scratch files into `tmp_dir`, `EN_open`, then steps `EN_openH/EN_initH/EN_runH/EN_nextH` and records every
reporting period; with the quality flag a second pass `EN_openQ/EN_initQ/EN_runQ/EN_nextQ` over the saved
hydraulics records quality. Then `EN_close`, `EN_deleteproject`, temp files deleted. Every call has its
own project, so calls may run concurrently (separate isolates / workers).

## Result JSON (the contract)
```json
{"ok":true,"version":20305,"errorCode":0,
 "errors":[{"code":202,"msg":"Error 202: illegal numeric value ..."}],
 "warnings":[{"code":6,"msg":"WARNING: ...","t":3600}],
 "flowUnits":"LPS","headloss":"D-W","pressureUnits":"m",
 "units":{"flow":"L/s","head":"m","pressure":"m","length":"m","diameter":"mm","velocity":"m/s",
          "unitHeadloss":"m/km","power":"kW","volume":"m3","quality":"mg/L"},
 "quality":{"type":"none|chem|age|trace","units":"","chem":"","ran":false},
 "startTime":0,"duration":0,"reportStep":3600,"reportStart":0,
 "times":[0],
 "nodes":[{"id":"J1","type":"junction|reservoir|tank","elev":0,
           "head":[..],"pressure":[..],"demand":[..],"deficit":[..],
           "tankLevel":[..],"tankVolume":[..],   "// tanks only"
           "emitterFlow":[..],                    "// junctions with an emitter only"
           "leakageFlow":[..],                    "// only if the network models pipe leakage"
           "quality":[..]}],                      "// only if quality ran"
 "links":[{"id":"P1","type":"pipe|cvpipe|pump|prv|psv|pbv|fcv|tcv|gpv|pcv","from":"J1","to":"J2",
           "length":100,"diameter":150,
           "flow":[..],"velocity":[..],"headloss":[..],"unitHeadloss":[..],"status":[..],"setting":[..],
           "frictionFactor":[..],                 "// pipes only"
           "energy":[..],"pumpEfficiency":[..],"pumpState":[..],   "// pumps only"
           "quality":[..]}],
 "energy":{"pumps":[{"id":"PU1","utilization":57.7,"avgEfficiency":75,"kwhPerFlow":880.4,"avgKw":96.3,
                     "peakKw":96.7,"costPerDay":0}],"demandCharge":0,"totalCostPerDay":0},
 "balance":{"totalInflow":..,"totalOutflow":..,"consumerDemand":..,"emitterDemand":..,"leakageDemand":..,
            "deficitDemand":..,"storageDemand":..,"ratio":1,"iterations":3,"relativeError":..,
            "deficientNodes":0,"demandReduction":0,"leakageLoss":0,"massBalance":0},
 "report":"EPANET status report text (≤ 64 KiB)"}
```
(the `"// ..."` strings above are annotations, not part of the output). Every series has one value per
entry of `times`. Non-finite numbers are written as `null` (Dart maps them to NaN).

Semantics (values in the INP's unit system):
- `times`: REPORT START + k·REPORT STEP up to DURATION; DURATION 0 ⇒ `[0]`.
- `pressure` = head − elevation in `pressureUnits`; `demand` = total node outflow incl. emitter and leakage
  flow (reservoirs/tanks: net outflow, negative = supplying); `deficit` = full − delivered demand (PDA).
- `tankLevel` = head − tank bottom elevation (EN_TANKLEVEL itself returns the *initial* level in 2.3.5).
- link `flow` signed; `headloss` = |Δh| for pipes/valves, negative head gain for pumps (EN_HEADLOSS);
  `unitHeadloss` = 1000·headloss/length for pipes, else = headloss; `status` 0 closed / 1 open / 2 active;
  `setting` pipe roughness, pump speed, valve setting; `frictionFactor` as in EPANET's binary output;
  `pumpState` 0 XHEAD, 2 closed, 3 open, 5 XFLOW; `pumpEfficiency` %.
- `energy`: EPANET's energy report (utilization %, avg efficiency %, kWh/m³ or kWh/Mgal, avg kW, peak kW, cost/day).
- `balance`: EPANET 2.3 time-averaged system flow balance (flow units) + last-period solver statistics.
- `ok:false` when an EPANET error > 100 occurs. `errorCode` = first fatal code; `errors[]` = its message
  plus every "Error nnn: ..." line EPANET wrote (they name the offending section / ID). If the INP did not
  parse, `nodes`/`links` are empty; if it parsed but the solver failed, elements are listed with the periods
  solved so far (often none).
- Warnings: 1–6 from the hydraulic solver (6 = negative pressures) with time `t`; 900 = result size cap
  reached (≤ 4,000,000 stored values; every n-th period kept), 901 = report truncated to 64 KiB.

## Tests
- `node scripts/epanet-test.mjs [--md file]` — 52 checks: Net1 vs. EPANET's shipped reference output
  (every pressure/head/demand/flow/velocity/head loss/status of all 25 periods), Net1–3 continuity and
  balance, 14 hand-checked cases (D-W/Swamee–Jain and Colebrook, H-W, parallel pipes, three reservoirs,
  pump 3-point curve, PRV, FCV, tank EPS volume balance, emitter, check valve, PDA, error/warning handling).
- `cd app && flutter test test/e_epanet_test.dart` — the Dart API through the Node runner + JSON mapping.
