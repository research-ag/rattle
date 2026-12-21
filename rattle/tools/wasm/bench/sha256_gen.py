#!/usr/bin/env python3
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

"""Writes `sha256_unrolled` into sha256.rt, between its two marker lines: SHA-256 of one block with the schedule and
the rounds written out, as the Motoko package sha2 writes its own. Run it from this directory after a change."""

import re

BEGIN = "// BEGIN: written by sha256_gen.py; edit that instead.\n"
END = "// END: written by sha256_gen.py.\n"
K = [
    0x428A2F98, 0x71374491, 0xB5C0FBCF, 0xE9B5DBA5, 0x3956C25B, 0x59F111F1, 0x923F82A4, 0xAB1C5ED5,
    0xD807AA98, 0x12835B01, 0x243185BE, 0x550C7DC3, 0x72BE5D74, 0x80DEB1FE, 0x9BDC06A7, 0xC19BF174,
    0xE49B69C1, 0xEFBE4786, 0x0FC19DC6, 0x240CA1CC, 0x2DE92C6F, 0x4A7484AA, 0x5CB0A9DC, 0x76F988DA,
    0x983E5152, 0xA831C66D, 0xB00327C8, 0xBF597FC7, 0xC6E00BF3, 0xD5A79147, 0x06CA6351, 0x14292967,
    0x27B70A85, 0x2E1B2138, 0x4D2C6DFC, 0x53380D13, 0x650A7354, 0x766A0ABB, 0x81C2C92E, 0x92722C85,
    0xA2BFE8A1, 0xA81A664B, 0xC24B8B70, 0xC76C51A3, 0xD192E819, 0xD6990624, 0xF40E3585, 0x106AA070,
    0x19A4C116, 0x1E376C08, 0x2748774C, 0x34B0BCB5, 0x391C0CB3, 0x4ED8AA4A, 0x5B9CCA4F, 0x682E6FF3,
    0x748F82EE, 0x78A5636F, 0x84C87814, 0x8CC70208, 0x90BEFFFA, 0xA4506CEB, 0xBEF9A3F7, 0xC67178F2,
]
IV = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]


def hexed(n):
    return f"0x{n:08x}"


def generate():
    out = [
        "/// SHA-256 of a message of up to 55 bytes, written out: the 64 words of the schedule and the eight working",
        "/// variables are locals, the constants are inline, and the digest is stored from the locals.",
        "fn sha256_unrolled(message: &[u8]) -> [u8; 32] {",
        "    let mut block = [0u8; 64];",
        "    let n = message.len();",
        "    let mut i = 0;",
        "    while i < n {",
        "        block[i] = message[i];",
        "        i += 1;",
        "    }",
        "    block[n] = 0x80;",
        "    // The length in bits is at most 440, so it takes the last two bytes.",
        "    let bits = n * 8;",
        "    block[62] = (bits >> 8) as u8;",
        "    block[63] = bits as u8;",
    ]
    for t in range(16):
        out.append(
            f"    let w{t} = ((block[{4 * t}] as u32) << 24) | ((block[{4 * t + 1}] as u32) << 16)"
            f" | ((block[{4 * t + 2}] as u32) << 8) | (block[{4 * t + 3}] as u32);"
        )
    for t in range(16, 64):
        a, b, c, d = t - 16, t - 15, t - 7, t - 2
        out.append(
            f"    let w{t} = w{a}\n"
            f"        .wrapping_add(w{b}.rotate_right(7) ^ w{b}.rotate_right(18) ^ (w{b} >> 3))\n"
            f"        .wrapping_add(w{c})\n"
            f"        .wrapping_add(w{d}.rotate_right(17) ^ w{d}.rotate_right(19) ^ (w{d} >> 10));"
        )
    regs = "abcdefgh"
    for r, v in zip(regs, IV):
        out.append(f"    let {r}0: u32 = {hexed(v)};")
    cur = {r: f"{r}0" for r in regs}
    for t in range(64):
        a, b, c, d, e, f, g, h = (cur[r] for r in regs)
        out.append(
            f"    let t{t} = {h}\n"
            f"        .wrapping_add({e}.rotate_right(6) ^ {e}.rotate_right(11) ^ {e}.rotate_right(25))\n"
            f"        .wrapping_add(({e} & {f}) ^ (!{e} & {g}))\n"
            f"        .wrapping_add({hexed(K[t])})\n"
            f"        .wrapping_add(w{t});"
        )
        out.append(
            f"    let u{t} = ({a}.rotate_right(2) ^ {a}.rotate_right(13) ^ {a}.rotate_right(22))\n"
            f"        .wrapping_add(({a} & {b}) ^ ({a} & {c}) ^ ({b} & {c}));"
        )
        out.append(f"    let e{t + 1} = {d}.wrapping_add(t{t});")
        out.append(f"    let a{t + 1} = t{t}.wrapping_add(u{t});")
        cur = {"a": f"a{t + 1}", "b": a, "c": b, "d": c, "e": f"e{t + 1}", "f": e, "g": f, "h": g}
    for j, (r, v) in enumerate(zip(regs, IV)):
        out.append(f"    let s{j} = {cur[r]}.wrapping_add({hexed(v)});")
    out.append("    [")
    for j in range(8):
        out.append(f"        (s{j} >> 24) as u8, (s{j} >> 16) as u8, (s{j} >> 8) as u8, s{j} as u8,")
    out.append("    ]")
    out.append("}")
    return "\n".join(out) + "\n"


def main():
    text = open("sha256.rt").read()
    start, end = text.index(BEGIN) + len(BEGIN), text.index(END)
    open("sha256.rt", "w").write(text[:start] + generate() + text[end:])


if __name__ == "__main__":
    main()
