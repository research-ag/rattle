# Proof, step A5: notes

The spec reads the bytes of instructions back, and the reader is proved to give a list of whole instructions back
from its bytes. With that a clause sees the encoder's `Code` as the list of its instructions, and the spec of a
module takes the code of a function as that list. Only `encoder/` changes. No body of a function changes, and no
module. The tool needed no change.

The work is on top of step A4 (`NOTES-proof-step-a4.md`), `wasm-backend-proof-a4` at `8e158f9ba`, which has no pull
request yet.

## What is claimed

**The reader.** `encoder/specs/Instructions.antt`, 213 lines of which 83 are new, ends with it:

- `read_instruction : List ℕ → Option (Instruction × List ℕ)` gives the instruction at the front of the bytes and
  what follows it. The first byte decides the form. After it come an index, which has to be below 2^32, a number,
  which has to be within its type, or the fixed bytes of that form.
- `read_instructions : List ℕ → Option (List Instruction)` reads instructions up to the end of the bytes.
- `code bytes` is that list, and the empty list where the bytes are not whole instructions.

**The round trip.** `encoder/lemmas/ReadBack.antt`, 149 lines:

```antt
read-instruction : (it : Instruction) (rest : List ℕ)
    → Whole it → read_instruction (instruction it ++ rest) ≡ Some (it, rest)
read-instructions : (list : List Instruction)
    → AllWhole list → read_instructions (instructions list) ≡ Some list
instructions-injective : (first second : List Instruction)
    → AllWhole first → AllWhole second → instructions first ≡ instructions second → first ≡ second
```

So the bytes of whole instructions give the list back, and two lists of whole instructions with the same bytes are
the same list. Both lists have to be whole: `[ Plain 0x41, Plain 0x00 ]` and `[ I32Const 0 ]` have the same two
bytes, and the first, a constant's opcode taken for an instruction of one byte, is not whole.

What this says of step A4's tables: no opcode has two forms. If `plain` held of `0x41`, the reader would take the
first byte of an `i32.const` for a whole instruction, and the round trip of `I32Const` would fail. It also says
that the fixed bytes that the reader expects, the block type, the zeros and the prefix, are the ones that
`instruction` writes; the two are written apart.

**A `Code` is its list.** In `encoder/src/lib.rt`:

```rattle
impl Model for Code {
    ghost Value = { List specs.Instruction };
    ghost Code = { λ bytes. specs.code bytes };
}
```

| Method | Clause |
|---|---|
| `new()` | `result ≡ []` |
| `op(opcode)` | `self.new ≡ self.old ++ [ specs.Plain opcode ]`, with step A4's `requires` |
| `op_index(opcode, index)` | `… ++ [ specs.Indexed opcode index ]` |
| `begin(opcode)`, `memory(opcode)` | `… ++ [ specs.Begin opcode ]`, `… ++ [ specs.Access opcode ]` |
| `i32_const(n)`, `i64_const(n)` | `… ++ [ specs.I32Const n ]`, `… ++ [ specs.I64Const n ]` |
| `local_get`, `local_set`, `local_tee`, `global_get`, `global_set`, `call`, `br`, `br_if` | `… ++ [ specs.NAME index ]` |
| `memory_init`, `memory_copy`, `memory_fill`, `memory_size`, `memory_grow` | `… ++ [ specs.MemoryInit ]`, and so on |
| `append(other)` | `self.new ≡ self.old ++ other.now` |
| `bytes()` | `result.now ≡ specs.instructions self.now`, and `specs.AllWhole self.now` |

All 22 are `#[total]`, as before. The invariant of step A4 is unchanged: the bytes are those of whole instructions.
From it and the round trip, the list that a clause sees is the list that the methods were called for, and `bytes`
gives exactly its bytes.

**The module.** In `specs/Module.antt` a `Function` is the type with its code as a `List Instruction`, and

```antt
body it = uleb (length it.locals) ++ local_declarations it.locals ++ instructions it.code ++ [ 0x0b ]
```

The clause of `encode` reads as before, `result ≡ specs.module_binary module.now`. What it now says: the bytes of a
module are a function of a value whose functions hold lists of instructions. That is "the instructions and the
module as values" of `BACKEND.md`.

