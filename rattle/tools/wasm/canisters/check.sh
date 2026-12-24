#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Builds the canisters and checks them in four builds. The release build comes first, without a mark: the module of
# `canister`, which runs the compiler's MIR optimizer, after `wasm-opt -O3 --optimize-instructions`. Then the same
# module without wasm-opt, marked ` (no wasm-opt)`, and the module of `canister-plain`, without the MIR optimizer,
# before and after wasm-opt, marked ` (plain)` and ` (plain, wasm-opt)`. In each build every module is valid and every
# case of cases.txt passes in PocketIC; the hand-written modules are in each, after wasm-opt in the two builds that
# have it. Two runs of each command give the built bytes, the dumps start as they should, and the replies of the two
# paths are the same. The runner fails each case of wrong-cases.txt that is wrong, with the output of
# wrong-expected.txt. Run it from `rattle/`, with `POCKET_IC_BIN` naming the PocketIC server. It runs outside Bazel's
# sandbox, so that it finds wasm-tools, wasm-opt, Cargo and the server. The runner's build output goes to
# `CARGO_TARGET_DIR`, which is outside the repository: `~/.cache/rattle-wasm-runner` if it isn't set.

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
# The flags of `wasm-opt`: `-O3`, then `optimize-instructions` once more at that level, since `-O3` can end with a
# negated comparison that only that pass folds (`bench/README.md`, on `collatz`); the features that the modules use;
# and nothing that lets it assume that a trap never happens.
WASM_OPT_FLAGS=(-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory)
# The canisters that the tool builds, in the order of cases.txt.
canisters=(hello echo counter library chain buffer journal buffer_heap journal_heap pool sorts context candid_demo icrc1_ledger upgrade_trap upgrade_mark upgrade_guard)
# The modules written by hand, as text: `handmade`, and two that keep their memory across an upgrade.
handwritten=(handmade kept kept_b)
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

mkdir "$scratch/default" "$scratch/plain"
for name in "${canisters[@]}"; do
  for suffix in _wasm _plain_wasm; do
    dir=$([ $suffix = _wasm ] && echo default || echo plain)
    if ! cp "$out/${name}${suffix}.wasm" "$scratch/$dir/$name.wasm" 2> "$scratch/errors"; then
      echo "FAILED: can't stage ${name}${suffix}.wasm: $(head -n 1 "$scratch/errors")"
      failed=1
    fi
  done
done
for name in "${handwritten[@]}"; do
  if wasm-tools parse "$here/$name.wat" -o "$scratch/$name.wasm"; then
    cp "$scratch/$name.wasm" "$scratch/default/$name.wasm"
    cp "$scratch/$name.wasm" "$scratch/plain/$name.wasm"
  else
    echo "FAILED: can't make $name.wasm"
    failed=1
  fi
done

# optimise FROM TO MARK: each module of FROM after `wasm-opt`.
optimise() {
  local from=$1 to=$2 mark=$3
  mkdir "$to"
  for name in "${handwritten[@]}" "${canisters[@]}"; do
    if ! wasm-opt "${WASM_OPT_FLAGS[@]}" "$from/$name.wasm" -o "$to/$name.wasm" \
      2> "$scratch/errors"; then
      echo "FAILED valid ($name$mark): wasm-opt refused it: $(head -n 1 "$scratch/errors")"
      failed=1
    elif [ ! -f "$to/$name.wasm" ]; then
      echo "FAILED valid ($name$mark): wasm-opt wrote no module"
      failed=1
    fi
  done
}
optimise "$scratch/default" "$scratch/release" ""
optimise "$scratch/plain" "$scratch/plain-opt" ", plain, wasm-opt"

# run_build DIR MARK CASES: each module of DIR is valid, and the cases pass on DIR. The runner's lines go to CASES,
# and are printed with ` (MARK)` at their ends.
run_build() {
  local dir=$1 mark=$2 cases=$3
  for name in "${handwritten[@]}" "${canisters[@]}"; do
    if [ ! -f "$dir/$name.wasm" ]; then
      echo "FAILED valid ($name${mark:+, $mark}): the module $name.wasm is not there"
      failed=1
    elif wasm-tools validate "$dir/$name.wasm" 2> "$scratch/errors"; then
      echo "ok valid ($name${mark:+, $mark})"
    else
      echo "FAILED valid ($name${mark:+, $mark}): $(head -n 1 "$scratch/errors")"
      failed=1
    fi
  done
  "$CARGO_TARGET_DIR/release/runner" "$here/cases.txt" "$dir" > "$cases"
  local status=$?
  if [ -n "$mark" ]; then
    sed "s/\$/ ($mark)/" "$cases"
  else
    cat "$cases"
  fi
  if [ $status != 0 ] || grep -qv '^ok ' "$cases"; then
    failed=1
  fi
}

