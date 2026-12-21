#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Builds the Rattle and the Motoko SHA-256 canister, runs `wasm-opt -O3 --optimize-instructions` on both, plays
# sha256-cases.txt in PocketIC with the step-4 runner on the raw and on the optimised modules, checks every digest
# against Python's `hashlib`, and prints the table of README.md. Rattle's counts of record are the release build's:
# `mir_to_wasm canister`, then the same `wasm-opt`. The plain path's module (`canister-plain`) after `wasm-opt` gives
# the two `plain` columns. Run it from `rattle/`, as `run.sh`, with the same tools and `mops` on the `PATH` as well: it
# installs the package `sha2` 0.4.0 that mops.toml and mops.lock name into a scratch copy of this directory.

set -uo pipefail

# The flags of step 5's release build (`canisters/measure.sh`): `-O3`, then `optimize-instructions` once more, which
# folds the negated comparison that `-O3` can leave (see collatz in README.md), and the features that the Rattle
# module uses. The Motoko module gets the same flags, and names its own features in its `target_features` section.
WASM_OPT_FLAGS=(-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory)

for tool in moc mops wasm-opt wasm-tools cargo; do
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
bazel build --ui_event_filters=-info,-stdout,-stderr --noshow_progress //tools/wasm/bench:sha256_wasm \
  //tools/wasm/bench:sha256_plain_wasm || exit 1
cargo build --quiet --release --manifest-path tools/wasm/canisters/runner/Cargo.toml || exit 1

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/raw" "$scratch/opt" "$scratch/plain" "$scratch/plain-opt" "$scratch/motoko"
cp "$here/sha256.mo" "$here/mops.toml" "$here/mops.lock" "$scratch/motoko/"
cp "bazel-bin/$here/sha256_wasm.wasm" "$scratch/raw/rattle.wasm"
cp "bazel-bin/$here/sha256_plain_wasm.wasm" "$scratch/plain/rattle.wasm"
(
  cd "$scratch/motoko" && mops install > /dev/null && moc --release $(mops sources) sha256.mo -o ../raw/motoko.wasm
) || exit 1
failed=0
for name in rattle motoko; do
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
  "$CARGO_TARGET_DIR/release/runner" "$here/sha256-cases.txt" "$scratch/$kind" > "$scratch/$kind.txt" || failed=1
done

echo "$(moc --version | head -n 1); sha2 0.4.0; $(wasm-opt --version); $("$POCKET_IC_BIN" --version)"
echo "bytes: rattle $(stat -c %s "$scratch/raw/rattle.wasm") -> $(stat -c %s "$scratch/opt/rattle.wasm"), plain $(stat -c %s "$scratch/plain/rattle.wasm") -> $(stat -c %s "$scratch/plain-opt/rattle.wasm"), motoko $(stat -c %s "$scratch/raw/motoko.wasm") -> $(stat -c %s "$scratch/opt/motoko.wasm")"

python3 -I - "$scratch/raw.txt" "$scratch/opt.txt" "$scratch/plain-opt.txt" << 'PY' || failed=1
import hashlib
import sys

# Candid header of a reply (blob, nat64, nat64, nat64, nat64), and of an argument (blob).
REPLY = "4449444c016d7b050078787878"
ARGUMENT = "4449444c016d7b0100"
NAMES = {"": "empty", "abc": "abc", bytes(range(32)).hex(): "0..31", bytes(range(100, 155)).hex(): "100..154"}
bad = False


def numbers(raw):
    return [int.from_bytes(raw[8 * k:8 * k + 8], "little") for k in range(len(raw) // 8)]


def read(path):
    """By (canister, method, message name): the digest's check, cold, warm, end-of-message and allocated."""
    global bad
    found, statics = {}, []
    for line in open(path):
        words = line.split()
        if not words or words[0] != "ok":
            print("FAILED case: " + line.rstrip())
            bad = True
            continue
        if words[2] != "query":
            continue
        canister, method, argument, hexed = words[3], words[4], words[5], words[-1]
        if method in ("statics", "order"):
            statics.append((method, numbers(bytes.fromhex(hexed))[:2]))
            continue
        if canister == "m":
            message = bytes.fromhex(argument[len(ARGUMENT) + 2:])
            if not hexed.startswith(REPLY) or hexed[len(REPLY):len(REPLY) + 2] != "20":
                print("FAILED reply: " + line.rstrip())
                bad = True
                continue
            raw = bytes.fromhex(hexed[len(REPLY) + 2:])
        else:
            message = b"" if argument == "-" else bytes.fromhex(argument)
            raw = bytes.fromhex(hexed)
        digest, rest = raw[:32], numbers(raw[32:])
        if digest != hashlib.sha256(message).digest():
            print("FAILED digest: " + line.rstrip())
            bad = True
            continue
        name = NAMES.get(message.hex(), NAMES.get(message.decode("latin-1"), message.hex()))
        found[(canister, method, name)] = rest + ([0] if canister == "r" else [])
    return found, statics


(raw, raw_statics), (opt, opt_statics) = read(sys.argv[1]), read(sys.argv[2])
plain, plain_statics = read(sys.argv[3])


def cell(table, key, index):
    got = table.get(key)
    return f"{got[index]:,}" if got else "-"


print("| Message | Rattle cold | Rattle warm | Rattle loops, warm | Rattle plain warm | Rattle plain loops, warm | Motoko `fromBlob` | Motoko `Hasher` | Rattle message "
      "| Motoko message | Motoko allocated | Rattle warm / `fromBlob` |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|")
for kind, table in (("opt", opt), ("raw", raw)):
    for name in NAMES.values():
        r, m, h = table.get(("r", "sha256", name)), table.get(("m", "sha256", name)), table.get(("m", "hasher32", name))
        ratio = f"{r[1] / m[1]:.2f}" if r and m else "-"
        hasher = f"{h[1]:,}" if h else ""
        print(f"| {name}, {kind} | {cell(table, ('r', 'sha256', name), 0)} | {cell(table, ('r', 'sha256', name), 1)} "
              f"| {cell(table, ('r', 'sha256_loops', name), 1)} | {cell(plain if kind == 'opt' else {}, ('r', 'sha256', name), 1)} "
              f"| {cell(plain if kind == 'opt' else {}, ('r', 'sha256_loops', name), 1)} | {cell(table, ('m', 'sha256', name), 1)} | {hasher} | {cell(table, ('r', 'sha256', name), 2)} "
              f"| {cell(table, ('m', 'sha256', name), 2)} | {cell(table, ('m', 'sha256', name), 3)} | {ratio} |")
print()
print(f"statics (K[5], K[6]) twice, then order (64 KiB array, K[5]): raw {raw_statics}, opt {opt_statics}, plain opt {plain_statics}")
sys.exit(1 if bad else 0)
PY

exit $failed
