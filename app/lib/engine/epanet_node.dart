// Development / test backend for desktop dart:io (e.g. `flutter test` on a machine
// without a C toolchain): runs the same EPANET WebAssembly through Node.js by
// spawning `node walc/scripts/epanet-run.mjs` (INP on stdin, JSON on stdout).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'epanet.dart';

/// [Epanet] implemented by the Node runner script.
class EpanetNodeRunner implements Epanet, EpanetCancellable {
  EpanetNodeRunner._(this.script, this.node, this._version);

  /// Absolute path of `epanet-run.mjs`.
  final String script;

  /// Node executable.
  final String node;

  final int _version;

  /// Environment variable that overrides the runner script location.
  static const scriptEnv = 'WALC_EPANET_RUNNER';

  /// Environment variable that overrides the node executable.
  static const nodeEnv = 'WALC_NODE';

  static int _live = 0;

  /// Number of runner processes still alive (for tests: a cancelled run's process
  /// must disappear long before the run would have ended).
  static int get debugLiveProcesses => _live;

  /// Finds `walc/scripts/epanet-run.mjs` from [scriptEnv], the current directory
  /// (and its parents) or the running script's directory (and its parents).
  static String? locateScript() {
    final env = Platform.environment[scriptEnv];
    if (env != null && env.isNotEmpty && File(env).existsSync()) return File(env).absolute.path;
    final starts = <Directory>[Directory.current];
    try {
      if (Platform.script.scheme == 'file') starts.add(File.fromUri(Platform.script).parent);
    } catch (_) {}
    for (final start in starts) {
      var dir = start.absolute;
      for (var i = 0; i < 12; i++) {
        for (final rel in const ['scripts/epanet-run.mjs', 'walc/scripts/epanet-run.mjs']) {
          final f = File('${dir.path}${Platform.pathSeparator}$rel');
          if (f.existsSync()) return f.absolute.path;
        }
        final parent = dir.parent;
        if (parent.path == dir.path) break;
        dir = parent;
      }
    }
    return null;
  }

  /// Locates the script and checks that Node can load the engine.
  static Future<EpanetNodeRunner> open() async {
    final script = locateScript();
    if (script == null) {
      throw const EpanetUnavailable(
          'EPANET Node runner (walc/scripts/epanet-run.mjs) not found; set $scriptEnv');
    }
    final node = Platform.environment[nodeEnv] ?? 'node';
    final ProcessResult r;
    try {
      r = await Process.run(node, [script, '--version']);
    } on ProcessException catch (e) {
      throw EpanetUnavailable('Node.js not available ($node): ${e.message}');
    }
    final v = int.tryParse('${r.stdout}'.trim());
    if (r.exitCode != 0 || v == null) {
      throw EpanetUnavailable('EPANET Node runner failed (exit ${r.exitCode}): ${r.stderr}');
    }
    return EpanetNodeRunner._(script, node, v);
  }

  @override
  Future<int> version() async => _version;

  @override
  Future<EpanetResult> run(String inp, {bool quality = false}) => _run(inp, quality, null);

  /// Cancelling kills the Node process (one process per run, so nothing else is
  /// affected and the next run simply starts a new one).
  @override
  Future<EpanetResult> runCancellable(String inp, {bool quality = false, required EpanetCancelToken cancel}) =>
      raceCancel(_run(inp, quality, cancel), cancel);

  Future<EpanetResult> _run(String inp, bool quality, EpanetCancelToken? cancel) async {
    final Process p;
    try {
      p = await Process.start(node, [script, '-', if (quality) '--quality']);
    } on ProcessException catch (e) {
      throw EpanetUnavailable('Node.js not available: ${e.message}');
    }
    _live++;
    p.exitCode.whenComplete(() => _live--).ignore();
    final off = cancel?.onCancel(() => p.kill(ProcessSignal.sigkill));
    try {
      final out = p.stdout.transform(utf8.decoder).join();
      final err = p.stderr.transform(utf8.decoder).join();
      try {
        p.stdin.add(utf8.encode(inp));
        await p.stdin.flush();
        await p.stdin.close();
      } on Object {
        // the process was killed (cancel) before it read its input
        if (cancel?.isCancelled != true) rethrow;
      }
      final code = await p.exitCode;
      final json = await out;
      if (cancel?.isCancelled == true) throw const EpanetCancelled();
      if (code != 0) {
        throw EpanetUnavailable('EPANET Node runner exit $code: ${await err}');
      }
      return Epanet.parse(json);
    } finally {
      off?.call();
    }
  }
}
