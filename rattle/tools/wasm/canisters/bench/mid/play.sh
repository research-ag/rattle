#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# play.sh DIRECTORY: installs every module of DIRECTORY/bench and DIRECTORY/sha256 as a canister in PocketIC, calls
# each kernel as a query, and prints the tables of README.md. A module's file name without `.wasm` is its column
# (see `tables.py`). Each count is the difference of two reads of the performance counter inside the message, as the
# canister replies it. A module that the server refuses is listed with the server's message, word for word.
#
# Run it from `rattle/`, with `POCKET_IC_BIN` naming the PocketIC server 15.0.0, `wasm-tools` on the `PATH`, and the
# runner of `canisters/runner` built into `CARGO_TARGET_DIR` (`~/.cache/rattle-wasm-runner` if it isn't set):
#
#   cargo build --release --manifest-path tools/wasm/canisters/runner/Cargo.toml
#
# `TABLES` names another script to print the tables with, in place of `tables.py`.

set -uo pipefail

if [ -z "${POCKET_IC_BIN:-}" ]; then
  echo "FAILED: POCKET_IC_BIN is not set: it has to name the PocketIC server"
  exit 1
fi
directory=$(realpath "$1")
here=$(dirname "$(realpath "$0")")
runner=${CARGO_TARGET_DIR:-$HOME/.cache/rattle-wasm-runner}/release/runner

KERNELS="empty mix gcd primes collatz fib xorshift sort_none sort_insertion sort_insertion_indexed sort_unstable sort_unstable_rising"
# The messages of `sha256-cases.txt`: empty, "abc", the bytes 0 to 31, the bytes 100 to 154.
MESSAGES="- 616263 000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f 6465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a"

failed=0
for kind in bench sha256; do
  [ -d "$directory/$kind" ] || continue
  cases=$directory/$kind-cases.txt
  : > "$cases"
  for module in "$directory/$kind"/*.wasm; do
    name=$(basename "$module" .wasm)
    echo "install $name $name -" >> "$cases"
    if [ $kind = bench ]; then
      for kernel in $KERNELS; do echo "query $name $kernel - reply *" >> "$cases"; done
    else
      for method in sha256 sha256_loops; do
        for message in $MESSAGES; do echo "query $name $method $message reply *" >> "$cases"; done
      done
    fi
  done
  # A refused install fails its queries too, so the runner's exit status says nothing more than the lines do.
  "$runner" "$cases" "$directory/$kind" > "$directory/$kind-played.txt"
done

echo "$("$POCKET_IC_BIN" --version); $(wasm-tools --version)"
echo
python3 -I "${TABLES:-$here/tables.py}" "$directory" || failed=1
exit $failed
