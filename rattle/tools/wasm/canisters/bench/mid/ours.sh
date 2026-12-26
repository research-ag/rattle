#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# ours.sh OUT: builds the benchmark's canisters with `mir_to_wasm`, the build that counts.
#
#   OUT/modules/KIND/ours_raw.wasm   what `mir_to_wasm canister` wrote, after the compiler's MIR optimizer
#   OUT/modules/KIND/ours.wasm       that after `wasm-opt`: the release build
#
# KIND is `bench` or `sha256`. Run it from `rattle/`, with the compiler at `build/rattle`, Bazelisk as `bazel`, and
# `wasm-opt` (Binaryen 133) and `wasm-tools` on the `PATH`.

set -euo pipefail

mkdir -p "$1"
out=$(realpath "$1")
here=tools/wasm/canisters/bench
WASM_OPT_FLAGS=(-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory)

bazel build --ui_event_filters=-info,-stdout,-stderr --noshow_progress \
  //$here:bench_wasm //$here:sha256_wasm

for kind in bench sha256; do
  modules=$out/modules/$kind
  mkdir -p "$modules"
  install -m 644 "bazel-bin/$here/${kind}_wasm.wasm" "$modules/ours_raw.wasm"
  wasm-opt "${WASM_OPT_FLAGS[@]}" "$modules/ours_raw.wasm" -o "$modules/ours.wasm"
  wasm-tools validate "$modules/ours_raw.wasm"
  wasm-tools validate "$modules/ours.wasm"
  echo "built: $kind ours"
done
