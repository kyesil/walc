/// EPANET 2.3 network simulation engine — one API on every platform.
///
/// "INP text in → results out": [Epanet.run] executes a complete EPANET 2.3.5
/// simulation (steady state or extended period, optional water quality) and
/// returns an [EpanetResult].
///
/// Backends (chosen automatically):
///  * web: WebAssembly build (`web/epanet/walc_epanet.js|wasm`) running in a Web Worker;
///  * Android / iOS: native library built from `walc/engine` by `hook/build.dart`,
///    called through `dart:ffi` inside `Isolate.run`;
///  * desktop `dart:io` without a native library (e.g. `flutter test` on Windows):
///    the Node runner `walc/scripts/epanet-run.mjs` (same wasm), for development/tests.
///
/// Values are in the unit system of the INP file (see [EpanetResult.flowUnits],
/// [EpanetResult.units]). The full JSON contract is in `walc/engine/README.md`.
///
/// Cancelling: `engine.runWithCancel(inp, cancel: token)` + `token.cancel()`
/// (see [EpanetCancelToken], [EpanetCancelRun]).
library;

import 'dart:async';
import 'dart:convert';

import 'epanet_backend_stub.dart'
    if (dart.library.js_interop) 'epanet_web.dart'
    if (dart.library.io) 'epanet_io.dart' as backend;
import 'epanet_license.dart';

export 'epanet_license.dart' show registerEpanetLicense;

/// Thrown when no EPANET backend can be loaded (missing wasm, missing native
/// library, Node runner not found) or a backend crashed. Model errors never
/// throw — they come back as `EpanetResult.ok == false`.
class EpanetUnavailable implements Exception {
  /// Creates the exception with a technical [message] (English).
  const EpanetUnavailable(this.message);

  /// Technical description (English); the UI shows its own bilingual text.
  final String message;

  @override
  String toString() => 'EpanetUnavailable: $message';
}

/// Thrown by [EpanetCancelRun.runWithCancel] when the run was aborted through its
/// [EpanetCancelToken]. Not an error: the caller asked for it.
class EpanetCancelled implements Exception {
  /// Creates the exception.
  const EpanetCancelled();

  @override
  String toString() => 'EpanetCancelled: the EPANET run was cancelled';
}

/// Handle that aborts one (or several) [EpanetCancelRun.runWithCancel] calls.
///
/// Create one per run, pass it to `runWithCancel`, call [cancel] to abort.
/// Cancelling is idempotent; a token cannot be reset.
class EpanetCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  /// True once [cancel] was called.
  bool get isCancelled => _cancelled;

  /// Aborts the run(s) using this token. The pending `runWithCancel` futures
  /// complete with [EpanetCancelled].
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final all = List.of(_listeners);
    _listeners.clear();
    for (final f in all) {
      try {
        f();
      } catch (_) {
        // a backend's abort hook must not stop the others
      }
    }
  }

  /// Registers [f] to run once when the token is cancelled (immediately if it
  /// already is). Returns a function that unregisters it. For backends.
  void Function() onCancel(void Function() f) {
    if (_cancelled) {
      f();
      return () {};
    }
    _listeners.add(f);
    return () => _listeners.remove(f);
  }
}

/// Implemented by backends that can really stop a running simulation
/// (web Worker: terminated and recreated; Node runner: process killed;
/// native: see `EpanetFfi`). Use [EpanetCancelRun.runWithCancel] instead of
/// calling this directly.
abstract interface class EpanetCancellable {
  /// Like [Epanet.run], aborted when [cancel] fires: completes with
  /// [EpanetCancelled] as soon as the token is cancelled.
  Future<EpanetResult> runCancellable(String inp, {bool quality = false, required EpanetCancelToken cancel});
}

