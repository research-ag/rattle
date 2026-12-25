# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

"""Runs the instructions of `specs/Machine.antt` in wasmtime and writes what it gave, for `machine.sh`.

`machine.py MODULE [OPTION ...]` writes a WebAssembly module to the file MODULE, runs its functions with
`wasmtime run OPTION ... --invoke`, and prints `lemmas/Engine.antt`: for each instruction a list of operands with
wasmtime's result, a value or a trap, and a proof by `refl`, one for an instruction, that the machine computes the
same. The options choose how wasmtime runs the module; what is printed does not name them.

The module is written byte by byte, so that an instruction is tested by its opcode and not by a name. A function
loads its operands from the module's memory, so that the compiler of the engine does not know them, applies the
instruction to each list of operands, and returns all the results. An instruction that can trap has a function of
its own for each list of operands with which it does.
"""

import subprocess
import sys

I32, I64 = 0x7F, 0x7E
BITS = {I32: 32, I64: 64}
MAKE = {I32: "w32", I64: "w64"}
MIN32, MAX32 = -(2**31), 2**31 - 1
MIN64, MAX64 = -(2**63), 2**63 - 1

# The operands of an instruction of two: every pair of these. They have the ends of the type, both signs for the
# divisions and the comparisons, and as amounts of a shift the width with its two neighbours.
PAIRED = {
    I32: [0, 1, -1, 2, -2, 7, -7, MIN32, MAX32, 31, 32, 33, 0x12345678, -0x12345679],
    I64: [0, 1, -1, 2, -2, 7, -7, MIN64, MAX64, 63, 64, 65, 0x123456789ABCDEF0, -0x123456789ABCDEF1],
}

# The operands of an instruction of one: those, and the ends of the narrower types.
SINGLE = {
    I32: PAIRED[I32]
    + [3, 4, 8, 16, 0x7F, 0x80, 0xFF, 0x100, 0x7FFF, 0x8000, 0xFFFF, 0x10000, 0x00FF00FF, 0x40000000]
    + [0x55555555, -0x55555556, MIN32 + 1, MAX32 - 1],
    I64: PAIRED[I64]
    + [3, 4, 8, 16, 0x7F, 0x80, 0xFF, 0x100, 0x7FFF, 0x8000, 0xFFFF, 0x10000, 2**31 - 1, 2**31, 2**32 - 1, 2**32]
    + [-(2**31), -(2**31) - 1, -(2**32), 2**62, 0x5555555555555555, -0x5555555555555556, MIN64 + 1, MAX64 - 1],
}

COMPARISONS = ["eq", "ne", "lt_s", "lt_u", "gt_s", "gt_u", "le_s", "le_u", "ge_s", "ge_u"]
COUNTS = ["clz", "ctz", "popcnt"]
BINARY = ["add", "sub", "mul", "div_s", "div_u", "rem_s", "rem_u", "and", "or", "xor", "shl", "shr_s", "shr_u"]
BINARY += ["rotl", "rotr"]

# The instructions of one byte with one or two operands of one type: the opcode, a name for the lemma, the type of
# the operands, how many there are, and the type of the result. wasmtime validates the module, so it checks the types.
PLAIN = [(0x45, "i32_eqz", I32, 1, I32)]
PLAIN += [(0x46 + i, "i32_" + name, I32, 2, I32) for i, name in enumerate(COMPARISONS)]
PLAIN += [(0x50, "i64_eqz", I64, 1, I32)]
PLAIN += [(0x51 + i, "i64_" + name, I64, 2, I32) for i, name in enumerate(COMPARISONS)]
PLAIN += [(0x67 + i, "i32_" + name, I32, 1, I32) for i, name in enumerate(COUNTS)]
PLAIN += [(0x6A + i, "i32_" + name, I32, 2, I32) for i, name in enumerate(BINARY)]
PLAIN += [(0x79 + i, "i64_" + name, I64, 1, I64) for i, name in enumerate(COUNTS)]
PLAIN += [(0x7C + i, "i64_" + name, I64, 2, I64) for i, name in enumerate(BINARY)]
PLAIN += [
    (0xA7, "i32_wrap_i64", I64, 1, I32),
    (0xAC, "i64_extend_i32_s", I32, 1, I64),
    (0xAD, "i64_extend_i32_u", I32, 1, I64),
    (0xC0, "i32_extend8_s", I32, 1, I32),
    (0xC1, "i32_extend16_s", I32, 1, I32),
]
DROP, SELECT = 0x1A, 0x1B
# `unreachable` is not an instruction of the machine. It always traps, and the machine gives nothing for an opcode
# that it does not have.
UNREACHABLE = 0x00

