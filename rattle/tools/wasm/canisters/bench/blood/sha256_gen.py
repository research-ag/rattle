# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

"""sha256_gen.py SHA256_RT: prints `sha256/unrolled.blood`: `sha256_unrolled` in Blood, statement for statement from
the Rattle function that `../sha256_gen.py` wrote into `sha256.rt` (the lines between its BEGIN and END marks). Only
the spelling changes: `x as u8` is `x.to_u8()`, `!x` is `~x`, a method chain is one line, and no statement ends
with `;`.

    python3 sha256_gen.py ../sha256.rt > sha256/unrolled.blood
"""

import re
import sys

HEAD = """\
// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

// Written by ../sha256_gen.py from ../../sha256.rt; edit that instead.
namespace icsha
"""

# The lines whose types Blood wants written.
FIRST = {
    "fn sha256_unrolled(message: &[u8]) -> [u8; 32] {": "priv fn sha256_unrolled(message: [u8]) -> [u8; 32] {",
    "    let mut block = [0u8; 64];": "    let block: [u8; 64] = [0; 64]",
    "    let n = message.len();": "    let n: u64 = message.len()",
    "    let mut i = 0;": "    let i: u64 = 0",
}


def blood(statement):
    s = statement.rstrip(";")
    s = re.sub(r"\((block\[\d+\]) as u32\)", r"\1.to_u32()", s)
    s = re.sub(r"\(([a-z0-9]+ >> \d+)\) as u8", r"(\1).to_u8()", s)
    s = re.sub(r"\b([a-z0-9]+) as u8", r"\1.to_u8()", s)
    return s.replace("!", "~")


def main():
    lines = open(sys.argv[1]).read().split("\n")
    start = next(i for i, line in enumerate(lines) if line.startswith("// BEGIN"))
    end = next(i for i, line in enumerate(lines) if line.startswith("// END"))
    out = []
    for line in lines[start + 1:end]:
        if line.strip().startswith("."):
            out[-1] += line.strip()
        else:
            out.append(line)
    print(HEAD)
    for line in out:
        print(FIRST[line] if line in FIRST else blood(line))


main()
