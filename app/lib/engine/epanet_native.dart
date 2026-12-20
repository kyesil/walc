/// Raw `dart:ffi` bindings to the native EPANET library compiled by `hook/build.dart`
/// (code asset `package:walc/engine/epanet_native.dart`; Android and iOS only).
@DefaultAsset('package:walc/engine/epanet_native.dart')
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// `char* walc_epanet_run(const char* inp_text, const char* tmp_dir, int flags)`.
@Native<Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, Int32)>(symbol: 'walc_epanet_run')
external Pointer<Utf8> walcEpanetRun(Pointer<Utf8> inp, Pointer<Utf8> tmpDir, int flags);

/// `void walc_free(char* p)`.
@Native<Void Function(Pointer<Utf8>)>(symbol: 'walc_free')
external void walcFree(Pointer<Utf8> p);

/// `int walc_epanet_version(void)`.
@Native<Int32 Function()>(symbol: 'walc_epanet_version')
external int walcEpanetVersion();
