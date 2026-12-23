#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# The heap benchmark of README.md. Builds the Rattle canister on `heap::Heap` and on `bump` (the release build:
# `mir_to_wasm canister`, then `wasm-opt`), the Rust canister `vec.rs` on `std` and dlmalloc (from `rust/`, with the
# toolchain that `rust/rust-toolchain.toml` pins, then the same `wasm-opt`) and the two Motoko canisters with `core`'s
# `List`, of `Nat` and of `Nat64` (`moc --release`, then the same `wasm-opt`), plays two rounds of `grow` 100,000 and
# `shrink` on each in PocketIC, checks every reply, and prints the table of README.md. Then the sorts of 100,000
# numbers in each language (`sort.rt`, `sort.rs`, `sort.mo`), with their checksums checked, and the size of every
# module. Run it from `rattle/`, with `POCKET_IC_BIN` naming the PocketIC 15.0.0 server and `moc`, `mops`, `wasm-opt`,
# `wasm-tools`, `rustup` and Cargo on the `PATH`. `mops` installs `core` 2.7.1, as mops.toml and mops.lock name it,
# into a scratch copy of this directory.

set -uo pipefail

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

# The flags of the release build (`canisters/measure.sh`), for every module.
WASM_OPT_FLAGS=(-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory)
here=tools/wasm/heapbench
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$HOME/.cache/rattle-wasm-runner}
bazel build --ui_event_filters=-info,-stdout,-stderr --noshow_progress //tools/wasm/heapbench:all || exit 1
cargo build --quiet --release --manifest-path tools/wasm/canisters/runner/Cargo.toml || exit 1
(cd "$here/rust" && cargo build --quiet --release --target wasm32-unknown-unknown) || exit 1
rust="$CARGO_TARGET_DIR/wasm32-unknown-unknown/release"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/raw" "$scratch/opt" "$scratch/motoko"
cp "bazel-bin/$here/vec_wasm.wasm" "$scratch/raw/heap.wasm"
cp "bazel-bin/$here/vec_bump_wasm.wasm" "$scratch/raw/bump.wasm"
cp "bazel-bin/$here/sort_wasm.wasm" "$scratch/raw/rattle_sort.wasm"
cp "$rust/heap_vec.wasm" "$scratch/raw/rust.wasm"
cp "$rust/heap_sort.wasm" "$scratch/raw/rust_sort.wasm"
cp "$here/list.mo" "$here/list64.mo" "$here/sort.mo" "$here/mops.toml" "$here/mops.lock" "$scratch/motoko/"
(
  cd "$scratch/motoko" && mops install > /dev/null && moc --release $(mops sources) list.mo -o ../raw/motoko.wasm \
    && moc --release $(mops sources) list64.mo -o ../raw/motoko64.wasm \
    && moc --release $(mops sources) sort.mo -o ../raw/motoko_sort.wasm
) || exit 1
failed=0
for name in heap bump rust motoko motoko64 rattle_sort rust_sort motoko_sort; do
  chmod u+w "$scratch/raw/$name.wasm"
  wasm-opt "${WASM_OPT_FLAGS[@]}" "$scratch/raw/$name.wasm" -o "$scratch/opt/$name.wasm" || exit 1
  wasm-tools validate "$scratch/opt/$name.wasm" || failed=1
done
cp "$scratch/raw/motoko.wasm" "$scratch/opt/motoko_raw.wasm"
cp "$scratch/raw/motoko64.wasm" "$scratch/opt/motoko64_raw.wasm"

# 100,000 as 8 bytes for Rattle, as a Candid `nat` for `list.mo` and as a Candid `nat64` for `list64.mo`; Motoko's
# `shrink` takes the empty Candid argument.
N=a086010000000000
N_CANDID=4449444c00017da08d06
N_CANDID64=4449444c000178a086010000000000
{
  for id in heap bump rust motoko motoko_raw motoko64 motoko64_raw; do
    if [ "${id#motoko}" = "$id" ]; then
      grow=$N shrink=- install=-
    else
      grow=$N_CANDID shrink=4449444c0000 install=4449444c0000
    fi
    if [ "${id#motoko64}" != "$id" ]; then grow=$N_CANDID64; fi
    echo "install $id $id $install"
    echo "memory $id max 4000000000"
    for round in 1 2; do
      echo "update $id grow $grow reply *"
      echo "memory $id max 4000000000"
      echo "update $id shrink $shrink reply *"
      echo "memory $id max 4000000000"
    done
  done
} > "$scratch/cases.txt"
"$CARGO_TARGET_DIR/release/runner" "$scratch/cases.txt" "$scratch/opt" > "$scratch/out.txt" || failed=1

