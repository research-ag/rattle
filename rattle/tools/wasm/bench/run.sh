#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Builds the Rattle, Rust and Motoko canisters of the benchmark, runs `wasm-opt -O3 --optimize-instructions` on all,
# plays cases.txt in PocketIC with the step-4 runner on the raw and on the optimised modules, checks every checksum,
# and prints the tables of README.md: instructions, then module sizes. Rattle's count of record is the release build:
# `mir_to_wasm canister`, then the same `wasm-opt`. The plain path's module (`canister-plain`) after `wasm-opt` is
# measured too, as a comparison column. Rust is built from `rust/` for wasm32-unknown-unknown with the toolchain that
# `rust/rust-toolchain.toml` pins, twice (profiles `release` and `checked`), and for wasm64-unknown-unknown with the
# nightly `RUST_NIGHTLY` (default below) and `-Zbuild-std`. Motoko's sorts are in `sort.mo`, which uses the package
# `core` that mops.toml and mops.lock pin. Run it from `rattle/`, outside Bazel's sandbox, with `POCKET_IC_BIN`
# naming the PocketIC server and with `moc`, `mops`, `wasm-opt`, `wasm-tools`, `rustup` and Cargo on the `PATH`.
# Cargo's output goes to `CARGO_TARGET_DIR`, outside the repository: `~/.cache/rattle-wasm-runner` if it isn't set.

set -uo pipefail

# The flags of step 5's release build (`canisters/measure.sh`): `-O3`, then `optimize-instructions` once more, which
# folds the negated comparison that `-O3` can leave (see collatz in README.md), and the features that the Rattle
# module uses. The Motoko module gets the same flags, and names its own features in its `target_features` section.
WASM_OPT_FLAGS=(-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory)

for tool in moc mops wasm-opt wasm-tools rustup cargo; do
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
RUST_NIGHTLY=${RUST_NIGHTLY:-nightly-2026-08-15}
(
  cd "$here/rust" \
    && cargo build --quiet --profile release --target wasm32-unknown-unknown -p bench \
    && cargo build --quiet --profile checked --target wasm32-unknown-unknown -p bench \
    && cargo "+$RUST_NIGHTLY" build --quiet --profile release --target wasm64-unknown-unknown \
      -Zbuild-std=core,panic_abort -p bench
) || exit 1
rust="$CARGO_TARGET_DIR/wasm32-unknown-unknown"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/raw" "$scratch/opt" "$scratch/plain" "$scratch/plain-opt" "$scratch/motoko"
cp "bazel-bin/$here/bench_wasm.wasm" "$scratch/raw/rattle.wasm"
cp "bazel-bin/$here/bench_plain_wasm.wasm" "$scratch/plain/rattle.wasm"
cp "$rust/release/bench.wasm" "$scratch/raw/rust.wasm"
cp "$rust/checked/bench.wasm" "$scratch/raw/rust_checked.wasm"
cp "$CARGO_TARGET_DIR/wasm64-unknown-unknown/release/bench.wasm" "$scratch/raw/rust64.wasm"
moc --release "$here/bench.mo" -o "$scratch/raw/motoko.wasm" || exit 1
cp "$here/sort.mo" "$here/mops.toml" "$here/mops.lock" "$scratch/motoko/"
(
  cd "$scratch/motoko" && mops install > /dev/null && moc --release $(mops sources) sort.mo -o ../raw/motoko_sort.wasm
) || exit 1
failed=0
modules=(rattle rust rust_checked rust64 motoko motoko_sort)
for name in "${modules[@]}"; do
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
for name in "${modules[@]:1}"; do
  cp "$scratch/opt/$name.wasm" "$scratch/plain-opt/$name.wasm"
done

for kind in raw opt plain-opt; do
  "$CARGO_TARGET_DIR/release/runner" "$here/cases.txt" "$scratch/$kind" > "$scratch/$kind.txt" || failed=1
done

# Each module, raw and after `wasm-opt`, and the modules without some sort exports, for the sizes of the sorts:
# `wasm-opt` drops the code that only the dropped exports reached.
cp "$scratch/plain/rattle.wasm" "$scratch/raw/rattle_plain.wasm"
cp "$scratch/plain-opt/rattle.wasm" "$scratch/opt/rattle_plain.wasm"
mkdir "$scratch/sorts"
python3 -I tools/wasm/bench/sizes.py strip "$scratch" "${WASM_OPT_FLAGS[*]}" || failed=1

echo "$(moc --version | head -n 1); core 2.7.1; $(rustc --version); $(rustc "+$RUST_NIGHTLY" --version); $(wasm-opt --version); $("$POCKET_IC_BIN" --version)"

python3 -I - "$scratch/raw.txt" "$scratch/opt.txt" "$scratch/plain-opt.txt" << 'EOF' || failed=1
import sys

