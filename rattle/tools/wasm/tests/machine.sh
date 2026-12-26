#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Checks that `lemmas/Engine.antt` is what `machine.py` writes: the instructions of `specs/Machine.antt`, each with
# operands and what wasmtime gives for them. The prover checks that file in every build, so it checks that the machine
# computes what the file says; this script checks that the file says what wasmtime does. It asks wasmtime three
# times: with Cranelift, its optimizing compiler; with Winch, its baseline compiler; and with Pulley, its interpreter.
# Run it from `rattle/`. It needs python3 and wasmtime on the PATH, and no build.

set -uo pipefail

for tool in python3 wasmtime; do
  if ! command -v "$tool" > /dev/null; then
    echo "FAILED: $tool is not on the PATH"
    exit 1
  fi
done

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
failed=0

# A name for the line, then wasmtime's options.
check() {
  local name=$1
  shift
  local written=$scratch/Engine.antt
  if ! python3 tools/wasm/tests/machine.py "$scratch/machine.wasm" "$@" > "$written" 2> "$scratch/errors"; then
    echo "FAILED machine ($name): $(head -n 1 "$scratch/errors")"
    failed=1
  elif cmp -s "$written" tools/wasm/lemmas/Engine.antt; then
    echo "ok machine ($name): $(tail -n 1 "$written" | tr -d '.-' | xargs)"
  else
    echo "FAILED machine ($name): lemmas/Engine.antt is not what machine.py writes"
    diff "$written" tools/wasm/lemmas/Engine.antt | head -n 6
    failed=1
  fi
}

check Cranelift
check Winch -C compiler=winch
check Pulley --target pulley64

exit $failed
