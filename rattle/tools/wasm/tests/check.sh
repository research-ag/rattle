#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Runs each test program's WebAssembly module in wasmtime, and checks it against expected.txt.
# Run it from `rattle/`. It runs outside Bazel's sandbox, so that it finds wasm-tools and wasmtime.

set -uo pipefail

bazel build //tools/wasm/tests:all || exit 1

out=bazel-bin/tools/wasm/tests
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
failed=0

while read -r name expected; do
  module=$out/${name}_wasm.wasm
  if ! wasm-tools validate "$module" 2> "$scratch/errors"; then
    echo "FAILED $name: invalid module: $(head -n 1 "$scratch/errors")"
    failed=1
    continue
  fi
  wasmtime run --invoke main "$module" > "$scratch/output" 2> "$scratch/errors"
  status=$?
  if [ "$expected" = trap ]; then
    if [ $status = 0 ]; then
      echo "FAILED $name: returned $(cat "$scratch/output") instead of trapping"
      failed=1
      continue
    elif ! grep -q -F unreachable "$scratch/errors"; then
      echo "FAILED $name: failed without the unreachable trap: $(grep -v -i warning "$scratch/errors" | head -n 1)"
      failed=1
      continue
    fi
  elif [ $status != 0 ]; then
    echo "FAILED $name: exited with $status: $(grep -v -i warning "$scratch/errors" | head -n 1)"
    failed=1
    continue
  elif [ "$(cat "$scratch/output")" != "$expected" ]; then
    echo "FAILED $name: printed $(cat "$scratch/output") instead of $expected"
    failed=1
    continue
  fi
  echo "ok $name"
done < "$out/expected.txt"

# A trap passes when wasmtime fails and says the expected text, such as `unreachable` for the stack check.
while read -r name text; do
  module=$out/${name}_wasm.wasm
  if ! wasm-tools validate "$module" 2> "$scratch/errors"; then
    echo "FAILED $name: invalid module: $(head -n 1 "$scratch/errors")"
    failed=1
    continue
  fi
  wasmtime run --invoke main "$module" > "$scratch/output" 2> "$scratch/errors"
  status=$?
  if [ $status = 0 ]; then
    echo "FAILED $name: returned $(cat "$scratch/output") instead of trapping"
    failed=1
  elif ! grep -q -F "$text" "$scratch/errors"; then
    echo "FAILED $name: trapped without saying $text: $(grep -v -i warning "$scratch/errors" | head -n 1)"
    failed=1
  else
    echo "ok $name"
  fi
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

exit $failed
