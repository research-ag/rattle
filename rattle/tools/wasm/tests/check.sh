#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Runs each test program's WebAssembly module in wasmtime, and checks it against expected.txt. Then it does the same
# with each module after `wasm-opt -O3`. Then the same for the optimized path of `SPEC-step-5.md` (`compile-o3`),
# before and after `wasm-opt`, with ` (o3)` and ` (o3, wasm-opt)`.
# Run it from `rattle/`. It runs outside Bazel's sandbox, so that it finds wasm-tools, wasmtime and wasm-opt.

set -uo pipefail

if ! command -v wasm-opt > /dev/null; then
  echo "FAILED: wasm-opt is not on the PATH: it is part of Binaryen"
  exit 1
fi

bazel build //tools/wasm/tests:all || exit 1

out=bazel-bin/tools/wasm/tests
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
failed=0

# The flags of `wasm-opt`: the features that the modules use, and nothing that lets it assume that a trap never happens.
WASM_OPT_FLAGS=(-O3 --enable-memory64 --enable-bulk-memory)

# check_result NAME LABEL MODULE EXPECTED: the module returns EXPECTED from `main`, or traps with `unreachable` if
# EXPECTED is `trap`.
check_result() {
  local name=$1 label=$2 module=$3 expected=$4
  if ! wasm-tools validate "$module" 2> "$scratch/errors"; then
    echo "FAILED $name: invalid module: $(head -n 1 "$scratch/errors")"
    failed=1
    return
  fi
  wasmtime run --invoke main "$module" > "$scratch/output" 2> "$scratch/errors"
  local status=$?
  if [ "$expected" = trap ]; then
    if [ $status = 0 ]; then
      echo "FAILED $name: returned $(cat "$scratch/output") instead of trapping"
      failed=1
      return
    elif ! grep -q -F unreachable "$scratch/errors"; then
      echo "FAILED $name: failed without the unreachable trap: $(grep -v -i warning "$scratch/errors" | head -n 1)"
      failed=1
      return
    fi
  elif [ $status != 0 ]; then
    echo "FAILED $name: exited with $status: $(grep -v -i warning "$scratch/errors" | head -n 1)"
    failed=1
    return
  elif [ "$(cat "$scratch/output")" != "$expected" ]; then
    echo "FAILED $name: printed $(cat "$scratch/output") instead of $expected"
    failed=1
    return
  fi
  echo "ok $label"
}

# check_trap NAME LABEL MODULE TEXT: a trap passes when wasmtime fails and says the expected text, such as
# `unreachable` for the stack check.
check_trap() {
  local name=$1 label=$2 module=$3 text=$4
  if ! wasm-tools validate "$module" 2> "$scratch/errors"; then
    echo "FAILED $name: invalid module: $(head -n 1 "$scratch/errors")"
    failed=1
    return
  fi
  wasmtime run --invoke main "$module" > "$scratch/output" 2> "$scratch/errors"
  if [ $? = 0 ]; then
    echo "FAILED $name: returned $(cat "$scratch/output") instead of trapping"
    failed=1
  elif ! grep -q -F "$text" "$scratch/errors"; then
    echo "FAILED $name: trapped without saying $text: $(grep -v -i warning "$scratch/errors" | head -n 1)"
    failed=1
  else
    echo "ok $label"
  fi
}

while read -r name expected; do
  check_result "$name" "$name" "$out/${name}_wasm.wasm" "$expected"
done < "$out/expected.txt"

while read -r name text; do
  check_trap "$name" "$name" "$out/${name}_wasm.wasm" "$text"
done < "$out/traps.txt"

tool=bazel-bin/tools/wasm/mir_to_wasm

# The first line of a dump counts the instances.
while read -r name count; do
  mir=$(bazel cquery --output=starlark --starlark:expr='" ".join([f.path for f in providers(target)["//bazel:rules.bzl%CrateInfo"].mir.to_list()])' //tools/wasm/tests:$name 2> /dev/null)
  first=$("$tool" dump "$name" $mir 2> /dev/null | head -n 1)
  case "$first" in
    "instances: $count of "*) echo "ok instances ($name)" ;;
    *)
      echo "FAILED instances: $name: $first instead of $count instances"
      failed=1
      ;;
  esac