# `select`: the two values, of one type, and the condition.
SELECTED = [
    (ty, a, b, c)
    for ty in (I32, I64)
    for a, b in ((7, -7), (0, 1), (MIN32, MAX32))
    for c in (0, 1, -1, 2, MIN32)
]
# `drop`: the value that stays and the one that goes, each with its type.
DROPPED = [
    (I32, 7, I32, -1), (I64, -7, I64, 1), (I32, MIN32, I64, MAX64), (I64, MIN64, I32, MAX32),
    (I32, 0, I32, 0), (I64, 0, I64, 0), (I32, -1, I64, -1), (I64, 1, I32, 1),
]  # fmt: skip

# Lists of instructions with locals and constants. Each has the types of its locals, which start as 0, the operands
# that are on the stack at the start, the first lowest, the instructions, and the types of the results.
GET, SET, TEE, CONST32, CONST64, OP = "get", "set", "tee", "i32.const", "i64.const", "op"
ADD32, SUB32, ADD64 = (OP, 0x6A), (OP, 0x6B), (OP, 0x7C)
SEQUENCES = [
    ("a local that was set is read", [I32], [(I32, 7)], [(SET, 0), (GET, 0)], [I32]),
    ("the same, a negative value", [I32], [(I32, MIN32)], [(SET, 0), (GET, 0)], [I32]),
    ("local.tee leaves the value and sets the local", [I32], [(I32, -7)], [(TEE, 0), (GET, 0)], [I32, I32]),
    ("the two are added", [I32], [(I32, MAX32)], [(TEE, 0), (GET, 0), ADD32], [I32]),
    ("two locals, read in the order in which they were pushed", [I32, I32], [(I32, 7), (I32, 2)],
     [(SET, 1), (SET, 0), (GET, 0), (GET, 1), SUB32], [I32]),
    ("the same, read the other way", [I32, I32], [(I32, 7), (I32, 2)],
     [(SET, 1), (SET, 0), (GET, 1), (GET, 0), SUB32], [I32]),
    ("a second local.set takes the first one's place", [I32], [(I32, 7), (I32, 2)], [(SET, 0), (SET, 0), (GET, 0)],
     [I32]),
    ("setting a local leaves the other", [I32, I32], [(I32, 7), (I32, 2)],
     [(SET, 0), (SET, 1), (GET, 0), (GET, 1)], [I32, I32]),
    ("a local that was not set has 0", [I32], [], [(GET, 0)], [I32]),
    ("the same, of 64 bits", [I64], [], [(GET, 0)], [I64]),
    ("a local of 64 bits", [I64], [(I64, MIN64)], [(TEE, 0), (GET, 0), ADD64], [I64]),
    ("locals of both types", [I32, I64], [(I32, -1), (I64, MAX64)], [(SET, 1), (SET, 0), (GET, 1), (GET, 0)],
     [I64, I32]),
    ("a local is read twice", [I64], [(I64, 2**32)], [(SET, 0), (GET, 0), (GET, 0), ADD64], [I64]),
    ("constants, and the order of a subtraction", [], [], [(CONST32, 5), (CONST32, 3), SUB32], [I32]),
    ("the same, with a wrap", [], [], [(CONST32, MIN32), (CONST32, 1), SUB32], [I32]),
    ("constants of 64 bits", [], [], [(CONST64, MAX64), (CONST64, 1), ADD64], [I64]),
    ("an instruction after a local.tee", [I32], [(I32, 5), (I32, 3)], [(TEE, 0), SUB32, (GET, 0), ADD32], [I32]),
]  # fmt: skip


