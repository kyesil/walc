// dart:io platforms: native library on Android/iOS, Node runner elsewhere.
import 'dart:io';

import 'epanet.dart';
import 'epanet_ffi.dart';
import 'epanet_node.dart';

/// Creates the backend for this dart:io platform.
Future<Epanet> createEpanetBackend() async {
  if (Platform.isAndroid || Platform.isIOS) return EpanetFfi.open();
  // Desktop: a native build is not produced by hook/build.dart; try it anyway (a future
  // desktop hook would make it available) and fall back to the Node runner.
  try {
    return await EpanetFfi.open();
  } on EpanetUnavailable {
    return EpanetNodeRunner.open();
  }
}

/// Whether this platform can host the engine (desktop: only if the Node runner exists).
bool epanetBackendSupported() =>
    Platform.isAndroid || Platform.isIOS || EpanetNodeRunner.locateScript() != null;

/// Reason shown when [epanetBackendSupported] is false.
String epanetBackendUnsupportedReason() =>
    'EPANET is bundled for Android, iOS and web; on this desktop the Node runner '
    '(walc/scripts/epanet-run.mjs) was not found';