echo "$(moc --version | head -n 1); core 2.7.1; $(cd "$here/rust" && rustc --version); $(wasm-opt --version); $("$POCKET_IC_BIN" --version)"
python3 -I - "$scratch/cases.txt" "$scratch/out.txt" << 'PY' || failed=1
import sys

cases = [line.split() for line in open(sys.argv[1])]
got = {}
bad = False
for line in open(sys.argv[2]):
    words = line.split()
    if len(words) < 2 or not words[1].rstrip(":").isdigit():
        continue
    number = int(words[1].rstrip(":"))
    if words[0] != "ok":
        print(f"FAILED: {line.strip()}")
        bad = True
        continue
    if words[-2] == "got":
        got[number] = words[-1]

N = 100_000
checksum = 0
for x in reversed(range(N)):
    checksum = (checksum * 31 + x) % 2**64
LABELS = {"heap": "Rattle `Vec`, `heap::Heap`", "bump": "Rattle `Vec`, `bump`", "rust": "Rust `Vec`, dlmalloc",
          "motoko": "Motoko `List<Nat>`", "motoko_raw": "Motoko `List<Nat>`, without wasm-opt",
          "motoko64": "Motoko `List<Nat64>`, wrapping",
          "motoko64_raw": "Motoko `List<Nat64>`, wrapping, without wasm-opt"}
rows = {}
for number, case in enumerate(cases, 1):
    if case[0] == "install":
        sizes, counts = [], []
        rows[case[1]] = (sizes, counts)
        continue
    if case[0] == "memory":
        sizes.append(int(got.get(number, "0")))
        continue
    raw = bytes.fromhex(got.get(number, ""))
    motoko = case[1].startswith("motoko")
    values = [int.from_bytes(raw[i:i + 8], "little") for i in range(len(raw) - (24 if motoko else 32), len(raw), 8)]
    if case[2] == "grow":
        if values[0] != N:
            print(f"FAILED {case[1]} grow: size {values[0]}")
            bad = True
        counts.append(("grow", values[1], values[2]))
    else:
        if values[0] != checksum:
            print(f"FAILED {case[1]} shrink: checksum {values[0]} instead of {checksum}")
            bad = True
        counts.append(("shrink", values[1], values[2], None if motoko else values[3]))

show = lambda n: f"{n:,}"
print()
print("| Canister | Grow 1 | Shrink 1 | Grow 2 | Shrink 2 | Memory: install | after grow 1 | after shrink 1 | after grow 2 | after shrink 2 |")
print("|---|---|---|---|---|---|---|---|---|---|")
for id, (sizes, counts) in rows.items():
    cells = []
    for c in counts:
        if c[0] == "grow" or c[1] is None:
            cells.append(show(c[1]))
        elif id.startswith("motoko"):
            cells.append(show(c[1]))
        else:
            cells.append(f"{show(c[1])} + {show(c[2])}")
    print(f"| {LABELS[id]} | " + " | ".join(cells) + " | " + " | ".join(show(s) for s in sizes) + " |")
print()
print("Rattle's shrink is the pops + `shrink_to_fit`. Bytes allocated by Motoko, grow and shrink, two rounds: `Nat` "
      + ", ".join(show(c[2]) for c in rows["motoko"][1]) + "; `Nat64` "
      + ", ".join(show(c[2]) for c in rows["motoko64"][1]) + ". Rattle's capacity after grow and after shrink: "
      + ", ".join(f"{id} " + " / ".join(show(c[2] if c[0] == 'grow' else c[3]) for c in rows[id][1]) for id in ("heap", "bump", "rust")) + ".")
sys.exit(1 if bad else 0)
PY
# The sorts of 100,000 numbers: Rattle and Rust take no argument and reply with three 8-byte numbers, Motoko with
# three Candid `nat64`.
{
  echo "install rs rattle_sort -"
  for method in sort_none sort_unstable sort_unstable_rising sort_stable sort_stable_rising; do
    echo "query rs $method - reply *"
  done
  echo "install us rust_sort -"
  for method in sort_none sort_unstable sort_unstable_rising sort_stable sort_stable_rising; do
    echo "query us $method - reply *"
  done
  echo "install ms motoko_sort 4449444c0000"
  for method in sort_none sort_stable sort_stable_rising; do
    echo "query ms $method 4449444c0000 reply *"
  done
} > "$scratch/sorts.txt"
"$CARGO_TARGET_DIR/release/runner" "$scratch/sorts.txt" "$scratch/opt" > "$scratch/sorts-out.txt" || failed=1

