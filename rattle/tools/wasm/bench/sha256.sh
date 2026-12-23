#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Builds the Rattle, the Rust and the Motoko SHA-256 canister, runs `wasm-opt -O3 --optimize-instructions` on both, plays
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
# Rust: `sha256.rs` with the toolchain and the crates that rust/rust-toolchain.toml and rust/Cargo.lock pin.
(cd "$here/rust" && cargo build --quiet --profile release --target wasm32-unknown-unknown -p sha256) || exit 1

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/raw" "$scratch/opt" "$scratch/plain" "$scratch/plain-opt" "$scratch/motoko"
cp "$here/sha256.mo" "$here/mops.toml" "$here/mops.lock" "$scratch/motoko/"
cp "bazel-bin/$here/sha256_wasm.wasm" "$scratch/raw/rattle.wasm"
cp "bazel-bin/$here/sha256_plain_wasm.wasm" "$scratch/plain/rattle.wasm"
cp "$CARGO_TARGET_DIR/wasm32-unknown-unknown/release/sha256.wasm" "$scratch/raw/rust.wasm"
(
  cd "$scratch/motoko" && mops install > /dev/null && moc --release $(mops sources) sha256.mo -o ../raw/motoko.wasm
) || exit 1
failed=0
for name in rattle rust motoko; do
  wasm-opt "${WASM_OPT_FLAGS[@]}" "$scratch/raw/$name.wasm" -o "$scratch/opt/$name.wasm" || exit 1
  for kind in raw opt; do
    wasm-tools validate "$scratch/$kind/$name.wasm" || failed=1
  done
done
# The plain path: its Rattle module after `wasm-opt`, beside the same Motoko module.
wasm-opt "${WASM_OPT_FLAGS[@]}" "$scratch/plain/rattle.wasm" -o "$scratch/plain-opt/rattle.wasm" \
  || exit 1
wasm-tools validate "$scratch/plain-opt/rattle.wasm" || failed=1
cp "$scratch/opt/motoko.wasm" "$scratch/opt/rust.wasm" "$scratch/plain-opt/"

for kind in raw opt plain-opt; do
  "$CARGO_TARGET_DIR/release/runner" "$here/sha256-cases.txt" "$scratch/$kind" > "$scratch/$kind.txt" || failed=1
done

echo "$(moc --version | head -n 1); sha2 0.4.0; $(cd "$here/rust" && rustc --version); crate sha2 $(grep -A1 '^name = "sha2"' "$here/rust/Cargo.lock" | tail -n 1 | cut -d'"' -f2); $(wasm-opt --version); $("$POCKET_IC_BIN" --version)"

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
        found[(canister, method, name)] = rest + ([0] if canister in "ru" else [])
    return found, statics


(raw, raw_statics), (opt, opt_statics) = read(sys.argv[1]), read(sys.argv[2])
plain, plain_statics = read(sys.argv[3])


def cell(table, key, index):
    got = table.get(key)
    return f"{got[index]:,}" if got else "-"


print("| Message | Rattle cold | Rattle warm | Rattle loops, warm | Rattle plain warm | Rattle plain loops, warm "
      "| Rust warm | Rust loops, warm | Rust `sha2`, warm | Motoko `fromBlob` | Motoko `Hasher` | Rattle message "
      "| Motoko message | Motoko allocated | Rattle warm / Rust warm | Rattle warm / `fromBlob` |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for kind, table in (("opt", opt), ("raw", raw)):
    for name in NAMES.values():
        r, m, h = table.get(("r", "sha256", name)), table.get(("m", "sha256", name)), table.get(("m", "hasher32", name))
        u = table.get(("u", "sha256", name))
        ratio = f"{r[1] / m[1]:.2f}" if r and m else "-"
        rust_ratio = f"{r[1] / u[1]:.2f}" if r and u else "-"
        hasher = f"{h[1]:,}" if h else ""
        print(f"| {name}, {kind} | {cell(table, ('r', 'sha256', name), 0)} | {cell(table, ('r', 'sha256', name), 1)} "
              f"| {cell(table, ('r', 'sha256_loops', name), 1)} | {cell(plain if kind == 'opt' else {}, ('r', 'sha256', name), 1)} "
              f"| {cell(plain if kind == 'opt' else {}, ('r', 'sha256_loops', name), 1)} | {cell(table, ('u', 'sha256', name), 1)} "
              f"| {cell(table, ('u', 'sha256_loops', name), 1)} | {cell(table, ('u', 'sha256_crate', name), 1)} "
              f"| {cell(table, ('m', 'sha256', name), 1)} | {hasher} | {cell(table, ('r', 'sha256', name), 2)} "
              f"| {cell(table, ('m', 'sha256', name), 2)} | {cell(table, ('m', 'sha256', name), 3)} | {rust_ratio} | {ratio} |")
print()
print(f"statics (K[5], K[6]) twice, then order (64 KiB array, K[5]): raw {raw_statics}, opt {opt_statics}, plain opt {plain_statics}")
sys.exit(1 if bad else 0)
PY

# The modules' sizes, as run.sh gives them.
python3 -I - "$scratch" << 'PY' || failed=1
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, "tools/wasm/bench")
from sizes import measure

scratch = sys.argv[1]
print()
print("| Module | Bytes | Code | Data | Bytes, raw | Code, raw | Data, raw | Rattle / it, bytes | Rattle / it, code |")
print("|---|---|---|---|---|---|---|---|---|")
rattle = measure(f"{scratch}/opt/rattle.wasm")
for name, title, opt, raw in (("rattle", "Rattle", "opt", "raw"), ("rattle", "Rattle plain", "plain-opt", "plain"),
                              ("rust", "Rust", "opt", "raw"), ("motoko", "Motoko", "opt", "raw")):
    o, r = measure(f"{scratch}/{opt}/{name}.wasm"), measure(f"{scratch}/{raw}/{name}.wasm")
    print(f"| {title} | {o[0]:,} | {o[1]:,} | {o[2]:,} | {r[0]:,} | {r[1]:,} | {r[2]:,} | {rattle[0] / o[0]:.2f} "
          f"| {rattle[1] / o[1]:.2f} |")
PY

exit $failed