done < "$out/instances.txt"

# The same input gives the same bytes.
for program in primes statics closure; do
  mir=$(bazel cquery --output=starlark --starlark:expr='" ".join([f.path for f in providers(target)["//bazel:rules.bzl%CrateInfo"].mir.to_list()])' //tools/wasm/tests:$program 2> /dev/null)
  if [ -z "$mir" ]; then
    echo "FAILED determinism: can't find the MIR files of $program"
    failed=1
  elif "$tool" compile $program "$scratch/first.wasm" $mir && "$tool" compile $program "$scratch/second.wasm" $mir \
    && cmp -s "$scratch/first.wasm" "$scratch/second.wasm" && cmp -s "$scratch/first.wasm" "$out/${program}_wasm.wasm"; then
    echo "ok determinism ($program)"
  else
    echo "FAILED determinism: two runs on $program gave different bytes"
    failed=1
  fi
done

# A helper target of a crate names the same crate: `gcd.baseline` has the module of `gcd`.
if cmp -s "$out/gcd_baseline_wasm.wasm" "$out/gcd_wasm.wasm"; then
  echo "ok crate name (gcd.baseline)"
else
  echo "FAILED crate name: the module of gcd.baseline differs from that of gcd"
  failed=1
fi

# The second pass: each module after `wasm-opt -O3`, with the same expectation.
mkdir "$scratch/opt"
optimise() {
  if ! wasm-opt "${WASM_OPT_FLAGS[@]}" "$out/${1}_wasm.wasm" -o "$scratch/opt/$1.wasm" 2> "$scratch/errors"; then
    echo "FAILED $1 (wasm-opt): wasm-opt refused it: $(head -n 1 "$scratch/errors")"
    failed=1
    return 1
  fi
}
while read -r name expected; do
  optimise "$name" && check_result "$name (wasm-opt)" "$name (wasm-opt)" "$scratch/opt/$name.wasm" "$expected"
done < "$out/expected.txt"
while read -r name text; do
  optimise "$name" && check_trap "$name (wasm-opt)" "$name (wasm-opt)" "$scratch/opt/$name.wasm" "$text"
done < "$out/traps.txt"

# The third pass: each program of expected.txt from its optimized module, with the same expectation.
while read -r name expected; do
  check_result "$name (o3)" "$name (o3)" "$out/${name}_o3_wasm.wasm" "$expected"
done < "$out/expected.txt"
for program in primes statics closure; do
  mir=$(bazel cquery --output=starlark --starlark:expr='" ".join([f.path for f in providers(target)["//bazel:rules.bzl%CrateInfo"].mir.to_list()])' //tools/wasm/tests:$program 2> /dev/null)
  if [ -n "$mir" ] && "$tool" compile-o3 $program "$scratch/first.wasm" $mir \
    && "$tool" compile-o3 $program "$scratch/second.wasm" $mir && cmp -s "$scratch/first.wasm" "$scratch/second.wasm" \
    && cmp -s "$scratch/first.wasm" "$out/${program}_o3_wasm.wasm"; then
    echo "ok determinism ($program, o3)"
  else
    echo "FAILED determinism ($program, o3): two runs of compile-o3 didn't give the bytes of the built module"
    failed=1
  fi
done

# The fourth pass: the optimized modules after `wasm-opt -O3`.
mkdir "$scratch/o3-opt"
while read -r name expected; do
  if ! wasm-opt "${WASM_OPT_FLAGS[@]}" "$out/${name}_o3_wasm.wasm" -o "$scratch/o3-opt/$name.wasm" 2> "$scratch/errors"; then
    echo "FAILED $name (o3, wasm-opt): wasm-opt refused it: $(head -n 1 "$scratch/errors")"
    failed=1
    continue
  fi
  check_result "$name (o3, wasm-opt)" "$name (o3, wasm-opt)" "$scratch/o3-opt/$name.wasm" "$expected"
done < "$out/expected.txt"

exit $failed