python3 -I - "$scratch/sorts-out.txt" "$scratch" << 'PY' || failed=1
import sys

N = 100_000


def xorshift():
    x, out = 88172645463325252, []
    for _ in range(N):
        x ^= (x << 13) % 2**64
        x ^= x >> 7
        x ^= (x << 17) % 2**64
        out.append(x)
    return out


def checksum(values):
    total = 0
    for x in sorted(values):
        total = (total * 31 + x) % 2**64
    return total


random, rising = checksum(xorshift()), checksum(range(N))
EXPECTED = {"sort_none": rising, "sort_unstable": random, "sort_unstable_rising": rising, "sort_stable": random,
            "sort_stable_rising": rising}
bad = False
found = {}
for line in open(sys.argv[1]):
    words = line.split()
    if not words or words[0] != "ok":
        print("FAILED case: " + line.rstrip())
        bad = True
        continue
    if words[2] != "query":
        continue
    hexed = words[-1]
    if words[3] == "ms":
        hexed = hexed[len("4449444c0003787878"):]
    numbers = [int.from_bytes(bytes.fromhex(hexed)[8 * k:8 * k + 8], "little") for k in range(3)]
    if numbers[0] != EXPECTED[words[4]]:
        print(f"FAILED checksum: {words[3]} {words[4]}: {numbers[0]} instead of {EXPECTED[words[4]]}")
        bad = True
        continue
    found[(words[3], words[4])] = numbers


def cell(key):
    return f"{found[key][1]:,}" if key in found else "-"


def ratio(a, b):
    return f"{found[a][1] / found[b][1]:.2f}" if a in found and b in found else "-"


print()
print("| Sort, 100,000 numbers | Rattle | Rust | Motoko | Motoko allocated | Rattle / Rust | Rattle / Motoko |")
print("|---|---|---|---|---|---|---|")
for method, title, motoko in (("sort_none", "no sort", "sort_none"),
                              ("sort_unstable", "`sort_unstable`, random", "sort_stable"),
                              ("sort_unstable_rising", "`sort_unstable`, rising", "sort_stable_rising"),
                              ("sort_stable", "stable `sort`, random", "sort_stable"),
                              ("sort_stable_rising", "stable `sort`, rising", "sort_stable_rising")):
    allocated = f"{found[('ms', motoko)][2]:,}" if ("ms", motoko) in found else "-"
    print(f"| {title} | {cell(('rs', method))} | {cell(('us', method))} | {cell(('ms', motoko))} | {allocated} "
          f"| {ratio(('rs', method), ('us', method))} | {ratio(('rs', method), ('ms', motoko))} |")
print()
print("Motoko's column is `VarArray.sortInPlace`, a stable merge sort, in both pairs of rows.")


def sections(data):
    at, found = 8, []
    while at < len(data):
        kind, size, shift, at = data[at], 0, 0, at + 1
        while True:
            byte = data[at]
            at += 1
            size |= (byte & 0x7F) << shift
            shift += 7
            if byte < 0x80:
                break
        found.append((kind, size))
        at += size
    return found


def measure(path):
    data = open(path, "rb").read()
    parts = sections(data)
    return len(data), sum(size for kind, size in parts if kind == 10), sum(size for kind, size in parts if kind == 11)


scratch = sys.argv[2]
print()
print("| Module | Bytes | Code | Data | Bytes, raw | Code, raw | Data, raw | Rattle / it, bytes | Rattle / it, code |")
print("|---|---|---|---|---|---|---|---|---|")
for names in ((("heap", "Rattle `Vec`, `heap::Heap`"), ("bump", "Rattle `Vec`, `bump`"), ("rust", "Rust `Vec`, dlmalloc"),
               ("motoko", "Motoko `List<Nat>`"), ("motoko64", "Motoko `List<Nat64>`")),
              (("rattle_sort", "Rattle sorts"), ("rust_sort", "Rust sorts"), ("motoko_sort", "Motoko sorts"))):
    rattle = measure(f"{scratch}/opt/{names[0][0]}.wasm")
    for name, title in names:
        opt, raw = measure(f"{scratch}/opt/{name}.wasm"), measure(f"{scratch}/raw/{name}.wasm")
        print(f"| {title} | {opt[0]:,} | {opt[1]:,} | {opt[2]:,} | {raw[0]:,} | {raw[1]:,} | {raw[2]:,} "
              f"| {rattle[0] / opt[0]:.2f} | {rattle[1] / opt[1]:.2f} |")
sys.exit(1 if bad else 0)
PY

exit $failed
