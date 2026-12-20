// Native backend (Android / iOS): the EPANET library built by hook/build.dart,
// called through dart:ffi inside Isolate.run so the UI isolate never blocks.
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'epanet.dart';
import 'epanet_native.dart';

/// [Epanet] implemented with the bundled native library.
class EpanetFfi implements Epanet, EpanetCancellable {
  EpanetFfi._(this._version);

  final int _version;

  /// Opens the native library and checks it answers `walc_epanet_version`.
  /// Throws [EpanetUnavailable] if the code asset is missing.
  static Future<EpanetFfi> open() async {
    try {
      final v = walcEpanetVersion();
      if (v < 20300) throw EpanetUnavailable('unexpected EPANET version $v');
      return EpanetFfi._(v);
    } on EpanetUnavailable {
      rethrow;
    } catch (e) {
      throw EpanetUnavailable('native EPANET library not loadable: $e');
    }
  }

  @override
  Future<int> version() async => _version;

  @override
  Future<EpanetResult> run(String inp, {bool quality = false}) {
    // Android: the Flutter engine points systemTemp at the app's code-cache dir
    // (PathUtils.getCacheDirectory → SetSystemTempDirectory); iOS: the app's tmp dir.
    final tmp = Directory.systemTemp.path;
    final flags = quality ? EpanetFlags.quality : 0;
    // Run and parse off the UI isolate; the parsed result is handed back by Isolate.exit.
    return Isolate.run(() => Epanet.parse(runNativeSync(inp, tmp, flags)));
  }

  /// Best effort, because the C call itself cannot be interrupted (the shim has
  /// no abort hook, and killing an isolate only takes effect once a native call
  /// returns — killing it then would also leak the native result buffer):
  ///  * the returned future completes with [EpanetCancelled] at once, so the UI
  ///    is free and a new run can start immediately (it runs in its own isolate;
  ///    the shim's temp files are unique per call);
  ///  * the background isolate finishes the native call, frees the native result
  ///    and its temp files as usual, then sees the cancel flag (a shared native
  ///    int) and skips JSON parsing and sending the result back.
  @override
  Future<EpanetResult> runCancellable(String inp, {bool quality = false, required EpanetCancelToken cancel}) {
    final tmp = Directory.systemTemp.path;
    final flags = quality ? EpanetFlags.quality : 0;
    final flag = calloc<Int32>();
    final addr = flag.address;
    final off = cancel.onCancel(() => flag.value = 1);
    final work = _runFlagged(inp, tmp, flags, addr);
    // free the flag only after the isolate has finished reading it
    work.whenComplete(() {
      off();
      calloc.free(flag);
    }).ignore();
    return raceCancel(
      work.then((r) => r ?? (throw const EpanetCancelled())),
      cancel,
    );
  }
}

/// Background run that skips the parse when the int at [cancelFlagAddr] is non-zero
/// after the native call (separate function so the isolate closure captures only these values).
Future<EpanetResult?> _runFlagged(String inp, String tmp, int flags, int cancelFlagAddr) =>
    Isolate.run<EpanetResult?>(() {
      final json = runNativeSync(inp, tmp, flags);
      if (Pointer<Int32>.fromAddress(cancelFlagAddr).value != 0) return null; // cancelled: skip the parse
      return Epanet.parse(json);
    });

/// Synchronous call into the native library (use from a background isolate).
String runNativeSync(String inp, String tmpDir, int flags) {
  final pInp = inp.toNativeUtf8();
  final pDir = tmpDir.toNativeUtf8();
  try {
    final out = walcEpanetRun(pInp, pDir, flags);
    if (out.address == 0) {
      return '{"ok":false,"errorCode":101,"errors":[{"code":101,"msg":"insufficient memory"}],"warnings":[]}';
    }
    try {
      return out.toDartString();
    } finally {
      walcFree(out);
    }
  } finally {
    malloc.free(pInp);
    malloc.free(pDir);
  }
}
