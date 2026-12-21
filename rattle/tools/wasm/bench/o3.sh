#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# SPIKE: the benchmark's Rattle methods built four ways, each played in PocketIC:
# - `canister` on the whole crate, as `run.sh` and `sha256.sh` build it;
# - the same after `wasm-opt -O3`;
# - `canister-o3`, one module for each method, from the MIR after the compiler's own optimizer, through a wrapper
#   of `spike/wrappers` whose `main` calls the method;
# - that after `wasm-opt -O3`;
# - `canister-o3-all` on the whole crate, from the MIR after one run of the optimizer from every entry point, and
#   that after `wasm-opt -O3`.
# It checks every checksum and digest, and prints one table. Run it from `rattle/`, with the tools of `run.sh` on
# the `PATH` and `POCKET_IC_BIN` set.

set -uo pipefail

if [ -z "${POCKET_IC_BIN:-}" ]; then
  echo "FAILED: POCKET_IC_BIN is not set: it has to name the PocketIC server"
  exit 1
fi
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$HOME/.cache/rattle-wasm-runner}
bazel build --ui_event_filters=-info,-stdout,-stderr --noshow_progress //tools/wasm:mir_to_wasm \
  //tools/wasm/bench:all //tools/wasm/canisters:library_wasm //tools/wasm/spike/wrappers:all || exit 1
cargo build --quiet --release --manifest-path tools/wasm/canisters/runner/Cargo.toml || exit 1

tool=bazel-bin/tools/wasm/mir_to_wasm
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/base" "$scratch/base-opt" "$scratch/o3" "$scratch/o3-opt" "$scratch/all" "$scratch/all-opt"
WASM_OPT_FLAGS=(-O3 --enable-memory64 --enable-bulk-memory)

# The method, its entry point's symbol and its wrapper.
METHODS="empty canister_query_empty bench_empty
mix canister_query_mix bench_mix
gcd canister_query_gcd bench_gcd_sum
primes canister_query_primes bench_primes
collatz canister_query_collatz bench_collatz
fib canister_query_fib bench_fib24
xorshift canister_query_xorshift bench_xorshift
sha256 canister_query_sha256 sha256_sha256
sha256_loops canister_query_sha256_loops sha256_sha256_loops_query
cost canister_query_cost library_cost"

failed=0
cp bazel-bin/tools/wasm/bench/bench_wasm.wasm "$scratch/base/bench.wasm"
cp bazel-bin/tools/wasm/bench/sha256_wasm.wasm "$scratch/base/sha256.wasm"
cp bazel-bin/tools/wasm/canisters/library_wasm.wasm "$scratch/base/library.wasm"
while read -r method symbol wrapper; do
  mir=$(bazel cquery --output=files "//tools/wasm/spike/wrappers:${wrapper}_mir" 2> /dev/null | tr '\n' ' ')
  if ! "$tool" canister-o3 "$symbol" "$wrapper" "$scratch/o3/$method.wasm" $mir 2> "$scratch/error"; then
    echo "FAILED canister-o3 $method: $(cat "$scratch/error")"
    failed=1
  fi
done <<< "$METHODS"
mir_of() {
  bazel cquery --output=starlark \
    --starlark:expr='" ".join([f.path for f in providers(target)["//bazel:rules.bzl%CrateInfo"].mir.to_list()])' \
    "$1" 2> /dev/null
}
for target in bench:bench bench:sha256 canisters:library; do
  if ! "$tool" canister-o3-all "$scratch/all/${target#*:}.wasm" $(mir_of "//tools/wasm/$target") 2> "$scratch/error"; then
    echo "FAILED canister-o3-all $target: $(cat "$scratch/error")"
    failed=1
  fi
done
for file in "$scratch"/base/*.wasm "$scratch"/o3/*.wasm "$scratch"/all/*.wasm; do
  chmod u+w "$file"
  kind=$(basename "$(dirname "$file")")
  wasm-opt "${WASM_OPT_FLAGS[@]}" "$file" -o "$scratch/$kind-opt/$(basename "$file")" || failed=1
done
for file in "$scratch"/*/*.wasm; do
  wasm-tools validate "$file" || failed=1
done

# The messages of sha256-cases.txt: empty, "abc", the bytes 0 to 31, the bytes 100 to 154.
MESSAGES="- 616263 $(python3 -c 'print(bytes(range(32)).hex(), bytes(range(100, 155)).hex())')"
for kind in base base-opt o3 o3-opt all all-opt; do
  cases="$scratch/$kind.cases"
  if [[ $kind != o3* ]]; then
    printf 'install bench bench -\ninstall sha256 sha256 -\ninstall library library -\n' > "$cases"
  fi
  while read -r method symbol wrapper; do
    canister=$method
    if [[ $kind != o3* ]]; then
      case $method in sha256*) canister=sha256 ;; cost) canister=library ;; *) canister=bench ;; esac
    else
      echo "install $method $method -" >> "$cases"
    fi
    case $method in
      sha256*) for message in $MESSAGES; do echo "query $canister $method $message reply *" >> "$cases"; done ;;
      *) echo "query $canister $method - reply *" >> "$cases" ;;
    esac
  done <<< "$METHODS"
  "$CARGO_TARGET_DIR/release/runner" "$cases" "$scratch/$kind" > "$scratch/$kind.txt" || failed=1
