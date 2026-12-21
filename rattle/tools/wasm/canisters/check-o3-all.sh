#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# SPIKE: the canisters built with `mir_to_wasm canister-o3-all`, which starts the compiler's MIR optimizer from every
# entry point, checked as `check.sh` checks `canister`: each module is valid and the same bytes twice, every case of
# cases.txt passes in PocketIC, raw and after `wasm-opt -O3`, and gives the replies that today's modules give where a
# case takes any reply. Each refusal crate is refused with the lines that `canister` gives. Run it from `rattle/`,
# with `POCKET_IC_BIN` set and the tools of `check.sh` on the `PATH`.

set -uo pipefail

if [ -z "${POCKET_IC_BIN:-}" ]; then
  echo "FAILED: POCKET_IC_BIN is not set: it has to name the PocketIC server"
  exit 1
fi
here=tools/wasm/canisters
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$HOME/.cache/rattle-wasm-runner}
bazel build --ui_event_filters=-info,-stdout,-stderr --noshow_progress //tools/wasm:mir_to_wasm \
  //tools/wasm/canisters:all || exit 1
cargo build --quiet --release --manifest-path "$here/runner/Cargo.toml" || exit 1

tool=bazel-bin/tools/wasm/mir_to_wasm
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/base" "$scratch/base-opt" "$scratch/all" "$scratch/all-opt" "$scratch/again"
failed=0

mir_of() {
  bazel cquery --output=starlark --starlark:expr='" ".join([f.path for f in providers(target)["//bazel:rules.bzl%CrateInfo"].mir.to_list()])' "//$here:$1" 2> /dev/null
}

wasm-tools parse "$here/handmade.wat" -o "$scratch/base/handmade.wasm" || failed=1
cp "$scratch/base/handmade.wasm" "$scratch/all/handmade.wasm"
for name in hello echo counter library; do
  cp "bazel-bin/$here/${name}_wasm.wasm" "$scratch/base/$name.wasm"
  mir=$(mir_of "$name")
  if ! "$tool" canister-o3-all "$scratch/all/$name.wasm" $mir 2> "$scratch/errors"; then
    echo "FAILED build ($name): $(cat "$scratch/errors")"
    failed=1
    continue
  fi
  "$tool" canister-o3-all "$scratch/again/$name.wasm" $mir
  if cmp -s "$scratch/all/$name.wasm" "$scratch/again/$name.wasm"; then
    echo "ok determinism ($name)"
  else
    echo "FAILED determinism ($name): two runs gave different bytes"
    failed=1
  fi
done
for file in "$scratch"/all/*.wasm; do
  name=$(basename "$file" .wasm)
  wasm-opt -O3 --enable-memory64 --enable-bulk-memory "$file" -o "$scratch/all-opt/$name.wasm" || failed=1
  for it in "$file" "$scratch/all-opt/$name.wasm"; do
    if wasm-tools validate "$it" 2> "$scratch/errors"; then
      echo "ok valid ($name$([[ $it == */all-opt/* ]] && echo ', wasm-opt'))"
    else
      echo "FAILED valid ($name): $(head -n 1 "$scratch/errors")"
      failed=1
    fi
  done
done

for file in "$scratch"/base/*.wasm; do
  wasm-opt -O3 --enable-memory64 --enable-bulk-memory "$file" -o "$scratch/base-opt/$(basename "$file")" || failed=1
done
for kind in base all all-opt; do
  "$CARGO_TARGET_DIR/release/runner" "$here/cases.txt" "$scratch/$kind" > "$scratch/$kind.txt"
  status=$?
  if [ "$kind" != base ]; then
    sed "s/\$/ ($kind)/" "$scratch/$kind.txt"
    if [ $status != 0 ] || grep -qv '^ok ' "$scratch/$kind.txt"; then
      failed=1
    fi
  fi
done
# A case that takes any reply prints it: it has to be today's, but for `cost`, which counts instructions.
for kind in all all-opt; do
  if ! diff <(grep -v ' cost ' "$scratch/base.txt") <(grep -v ' cost ' "$scratch/$kind.txt") > "$scratch/diff"; then
    echo "FAILED replies ($kind): $(head -n 4 "$scratch/diff" | tr '\n' '|')"
    failed=1
  else
    echo "ok replies ($kind): the same as today's"
  fi
done

for name in refuses_no_method refuses_entry refuses_parameter refuses_import refuses_signature refuses_aggregate \
  refuses_aggregate_result; do
  mir=$(mir_of "$name")
  "$tool" canister "$scratch/refused.wasm" $mir 2> "$scratch/today"
  if "$tool" canister-o3-all "$scratch/refused.wasm" $mir 2> "$scratch/new"; then
    echo "FAILED refusal ($name): canister-o3-all built it"
    failed=1
  elif cmp -s "$scratch/today" "$scratch/new"; then
    echo "ok refusal ($name): $(head -n 1 "$scratch/new")"
  else
    echo "FAILED refusal ($name): $(tr '\n' '|' < "$scratch/new") instead of $(tr '\n' '|' < "$scratch/today")"
    failed=1
  fi
done

echo "bytes: $(for kind in base base-opt all all-opt; do printf '%s ' "$kind"; for f in "$scratch/$kind"/*.wasm; do
  printf '%s=%s ' "$(basename "$f" .wasm)" "$(stat -c %s "$f")"; done; done)"
exit $failed