/// Cancellable run for any [Epanet] (including test fakes injected with
/// [Epanet.debugOverride], which only implement [Epanet.run]).
extension EpanetCancelRun on Epanet {
  /// Runs [inp] like [Epanet.run]; when [cancel] is cancelled the returned future
  /// completes with [EpanetCancelled] immediately.
  ///
  /// Backends implementing [EpanetCancellable] also stop the computation itself
  /// (see their docs). Any other engine (e.g. a test fake) finishes in the
  /// background and its result is discarded.
  Future<EpanetResult> runWithCancel(String inp, {bool quality = false, EpanetCancelToken? cancel}) {
    if (cancel == null) return run(inp, quality: quality);
    if (cancel.isCancelled) return Future<EpanetResult>.error(const EpanetCancelled());
    if (this case final EpanetCancellable c) {
      return c.runCancellable(inp, quality: quality, cancel: cancel);
    }
    return raceCancel(run(inp, quality: quality), cancel);
  }
}

/// Completes with [work]'s outcome, or with [EpanetCancelled] as soon as [cancel]
/// fires (whichever comes first). [work] keeps running; its late outcome is dropped.
Future<T> raceCancel<T>(Future<T> work, EpanetCancelToken cancel) {
  final c = Completer<T>();
  final off = cancel.onCancel(() {
    if (!c.isCompleted) c.completeError(const EpanetCancelled());
  });
  work.then((v) {
    off();
    if (!c.isCompleted) c.complete(v);
  }, onError: (Object e, StackTrace st) {
    off();
    if (!c.isCompleted) c.completeError(e, st);
  });
  return c.future;
}

/// The EPANET engine. Obtain it with [Epanet.instance].
abstract class Epanet {
  /// Tests may inject a fake (or a specific runner). Set back to `null` to restore.
  static Epanet? debugOverride;

  static Future<Epanet>? _instance;
  static String? _failure;

  /// Lazy singleton: loads the wasm (web), opens the native library (Android/iOS)
  /// or locates the Node runner (desktop/tests). Throws [EpanetUnavailable].
  static Future<Epanet> instance() {
    final o = debugOverride;
    if (o != null) return Future<Epanet>.value(o);
    registerEpanetLicense();
    return _instance ??= backend.createEpanetBackend().then<Epanet>((e) => e, onError: (Object e) {
      _instance = null;
      _failure = e is EpanetUnavailable ? e.message : e.toString();
      throw e is EpanetUnavailable ? e : EpanetUnavailable(e.toString());
    });
  }

  /// Best-known synchronous availability: `false` if this platform has no backend
  /// or a previous load attempt failed. When false, show [unavailableReason].
  static bool get isAvailable =>
      debugOverride != null || (_failure == null && backend.epanetBackendSupported());

  /// Why the engine is not available (technical English text), or null.
  static String? get unavailableReason =>
      isAvailable ? null : (_failure ?? backend.epanetBackendUnsupportedReason());

  /// Forgets a failed/loaded backend so the next [instance] call retries (tests).
  static void debugReset() {
    _instance = null;
    _failure = null;
  }

  /// Runs a complete simulation of the EPANET input text [inp].
  ///
  /// Steady state when `[TIMES] DURATION` is 0, extended period otherwise.
  /// With [quality] the water quality solver also runs (if the INP sets a
  /// `[OPTIONS] QUALITY` other than NONE). Never throws for model errors
  /// (`ok == false`); throws [EpanetUnavailable] only for infrastructure failures.
  Future<EpanetResult> run(String inp, {bool quality = false});

  /// `EN_getversion`, e.g. 20305 for EPANET 2.3.5.
  Future<int> version();

  /// Parses the result JSON produced by the C shim `walc_epanet_run`.
  static EpanetResult parse(String json) =>
      EpanetResult.fromJson((jsonDecode(json) as Map).cast<String, dynamic>());
}

/// Flags understood by the C shim (`walc_epanet_run`).
abstract final class EpanetFlags {
  /// Run the water quality solver too.
  static const int quality = 1;

  /// Omit the status report text from the result.
  static const int noReport = 2;
}

/// An error or warning reported by EPANET.
class EpanetMessage {
  /// Creates a message.
  const EpanetMessage(this.code, this.msg, [this.t = -1]);

  /// EPANET error/warning code (errors > 100; warnings 1–6; 900/901 shim warnings).
  final int code;