# The checksum of each task.
EXPECTED = {
    "empty": 0, "mix": 17140587634891161152, "gcd": 336784, "primes": 2262, "collatz": 849666, "fib": 46368,
    "xorshift": 7290476056423008982,
}


def sorted_checksum(values):
    """`sum * 31 + x` over the values sorted, wrapping."""
    total = 0
    for x in sorted(values):
        total = (total * 31 + x) % 2**64
    return total


def xorshift(count):
    x, out = 88172645463325252, []
    for _ in range(count):
        x ^= (x << 13) % 2**64
        x ^= x >> 7
        x ^= (x << 17) % 2**64
        out.append(x)
    return out


SORTS = {
    "sort_none": sorted_checksum(range(1000)),
    "sort_insertion": sorted_checksum(xorshift(1000)),
    "sort_insertion_indexed": sorted_checksum(xorshift(1000)),
    "sort_unstable": sorted_checksum(xorshift(1000)),
    "sort_unstable_rising": sorted_checksum(range(1000)),
}
CHECKSUMS = dict(EXPECTED, **SORTS, sort_insertion_generic=SORTS["sort_insertion"])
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
        if words[3] in "ms":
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
    if checksum != CHECKSUMS[task]:
        print(f"FAILED checksum: {canister} {method}: {checksum} instead of {CHECKSUMS[task]}")
        bad = True
        return "wrong", None
    mark = "" if allocated == 0 or canister == "s" else f" (allocated {allocated})"
    return f"{instructions:,}{mark}", instructions


def ratio(a, b):
    return f"{a / b:.2f}" if a and b else "-"


print("| Task | Rattle | Rattle, raw | Rattle plain | Rust | Rust, raw | Rust checked | Rust wasm64 | Motoko wrapping "
      "| Motoko wrapping, raw | Motoko checked | Motoko checked, raw | Motoko allocated | Rattle / Rust "
      "| Rattle / Motoko wrapping |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for task in EXPECTED:
    two = task != "empty"
    wrapping, checked = (task + "_wrapping", task + "_checked") if two else (task, None)
    r_opt, r = count(opt, "r", task, task)
    r_raw, _ = count(raw, "r", task, task)
    r_plain, _ = count(plain, "r", task, task)
    u_opt, u = count(opt, "u", task, task)
    u_raw, _ = count(raw, "u", task, task)
    c_rust, _ = count(opt, "c", task, task)
    count(raw, "c", task, task)
    w_opt, _ = count(opt, "w", task, task)
    count(raw, "w", task, task)
    count(plain, "m", wrapping, task)
    if checked:
        count(plain, "m", checked, task)
    w_mo, w = count(opt, "m", wrapping, task)
    w_raw, _ = count(raw, "m", wrapping, task)
    c_opt, _ = count(opt, "m", checked, task) if checked else ("", None)
    c_raw, _ = count(raw, "m", checked, task) if checked else ("", None)
    allocated = sorted({t[(k, m)][2] for t in (raw, opt) for (k, m) in t if k == "m" and m in (wrapping, checked)})
    print(f"| `{task}` | {r_opt} | {r_raw} | {r_plain} | {u_opt} | {u_raw} | {c_rust} | {w_opt} | {w_mo} | {w_raw} "
          f"| {c_opt} | {c_raw} | {', '.join(str(a) for a in allocated)} | {ratio(r, u)} | {ratio(r, w)} |")

print()
print("| Sort, 1,000 numbers | Rattle | Rattle, raw | Rattle plain | Rust | Rust, raw | Rust checked | Rust wasm64 "
      "| Motoko | Motoko, raw | Motoko allocated | Rattle / Rust | Rattle / Motoko |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for task, title in (("sort_none", "no sort"), ("sort_insertion", "insertion, random"),
                    ("sort_insertion_indexed", "insertion without `swap`, random"),
                    ("sort_insertion_generic", "insertion, Motoko generic"), ("sort_unstable", "library, random"),
                    ("sort_unstable_rising", "library, rising")):
    r_opt, r = count(opt, "r", task, task)
    r_raw, _ = count(raw, "r", task, task)
    r_plain, _ = count(plain, "r", task, task)
    u_opt, u = count(opt, "u", task, task)
    u_raw, _ = count(raw, "u", task, task)
    c_rust, _ = count(opt, "c", task, task)
    w_opt, _ = count(opt, "w", task, task)
    m_opt, m = count(opt, "s", task, task)
    m_raw, _ = count(raw, "s", task, task)
    allocated = sorted({t[("s", task)][2] for t in (raw, opt) if ("s", task) in t})
    print(f"| {title} | {r_opt} | {r_raw} | {r_plain} | {u_opt} | {u_raw} | {c_rust} | {w_opt} | {m_opt} | {m_raw} "
          f"| {', '.join(f'{a:,}' for a in allocated)} | {ratio(r, u)} | {ratio(r, m)} |")
sys.exit(1 if bad else 0)
EOF

python3 -I tools/wasm/bench/sizes.py table "$scratch" || failed=1

exit $failed
