#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# The instruction counts of section 9.2 of `SPEC-step-5.md`. It builds four modules of `generic` and of `library`: plain
# (`canister-plain`), plain after `wasm-opt -O3 --optimize-instructions`, the default path (`canister`) without
# wasm-opt, and the default path after the same `wasm-opt`, the release build. It plays the queries of
# `measure-cases.txt` on each build of `generic` and `cost` on each build of `library`, checks every result of `generic`
# against what it computes from the argument, and prints a table. It fails on a wrong result, and unless the release
# build's sort of the descending and of the shuffled 64 bytes takes at most a fifth of the plain count after `wasm-opt`.
# Run it from `rattle/`, with `POCKET_IC_BIN` naming the PocketIC server and wasm-tools, wasm-opt and Cargo on the
# `PATH`.

set -uo pipefail

if [ -z "${POCKET_IC_BIN:-}" ]; then
  echo "FAILED: POCKET_IC_BIN is not set: it has to name the PocketIC server"
  exit 1
fi
here=tools/wasm/canisters
# The flags of `wasm-opt`: `-O3`, then `optimize-instructions` once more at that level, since `-O3` can end with a
# negated comparison that only that pass folds (`bench/README.md`, on `collatz`); the features that the modules use;
# and nothing that lets it assume that a trap never happens.
WASM_OPT_FLAGS=(-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory)
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$HOME/.cache/rattle-wasm-runner}
bazel build --ui_event_filters=-info,-stdout,-stderr --noshow_progress //tools/wasm/canisters:all || exit 1
cargo build --quiet --release --manifest-path "$here/runner/Cargo.toml" || exit 1

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
KINDS="plain plain-opt default release"
for kind in $KINDS; do mkdir "$scratch/$kind"; done
failed=0

for name in generic library; do
  cp "bazel-bin/$here/${name}_plain_wasm.wasm" "$scratch/plain/$name.wasm" || failed=1
  cp "bazel-bin/$here/${name}_wasm.wasm" "$scratch/default/$name.wasm" || failed=1
  chmod u+w "$scratch/plain/$name.wasm" "$scratch/default/$name.wasm"
  wasm-opt "${WASM_OPT_FLAGS[@]}" "$scratch/plain/$name.wasm" -o "$scratch/plain-opt/$name.wasm" \
    || failed=1
  wasm-opt "${WASM_OPT_FLAGS[@]}" "$scratch/default/$name.wasm" -o "$scratch/release/$name.wasm" \
    || failed=1
done
# Each of the eight modules is there and valid.
for kind in $KINDS; do
  for name in generic library; do
    if [ ! -f "$scratch/$kind/$name.wasm" ]; then
      echo "FAILED: the $kind module of $name is not there"
      failed=1
    else
      wasm-tools validate "$scratch/$kind/$name.wasm" || failed=1
    fi
  done
done

for kind in $KINDS; do
  cases="$scratch/$kind.cases"
  printf 'install generic generic -\ninstall library library -\n' > "$cases"
  while read -r method name argument; do
    echo "query generic $method $argument reply *" >> "$cases"
  done < <(grep -v '^#' "$here/measure-cases.txt")
  echo "query library cost - reply *" >> "$cases"
  "$CARGO_TARGET_DIR/release/runner" "$cases" "$scratch/$kind" > "$scratch/$kind.txt" || failed=1
done

python3 -I - "$scratch" "$here/measure-cases.txt" << 'PY' || failed=1
import sys

scratch, inputs = sys.argv[1:]
CASES = [line.split() for line in open(inputs) if line.strip() and not line.startswith("#")]
KINDS = ["plain", "plain-opt", "default", "release"]
# The inputs whose instructions for each swap are shown, and whose release count the guard bounds.
MOST_SWAPS = {"descending", "random"}


def argument(hexed):
    return b"" if hexed == "-" else bytes.fromhex(hexed)


def expected(method, data):
    if method == "sort":
        return bytes(sorted(data))
    if method in ("sum", "sum_loop"):
        return sum(data).to_bytes(8, "little")
    return bytes([max(data)]) if data else b""


def swaps(data):
    return sum(1 for i in range(len(data)) for j in range(i + 1, len(data)) if data[i] > data[j])


bad = False
counts = {}
for kind in KINDS:
    lines = [line.split() for line in open(f"{scratch}/{kind}.txt")]
    for words in lines:
        if not words or words[0] != "ok":
            print(f"FAILED {kind}: {' '.join(words)}")
            bad = True
    queries = [words for words in lines if len(words) > 4 and words[2] == "query"]
    if len(queries) != len(CASES) + 1:
        print(f"FAILED {kind}: {len(queries)} replies for {len(CASES) + 1} queries")
        bad = True
        continue
    for (method, name, hexed), words in zip(CASES, queries):
        raw = bytes.fromhex(words[-1])
        want = expected(method, argument(hexed))
        if words[4] != method or words[5] != hexed or len(raw) < 8 or raw[8:] != want:
            print(f"FAILED result ({kind}): {method} {name}: {raw[8:].hex()} instead of {want.hex()}")
            bad = True
            continue
        counts[kind, method, name] = int.from_bytes(raw[:8], "little")
    cost = queries[-1]
    if cost[4] == "cost":
        counts[kind, "cost", "-"] = int.from_bytes(bytes.fromhex(cost[-1])[:8], "little")

show = lambda n: f"{n:,}" if n is not None else "-"
print("| Method | Input | Swaps | Plain, raw | Plain, after wasm-opt | Default, no wasm-opt | Release | Release / plain after wasm-opt | Plain per swap | Release per swap |")
print("|---|---|---|---|---|---|---|---|---|---|")
for method, name, hexed in CASES + [["cost", "-", "-"]]:
    cells = [counts.get((kind, method, name)) for kind in KINDS]
    n = swaps(argument(hexed)) if method == "sort" else None
    ratio = f"{cells[3] / cells[1]:.2f}" if cells[1] and cells[3] is not None else "-"
    per = lambda c: f"{c / n:.1f}" if method == "sort" and name in MOST_SWAPS and n and c is not None else "-"
    label = "`cost` (whole message)" if method == "cost" else f"`{method}`"
    print(f"| {label} | {name if method != 'cost' else '64 bytes, fixed'} | {show(n)} | {show(cells[0])} | "
          f"{show(cells[1])} | {show(cells[2])} | {show(cells[3])} | {ratio} | {per(cells[1])} | {per(cells[3])} |")

for name in sorted(MOST_SWAPS):
    plain, release = counts.get(("plain-opt", "sort", name)), counts.get(("release", "sort", name))
    if plain is None or release is None or 5 * release > plain:
        print(f"FAILED measure: the release build's sort of the {name} bytes takes {show(release)} instructions, "
              f"more than a fifth of {show(plain)}")
        bad = True
sys.exit(1 if bad else 0)
PY

if [ $failed = 0 ]; then
  echo "ok measure"
fi
exit $failed