  /// EPANET's message text (English).
  final String msg;

  /// Simulation time in seconds when raised, -1 if not time bound.
  final int t;

  @override
  String toString() => t >= 0 ? '[$code @${t}s] $msg' : '[$code] $msg';
}

/// Node kinds.
enum EpanetNodeType { junction, reservoir, tank }

/// Link kinds (EPANET's EN_LinkType order).
enum EpanetLinkType { cvpipe, pipe, pump, prv, psv, pbv, fcv, tcv, gpv, pcv }

/// Per-node results; every series has one value per reporting period.
class EpanetNode {
  /// Creates a node result.
  const EpanetNode({
    required this.id,
    required this.type,
    required this.elev,
    required this.head,
    required this.pressure,
    required this.demand,
    required this.deficit,
    this.tankLevel = const [],
    this.tankVolume = const [],
    this.emitterFlow = const [],
    this.leakageFlow = const [],
    this.quality = const [],
  });

  /// EPANET ID.
  final String id;

  /// Junction, reservoir or tank.
  final EpanetNodeType type;

  /// Elevation (m or ft).
  final double elev;

  /// Hydraulic head (m or ft).
  final List<double> head;

  /// Pressure = head − elevation, in [EpanetResult.pressureUnits].
  final List<double> pressure;

  /// Total outflow at the node (flow units); reservoirs/tanks: negative = supplying.
  final List<double> demand;

  /// Full demand − delivered demand (non-zero only under pressure-driven analysis).
  final List<double> deficit;

  /// Tank water level above the tank bottom (tanks only, else empty).
  final List<double> tankLevel;

  /// Tank volume (m³ or ft³; tanks only, else empty).
  final List<double> tankVolume;

  /// Emitter outflow (only for nodes with an emitter, else empty).
  final List<double> emitterFlow;

  /// Pipe leakage assigned to the node (only when the network models leakage).
  final List<double> leakageFlow;

  /// Water quality (only when quality ran, else empty).
  final List<double> quality;
}

/// Per-link results; every series has one value per reporting period.
class EpanetLink {
  /// Creates a link result.
  const EpanetLink({
    required this.id,
    required this.type,
    required this.from,
    required this.to,
    required this.length,
    required this.diameter,
    required this.flow,
    required this.velocity,
    required this.headloss,
    required this.unitHeadloss,
    required this.status,
    required this.setting,
    this.frictionFactor = const [],
    this.energy = const [],
    this.pumpEfficiency = const [],
    this.pumpState = const [],
    this.quality = const [],
  });

  /// EPANET ID.
  final String id;

  /// Link kind.
  final EpanetLinkType type;

  /// Start / end node IDs.
  final String from, to;

  /// Pipe length (m or ft; 0 for pumps/valves).
  final double length;

  /// Diameter (mm or in; 0 for pumps).
  final double diameter;

  /// Signed flow (flow units); negative = from [to] towards [from].
  final List<double> flow;

  /// Mean velocity (m/s or ft/s; 0 for pumps).
  final List<double> velocity;

  /// Head loss: |Δh| for pipes/valves; for pumps the negative head gain.
  final List<double> headloss;

  /// Pipes: 1000·headloss/length (m/km or ft/kft); others: same as [headloss].
  final List<double> unitHeadloss;

  /// 0 closed, 1 open, 2 active (valve regulating).
  final List<double> status;

  /// Pipes: roughness; pumps: speed; PRV/PSV/PBV: pressure; FCV: flow; TCV/PCV: coefficient.
  final List<double> setting;

  /// Darcy friction factor (pipes only).
  final List<double> frictionFactor;

  /// Pump power, kW (pumps only).
  final List<double> energy;

  /// Pump efficiency, % (pumps only).
  final List<double> pumpEfficiency;

  /// Pump state: 0 closed/cannot deliver head, 2 closed, 3 open, 5 open/cannot deliver flow.
  final List<double> pumpState;

  /// Water quality (only when quality ran).
  final List<double> quality;

  /// True for PRV, PSV, PBV, FCV, TCV, GPV, PCV.
  bool get isValve => type.index >= EpanetLinkType.prv.index;

