# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

"""tables.py DIRECTORY: the tables of README.md, from what `play.sh` left in DIRECTORY.

`bench-played.txt` and `sha256-played.txt` are the runner's lines, and `bench/` and `sha256/` hold the modules. A
module's file name is its column. Every checksum is compared with the value that `bench/run.sh` expects, and every
digest with `hashlib`'s: a kernel with a wrong one is printed as `wrong` and not counted. Exits with 1 if a case
failed or a checksum is wrong.
"""

import hashlib
import os
import sys

# A module's file name, and its column's title.
COLUMNS = [
    ("ours", "Ours"),
    ("ours_raw", "Ours, no `wasm-opt`"),
    ("theirs_raw", "Theirs as written"),
    ("theirs", "Theirs after `wasm-opt`"),
    ("theirs_on_raw", "Theirs, options on, as written"),
    ("theirs_on", "Theirs, options on, after `wasm-opt`"),
    ("theirs_checked_raw", "Theirs with run-time checks, as written"),
    ("theirs_checked", "Theirs with run-time checks, after `wasm-opt`"),
]
# Each is divided by `ours`.
RATIOS = [
    ("theirs", "Theirs after `wasm-opt` / ours"),
    ("theirs_on", "Theirs, options on, after `wasm-opt` / ours"),
]

# The checksum of each task, as in `bench/run.sh`.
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


CHECKSUMS = dict(
    EXPECTED,
    sort_none=sorted_checksum(range(1000)),
    sort_insertion=sorted_checksum(xorshift(1000)),
    sort_insertion_indexed=sorted_checksum(xorshift(1000)),
    sort_unstable=sorted_checksum(xorshift(1000)),
    sort_unstable_rising=sorted_checksum(range(1000)),
)
MESSAGES = {"": "empty", b"abc".hex(): "abc", bytes(range(32)).hex(): "0..31", bytes(range(100, 155)).hex(): "100..154"}

bad = False


def lines(path):
    """The runner's lines as words; a failed one is printed as it is."""
    global bad
    if not os.path.exists(path):
        return
    for line in open(path):
        words = line.split()
        if not words:
            continue
        if words[0] != "ok":
            print("FAILED case: " + line.rstrip())
            bad = True
            continue
        yield words


def numbers(raw):
    return [int.from_bytes(raw[8 * k:8 * k + 8], "little") for k in range(len(raw) // 8)]


def read_bench(path):
    """By (module, kernel): the instruction count, or `None` for a wrong checksum."""
    global bad
    found = {}
    for words in lines(path):
        if words[2] != "query":
            continue
        module, kernel, raw = words[3], words[4], bytes.fromhex(words[-1])
        if len(raw) != 24:
            print(f"FAILED reply: {module} {kernel}: {words[-1]}")
            bad = True
            continue
        checksum, count, allocated = numbers(raw)
        if checksum != CHECKSUMS[kernel] or allocated != 0:
            print(f"FAILED checksum: {module} {kernel}: {checksum} instead of {CHECKSUMS[kernel]}, allocated {allocated}")
            bad = True
            found[(module, kernel)] = None
            continue
        found[(module, kernel)] = count
    return found


def read_sha256(path):
    """By (module, method, message): the counts of the first and of the second run, or `None` for a wrong digest."""
    global bad
    found = {}
    for words in lines(path):
        if words[2] != "query":
            continue
        module, method, argument, raw = words[3], words[4], words[5], bytes.fromhex(words[-1])
        message = b"" if argument == "-" else bytes.fromhex(argument)
        key = (module, method, MESSAGES[message.hex()])
        if len(raw) != 56 or raw[:32] != hashlib.sha256(message).digest():
            print(f"FAILED digest: {module} {method} {key[2]}: {words[-1]}")
            bad = True
            found[key] = None
            continue
        found[key] = numbers(raw[32:])[:2]
    return found


def sections(path):
    """A module's size, and the sizes of its code and data sections."""
    data = open(path, "rb").read()
    sizes, at = {}, 8
    while at < len(data):
        section = data[at]
        at += 1
        size = shift = 0
        while True:
            byte = data[at]
            at += 1
            size |= (byte & 0x7F) << shift
            shift += 7
            if byte < 0x80:
                break
        sizes[section] = sizes.get(section, 0) + size
        at += size
    return len(data), sizes.get(10, 0), sizes.get(11, 0)


def cell(count):
    return "wrong" if count is None else f"{count:,}"


def ratio(a, b):
    return f"{a / b:.2f}" if a and b else "-"


def table(title, rows, value, present):
    """One row for each of `rows`, a (key, text) pair; `value(module, key)` is a count, `None`, or missing (`...`)."""
    columns = [(name, text) for name, text in COLUMNS if name in present]
    ratios = [(name, text) for name, text in RATIOS if name in present and "ours" in present]
    print("| " + " | ".join([title] + [text for _, text in columns] + [text for _, text in ratios]) + " |")
    print("|" + "---|" * (1 + len(columns) + len(ratios)))
    for key, text in rows:
        cells = []
        for name, _ in columns:
            got = value(name, key)
            cells.append("-" if got is ... else cell(got))
        for name, _ in ratios:
            a, b = value(name, key), value("ours", key)
            cells.append("-" if a is ... or b is ... else ratio(a, b))
        print("| " + " | ".join([text] + cells) + " |")
    print()


def main(directory):
    bench = read_bench(f"{directory}/bench-played.txt")
    present = {module for module, _ in bench}
    if bench:
        kernels = [(kernel, f"`{kernel}`") for kernel in CHECKSUMS]
        table("Kernel", kernels, lambda module, kernel: bench.get((module, kernel), ...), present)

    sha256 = read_sha256(f"{directory}/sha256-played.txt")
    present = {module for module, _, _ in sha256}
    if sha256:
        rows = [((method, message), f"{title}, {message}")
                for method, title in (("sha256", "unrolled"), ("sha256_loops", "loops")) for message in MESSAGES.values()]

        def warm(module, key):
            got = sha256.get((module, key[0], key[1]), ...)
            return got if got is ... or got is None else got[1]

        table("SHA-256, second run", rows, warm, present)
        # Where the first run of a message isn't the second: by how much, for each method.
        more = {}
        for (module, method, _), got in sha256.items():
            if got and got[0] != got[1]:
                more.setdefault((method, got[0] - got[1]), set()).add(module)
        for (method, difference), modules in sorted(more.items()):
            print(f"`{method}`: the first run takes {difference:,} more than the second in {', '.join(sorted(modules))}")
        if more:
            print()

    for kind in ("bench", "sha256"):
        if not os.path.isdir(f"{directory}/{kind}"):
            continue
        print(f"| Module of `{kind}.rt` | Bytes | Code section | Data section |")
        print("|---|---|---|---|")
        for name, text in COLUMNS:
            path = f"{directory}/{kind}/{name}.wasm"
            if os.path.exists(path):
                size, code, data = sections(path)
                print(f"| {text} | {size:,} | {code:,} | {data:,} |")
        print()
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
