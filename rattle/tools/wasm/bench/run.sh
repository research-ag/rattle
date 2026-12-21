#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Builds the Rattle and the Motoko canister of the benchmark, runs `wasm-opt -O3 --optimize-instructions` on both, plays
# cases.txt in PocketIC with the step-4 runner on the raw and on the optimised modules, checks every checksum, and
# prints the table of README.md. Rattle's count of record is the release build: `mir_to_wasm canister`, then the same
# `wasm-opt`. The plain path's module (`canister-plain`) after `wasm-opt` is measured too, as a comparison column. Run
# it from `rattle/`, outside Bazel's sandbox, with `POCKET_IC_BIN` naming the PocketIC server and with `moc`,
# `wasm-opt`, `wasm-tools` and Cargo on the `PATH`. Cargo's output goes to `CARGO_TARGET_DIR`, outside the repository:
# `~/.cache/rattle-wasm-runner` if it isn't set.

set -uo pipefail

# The flags of step 5's release build (`canisters/measure.sh`): `-O3`, then `optimize-instructions` once more, which
# folds the negated comparison that `-O3` can leave (see collatz in README.md), and the features that the Rattle
# module uses. The Motoko module gets the same flags, and names its own features in its `target_features` section.
WASM_OPT_FLAGS=(-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory)

for tool in moc wasm-opt wasm-tools cargo; do
  if ! command -v $tool > /dev/null; then
    echo "FAILED: $tool is not on the PATH"
    exit 1
  fi
done
if [ -z "${POCKET_IC_BIN:-}" ]; then
  echo "FAILED: POCKET_IC_BIN is not set: it has to name the PocketIC server"
  exit 1
fi

here=tools/wasm/bench
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$HOME/.cache/rattle-wasm-runner}
bazel build --ui_event_filters=-info,-stdout,-stderr --noshow_progress //tools/wasm/bench:all || exit 1
cargo build --quiet --release --manifest-path tools/wasm/canisters/runner/Cargo.toml || exit 1

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/raw" "$scratch/opt" "$scratch/plain" "$scratch/plain-opt"
cp "bazel-bin/$here/bench_wasm.wasm" "$scratch/raw/rattle.wasm"
cp "bazel-bin/$here/bench_plain_wasm.wasm" "$scratch/plain/rattle.wasm"
moc --release "$here/bench.mo" -o "$scratch/raw/motoko.wasm" || exit 1
failed=0
for name in rattle motoko; do
  # The two features that the Rattle module uses; the Motoko module names its own in its `target_features` section,
  # and gives the same bytes with or without them.
  wasm-opt "${WASM_OPT_FLAGS[@]}" "$scratch/raw/$name.wasm" -o "$scratch/opt/$name.wasm" || exit 1
  for kind in raw opt; do
    wasm-tools validate "$scratch/$kind/$name.wasm" || failed=1
  done
done
# The plain path: its Rattle module after `wasm-opt`, beside the same Motoko module.
wasm-opt "${WASM_OPT_FLAGS[@]}" "$scratch/plain/rattle.wasm" -o "$scratch/plain-opt/rattle.wasm" \
  || exit 1
wasm-tools validate "$scratch/plain-opt/rattle.wasm" || failed=1
cp "$scratch/opt/motoko.wasm" "$scratch/plain-opt/motoko.wasm"

for kind in raw opt plain-opt; do
  "$CARGO_TARGET_DIR/release/runner" "$here/cases.txt" "$scratch/$kind" > "$scratch/$kind.txt" || failed=1
done

echo "$(moc --version | head -n 1); $(wasm-opt --version); $("$POCKET_IC_BIN" --version)"
echo "bytes: rattle $(stat -c %s "$scratch/raw/rattle.wasm") -> $(stat -c %s "$scratch/opt/rattle.wasm"), plain $(stat -c %s "$scratch/plain/rattle.wasm") -> $(stat -c %s "$scratch/plain-opt/rattle.wasm"), motoko $(stat -c %s "$scratch/raw/motoko.wasm") -> $(stat -c %s "$scratch/opt/motoko.wasm")"

python3 -I - "$scratch/raw.txt" "$scratch/opt.txt" "$scratch/plain-opt.txt" << 'EOF' || failed=1
import sys

# The checksum of each task.
EXPECTED = {
    "empty": 0, "mix": 17140587634891161152, "gcd": 336784, "primes": 2262, "collatz": 849666, "fib": 46368,
    "xorshift": 7290476056423008982,
}
HEADER = "4449444c0003787878"


def read(path):
    """By (canister, method): the checksum, the instruction count and the bytes allocated."""
    found = {}
    for line in open(path):
        words = line.split()
        if len(words) < 3 or words[0] != "ok" or words[2] != "query":
            if words and words[0] != "ok":
                print("FAILED case: " + line.rstrip())
                found[None] = True
            continue
        hexed = words[-1]
        if words[3] == "m":
            hexed = hexed[len(HEADER):] if hexed.startswith(HEADER) else ""
        raw = bytes.fromhex(hexed)
        if len(raw) != 24:
            print("FAILED reply: " + line.rstrip())
            found[None] = True
            continue
        found[(words[3], words[4])] = [int.from_bytes(raw[8 * k:8 * k + 8], "little") for k in range(3)]
    return found


raw, opt, plain = read(sys.argv[1]), read(sys.argv[2]), read(sys.argv[3])
bad = None in raw or None in opt or None in plain


def count(table, canister, method, task):
    global bad
    got = table.get((canister, method))
    if got is None:
        return "-", None
    checksum, instructions, allocated = got
    if checksum != EXPECTED[task]:
        print(f"FAILED checksum: {canister} {method}: {checksum} instead of {EXPECTED[task]}")
        bad = True
        return "wrong", None
    mark = "" if allocated == 0 else f" (allocated {allocated})"
    return f"{instructions:,}{mark}", instructions


print("| Task | Rattle | Rattle, raw | Rattle plain | Motoko wrapping | Motoko wrapping, raw | Motoko checked | Motoko checked, raw "
      "| Motoko allocated | Rattle / Motoko wrapping |")
print("|---|---|---|---|---|---|---|---|---|---|")
for task in EXPECTED:
    two = task != "empty"
    wrapping, checked = (task + "_wrapping", task + "_checked") if two else (task, None)
    r_opt, r = count(opt, "r", task, task)
    r_raw, _ = count(raw, "r", task, task)
    r_plain, _ = count(plain, "r", task, task)
    count(plain, "m", wrapping, task)
    if checked:
        count(plain, "m", checked, task)
    w_opt, w = count(opt, "m", wrapping, task)
    w_raw, _ = count(raw, "m", wrapping, task)
    c_opt, _ = count(opt, "m", checked, task) if checked else ("", None)
    c_raw, _ = count(raw, "m", checked, task) if checked else ("", None)
    allocated = sorted({t[(k, m)][2] for t in (raw, opt) for (k, m) in t if k == "m" and m in (wrapping, checked)})
    ratio = f"{r / w:.2f}" if r and w else "-"
    print(f"| `{task}` | {r_opt} | {r_raw} | {r_plain} | {w_opt} | {w_raw} | {c_opt} | {c_raw} | "
          f"{', '.join(str(a) for a in allocated)} | {ratio} |")
sys.exit(1 if bad else 0)
EOF

exit $failed
