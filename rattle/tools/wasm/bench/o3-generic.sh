#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# SPIKE: the generic code of `canisters/library.rt`, as `generic.rt` measures it on the message's argument, built
# six ways:
# - the four of `o3.sh`: `canister`, then `wasm-opt -O3`; `canister-o3` through a wrapper, one module for each
#   method, then `wasm-opt -O3`;
# - `canister-o3-all`, one module with the three methods, then `wasm-opt -O3`.
# It plays the queries of `generic-cases.txt` in PocketIC and checks every reply against what it computes from the
# argument, so a wrong result fails the run, and prints one table with the instructions per swap of `sort`. Run it
# from `rattle/`, with the tools of `run.sh` on the `PATH` and `POCKET_IC_BIN` set.

set -uo pipefail

if [ -z "${POCKET_IC_BIN:-}" ]; then
  echo "FAILED: POCKET_IC_BIN is not set: it has to name the PocketIC server"
  exit 1
fi
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$HOME/.cache/rattle-wasm-runner}
bazel build --ui_event_filters=-info,-stdout,-stderr --noshow_progress //tools/wasm:mir_to_wasm \
  //tools/wasm/bench:generic_wasm //tools/wasm/spike/wrappers:all || exit 1
cargo build --quiet --release --manifest-path tools/wasm/canisters/runner/Cargo.toml || exit 1

tool=bazel-bin/tools/wasm/mir_to_wasm
scratch=${KEEP:-$(mktemp -d)}
[ -n "${KEEP:-}" ] || trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/base" "$scratch/base-opt" "$scratch/o3" "$scratch/o3-opt" "$scratch/all" "$scratch/all-opt"
WASM_OPT_FLAGS=(-O3 --enable-memory64 --enable-bulk-memory)

# The method, its entry point's symbol and its wrapper.
METHODS="sort canister_query_sort generic_sort_bytes
sum canister_query_sum generic_sum
max canister_query_max generic_max"

failed=0
cp bazel-bin/tools/wasm/bench/generic_wasm.wasm "$scratch/base/generic.wasm"
while read -r method symbol wrapper; do
  mir=$(bazel cquery --output=files "//tools/wasm/spike/wrappers:${wrapper}_mir" 2> /dev/null | tr '\n' ' ')
  if ! "$tool" canister-o3 "$symbol" "$wrapper" "$scratch/o3/$method.wasm" $mir 2> "$scratch/error"; then
    echo "FAILED canister-o3 $method: $(cat "$scratch/error")"
    failed=1
  fi
done <<< "$METHODS"
# The crate's own MIR, with no wrapper.
mir=$(bazel cquery --output=starlark \
  --starlark:expr='" ".join([f.path for f in providers(target)["//bazel:rules.bzl%CrateInfo"].mir.to_list()])' \
  //tools/wasm/bench:generic 2> /dev/null)
if ! "$tool" canister-o3-all "$scratch/all/generic.wasm" $mir 2> "$scratch/error"; then
  echo "FAILED canister-o3-all: $(cat "$scratch/error")"
  failed=1
fi
for file in "$scratch"/base/*.wasm "$scratch"/o3/*.wasm "$scratch"/all/*.wasm; do
  chmod u+w "$file"
  kind=$(basename "$(dirname "$file")")
  wasm-opt "${WASM_OPT_FLAGS[@]}" "$file" -o "$scratch/$kind-opt/$(basename "$file")" || failed=1
done
for file in "$scratch"/*/*.wasm; do
  wasm-tools validate "$file" || failed=1
done

for kind in base base-opt o3 o3-opt all all-opt; do
  cases="$scratch/$kind.cases"
  if [[ $kind != o3* ]]; then
    echo "install generic generic -" > "$cases"
  else
    : > "$cases"
    while read -r method symbol wrapper; do echo "install $method $method -" >> "$cases"; done <<< "$METHODS"
  fi
  grep -v '^#' tools/wasm/bench/generic-cases.txt | while read -r method name argument; do
    canister=$method
    [[ $kind != o3* ]] && canister=generic
    echo "query $canister $method $argument reply *" >> "$cases"
  done
  "$CARGO_TARGET_DIR/release/runner" "$cases" "$scratch/$kind" > "$scratch/$kind.txt" || failed=1
done

echo "bytes: $(for kind in base base-opt o3 o3-opt all all-opt; do for f in "$scratch/$kind"/*.wasm; do
  printf '%s/%s=%s ' "$kind" "$(basename "$f" .wasm)" "$(stat -c %s "$f")"; done; done)"
echo "functions: $(for kind in base base-opt o3 o3-opt all all-opt; do for f in "$scratch/$kind"/*.wasm; do
  printf '%s/%s=%s ' "$kind" "$(basename "$f" .wasm)" "$(wasm-tools print "$f" | grep -c '^  (func ')"; done; done)"

python3 -I - "$scratch" tools/wasm/bench/generic-cases.txt << 'PY' || failed=1
import sys

scratch, inputs = sys.argv[1:]
CASES = [line.split() for line in open(inputs) if line.strip() and not line.startswith("#")]
KINDS = ["base", "base-opt", "o3", "o3-opt", "all", "all-opt"]


def argument(hexed):
    return b"" if hexed == "-" else bytes.fromhex(hexed)


def expected(method, data):
    if method == "sort":
        return bytes(sorted(data))
    if method == "sum":
        return sum(data).to_bytes(8, "little")
    return bytes([max(data)]) if data else b""


def swaps(data):
    return sum(1 for i in range(len(data)) for j in range(i + 1, len(data)) if data[i] > data[j])


bad = False
counts = {}
for kind in KINDS:
    replies = [line.split() for line in open(f"{scratch}/{kind}.txt")]
    queries = [words for words in replies if len(words) > 2 and words[2] == "query"]
    for words in replies:
        if not words or words[0] != "ok":
            print(f"FAILED {kind}: {' '.join(words)}")
            bad = True
    if len(queries) != len(CASES):
        print(f"FAILED {kind}: {len(queries)} replies for {len(CASES)} queries")
        bad = True
    for (method, name, hexed), words in zip(CASES, queries):
        raw = bytes.fromhex(words[-1]) if words[-1] != "got" else b""
        if words[4] != method or words[5] != hexed or raw[8:] != expected(method, argument(hexed)):
            print(f"FAILED result {kind}: {method} {name}: {raw[8:].hex()} instead of "
                  f"{expected(method, argument(hexed)).hex()}")
            bad = True
            continue
        counts[kind, method, name] = int.from_bytes(raw[:8], "little")

print("| Method | Input | Swaps | Today, raw | Today, opt | o3, raw | o3, opt | all, raw | all, opt | o3 / today, opt | all / today, opt | Today per swap, opt | o3 per swap, opt | all per swap, opt |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for method, name, hexed in CASES:
    cells = [counts.get((kind, method, name)) for kind in KINDS]
    show = lambda n: f"{n:,}" if n is not None else "-"
    ratio = lambda c: f"{c / cells[1]:.2f}" if cells[1] and c is not None else "-"
    n = swaps(argument(hexed)) if method == "sort" else None
    per = lambda c: f"{c / n:.1f}" if n and c is not None else "-"
    print(f"| `{method}` | {name} | {show(n)} | {show(cells[0])} | {show(cells[1])} | {show(cells[2])} | "
          f"{show(cells[3])} | {show(cells[4])} | {show(cells[5])} | {ratio(cells[3])} | {ratio(cells[5])} | "
          f"{per(cells[1])} | {per(cells[3])} | {per(cells[5])} |")
sys.exit(1 if bad else 0)
PY

exit $failed