  /// True for pumps.
  bool get isPump => type == EpanetLinkType.pump;

  /// True for pipes (with or without check valve).
  bool get isPipe => type == EpanetLinkType.pipe || type == EpanetLinkType.cvpipe;
}

/// EPANET's per-pump energy report.
class EpanetPumpEnergy {
  /// Creates a pump energy record.
  const EpanetPumpEnergy({
    required this.id,
    required this.utilization,
    required this.avgEfficiency,
    required this.kwhPerFlow,
    required this.avgKw,
    required this.peakKw,
    required this.costPerDay,
  });

  /// Pump link ID.
  final String id;

  /// % of the simulated time the pump was online.
  final double utilization;

  /// Time-averaged efficiency while online, %.
  final double avgEfficiency;

  /// kWh per m³ (SI INP) or per million gallons (US INP).
  final double kwhPerFlow;

  /// Average power while online, kW.
  final double avgKw;

  /// Peak power, kW.
  final double peakKw;

  /// Energy cost per day (INP energy price units).
  final double costPerDay;
}

/// Energy summary.
class EpanetEnergy {
  /// Creates an energy summary.
  const EpanetEnergy({this.pumps = const [], this.demandCharge = 0, this.totalCostPerDay = 0});

  /// One entry per pump.
  final List<EpanetPumpEnergy> pumps;

  /// Demand charge (peak kW × charge).
  final double demandCharge;

  /// Sum of pump costs per day + demand charge.
  final double totalCostPerDay;
}

/// Time-averaged system flow balance (EPANET 2.3) plus solver statistics.
class EpanetBalance {
  /// Creates a balance record.
  const EpanetBalance({
    this.totalInflow = 0,
    this.totalOutflow = 0,
    this.consumerDemand = 0,
    this.emitterDemand = 0,
    this.leakageDemand = 0,
    this.deficitDemand = 0,
    this.storageDemand = 0,
    this.ratio = 0,
    this.iterations = 0,
    this.relativeError = 0,
    this.deficientNodes = 0,
    this.demandReduction = 0,
    this.leakageLoss = 0,
    this.massBalance = 0,
  });

  /// Flow-balance components (flow units, time averaged).
  final double totalInflow, totalOutflow, consumerDemand, emitterDemand, leakageDemand,
      deficitDemand, storageDemand;

  /// Outflow / inflow (≈ 1.0 for a balanced run).
  final double ratio;

  /// Trials used in the last hydraulic solution.
  final int iterations;

  /// Last-period relative flow change, pressure-deficient node count, % demand
  /// reduction, % leakage loss, quality mass balance ratio.
  final double relativeError, deficientNodes, demandReduction, leakageLoss, massBalance;
}

/// Unit labels for the quantities in an [EpanetResult].
class EpanetUnits {
  /// Creates unit labels.
  const EpanetUnits({
    this.flow = '',
    this.head = '',
    this.pressure = '',
    this.length = '',
    this.diameter = '',
    this.velocity = '',
    this.unitHeadloss = '',
    this.power = 'kW',
    this.volume = '',
    this.quality = '',
  });

  /// Labels, e.g. flow 'L/s', head 'm', pressure 'm', diameter 'mm', unitHeadloss 'm/km'.
  final String flow, head, pressure, length, diameter, velocity, unitHeadloss, power, volume, quality;

  /// True when the INP used US customary units (ft, psi, gpm…).
  bool get isUS => head == 'ft';
}

/// Complete result of one simulation.
class EpanetResult {
  /// Creates a result (normally via [EpanetResult.fromJson]).
  const EpanetResult({
    required this.ok,
    required this.version,
    required this.errorCode,
    required this.errors,
    required this.warnings,
    required this.flowUnits,
    required this.headlossFormula,
    required this.pressureUnits,
    required this.units,
    required this.qualityRan,
    required this.qualityType,
    required this.qualityUnits,
    required this.startTime,
    required this.times,
    required this.nodes,
    required this.links,
    required this.energy,
    required this.balance,
    required this.report,
    required this.raw,
  });

