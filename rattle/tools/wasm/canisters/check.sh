#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Builds the canisters and checks them: each module is valid, `canister` gives the same bytes twice, `dump-canister`
# starts as it should, and every case of cases.txt passes in PocketIC. Then it checks the five modules again after
# `wasm-opt -O3`: each is valid, and every case passes; those lines end with ` (wasm-opt)`.
# Run it from `rattle/`, with `POCKET_IC_BIN` naming the PocketIC server. It runs outside Bazel's sandbox, so that it
# finds wasm-tools, wasm-opt, Cargo and the server. The runner's build output goes to `CARGO_TARGET_DIR`, which is
# outside the repository: `~/.cache/rattle-wasm-runner` if it isn't set.

set -uo pipefail

if [ -z "${POCKET_IC_BIN:-}" ]; then
  echo "FAILED: POCKET_IC_BIN is not set: it has to name the PocketIC server"
  exit 1
fi

if ! command -v wasm-opt > /dev/null; then
  echo "FAILED: wasm-opt is not on the PATH: it is part of Binaryen"
  exit 1
fi

here=tools/wasm/canisters
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$HOME/.cache/rattle-wasm-runner}
bazel build //tools/wasm:mir_to_wasm //tools/wasm/canisters:all || exit 1
cargo build --quiet --release --manifest-path "$here/runner/Cargo.toml" || exit 1
# The runner's own unit tests, in the profile just built, so that its dependencies are built once.
cargo test --quiet --release --manifest-path "$here/runner/Cargo.toml" > /dev/null || exit 1

out=bazel-bin/$here
tool=bazel-bin/tools/wasm/mir_to_wasm
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
failed=0

for name in hello echo counter library; do
  cp "$out/${name}_wasm.wasm" "$scratch/$name.wasm"
done
if ! wasm-tools parse "$here/handmade.wat" -o "$scratch/handmade.wasm"; then
  echo "FAILED: can't make handmade.wasm"
  failed=1
fi

for name in handmade hello echo counter library; do
  if wasm-tools validate "$scratch/$name.wasm" 2> "$scratch/errors"; then
    echo "ok valid ($name)"
  else
    echo "FAILED valid ($name): $(head -n 1 "$scratch/errors")"
    failed=1
  fi
done

mir_of() {
  bazel cquery --output=starlark --starlark:expr='" ".join([f.path for f in providers(target)["//bazel:rules.bzl%CrateInfo"].mir.to_list()])' "//$here:$1" 2> /dev/null
}

# The same input gives the same bytes.
mir=$(mir_of counter)
if [ -z "$mir" ]; then
  echo "FAILED determinism: can't find the MIR files of counter"
  failed=1
elif "$tool" canister "$scratch/first.wasm" $mir && "$tool" canister "$scratch/second.wasm" $mir \
  && cmp -s "$scratch/first.wasm" "$scratch/second.wasm" && cmp -s "$scratch/first.wasm" "$scratch/counter.wasm"; then
  echo "ok determinism (counter)"
else
  echo "FAILED determinism: two runs on counter gave different bytes"
  failed=1
fi

# The dump starts with the instances and the imports.
expected=$'instances: 1 of 1 functions\nimports: 3\n  import 0 ic0.trap'
first=$("$tool" dump-canister $(mir_of hello) 2> /dev/null | head -n 3)
if [ "$first" = "$expected" ]; then
  echo "ok dump (hello)"
else
  echo "FAILED dump (hello): it starts with $(printf '%s' "$first" | tr '\n' '|')"
  failed=1
fi

"$CARGO_TARGET_DIR/release/runner" "$here/cases.txt" "$scratch" | tee "$scratch/cases"
if [ "${PIPESTATUS[0]}" != 0 ] || grep -qv '^ok ' "$scratch/cases"; then
  failed=1
fi

# The second pass: the same modules after `wasm-opt -O3`, with the features that they use and nothing that lets it
# assume that a trap never happens.
mkdir "$scratch/opt"
for name in handmade hello echo counter library; do
  if ! wasm-opt -O3 --enable-memory64 --enable-bulk-memory "$scratch/$name.wasm" -o "$scratch/opt/$name.wasm" \
    2> "$scratch/errors"; then
    echo "FAILED valid ($name, wasm-opt): wasm-opt refused it: $(head -n 1 "$scratch/errors")"
    failed=1
  elif wasm-tools validate "$scratch/opt/$name.wasm" 2> "$scratch/errors"; then
    echo "ok valid ($name, wasm-opt)"
  else
    echo "FAILED valid ($name, wasm-opt): $(head -n 1 "$scratch/errors")"
    failed=1
  fi
done

"$CARGO_TARGET_DIR/release/runner" "$here/cases.txt" "$scratch/opt" > "$scratch/cases-opt"
status=$?
sed 's/$/ (wasm-opt)/' "$scratch/cases-opt"
if [ $status != 0 ] || grep -qv '^ok ' "$scratch/cases-opt"; then
  failed=1
fi

exit $failed
