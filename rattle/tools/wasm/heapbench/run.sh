#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# The heap benchmark of README.md. Builds the Rattle canister on `heap::Heap` and on `bump` (the release build:
# `mir_to_wasm canister`, then `wasm-opt`) and the two Motoko canisters with `core`'s `List`, of `Nat` and of `Nat64`
# (`moc --release`, then the same `wasm-opt`), plays two rounds of `grow` 100,000 and `shrink` on each in PocketIC,
# checks every reply, and prints the table of README.md. Run it from `rattle/`, with `POCKET_IC_BIN` naming the PocketIC
# 15.0.0 server and `moc`, `mops`, `wasm-opt`, `wasm-tools` and Cargo on the `PATH`. `mops` installs `core` 2.7.1, as
# mops.toml and mops.lock name it, into a scratch copy of this directory.

set -uo pipefail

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

# The flags of the release build (`canisters/measure.sh`), for every module.
WASM_OPT_FLAGS=(-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory)
here=tools/wasm/heapbench
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$HOME/.cache/rattle-wasm-runner}
bazel build --ui_event_filters=-info,-stdout,-stderr --noshow_progress //tools/wasm/heapbench:all || exit 1
cargo build --quiet --release --manifest-path tools/wasm/canisters/runner/Cargo.toml || exit 1

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/raw" "$scratch/opt" "$scratch/motoko"
cp "bazel-bin/$here/vec_wasm.wasm" "$scratch/raw/heap.wasm"
cp "bazel-bin/$here/vec_bump_wasm.wasm" "$scratch/raw/bump.wasm"
cp "$here/list.mo" "$here/list64.mo" "$here/mops.toml" "$here/mops.lock" "$scratch/motoko/"
(
  cd "$scratch/motoko" && mops install > /dev/null && moc --release $(mops sources) list.mo -o ../raw/motoko.wasm \
    && moc --release $(mops sources) list64.mo -o ../raw/motoko64.wasm
) || exit 1
failed=0
for name in heap bump motoko motoko64; do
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
  for id in heap bump motoko motoko_raw motoko64 motoko64_raw; do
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

echo "$(moc --version | head -n 1); core 2.7.1; $(wasm-opt --version); $("$POCKET_IC_BIN" --version)"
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
LABELS = {"heap": "Rattle `Vec`, `heap::Heap`", "bump": "Rattle `Vec`, `bump`",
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
      + ", ".join(f"{id} " + " / ".join(show(c[2] if c[0] == 'grow' else c[3]) for c in rows[id][1]) for id in ("heap", "bump")) + ".")
sys.exit(1 if bad else 0)
PY
exit $failed
