// Web backend: the EPANET WebAssembly build (web/epanet/walc_epanet.js + .wasm)
// running inside a dedicated Web Worker (web/epanet/walc_epanet_worker.js), so long
// simulations never block the page. If Workers cannot be created, the module is
// loaded on the main thread instead (that fallback cannot be cancelled: a run blocks
// the page until it ends).
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'epanet.dart';

/// Folder of the engine files, relative to the app's base href.
const _engineDir = 'epanet/';

/// Absolute URL of an engine file, resolved against `document.baseURI` (the
/// Flutter `<base href>`), so deep links like `/projects/42` still work.
String _engineUrl(String file) => Uri.parse(web.document.baseURI).resolve('$_engineDir$file').toString();

/// Creates the web backend.
Future<Epanet> createEpanetBackend() async {
  final worker = _newWorker();
  if (worker != null) return _EpanetWorker.open(worker);
  return _EpanetMainThread.open();
}

/// A new engine Worker, or null when Workers cannot be created (e.g. blocked).
web.Worker? _newWorker() {
  try {
    return web.Worker(_engineUrl('walc_epanet_worker.js').toJS);
  } catch (_) {
    return null; // fall back to the main thread
  }
}

/// Web always has a backend (the wasm is shipped with the app).
bool epanetBackendSupported() => true;

/// Reason shown when [epanetBackendSupported] is false (never on web).
String epanetBackendUnsupportedReason() => 'EPANET WebAssembly could not be loaded';

/// One request sent to the Worker (kept so it can be re-sent after a restart).
class _Job {
  _Job(this.msg);
  final Map<String, Object?> msg;
  final Completer<Map<Object?, Object?>> done = Completer();
}

/// Engine in a Web Worker. Cancelling a run terminates the Worker (the wasm stops
/// at once) and starts a fresh one; other requests still waiting are re-sent to it.
class _EpanetWorker implements Epanet, EpanetCancellable {
  _EpanetWorker(this._worker);

  web.Worker _worker;
  final Map<int, _Job> _pending = {};
  int _nextId = 0;
  int _version = 0;
  String? _dead;

  static Future<_EpanetWorker> open(web.Worker w) async {
    final e = _EpanetWorker(w);
    e._attach(w);
    final r = await e._call({'cmd': 'version'});
    e._version = (r['version'] as num?)?.toInt() ?? 0;
    if (e._version < 20300) throw EpanetUnavailable('unexpected EPANET version ${e._version}');
    return e;
  }

  void _attach(web.Worker w) {
    w.onmessage = ((web.MessageEvent ev) {
      if (identical(w, _worker)) _onMessage(ev);
    }).toJS;
    w.onerror = ((web.Event ev) {
      if (identical(w, _worker)) _onError(ev);
    }).toJS;
  }

  void _onMessage(web.MessageEvent ev) {
    final data = ev.data.dartify();
    if (data is! Map) return;
    final id = (data['id'] as num?)?.toInt();
    final job = _pending.remove(id);
    if (job == null) return;
    if (data['ok'] == true) {
      job.done.complete(data);
    } else {
      job.done.completeError(EpanetUnavailable('EPANET worker: ${data['error']}'));
    }
  }

  void _onError(web.Event ev) {
    final msg = ev.isA<web.ErrorEvent>() ? (ev as web.ErrorEvent).message : 'worker error';
    ev.preventDefault();
    _dead = 'EPANET worker failed: $msg';
    final all = _pending.values.toList();
    _pending.clear();
    for (final j in all) {
      j.done.completeError(EpanetUnavailable(_dead!));
    }
  }

  (int, Future<Map<Object?, Object?>>) _send(Map<String, Object?> msg) {
    if (_dead != null) return (0, Future.error(EpanetUnavailable(_dead!)));
    final id = ++_nextId;
    final job = _Job(msg);
    _pending[id] = job;
    _worker.postMessage({...msg, 'id': id}.jsify());
    return (id, job.done.future);
  }