done

echo "bytes: $(for kind in base base-opt o3 o3-opt all all-opt; do printf '%s ' "$kind"; for f in "$scratch/$kind"/*.wasm; do printf '%s=%s ' "$(basename "$f" .wasm)" "$(stat -c %s "$f")"; done; echo; done)"

python3 -I - "$scratch" << 'PY' || failed=1
import hashlib
import sys

scratch = sys.argv[1]
# The checksums of run.sh.
EXPECTED = {
    "empty": 0, "mix": 17140587634891161152, "gcd": 336784, "primes": 2262, "collatz": 849666, "fib": 46368,
    "xorshift": 7290476056423008982,
}
# Motoko after wasm-opt, from the README's tables: `_wrapping` for the six tasks, `fromBlob` for SHA-256.
MOTOKO = {
    "empty": 200, "mix": 21000224, "gcd": 13294334, "primes": 9523310, "collatz": 18607254, "fib": 3526337,
    "xorshift": 27000224, "sha256 empty": 9329, "sha256 abc": 12109, "sha256 0..31": 14384, "sha256 100..154": 16721,
}
NAMES = {"-": "empty", "616263": "abc", bytes(range(32)).hex(): "0..31", bytes(range(100, 155)).hex(): "100..154"}
bad = False


def numbers(raw):
    return [int.from_bytes(raw[8 * k:8 * k + 8], "little") for k in range(len(raw) // 8)]


def read(kind):
    """By row of the table: the count, warm for SHA-256."""
    global bad
    found = {}
    for line in open(f"{scratch}/{kind}.txt"):
        words = line.split()
        if not words or words[0] != "ok":
            print(f"FAILED {kind}: {line.rstrip()}")
            bad = True
            continue
        if words[2] != "query":
            continue
        method, argument, raw = words[4], words[5], bytes.fromhex(words[-1])
        if method.startswith("sha256"):
            message = b"" if argument == "-" else bytes.fromhex(argument)
            if raw[:32] != hashlib.sha256(message).digest():
                print(f"FAILED digest {kind}: {line.rstrip()}")
                bad = True
                continue
            found[f"{method} {NAMES[argument]}"] = numbers(raw[32:])[1]
        elif method == "cost":
            found["cost"] = numbers(raw)[0]
        else:
            checksum, count = numbers(raw)[:2]
            if checksum != EXPECTED[method]:
                print(f"FAILED checksum {kind}: {method}: {checksum} instead of {EXPECTED[method]}")
                bad = True
                continue
            found[method] = count
    return found


tables = {kind: read(kind) for kind in ["base", "base-opt", "o3", "o3-opt", "all", "all-opt"]}
rows = list(EXPECTED) + [f"{m} {n}" for m in ["sha256", "sha256_loops"] for n in NAMES.values()] + ["cost"]
empty = tables["o3-opt"].get("empty")
print("| Task | Rattle, opt | Rattle o3, opt | o3 / today | Rattle, raw | Rattle o3, raw | Motoko, opt | Rattle o3 / Motoko | | "
      "Rattle all, opt | all / today | Rattle all, raw |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|")
for row in rows:
    cells = [tables[kind].get(row) for kind in ["base-opt", "o3-opt", "base", "o3", "all-opt", "all"]]
    show = lambda n: f"{n:,}" if n is not None else "-"
    ratio = f"{cells[1] / cells[0]:.2f}" if cells[0] and cells[1] is not None else "-"
    motoko = MOTOKO.get(row.replace("sha256 ", "sha256 ") if not row.startswith("sha256_loops") else row.replace("sha256_loops", "sha256"))
    against = f"{cells[1] / motoko:.2f}" if motoko and cells[1] is not None else "-"
    folded = "folded" if row != "empty" and cells[1] is not None and empty is not None and cells[1] <= empty + 50 else ""
    print(f"| `{row}` | {show(cells[0])} | {show(cells[1])} | {ratio} | {show(cells[2])} | {show(cells[3])} | "
          f"{show(motoko)} | {against} | {folded} | {show(cells[4])} | "
          f"{f'{cells[4] / cells[0]:.2f}' if cells[0] and cells[4] is not None else '-'} | {show(cells[5])} |")
sys.exit(1 if bad else 0)
PY

exit $failed
