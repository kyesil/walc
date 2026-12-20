// Build hook (Dart native assets): compiles the EPANET 2.3 engine + Walculator shim
// (walc/engine/**) into a shared library for Android and iOS.
//
// Deliberately a no-op for every other target:
//  * web       – uses the prebuilt WebAssembly in web/epanet/ (no code assets on web);
//  * desktop / `flutter test` – the Dart side falls back to the Node runner
//    (walc/scripts/epanet-run.mjs), so machines without a C toolchain
//    (e.g. Windows without MSVC) can still build and test the app.
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Asset id suffix; the Dart side uses `@DefaultAsset('package:walc/engine/epanet_native.dart')`.
const _assetName = 'engine/epanet_native.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    if (os != OS.android && os != OS.iOS) return;

    // Sources live next to the app: <repo>/walc/engine (package root = <repo>/walc/app).
    final engine = input.packageRoot.resolve('../engine/');
    final epanetSrc = Directory.fromUri(engine.resolve('third_party/epanet/src/'));
    final cFiles = epanetSrc
        .listSync()
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last)
        .where((n) => n.endsWith('.c'))
        .toList()
      ..sort();

    final builder = CBuilder.library(
      name: 'walc_epanet',
      assetName: _assetName,
      sources: [
        '../engine/src/walc_epanet.c',
        for (final f in cFiles) '../engine/third_party/epanet/src/$f',
      ],
      includes: [
        '../engine/src',
        '../engine/third_party/epanet/include',
        '../engine/third_party/epanet/src',
      ],
      libraries: [if (os == OS.android) 'm'],
      flags: const [
        // upstream EPANET compiles with a few benign warnings; keep the build log readable
        '-Wno-unused-but-set-variable',
        '-Wno-deprecated-non-prototype',
        '-Wno-logical-not-parentheses',
        '-Wno-switch',
        '-Wno-parentheses',
        '-Wno-unused-variable',
        '-Wno-unused-function',
      ],
      optimizationLevel: OptimizationLevel.o2,
      linkModePreference: LinkModePreference.dynamic,
    );
    await builder.run(input: input, output: output);
    // Re-run when files are added to / removed from the vendored source folder.
    output.dependencies.add(epanetSrc.uri);
  });
}