  Future<Map<Object?, Object?>> _call(Map<String, Object?> msg) => _send(msg).$2;

  /// Stops request [id]: terminates the Worker, starts a new one and re-sends the
  /// other pending requests to it (same ids, so their callers are unaffected).
  void _abort(int id) {
    final job = _pending.remove(id);
    if (job == null) return; // already answered
    if (!job.done.isCompleted) job.done.completeError(const EpanetCancelled());
    _worker.terminate();
    final w = _newWorker();
    if (w == null) {
      _dead = 'EPANET worker could not be restarted';
      final all = _pending.values.toList();
      _pending.clear();
      for (final j in all) {
        j.done.completeError(EpanetUnavailable(_dead!));
      }
      return;
    }
    _worker = w;
    _attach(w);
    for (final e in _pending.entries) {
      w.postMessage({...e.value.msg, 'id': e.key}.jsify());
    }
  }

  @override
  Future<int> version() async => _version;

  @override
  Future<EpanetResult> run(String inp, {bool quality = false}) async {
    final r = await _call(_runMsg(inp, quality));
    return Epanet.parse(r['json'] as String);
  }

  @override
  Future<EpanetResult> runCancellable(String inp, {bool quality = false, required EpanetCancelToken cancel}) async {
    final (id, f) = _send(_runMsg(inp, quality));
    final off = cancel.onCancel(() => _abort(id));
    try {
      final r = await f;
      return Epanet.parse(r['json'] as String);
    } finally {
      off();
    }
  }

  Map<String, Object?> _runMsg(String inp, bool quality) =>
      {'cmd': 'run', 'inp': inp, 'flags': quality ? EpanetFlags.quality : 0};
}

@JS('WalcEpanet')
external JSFunction? get _walcEpanetFactory;

/// Fallback: the emscripten module on the main thread (blocks while a run executes).
class _EpanetMainThread implements Epanet {
  _EpanetMainThread(this._m);

  final JSObject _m;

  static Future<_EpanetMainThread> open() async {
    if (_walcEpanetFactory == null) {
      final script = web.HTMLScriptElement()..src = _engineUrl('walc_epanet.js');
      final done = Completer<void>();
      script.onload = ((web.Event _) => done.complete()).toJS;
      script.onerror = ((web.Event _) =>
          done.completeError(const EpanetUnavailable('epanet/walc_epanet.js could not be loaded'))).toJS;
      web.document.head!.append(script);
      await done.future;
    }
    final factory = _walcEpanetFactory;
    if (factory == null) throw const EpanetUnavailable('WalcEpanet factory missing');
    final opts = JSObject()
      ..['locateFile'] = ((JSString p, JSString _) => _engineUrl(p.toDart).toJS).toJS;
    final promise = factory.callAsFunction(null, opts) as JSPromise<JSObject>;
    return _EpanetMainThread(await promise.toDart);
  }

  int _call(String fn, [List<JSAny?> args = const []]) =>
      (_m.callMethodVarArgs<JSNumber>(fn.toJS, args)).toDartInt;

  @override
  Future<int> version() async => _call('_walc_epanet_version');

  @override
  Future<EpanetResult> run(String inp, {bool quality = false}) async {
    final pInp = _m.callMethod<JSNumber>('stringToNewUTF8'.toJS, inp.toJS);
    final pDir = _m.callMethod<JSNumber>('stringToNewUTF8'.toJS, '/tmp'.toJS);
    try {
      final out = _m.callMethodVarArgs<JSNumber>(
          '_walc_epanet_run'.toJS, [pInp, pDir, (quality ? EpanetFlags.quality : 0).toJS]);
      final json = _m.callMethod<JSString>('UTF8ToString'.toJS, out).toDart;
      _m.callMethod<JSAny?>('_walc_free'.toJS, out);
      return Epanet.parse(json);
    } finally {
      _m.callMethod<JSAny?>('_free'.toJS, pInp);
      _m.callMethod<JSAny?>('_free'.toJS, pDir);
    }
  }
}
