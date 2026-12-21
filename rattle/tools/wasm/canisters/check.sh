#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Builds the canisters and checks them: each module is valid, `canister` gives the same bytes twice, `dump-canister`
# starts as it should, and every case of cases.txt passes in PocketIC. Then it checks the six modules again after
# `wasm-opt -O3`: each is valid, and every case passes; those lines end with ` (wasm-opt)`. Then the same for the
# optimized path of `SPEC-step-5.md` (`canister-o3`), before and after `wasm-opt`, with ` (o3)` and
# ` (o3, wasm-opt)`: there two runs give each module's bytes, the dump of counter starts as it should, and the
# replies are those of the plain path.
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

for name in hello echo counter library chain; do
  cp "$out/${name}_wasm.wasm" "$scratch/$name.wasm"
done
if ! wasm-tools parse "$here/handmade.wat" -o "$scratch/handmade.wasm"; then
  echo "FAILED: can't make handmade.wasm"
  failed=1
fi

for name in handmade hello echo counter library chain; do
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
for name in handmade hello echo counter library chain; do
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

# The third pass: the optimized modules, with the hand-written one as it is.
mkdir "$scratch/o3" "$scratch/o3-opt"
cp "$scratch/handmade.wasm" "$scratch/o3/handmade.wasm"
cp "$scratch/opt/handmade.wasm" "$scratch/o3-opt/handmade.wasm"
for name in hello echo counter library chain; do
  cp "$out/${name}_o3_wasm.wasm" "$scratch/o3/$name.wasm"
  if wasm-tools validate "$scratch/o3/$name.wasm" 2> "$scratch/errors"; then
    echo "ok valid ($name, o3)"
  else
    echo "FAILED valid ($name, o3): $(head -n 1 "$scratch/errors")"
    failed=1
  fi
done
for name in hello echo counter library chain; do
  mir=$(mir_of "$name")
  if [ -n "$mir" ] && "$tool" canister-o3 "$scratch/first.wasm" $mir && "$tool" canister-o3 "$scratch/second.wasm" $mir \
    && cmp -s "$scratch/first.wasm" "$scratch/second.wasm" && cmp -s "$scratch/first.wasm" "$scratch/o3/$name.wasm"; then
    echo "ok determinism ($name, o3)"
  else
    echo "FAILED determinism ($name, o3): two runs of canister-o3 didn't give the bytes of the built module"
    failed=1
  fi
done
dump=$("$tool" dump-canister-o3 $(mir_of counter) 2> /dev/null)
if grep -qx 'imports: 6' <<< "$dump" && grep -qx '  import 0 ic0.trap' <<< "$dump" && grep -qx 'exports: 8' <<< "$dump"; then
  echo "ok dump (counter, o3)"
else
  echo "FAILED dump (counter, o3): it starts with $(head -n 4 <<< "$dump" | tr '\n' '|')"
  failed=1
fi
"$CARGO_TARGET_DIR/release/runner" "$here/cases.txt" "$scratch/o3" > "$scratch/cases-o3"
status=$?
sed 's/$/ (o3)/' "$scratch/cases-o3"
if [ $status != 0 ] || grep -qv '^ok ' "$scratch/cases-o3"; then
  failed=1
fi
# A case that takes any reply prints it: the optimized path's are the plain path's, but for `cost`'s count.
if diff <(grep -v ' cost ' "$scratch/cases") <(grep -v ' cost ' "$scratch/cases-o3") > "$scratch/diff"; then
  echo "ok same replies (o3)"
else
  echo "FAILED same replies (o3): $(head -n 4 "$scratch/diff" | tr '\n' '|')"
  failed=1
fi

# The fourth pass: the optimized modules after `wasm-opt -O3`.
for name in hello echo counter library chain; do
  if ! wasm-opt -O3 --enable-memory64 --enable-bulk-memory "$scratch/o3/$name.wasm" -o "$scratch/o3-opt/$name.wasm" \
    2> "$scratch/errors"; then
    echo "FAILED valid ($name, o3, wasm-opt): wasm-opt refused it: $(head -n 1 "$scratch/errors")"
    failed=1
  elif wasm-tools validate "$scratch/o3-opt/$name.wasm" 2> "$scratch/errors"; then
    echo "ok valid ($name, o3, wasm-opt)"
  else
    echo "FAILED valid ($name, o3, wasm-opt): $(head -n 1 "$scratch/errors")"
    failed=1
  fi
done
"$CARGO_TARGET_DIR/release/runner" "$here/cases.txt" "$scratch/o3-opt" > "$scratch/cases-o3-opt"
status=$?
sed 's/$/ (o3, wasm-opt)/' "$scratch/cases-o3-opt"
if [ $status != 0 ] || grep -qv '^ok ' "$scratch/cases-o3-opt"; then
  failed=1
fi

exit $failed