  /// False when EPANET reported an error (see [errors], [errorCode]).
  final bool ok;

  /// Engine version (`EN_getversion`), e.g. 20305.
  final int version;

  /// First fatal error code (0 when [ok]).
  final int errorCode;

  /// Errors (code + EPANET text, incl. detailed input-file error lines).
  final List<EpanetMessage> errors;

  /// Warnings (1 unbalanced, 2 disconnected, 3 pump, 4/5 valve, 6 negative pressures, 900/901 limits).
  final List<EpanetMessage> warnings;

  /// INP flow units: LPS, LPM, MLD, CMH, CMD, CMS, CFS, GPM, MGD, IMGD, AFD.
  final String flowUnits;

  /// 'H-W', 'D-W' or 'C-M'.
  final String headlossFormula;

  /// 'm', 'kPa', 'bar', 'psi' or 'ft'.
  final String pressureUnits;

  /// Unit labels.
  final EpanetUnits units;

  /// Whether quality arrays are present.
  final bool qualityRan;

  /// 'none', 'chem', 'age' or 'trace'.
  final String qualityType;

  /// Quality units label (e.g. 'mg/L', 'hrs', '%').
  final String qualityUnits;

  /// Clock time of day (s) at simulation start.
  final int startTime;

  /// Reporting times in seconds from the start (one per period).
  final List<int> times;

  /// Node results keyed by ID, in EPANET index order.
  final Map<String, EpanetNode> nodes;

  /// Link results keyed by ID, in EPANET index order.
  final Map<String, EpanetLink> links;

  /// Pump energy report.
  final EpanetEnergy energy;

  /// Flow balance and solver statistics.
  final EpanetBalance balance;

  /// EPANET status report text (≤ 64 KiB).
  final String report;

  /// Decoded JSON as returned by the engine.
  final Map<String, dynamic> raw;

  /// Number of reporting periods.
  int get periods => times.length;

  /// True if a warning with [code] was raised (6 = negative pressures).
  bool hasWarning(int code) => warnings.any((w) => w.code == code);