# A crate's MIR files, and then the page runtime's that are not among them, as the rules of `defs.bzl` pass them.
crate_mir_files() {
  bazel cquery --output=starlark --starlark:expr='" ".join([f.path for f in providers(target)["//bazel:rules.bzl%CrateInfo"].mir.to_list()])' "$1" 2> /dev/null
}
mir_of() {
  local own
  own=$(crate_mir_files "//$here:$1")
  [ -n "$own" ] || return 0
  { echo "$own"; crate_mir_files //tools/wasm/runtime:wasm_runtime; } | tr ' ' '\n' | awk 'NF && !seen[$0]++' | tr '\n' ' '
}

# The release build.
run_build "$scratch/release" "" "$scratch/cases-release"

# The default path without wasm-opt.
run_build "$scratch/default" "no wasm-opt" "$scratch/cases-default"

# The runner fails a case that is wrong, and says what came instead: the output for wrong-cases.txt is that of
# wrong-expected.txt, with HASH for each hash of a module, which changes with the tool that wrote the module.
"$CARGO_TARGET_DIR/release/runner" "$here/wrong-cases.txt" "$scratch/default" > "$scratch/wrong"
status=$?
sed -E -i 's/[0-9a-f]{64}/HASH/g' "$scratch/wrong"
if [ $status = 1 ] && diff "$here/wrong-expected.txt" "$scratch/wrong" > "$scratch/diff"; then
  echo "ok wrong cases fail"
else
  echo "FAILED wrong cases fail: status $status, $(head -n 4 "$scratch/diff" | tr '\n' '|')"
  failed=1
fi

# The same input gives the same bytes: on the default path for each canister, and on the plain path for counter.
for name in "${canisters[@]}"; do
  mir=$(mir_of "$name")
  if [ -n "$mir" ] && "$tool" canister "$scratch/first.wasm" $mir && "$tool" canister "$scratch/second.wasm" $mir \
    && cmp -s "$scratch/first.wasm" "$scratch/second.wasm" && cmp -s "$scratch/first.wasm" "$scratch/default/$name.wasm"; then
    echo "ok determinism ($name)"
  else
    echo "FAILED determinism ($name): two runs of canister didn't give the bytes of the built module"
    failed=1
  fi
done
mir=$(mir_of counter)
if [ -n "$mir" ] && "$tool" canister-plain "$scratch/first.wasm" $mir && "$tool" canister-plain "$scratch/second.wasm" $mir \
  && cmp -s "$scratch/first.wasm" "$scratch/second.wasm" && cmp -s "$scratch/first.wasm" "$scratch/plain/counter.wasm"; then
  echo "ok determinism (counter, plain)"
else
  echo "FAILED determinism (counter, plain): two runs of canister-plain didn't give the bytes of the built module"
  failed=1
fi

# The dumps: on the default path, counter's imports and exports; on the plain path, hello's first lines.
dump=$("$tool" dump-canister $(mir_of counter) 2> /dev/null)
if grep -qx 'imports: 6' <<< "$dump" && grep -qx '  import 0 ic0.trap' <<< "$dump" && grep -qx 'exports: 8' <<< "$dump"; then
  echo "ok dump (counter)"
else
  echo "FAILED dump (counter): it starts with $(head -n 4 <<< "$dump" | tr '\n' '|')"
  failed=1
fi
# Step 7 (section 7.4 of `BRIEF-step-7.md`): a canister with `heap` names the page runtime's two functions.
dump=$("$tool" dump-canister $(mir_of journal_heap) 2> /dev/null)
if grep -qE '^page runtime: fn [0-9]+ wasm_runtime::map_pages$' <<< "$dump" \
  && grep -qE '^page runtime: fn [0-9]+ wasm_runtime::unmap_pages$' <<< "$dump"; then
  echo "ok dump (journal_heap)"
else
  echo "FAILED dump (journal_heap): $(grep '^page runtime' <<< "$dump" | tr '\n' '|')"
  failed=1
fi
# A canister with a heap: `ic0.trap` is still import 0 (task T4 of `SPEC-step-6.md`).
dump=$("$tool" dump-canister $(mir_of buffer) 2> /dev/null)
if grep -qx '  import 0 ic0.trap' <<< "$dump"; then
  echo "ok dump (buffer)"
else
  echo "FAILED dump (buffer): it starts with $(head -n 4 <<< "$dump" | tr '\n' '|')"
  failed=1
fi
expected=$'instances: 1 of 1 functions\nimports: 3\n  import 0 ic0.trap'
first=$("$tool" dump-canister-plain $(mir_of hello) 2> /dev/null | head -n 3)
if [ "$first" = "$expected" ]; then
  echo "ok dump (hello, plain)"
else
  echo "FAILED dump (hello, plain): it starts with $(printf '%s' "$first" | tr '\n' '|')"
  failed=1
fi

# The plain path, before and after wasm-opt.
run_build "$scratch/plain" "plain" "$scratch/cases-plain"
run_build "$scratch/plain-opt" "plain, wasm-opt" "$scratch/cases-plain-opt"

# A case that takes any reply prints it: the release build's are the plain path's, but for `cost`'s count and the
# memory sizes, which take in the size of the code.
if diff <(grep -v -e ' cost ' -e ': memory ' "$scratch/cases-plain") \
  <(grep -v -e ' cost ' -e ': memory ' "$scratch/cases-release") > "$scratch/diff"; then
  echo "ok same replies (release, plain)"
else
  echo "FAILED same replies (release, plain): $(head -n 4 "$scratch/diff" | tr '\n' '|')"
  failed=1
fi

exit $failed