**The tool.** Nothing is added and nothing changes. Its 295 goals on the opcodes are proved as in step A4. A clause
in the tool can now say what a function appends to a `Code` as a list of values; none does yet.

## What it is not

- **The other direction of the reader.** Nothing is proved about bytes that are not those of whole instructions.
  That what the reader gives for any bytes is whole is true by its tests and not proved. That writing what was read
  gives the bytes back is false: the reader takes a number in a longer LEB128 form, `0x80 0x00` for 0, as step A1's
  notes say of the readers of numbers. `code` is only ever applied to the bytes of a `Code`, where neither matters.
  One consequence was tried: a reader that takes bytes that are no instruction for the end of the code passes every
  lemma here ("Two changes that pass").
- **A check of the tables against WebAssembly.** The round trip checks the tables and the bytes against each other.
  An opcode that stands in one wrong table and in no other is not found: with `0x06` in `plain` the build passes
  ("Two changes that pass"). That the tables are the format's is still a reading.
- **A second writing.** The reader uses the four tables of the writer, and has the same author. Only the fixed
  bytes are written twice.
- **Nesting, a valid function, all of WebAssembly, the lowering, the module after `wasm-opt`.** As in step A4's
  notes: `else` and `end` are plain instructions, an index need not point at anything, the type has only the forms
  that `Code` writes, and nothing says which instructions the tool writes for a program.
- **A reader for the module.** Step A3's notes have it as open, and it still is.

## What changed in the code

A proof step must not change what the tool emits. This one changes no body of a function:

- `encoder/src/lib.rt`: `use std::marker::Model;`, the `impl Model for Code`, which has ghost members only, the
  clauses of the 22 methods, and comments.
- The tool's `src/`: nothing.

A model changes how every crate sees the type. The generated types `Function` and `Module` now take the type of a
function's code as an argument, and `specs/Module.antt` fixes it to `List Instruction` in two abbreviations of the
same names. For the tool a `Code` in a goal is now a list of instructions.

## The files

| File | Lines | What |
|---|---|---|
| `encoder/specs/Instructions.antt` | 213, was 130 | The reader: one instruction by its form, a list up to the end of the bytes, and `code` |
| `encoder/lemmas/ReadBack.antt` | 149, new | 18 lemmas: the round trip of one instruction and of a list, the same bytes, and what is read from the bytes of a `Code` after one instruction more or another `Code` |
| `encoder/specs/Lemmas.antt` | 1 added | The new module of lemmas |
| `encoder/specs/Module.antt` | 13 added, 3 removed | `Function` and `Module` with the code as a list, and `body` with `instructions it.code` |
| `encoder/proofs/Lib.antt` | 123 added, 28 removed | 26 answers: for each of the twelve methods that write the bytes the invariant, as in step A4, and the clause on the list; two for `bytes` |
| `encoder/src/lib.rt` | 33 added, 24 removed | The model and the clauses |

## How it went

- **The reader** goes by the form: a test of the first byte for each table and each fixed opcode, in one cascade.
  Reading a list needs a bound that goes down, and takes the number of bytes, since an instruction has a byte at
  least.
- **That no opcode has two forms** needed no lemma of its own. Where the round trip of an instruction needs
  `plain opcode ≡ false` from `takes_index opcode ≡ true`, `grind` proves it from the two tables.
- **The trial does not check a file of lemmas that no proof imports.** The first lemmas passed the trial in 2
  seconds because nothing read them. A build checks them: a false lemma that was put into the file for this was
  refused by `bazel build` and not by the trial.
- **The model** was accepted at once, and left 25 things to do, all in `Code`. The facts of the twelve answers of
  step A4 have other names under a model: the fields come as `fields_of-self`, with an equation between the value
  that the clause sees and the fields, and the invariant as `invariant_of-self`. And the clause of each of the
  twelve methods is no longer proved by the default tactic, since it needs the round trip: one lemma,
  `code-written`, takes the bytes that were written and gives the clause, and each answer is a call of it.
- **Everything else was proved as it stood**: the eight methods that call `op_index`, `new`, the derived `clone`,
  `Function::body`, the functions of the sections, `encode`, the encoder's tests, and the tool.