  /// Parses the engine JSON (see `walc/engine/README.md`).
  factory EpanetResult.fromJson(Map<String, dynamic> j) {
    final unitsJ = _map(j['units']);
    final qualJ = _map(j['quality']);
    final nodes = <String, EpanetNode>{};
    for (final n in _list(j['nodes'])) {
      final m = _map(n);
      final id = '${m['id'] ?? ''}';
      nodes[id] = EpanetNode(
        id: id,
        type: _nodeType('${m['type']}'),
        elev: _d(m['elev']),
        head: _series(m['head']),
        pressure: _series(m['pressure']),
        demand: _series(m['demand']),
        deficit: _series(m['deficit']),
        tankLevel: _series(m['tankLevel']),
        tankVolume: _series(m['tankVolume']),
        emitterFlow: _series(m['emitterFlow']),
        leakageFlow: _series(m['leakageFlow']),
        quality: _series(m['quality']),
      );
    }
    final links = <String, EpanetLink>{};
    for (final l in _list(j['links'])) {
      final m = _map(l);
      final id = '${m['id'] ?? ''}';
      links[id] = EpanetLink(
        id: id,
        type: _linkType('${m['type']}'),
        from: '${m['from'] ?? ''}',
        to: '${m['to'] ?? ''}',
        length: _d(m['length']),
        diameter: _d(m['diameter']),
        flow: _series(m['flow']),
        velocity: _series(m['velocity']),
        headloss: _series(m['headloss']),
        unitHeadloss: _series(m['unitHeadloss']),
        status: _series(m['status']),
        setting: _series(m['setting']),
        frictionFactor: _series(m['frictionFactor']),
        energy: _series(m['energy']),
        pumpEfficiency: _series(m['pumpEfficiency']),
        pumpState: _series(m['pumpState']),
        quality: _series(m['quality']),
      );
    }
    final energyJ = _map(j['energy']);
    final balJ = _map(j['balance']);
    return EpanetResult(
      ok: j['ok'] == true,
      version: _i(j['version']),
      errorCode: _i(j['errorCode']),
      errors: _msgs(j['errors']),
      warnings: _msgs(j['warnings']),
      flowUnits: '${j['flowUnits'] ?? ''}',
      headlossFormula: '${j['headloss'] ?? ''}',
      pressureUnits: '${j['pressureUnits'] ?? ''}',
      units: EpanetUnits(
        flow: '${unitsJ['flow'] ?? ''}',
        head: '${unitsJ['head'] ?? ''}',
        pressure: '${unitsJ['pressure'] ?? ''}',
        length: '${unitsJ['length'] ?? ''}',
        diameter: '${unitsJ['diameter'] ?? ''}',
        velocity: '${unitsJ['velocity'] ?? ''}',
        unitHeadloss: '${unitsJ['unitHeadloss'] ?? ''}',
        power: '${unitsJ['power'] ?? 'kW'}',
        volume: '${unitsJ['volume'] ?? ''}',
        quality: '${unitsJ['quality'] ?? ''}',
      ),
      qualityRan: qualJ['ran'] == true,
      qualityType: '${qualJ['type'] ?? 'none'}',
      qualityUnits: '${qualJ['units'] ?? ''}',
      startTime: _i(j['startTime']),
      times: [for (final t in _list(j['times'])) _i(t)],
      nodes: nodes,
      links: links,
      energy: EpanetEnergy(
        pumps: [
          for (final p in _list(energyJ['pumps']))
            () {
              final m = _map(p);
              return EpanetPumpEnergy(
                id: '${m['id'] ?? ''}',
                utilization: _d(m['utilization']),
                avgEfficiency: _d(m['avgEfficiency']),
                kwhPerFlow: _d(m['kwhPerFlow']),
                avgKw: _d(m['avgKw']),
                peakKw: _d(m['peakKw']),
                costPerDay: _d(m['costPerDay']),
              );
            }(),
        ],
        demandCharge: _d(energyJ['demandCharge']),
        totalCostPerDay: _d(energyJ['totalCostPerDay']),
      ),
      balance: EpanetBalance(
        totalInflow: _d(balJ['totalInflow']),
        totalOutflow: _d(balJ['totalOutflow']),
        consumerDemand: _d(balJ['consumerDemand']),
        emitterDemand: _d(balJ['emitterDemand']),
        leakageDemand: _d(balJ['leakageDemand']),
        deficitDemand: _d(balJ['deficitDemand']),
        storageDemand: _d(balJ['storageDemand']),
        ratio: _d(balJ['ratio']),
        iterations: _i(balJ['iterations']),
        relativeError: _d(balJ['relativeError']),
        deficientNodes: _d(balJ['deficientNodes']),
        demandReduction: _d(balJ['demandReduction']),
        leakageLoss: _d(balJ['leakageLoss']),
        massBalance: _d(balJ['massBalance']),
      ),
      report: '${j['report'] ?? ''}',
      raw: j,
    );
  }
}

Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const <String, dynamic>{};

List<Object?> _list(Object? v) => v is List ? v : const [];

/// JSON number → double; null (the shim's encoding of NaN/inf) → NaN.
double _d(Object? v) => v is num ? v.toDouble() : double.nan;

int _i(Object? v) => v is num ? v.toInt() : 0;

List<double> _series(Object? v) =>
    v is List ? List<double>.unmodifiable(v.map(_d)) : const <double>[];

List<EpanetMessage> _msgs(Object? v) => [
      for (final e in _list(v))
        EpanetMessage(_i(_map(e)['code']), '${_map(e)['msg'] ?? ''}',
            _map(e).containsKey('t') ? _i(_map(e)['t']) : -1),
    ];

EpanetNodeType _nodeType(String s) => switch (s) {
      'reservoir' => EpanetNodeType.reservoir,
      'tank' => EpanetNodeType.tank,
      _ => EpanetNodeType.junction,
    };

EpanetLinkType _linkType(String s) =>
    EpanetLinkType.values.firstWhere((t) => t.name == s, orElse: () => EpanetLinkType.pipe);
