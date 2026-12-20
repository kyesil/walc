#!/usr/bin/env sh
# Thin wrapper: rebuild the EPANET wasm module (see build-wasm.mjs for details).
set -e
cd "$(dirname "$0")/../.."
exec node walc/engine/build-wasm.mjs "$@"