- **Trials.** Six of the encoder, 2 to 28 seconds, and one of the tool, 96 seconds.

## The checks

On 4 cores and 15 GiB, from `rattle/`. The base that was built alone is `wasm-backend-proof-a3` at `d5ce378ab`, as
for step A4, whose 240 modules were the same; step A4's state was not built again as a base.

| Check | `d5ce378ab` | With this step |
|---|---|---|
| `bazel run //tools/wasm/encoder:wasm_encoder.dev` | | passes its trial, 2 to 7 s, and 18 and 28 s after an edit of the spec |
| `bazel run //tools/wasm:mir_to_wasm_proved.dev` | | passes its trial, 96 s |
| `bazel build //tools/wasm/encoder/...` after an edit | | passes, 16 to 36 s, with the tests and their harness's verdict |
| `bazel build //tools/wasm/...` after it | passes, 138 s | passes, 70 to 100 s; it checks `mir_to_wasm_proved` and builds every module |
| The sha256 of each module (47 of canisters, 193 of tests) | 240 | 240 of 240 the same |
| `bazel test //tools/wasm/...` | 311 of 311 pass | 311 of 311 pass |
| `tools/wasm/tests/check.sh` | 397 `ok`, no `FAILED` | 397 `ok`, no `FAILED`, the same lines |

**Not run:** `canisters/check.sh`, `canisters/measure.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`.
This machine has no PocketIC. The modules that they would install are the same bytes as before.

### Together with the upgrades' step 3

The upgrades' step 3, `wasm-backend-upgrades-step-3` at `15c04e31b`, adds calls of `Code` in `src/kept.rt` and
changes `src/lower.rt`, and it holds `wasm-backend` at `bdbfba8a9`. Git merges it with this step without a
conflict. The merge was made here in a scratch state that is kept nowhere, to run the prover on the two together:

| Check | The upgrades' step 3 alone | Merged with this step |
|---|---|---|
| `bazel build //tools/wasm/...`, with `mir_to_wasm_proved` and the encoder | passes | passes, with no edit: the new calls meet step A4's `requires` as they are |
| The sha256 of each module | 262 | 262 of 262 the same |
| `bazel test //tools/wasm/...` | not run | 321 of 321 pass |

`tools/wasm/tests/check.sh` was not run on the merged state, nor the planted mistakes.

### Planted mistakes

Each was put in alone, `bazel build` was run on `//tools/wasm/encoder:wasm_encoder` or on
`//tools/wasm:mir_to_wasm_proved`, and the file was put back. All 33 are refused: the 30 in the encoder in 10 to 19 s
each, the 3 in the tool in 44 to 64 s each.

| Where | Mistake, one build each |
|---|---|
| The reader | `i32.const` expected at `0x43`; the block type `0x41`; an index only below 2^16; an `i32` number only within 2^30; `memory.fill` with two zeros; `memory.init` read as `memory.copy`; a load or store with one zero; `memory.grow` expected at `0x3e` |
| The tables | `plain` also holds of `i32.const`; of `local.get`; of the prefix `0xfc`; of `block`. `takes_index` up to the first load. `begins` from `nop`. `accesses` up to `memory.size` |
| The writer, `instruction` | `memory.grow` of memory 1; a block without its type |
| The clauses | `op` claims a `Begin`; `memory_copy` claims `MemoryFill`; `append` claims the other order; `new` claims one instruction; `bytes` claims the bytes of no instructions |
| The model | always the empty list |
| `specs.body` | without the code |
| `instructions-injective` | proved with the first list's wholeness for the second |
| Again from step A4 | `op` without its `requires`; `begin` without the block type; `i32_const` without the number; `append` with one byte more; a new method that writes any byte; in the tool, `Lowering::begin` without its `requires`, `call` in the array of `compare_bytes`, `op` with `i32.const` |

The first 17, on the reader, the tables and the writer, are all refused in `lemmas/ReadBack.antt`: the round trip
no longer holds, or the two tables that should exclude each other no longer do. Of the other 16, 6 are refused with
an open goal and nothing else, 9 because a written answer no longer fits, and one, the lemma, because its own proof
no longer does. A goal that is not proved does not by itself show that the claim is false; here each claim is false.

### Two changes that pass

Two more were tried because they were expected to pass. They mark where the claim ends:

- `plain` also holds of `0x06`, a byte that has no other form here. `bazel build //tools/wasm/encoder/...` passes.
  The round trip finds an opcode with two forms and no other mistake of a table.
- The reader takes bytes that are no instruction for the end of the code and gives the instructions before them.
  The build passes. No lemma speaks of bytes that are not whole instructions.

## For `BACKEND.md`

What the document says at `bdbfba8a9` that this step makes out of date, beyond what `NOTES-proof-step-a4.md` lists
for step A4, which the document has not taken in yet. The mark for the step would be "(proof A5)".

| Where | What it says | What is true with this step |
|---|---|---|
| Section 0, the status | The steps of the proof and their marks | Step A5 adds a reader for the instructions to the spec, with its round trip, and makes a `Code` the list of its instructions in every clause. No module changes. A mark for it is missing |
| Section 2.5, the cost of the proved crates | The seconds of the encoder's build and trial | Still right: 16 to 36 seconds and 2 to 7 here. New: the trial reads a file of `lemmas/` only if a proof imports it; a build checks every file |
| Section 3, the table of parts, the row `encoder/` | `specs/Instructions.antt` and `lemmas/` as step A4 leaves them | `specs/Instructions.antt` also has the reader of instructions and `code`. `lemmas/` also has `ReadBack.antt`: the round trip, and what is read from the bytes of a `Code` |
| Section 3, "What the prover checks", the point on the methods of `Code` | Each "appends what `specs/Instructions.antt` gives for its instruction; `new` gives no bytes and `bytes` gives the bytes" | A clause sees a `Code` as a `List Instruction`. Each method appends one value to that list, `[ specs.Plain opcode ]` and the like; `new` gives the empty list; `append` joins two lists; `bytes` gives `specs.instructions` of the list and says that each instruction is whole |
| The same, the point on what is not proved of the module's spec | "A function's code is bytes in it, not instructions" | A function's code is a list of instructions in it, and `specs.body` writes their bytes. Not proved: what the reader does with bytes that are not whole instructions, and that the tables are the format's |
| Section 14, the point on the encoder | The contracts and the invariant | And a model: `Code` is the list of its instructions, read back from its bytes by the spec |
| Section 15, R33 | "has an `ensures` on the bytes that it appends, with the bytes named in `encoder/specs/Instructions.antt`" | The `ensures` is on the list: the instruction that is appended, as a value. A new method that writes the bytes still needs its answer for the invariant, as since step A4, and without an `ensures` a caller knows nothing of the new list; the build does not ask for one |
| Section 18.1, the row "No theorem about a module" | The list of what is proved | Add: and that the bytes of whole instructions give the list back, so the spec of a module is about functions that hold lists of instructions |
| Section 18.2, "Proof" | The instructions as values, and what is open | "The instructions and the module as values, with `encode` equal to the spec's binary form" is done with this step. Open: a reader for the module; that blocks are closed; the reader's other direction, if a claim needs it. Then the instruction sequences of the operators |
| Section 19, the table of steps | Has no row for this step | A row "proof A5": a reader for the instructions in the spec and its round trip; two lists of whole instructions with the same bytes are the same; `Code` has a model, the list of its instructions; the spec of a module takes a function's code as that list; no module changes; this file |

Not out of date: section 16. This step adds no test, and the counts are those of the document, 311 tests and 397 `ok`
lines.

## What comes next

- **The instruction sequences of the operators.** A function of the lowering can say
  `self.new.code ≡ self.old.code ++ [ … ]`, with the list of values that it appends. These are the first contracts
  on what the tool writes, in `src/`, where the upgrades are also written. Step 3 of the upgrades changes
  `src/kept.rt` and `src/lower.rt`, so the first functions want a word with that session, and the step is easier
  once that pull request is in.
- **A reader for the module**, as step A3's notes have it. With the reader of instructions it would read a whole
  module back.
- **Nesting.** That the blocks of a function's code are closed where `Function::body` adds the final `end`. It is a
  claim about the lowering's `frames`.
- **The reader's other direction.** That what is read from any bytes is whole, and a reader of numbers that takes
  only the shortest form, with which reading and writing would be inverse to each other. Nothing needs it yet.