def uleb(n):
    out = bytearray()
    while True:
        byte, n = n & 0x7F, n >> 7
        if n == 0:
            out.append(byte)
            return bytes(out)
        out.append(byte | 0x80)


def sleb(n):
    out = bytearray()
    while True:
        byte, n = n & 0x7F, n >> 7
        if (n == 0 and not byte & 0x40) or (n == -1 and byte & 0x40):
            out.append(byte)
            return bytes(out)
        out.append(byte | 0x80)


def vec(items):
    return uleb(len(items)) + b"".join(items)


def section(code, body):
    return bytes([code]) + uleb(len(body)) + body


class Module:
    """A module with a memory that holds the operands, and exported functions without parameters."""

    def __init__(self):
        self.memory = bytearray()
        self.addresses = {}
        self.functions = []

    def load(self, ty, value):
        """The instructions that push the operand: it is read from the memory."""
        if (ty, value) not in self.addresses:
            self.addresses[ty, value] = len(self.memory)
            self.memory += (value % 2 ** BITS[ty]).to_bytes(BITS[ty] // 8, "little")
        return b"\x41" + sleb(self.addresses[ty, value]) + (b"\x28" if ty == I32 else b"\x29") + b"\x00\x00"

    def function(self, results, body, local_types=()):
        """Adds a function with this body and gives the name of its export."""
        local_groups = vec([uleb(1) + bytes([ty]) for ty in local_types])
        self.functions.append((bytes(results), local_groups + body + b"\x0b"))
        return f"f{len(self.functions) - 1}"

    def applied(self, opcode, operands):
        """The instructions that push the operands, each with its type, and then the instruction of one byte."""
        return b"".join(self.load(ty, value) for ty, value in operands) + bytes([opcode])

    def encoded(self):
        """The module's bytes."""
        types = sorted({results for results, _ in self.functions})
        out = b"\x00asm\x01\x00\x00\x00"
        out += section(1, vec([b"\x60" + vec([]) + vec([bytes([ty]) for ty in results]) for results in types]))
        out += section(3, vec([uleb(types.index(results)) for results, _ in self.functions]))
        out += section(5, vec([b"\x00" + uleb(1)]))
        names = [f"f{i}".encode() for i in range(len(self.functions))]
        out += section(7, vec([uleb(len(name)) + name + b"\x00" + uleb(i) for i, name in enumerate(names)]))
        out += section(10, vec([uleb(len(body)) + body for _, body in self.functions]))
        out += section(11, vec([b"\x00\x41\x00\x0b" + uleb(len(self.memory)) + bytes(self.memory)]))
        return out


# wasmtime's options, from the command line.
OPTIONS = []

# What wasmtime says of the traps that the instructions here have.
TRAPS = ["integer divide by zero", "integer overflow", "wasm `unreachable` instruction executed"]


def invoke(path, name):
    """What wasmtime gives for the function: its results, or `None` for a trap."""
    run = subprocess.run(["wasmtime", "run", *OPTIONS, "--invoke", name, path], capture_output=True, text=True)
    if run.returncode == 0:
        return [int(line) for line in run.stdout.split()]
    if any(f"wasm trap: {trap}" in run.stderr for trap in TRAPS):
        return None
    sys.exit(f"machine.py: wasmtime failed on {name}: {run.stderr.strip()}")


def traps(name, operands):
    """Whether the instruction is expected to trap. It only chooses which lists get a function of their own."""
    kind = name.split("_", 1)[1]
    if kind not in ("div_s", "div_u", "rem_s", "rem_u"):
        return False
    return operands[1] == 0 or (kind == "div_s" and operands[1] == -1 and operands[0] in (MIN32, MIN64))


def number(n):
    return f"pos {n}" if n >= 0 else f"negsuc {-n - 1}"


def outcome(result):
    return "None" if result is None else f"Some ({number(result)})"


def wrapped(items, indent, width=120):
    """The items with commas between them, on lines of at most `width` columns."""
    lines, line = [], ""
    for i, item in enumerate(items):
        piece = item + ("," if i + 1 < len(items) else "")
        if line and len(indent) + len(line) + 1 + len(piece) > width:
            lines.append(indent + line)
            line = piece
        else:
            line = f"{line} {piece}" if line else piece
    return "\n".join(lines + [indent + line])


def instruction(step):
    kind, argument = step
    if kind == OP:
        return f"Plain 0x{argument:02x}", bytes([argument])
    if kind in (GET, SET, TEE):
        opcode = {GET: 0x20, SET: 0x21, TEE: 0x22}[kind]
        return f"Indexed 0x{opcode:02x} {argument}", bytes([opcode]) + uleb(argument)
    if kind == CONST32:
        return f"I32Const ({number(argument)})", b"\x41" + sleb(argument)
    return f"I64Const ({number(argument)})", b"\x42" + sleb(argument)


HEAD = """\
-- Copyright 2026 Anthropic PBC
-- SPDX-License-Identifier: Apache-2.0

-- Written by `tests/machine.py`, and not by hand: `tests/machine.sh` checks that it is what that script writes.
--
-- The machine against an engine. A vector is the operands of an instruction and what wasmtime gave for them: a
-- value, or `None` for a trap. Each proof is `refl`: the machine of `specs/Machine.antt` computes the same, for
-- every vector of the list. An instruction of one byte is named by its opcode, as the module that wasmtime ran has
-- it.

from Prim.Native.Nat use ℕ
from RattleGenerated.Prelude use List, None, Option, Some, [], pos, ℤ, ◌∷◌
from RattleIntegers.Integer use negsuc
from Rattle.mir_to_wasm_proved.specs.Machine use Locals, State, Val, put, rows, run, w32, w64
from Rattle.wasm_encoder.specs.Instructions use I32Const, I64Const, Indexed, Instruction, Plain
from std.List use map
from std.Path use refl, ◌≡◌

-- ---- What a vector says

-- No local has a value.
abbrev none : Locals
none index = None

abbrev start : List Val → State
start stack = record { stack = stack; locals = none }

-- What the engine did: a trap, or one value on a stack that was empty.
abbrev ended : (ℤ → Val) → Option ℤ → Option State
ended out None = None
ended out (Some result) = Some (start [ out result ])

-- The instruction with the opcode, on the operand of each vector of a list: what the machine gives.
abbrev ran_one : ℕ → (ℤ → Val) → List (ℤ × Option ℤ) → List (Option State)
ran_one opcode from [] = []
ran_one opcode from (vector ∷ rest) = run [ Plain opcode ] (start [ from vector.0 ]) ∷ ran_one opcode from rest

-- What the engine gave for each vector.
abbrev gave_one : (ℤ → Val) → List (ℤ × Option ℤ) → List (Option State)
gave_one out [] = []
gave_one out (vector ∷ rest) = ended out vector.1 ∷ gave_one out rest

-- The machine gives what the engine gave, for each vector. `from` and `out` are the types of the operand and of
-- the result.
abbrev One : ℕ → (ℤ → Val) → (ℤ → Val) → List (ℤ × Option ℤ) → Type 0
One opcode from out vectors = ran_one opcode from vectors ≡ gave_one out vectors

-- The same with two operands. The second is on top of the stack.
abbrev ran_two : ℕ → (ℤ → Val) → List (ℤ × ℤ × Option ℤ) → List (Option State)
ran_two opcode from [] = []
ran_two opcode from (vector ∷ rest) =
    run [ Plain opcode ] (start [ from vector.1, from vector.0 ]) ∷ ran_two opcode from rest

abbrev gave_two : (ℤ → Val) → List (ℤ × ℤ × Option ℤ) → List (Option State)
gave_two out [] = []
gave_two out (vector ∷ rest) = ended out vector.2 ∷ gave_two out rest

abbrev Two : ℕ → (ℤ → Val) → (ℤ → Val) → List (ℤ × ℤ × Option ℤ) → Type 0
Two opcode from out vectors = ran_two opcode from vectors ≡ gave_two out vectors

-- A list of instructions from a stack and locals: the stack that it leaves, top first, or `None`.
abbrev stack_after : List Instruction → Locals → List Val → Option (List Val)
stack_after code locals stack =
    elim (run code (record { stack = stack; locals = locals })) [ None ↦ None | Some st ↦ Some st.stack ]
"""


def main():
    path = sys.argv[1]
    OPTIONS.extend(sys.argv[2:])
    module = Module()
    plans = []

    # The instructions of one byte.
    for opcode, name, ty, count, out in PLAIN:
        values = SINGLE[ty] if count == 1 else PAIRED[ty]
        lists = [(a,) for a in values] if count == 1 else [(a, b) for a in values for b in values]
        together = [operands for operands in lists if not traps(name, operands)]
        alone = [operands for operands in lists if traps(name, operands)]
        bodies = {operands: module.applied(opcode, [(ty, value) for value in operands]) for operands in lists}
        batch = module.function([out] * len(together), b"".join(bodies[operands] for operands in together))
        singles = {operands: module.function([out], bodies[operands]) for operands in alone}
        plans.append((opcode, name, ty, count, out, lists, together, batch, singles))

    selects = module.function(
        [ty for ty, _, _, _ in SELECTED],
        b"".join(module.applied(SELECT, [(ty, a), (ty, b), (I32, c)]) for ty, a, b, c in SELECTED),
    )
    drops = module.function(
        [ty for ty, _, _, _ in DROPPED],
        b"".join(module.applied(DROP, [(ty, a), (other, b)]) for ty, a, other, b in DROPPED),
    )
    constants = {
        ty: module.function([ty] * len(SINGLE[ty]), b"".join(opcode + sleb(n) for n in SINGLE[ty]))
        for ty, opcode in ((I32, b"\x41"), (I64, b"\x42"))
    }
    sequences = [
        module.function(
            results,
            b"".join(module.load(ty, value) for ty, value in operands) + b"".join(instruction(s)[1] for s in code),
            local_types,
        )
        for _, local_types, operands, code, results in SEQUENCES
    ]

    unreachable = module.function([], bytes([UNREACHABLE]))

    with open(path, "wb") as file:
        file.write(module.encoded())

    out = [HEAD]
    count = 0

    out.append("-- ---- The instructions of one byte\n")
    for opcode, name, ty, operands, result, lists, together, batch, singles in plans:
        results = invoke(path, batch)
        if results is None or len(results) != len(together):
            sys.exit(f"machine.py: {name} trapped, or gave another number of results, on operands taken together")
        given = dict(zip(together, results))
        for operand_list, function in singles.items():
            single = invoke(path, function)
            given[operand_list] = None if single is None else single[0]
        vectors = [f"({', '.join(map(number, o))}, {outcome(given[o])})" for o in lists]
        count += len(vectors)
        kind = "One" if operands == 1 else "Two"
        out.append(f"pub engine-{name} :\n    {kind} 0x{opcode:02x} {MAKE[ty]} {MAKE[result]}\n      [")
        out.append(wrapped(vectors, "        "))
        out.append("      ]")
        out.append(f"engine-{name} = refl")
        out.append("")

    out.append("-- ---- `select` and `drop`\n")
    out.append("-- `select`: the two values, the condition, and the value that wasmtime gave.")
    for i, ((ty, a, b, c), given) in enumerate(zip(SELECTED, invoke(path, selects))):
        make = MAKE[ty]
        stack = f"[ w32 ({number(c)}), {make} ({number(b)}), {make} ({number(a)}) ]"
        out.append(f"engine-select-{i + 1} :")
        out.append(f"    run [ Plain 0x{SELECT:02x} ] (start {stack})")
        out.append(f"      ≡ Some (start [ {make} ({number(given)}) ])")
        out.append(f"engine-select-{i + 1} = refl")
        count += 1
    out.append("\n-- `drop`: the value that stays, the value that goes, and what wasmtime gave.")
    for i, ((ty, a, other, b), given) in enumerate(zip(DROPPED, invoke(path, drops))):
        stack = f"[ {MAKE[other]} ({number(b)}), {MAKE[ty]} ({number(a)}) ]"
        out.append(f"engine-drop-{i + 1} :")
        out.append(f"    run [ Plain 0x{DROP:02x} ] (start {stack})")
        out.append(f"      ≡ Some (start [ {MAKE[ty]} ({number(given)}) ])")
        out.append(f"engine-drop-{i + 1} = refl")
        count += 1

    out.append("\n-- ---- Constants\n")
    for ty, name in ((I32, "I32Const"), (I64, "I64Const")):
        for i, (n, given) in enumerate(zip(SINGLE[ty], invoke(path, constants[ty]))):
            out.append(f"engine-{name}-{i + 1} :")
            out.append(f"    run [ {name} ({number(n)}) ] (start []) ≡ Some (start [ {MAKE[ty]} ({number(given)}) ])")
            out.append(f"engine-{name}-{i + 1} = refl")
            count += 1

    out.append("\n-- ---- Locals\n")
    out.append("-- A function's locals start as 0 in WebAssembly. The machine has no declaration of a local, so the")
    out.append("-- locals are given as that.")
    for i, ((title, local_types, operands, code, results), function) in enumerate(zip(SEQUENCES, sequences)):
        given = invoke(path, function)
        locals_ = "none"
        for index, ty in enumerate(local_types):
            locals_ = f"put ({locals_}) {index} ({MAKE[ty]} (pos 0))" if index else f"put none 0 ({MAKE[ty]} (pos 0))"
        stack = ", ".join(f"{MAKE[ty]} ({number(value)})" for ty, value in reversed(operands))
        left = ", ".join(f"{MAKE[ty]} ({number(value)})" for ty, value in reversed(list(zip(results, given))))
        steps = ", ".join(instruction(step)[0] for step in code)
        out.append(f"\n-- {title[0].upper()}{title[1:]}.")
        out.append(f"engine-locals-{i + 1} :\n    stack_after")
        out.append(wrapped([f"[ {steps} ]"], "      "))
        out.append(f"      ({locals_}) [{' ' + stack + ' ' if stack else ''}]")
        out.append(f"      ≡ Some [ {left} ]")
        out.append(f"engine-locals-{i + 1} = refl")
        count += 1

    out.append("\n-- ---- An instruction that the machine does not have\n")
    out.append("-- `unreachable` traps in the engine. The machine has no row for its opcode, and so gives nothing.")
    if invoke(path, unreachable) is not None:
        sys.exit("machine.py: unreachable did not trap")
    out.append(f"engine-unreachable : run [ Plain 0x{UNREACHABLE:02x} ] (start []) ≡ None")
    out.append("engine-unreachable = refl")
    count += 1

    out.append("\n-- ---- Which instructions\n")
    out.append("-- Every instruction of one byte that the machine has is above with its vectors, and the machine has no other.")
    opcodes = [f"0x{opcode:02x}" for opcode in sorted([DROP, SELECT] + [plan[0] for plan in plans])]
    out.append("pub every-row :\n    map (λ row. row.0) rows\n      ≡ [")
    out.append(wrapped(opcodes, "          "))
    out.append("        ]")
    out.append("every-row = refl")
    out.append(f"\n-- {count} vectors.")
    print("\n".join(out))


if __name__ == "__main__":
    main()
