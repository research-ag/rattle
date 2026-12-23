# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

"""The module sizes of `run.sh`.

`sizes.py strip SCRATCH FLAGS` writes, for each canister with sorts, its raw module with only the sort exports that a
row keeps, through `wasm-opt FLAGS`, into SCRATCH/sorts: `NAME-none.wasm` keeps `sort_none` alone, `NAME-TASK.wasm`
keeps `sort_none` and TASK. `wasm-opt` drops the code that only the other exports reached, so the difference of the two
sizes is what TASK alone adds. Every export that isn't a sort stays.

`sizes.py table SCRATCH` prints the two tables of sizes: each module, raw and after `wasm-opt`, whole and its code
and data sections; then the bytes of each sort.
"""

import subprocess
import sys

MODULES = (("rattle", "Rattle"), ("rattle_plain", "Rattle plain"), ("rust", "Rust"), ("rust_checked", "Rust checked"),
           ("rust64", "Rust wasm64"), ("motoko", "Motoko"), ("motoko_sort", "Motoko, sorts"))
SORTS = ("sort_none", "sort_insertion", "sort_insertion_generic", "sort_unstable", "sort_unstable_rising",
         "sort_insertion_indexed")
# The canisters with sorts, and the sorts each has.
WITH_SORTS = {"rattle": SORTS[:2] + SORTS[3:], "rust": SORTS[:2] + SORTS[3:], "motoko_sort": SORTS[:5]}


def leb(data, at):
    value, shift = 0, 0
    while True:
        byte = data[at]
        at += 1
        value |= (byte & 0x7F) << shift
        shift += 7
        if byte < 0x80:
            return value, at


def to_leb(value):
    out = bytearray()
    while True:
        byte = value & 0x7F
        value >>= 7
        if value:
            out.append(byte | 0x80)
        else:
            out.append(byte)
            return bytes(out)


def sections(data):
    """(id, start of the contents, end) of each section."""
    at, found = 8, []
    while at < len(data):
        kind = data[at]
        size, start = leb(data, at + 1)
        found.append((kind, start, start + size))
        at = start + size
    return found


def without_exports(data, dropped):
    """The module with the exports named in `dropped` removed."""
    out = bytearray(data[:8])
    for kind, start, end in sections(data):
        body = data[start:end]
        if kind == 7:
            count, at = leb(body, 0)
            kept = []
            for _ in range(count):
                first = at
                length, at = leb(body, at)
                name = body[at:at + length].decode()
                at += length + 1
                _, at = leb(body, at)
                if name not in dropped:
                    kept.append(body[first:at])
            body = to_leb(len(kept)) + b"".join(kept)
        out += bytes([kind]) + to_leb(len(body)) + body
    return bytes(out)


def measure(path):
    """The module's size, its code section's and its data section's (0 if it has none)."""
    data = open(path, "rb").read()
    code = sum(end - start for kind, start, end in sections(data) if kind == 10)
    data_section = sum(end - start for kind, start, end in sections(data) if kind == 11)
    return len(data), code, data_section


def strip(scratch, flags):
    for name, sorts in WITH_SORTS.items():
        data = open(f"{scratch}/raw/{name}.wasm", "rb").read()
        for keep in sorts:
            kept = {"sort_none", keep}
            dropped = {f"canister_query {s}" for s in sorts if s not in kept}
            if name == "rattle":
                dropped |= {f"canister_query_{s}" for s in sorts if s not in kept}
            stripped = f"{scratch}/sorts/{name}-{keep}-raw.wasm"
            open(stripped, "wb").write(without_exports(data, dropped))
            subprocess.run(["wasm-opt", *flags.split(), stripped, "-o", f"{scratch}/sorts/{name}-{keep}.wasm"],
                           check=True)


def table(scratch):
    sizes = {(kind, name): measure(f"{scratch}/{kind}/{name}.wasm") for kind in ("raw", "opt") for name, _ in MODULES}
    print()
    print("| Module | Bytes | Code | Data | Bytes, raw | Code, raw | Data, raw | Rattle / it, bytes | Rattle / it, code |")
    print("|---|---|---|---|---|---|---|---|---|")
    rattle = sizes[("opt", "rattle")]
    for name, title in MODULES:
        opt, raw = sizes[("opt", name)], sizes[("raw", name)]
        print(f"| {title} | {opt[0]:,} | {opt[1]:,} | {opt[2]:,} | {raw[0]:,} | {raw[1]:,} | {raw[2]:,} "
              f"| {rattle[0] / opt[0]:.2f} | {rattle[1] / opt[1]:.2f} |")
    print()
    print("| Sort | Rattle, bytes | Rattle, code | Rust, bytes | Rust, code | Motoko, bytes | Motoko, code |")
    print("|---|---|---|---|---|---|---|")
    for task in SORTS[1:]:
        cells = []
        for name in ("rattle", "rust", "motoko_sort"):
            if task not in WITH_SORTS[name]:
                cells += ["-", "-"]
                continue
            base = measure(f"{scratch}/sorts/{name}-sort_none.wasm")
            with_task = measure(f"{scratch}/sorts/{name}-{task}.wasm")
            cells += [f"{with_task[0] - base[0]:,}", f"{with_task[1] - base[1]:,}"]
        print(f"| `{task}` | " + " | ".join(cells) + " |")


if __name__ == "__main__":
    if sys.argv[1] == "strip":
        strip(sys.argv[2], sys.argv[3])
    else:
        table(sys.argv[2])
