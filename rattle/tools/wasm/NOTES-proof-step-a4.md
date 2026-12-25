# Proof, step A4: notes

The instructions that the encoder's `Code` writes are values of a type in the spec, and the bytes of every `Code` are
proved to be those of whole instructions, one after the other. For that the four methods that take an opcode ask for
one of their form, and the tool is proved to pass one at each call. It is the first step that puts a goal on the
tool, and the first with a clause in the tool's `src/`. No body of a function changes, and no module.

The work is on top of step A3 as its pull request has it, `wasm-backend-proof-a3` at `62813cb75`: step A3
(`NOTES-proof-step-a3.md`), `wasm-backend` at `45892d1ef` and the document's two commits for A3.

## What is claimed

`encoder/specs/Instructions.antt`, 130 lines, has a type of instructions, by their form:

```antt
pub data Instruction : Type 0 where
  Plain : ℕ → Instruction            -- one byte, and nothing after it
  Indexed : ℕ → ℕ → Instruction      -- an opcode and one index: of a label, a function, a local or a global
  I32Const : ℤ → Instruction
  I64Const : ℤ → Instruction
  Begin : ℕ → Instruction            -- `block`, `loop` or `if`, with the empty block type
  Access : ℕ → Instruction           -- a load or a store, with the alignment hint 0 and the offset 0
  MemoryInit : Instruction           -- and `MemoryCopy`, `MemoryFill`, `MemorySize`, `MemoryGrow`
```

With it the file has four things:

- **The bytes.** `instruction : Instruction → List ℕ` gives the bytes of one, and `instructions` those of a list, one
  after the other. The bytes are the ones that step A2 had under a name for each method.
- **Which opcode has which form.** `plain`, `takes_index`, `begins` and `accesses` say of a byte whether it is an
  opcode of that form. `plain` holds of `unreachable`, `nop`, `else`, `end`, `return`, `drop`, `select` and of `0x45`
  to `0xc4`, the numeric instructions without a constant. `takes_index` holds of `br`, `br_if`, `call` and `0x20` to
  `0x24`, the instructions of locals and globals. `begins` holds of `0x02` to `0x04`, and `accesses` of `0x28` to
  `0x3e`.
- **A whole instruction.** `Whole it` says that the opcode is one of its form, that an index is below 2^32 and that
  the number of a constant is within its type.
- **What holds of a `Code`.** `Encoded bytes` says that there is a list of instructions, each of them whole, whose
  bytes these are.

In `encoder/src/lib.rt`:

| Where | Clause |
|---|---|
| `struct Code` | The invariant `ghost encoded: { specs.Encoded bytes }`. It is a goal wherever a `Code` is built and after each write of its bytes. The field is private, so no other crate can build a `Code` without it |
| `Code::bytes()` | Also `specs.Encoded result.now`. An invariant on private fields is hidden from other crates, and this is where they learn it |
| `op(opcode)` | `requires { specs.plain opcode ≡ true }`; appends `specs.instruction (specs.Plain opcode)` |
| `op_index(opcode, index)` | `requires { specs.takes_index opcode ≡ true }`; appends `… (specs.Indexed opcode index)` |
| `begin(opcode)` | `requires { specs.begins opcode ≡ true }`; appends `… (specs.Begin opcode)` |
| `memory(opcode)` | `requires { specs.accesses opcode ≡ true }`; appends `… (specs.Access opcode)` |
| `i32_const(n)`, `i64_const(n)` | Appends `specs.instruction (specs.I32Const n)`, `… (specs.I64Const n)` |
| `local_get`, `local_set`, `local_tee`, `global_get`, `global_set`, `call`, `br`, `br_if` | Appends `specs.instruction (specs.NAME index)`, where `specs.NAME index` is `Indexed` with the opcode |
| `memory_init`, `memory_copy`, `memory_fill`, `memory_size`, `memory_grow` | Appends `specs.instruction specs.MemoryInit`, and so on |
| `append(other)` | As before, `self.new.bytes ≡ self.old.bytes ++ other.now.bytes`. That the joined bytes are whole instructions is the invariant |

All 22 methods are `#[total]`, as since step A2. In `specs/Module.antt` the three constant expressions, of the element
segment, the global and an active data segment, are written with `instruction (I32Const …)` and
`instruction (I64Const …)`; the bytes are the same.

In the tool, `mir_to_wasm_proved`:

- Each of the 291 calls of the three methods passes an opcode of the method's form: 269 of `op`, 15 of `begin` and 7
  of `memory`, in `src/lower.rt` and `src/kept.rt`. The tool does not call `op_index`.
- `Lowering::begin(opcode, is_mir_scope)`, which hands its opcode to `Code::begin`, has
  `requires { begins opcode ≡ true }`, and its 4 calls meet it.

Together: whatever the tool writes into a `Code`, for any program, is a sequence of whole instructions. It cannot
write a constant without its number, a branch without its label, a block without its type, a load without its
alignment and offset, or a byte that is no opcode of these forms. A later edit of the tool that does is refused by
the build ("Planted mistakes").

It follows for a module, though no clause says it: a `Function` holds a `Code`, and `specs.body` puts the code's
bytes between the declarations of the locals and the final `end`. So in every module that `encode` writes, the body
of each function is whole instructions.

## What it is not

- **The list of a `Code`.** The claim is that a list exists. No clause can name it: a clause still speaks of bytes,
  `self.new.bytes ≡ self.old.bytes ++ specs.instruction (…)`. For a `Code` to be its list in a clause, the bytes have
  to give the list back, and nothing proves that two lists of whole instructions with the same bytes are the same
  list. In the format they are, since no instruction's bytes are the start of another's. Proving it is a reader for
  instructions with its round trip, which this step does not have.
- **Nesting.** `else` and `end` are plain instructions here, like `nop`. Nothing says that a `block` has its `end`,
  that an `else` is inside an `if`, or that a branch's depth is that of a block around it.
- **A valid function.** Nothing says that the stack has the operands of an instruction, or that an index points at
  a local, a global or a function that exists. `memory.init` names the data segment 0 whether or not the module has
  one.
- **All of WebAssembly.** The type has the forms that `Code` writes. It has no block type but the empty one, no
  alignment or offset but 0, no `br_table`, no `call_indirect` and no constant of a float. `plain` holds of every
  opcode from `0x45` to `0xc4`, the operators of floats among them, which the tool never writes: they are whole
  instructions of one byte all the same.
- **The specification of WebAssembly.** That these bytes and these forms are the binary format is not proved. The
  four tables of opcodes were written from the format's table of instructions, by hand, and were not checked against
  a copy of it by a machine. One thing speaks for them beyond reading: they were written before the tool was tried,
  and all 291 calls passed without a change to a table or to the tool.
- **The lowering.** Nothing says which instructions the tool writes for a program, only that they are instructions.
- **The module after `wasm-opt`.** The claim is about what the tool hands to `encode`.

## The four `requires`

A `requires` on a method that had none makes its contract stronger for the caller, and the rules of the proof say
that this is never done to get a goal past the prover. Here it is the claim itself. Without the `requires` the
invariant is false: `op(0x41)` would leave an `i32.const` without its number in the `Code`. Each of the four was
taken out as a planted mistake, and the build refuses each. What the `requires` costs is a goal at every call, and
all of them are proved: 291 in the tool, 25 in the encoder's tests and 8 inside `Code`, where `local_get` and its
like call `op_index`.

## What changed in the code

A proof step must not change what the tool emits. This one changes no body of a function:

- `encoder/src/lib.rt`: the ghost field of `Code`, the four `requires`, the second `ensures` of `bytes`, the `ensures`
  of 19 methods said with an instruction's value, and four comments.
- `src/lower.rt`, the tool: one line that names the spec for clauses,
  `ghost { from Rattle.wasm_encoder.specs.Instructions use begins };`, and the `requires` of `Lowering::begin` with a
  sentence in its comment. This is the first clause in the tool's `src/`. The session that designs the upgrades
  edits that file too; the two additions are next to the imports and on one private function.

## The files

| File | Lines | What |
|---|---|---|
| `encoder/specs/Instructions.antt` | 130, was 72 | The type, the bytes, the forms of the opcodes, `Whole`, `Encoded` |
| `encoder/specs/Lib.antt`, `specs/Lemmas.antt` | 3 added, 4 removed | The new names for `specs.NAME`, and the new module of lemmas |
| `encoder/specs/Module.antt` | 6 added, 4 removed | The three constant expressions with `instruction` |
| `encoder/lemmas/Whole.antt` | 38, new | Six lemmas: the bytes of two lists, joined; whole lists, joined; and `Encoded` for the same bytes, for two `Code`s joined, for one instruction and for one instruction more |
| `encoder/proofs/Lib.antt` | 124 added | Twelve answers, one for each method that writes the bytes |
| `encoder/proofs/Invariants.antt` | 2 changed | An import's name |
| `encoder/src/lib.rt` | 30 added, 21 removed | The clauses above |
| `proofs/Invariants.antt`, the tool's | 22, new | The invariant of one loop |
| `src/lower.rt` | 6 added, 2 removed | The `requires` of `Lowering::begin` |

## How it went

- **The trial on the tool came first.** With the four `requires` and nothing else, `bazel run
  //tools/wasm:mir_to_wasm_proved.dev` left 2 of the 295 goals open. The tool's default tactic, the compiler's
  `usual`, proves the other 293 by itself. For a constant opcode it calculates the table. It does the same for 28
  calls whose opcode is no constant: a variable that a `match` or an `if` with constant arms has set, as in `load`
  and `store_value`, or what the closures `pick` and `pick_signed` choose by the width. The cost that step A3's
  notes left open was two goals.
- **`Lowering::begin`** takes its opcode as an argument, so the goal inside it can only be met by a `requires`, which
  its four callers meet with a constant.
- **`compare_bytes`** takes `i32.gt_u` and then `i32.lt_u` from an array in a `for` loop, and the opcode of
  `self.code.op(opcode)` is what the iterator gives. The loop's state has the list that the iterator still holds, and
  the invariant says that each opcode in it is plain. The tactic proves that it holds at the start, that a step keeps
  it, and the goal from it.
- **The invariant of `Code`** is a goal named `invariant_of-self` in each of the twelve methods that write the bytes.
  The default tactic proves none of them: it has to give the list. Each answer names it, the list that was there and
  one instruction more, with the lemma `encoded-more`; `append` has `encoded-joined`. The eight methods that call
  `op_index` have no such goal, and `bytes` writes nothing. For `new` and the derived `clone` the default tactic
  proves it.
- **Whole as a statement and not as a `Bool`.** The first version had a function to `Bool`. The prover knows the
  range of an argument as a statement, `index < 2 ^ 32` for a `u32` and the two bounds of an `i32`, and with `Whole`
  in the same form the facts are the proof as they are.
- **Trials.** Four of the encoder, 4 to 32 seconds, and two of the tool, 97 and 27 seconds, before both passed.
- **The base moved twice** while the step was made: step A2 was merged and step A3 got its pull request. The
  step's one commit was then put on top of that pull request's branch; it had been pushed nowhere.

## The checks

On 4 cores and 15 GiB, from `rattle/`. The base that was built alone for this is `wasm-backend-proof-a3` at
`d5ce378ab`. The branch has one commit more, `62813cb75`, which changes one sentence of `BACKEND.md`; this step is on
top of it.

| Check | `d5ce378ab` | With this step |
|---|---|---|
| `bazel run //tools/wasm/encoder:wasm_encoder.dev` | | passes its trial, 4 to 9 s, and 32 s once after an edit of the spec |
| `bazel run //tools/wasm:mir_to_wasm_proved.dev` | | passes its trial, 27 s |
| `bazel build //tools/wasm/encoder/...` after an edit | | passes, 31 to 41 s, with the tests and their harness's verdict |
| `bazel build //tools/wasm/...` after it | passes, 138 s | passes, 105 to 143 s; it checks `mir_to_wasm_proved` and builds every module |
| The sha256 of each module (47 of canisters, 193 of tests) | 240 | 240 of 240 the same |
| `bazel test //tools/wasm/...` | 311 of 311 pass | 311 of 311 pass |
| `tools/wasm/tests/check.sh` | 397 `ok`, no `FAILED` | 397 `ok`, no `FAILED`, the same lines |

The 240 modules of `d5ce378ab` are also the same bytes as those of `8956df5a4`, the base of step A3's checks. So
that pull request's branch, on which nothing had been built, gives the modules that step A3 was checked with, and
its tests and `tests/check.sh` pass.

**Not run:** `canisters/check.sh`, `canisters/measure.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`.
This machine has no PocketIC. The modules that they would install are the same bytes as before.

### Planted mistakes

Each was put in alone, `bazel build` was run on `//tools/wasm/encoder:wasm_encoder` or on
`//tools/wasm:mir_to_wasm_proved`, and the file was put back. All 32 are refused: the 17 in the encoder in 13 to 21 s
each, the 15 in the tool in 51 to 82 s each.

| Where | Mistake, one build each |
|---|---|
| `Code::op`, `op_index`, `begin`, `memory` | the `requires` taken out, one at a time |
| `Code::op` | claims the bytes of a `Begin` |
| `Code::begin` | no block type |
| `Code::memory` | the offset left out |
| `Code::memory_fill` | no prefix `0xfc` |
| `Code::i32_const` | the number left out |
| `Code::append` | one byte more |
| `Code::new` | starts with the byte `0x06` |
| A new method of `Code` | writes any byte that it is given; lends the buffer as `&mut Vec<u8>` |
| The answer of `op_index` | names a `Plain` instruction |
| The spec | an index has to be below 2^16; an `i32` number at most 2^31 - 2; `memory.copy` with one zero |
| `Lowering::begin` | the `requires` taken out |
| The tool's `proofs/Invariants.antt` | the loop of `compare_bytes` with the invariant `⊤` |
| `compare_bytes` | `call` as the second opcode of its array |
| `statement`, a block of MIR | opened with `end`, through `Lowering::begin` |
| `load` | a pointer loaded with the opcode of `i64.add` |
| `variant` | a tag of 8 bytes read with the opcode of `i64.const` |
| `write_tag` | a tag of 1 byte stored with `0x3f`, `memory.size`, the byte after the last store |
| `prologue`, where it writes `unreachable` | `op` with `i32.const`; with `block`; with `0x06`; with `0xc5`, the byte after the last plain opcode; with `0x44`, `f64.const`, the byte before the first numeric one; with the prefix `0xfc` |
| `src/kept.rt`, the check of the version | `br_if` through `op`; `if` through `op` |

Of the 32, 19 are refused with "`NAME` has goals that its tactic doesn't prove" and nothing else: the 15 in the tool
and 4 in the encoder. The other 13 touch a goal with a written answer, which no longer fits: a fact that it names is
gone, or a type differs. A goal that is not proved does not by itself show that the claim is false. Here each claim
is false: a `Code` could hold bytes that are no whole instructions, or a method would append other bytes than its
clause says. The two bounds of the spec show one side only. A bound that is tighter than the type of the argument is
refused; a looser one is a weaker claim and would pass.

A 33rd was refused and is not counted, because it is no mistake: a new method `nop` that writes the byte `0x01` and
has no proof. Its claim holds. The build refuses it all the same, since the default tactic does not prove the
invariant: a new method of `Code` that writes the bytes needs an answer that names its instruction.

The first 30 were run on the step as it stood on step A3's `d8dcbb0c6`, before it was put on the pull request's
branch. Seven were run on it there: the two new methods and `nop`, and four of the 30 again, with the same result.
Between the two states no file of the encoder or of the tool's `src/` differs.

## For `BACKEND.md`

What the document says at `62813cb75`, with step A3 taken in, that this step makes out of date. The mark for the
step would be "(proof A4)".

| Where | What it says | What is true with this step |
|---|---|---|
| Section 0, the status | The steps of the proof end with A3, and the marks with "(proof A3)" | Step A4 makes the instructions values of a type in the spec, proves that every `Code` holds whole instructions, and proves that the tool passes an opcode of the right form at each call. No module changes. A mark for it is missing |
| Section 1, the row "The tool is in the Rust dialect, and proved only to be safe" | "No function of the tool's `src/` has one" | One has: `Lowering::begin` asks for the opcode of `block`, `loop` or `if`. And each call of `Code::op`, `begin` and `memory` in the tool is proved to pass an opcode of that method's form |
| Section 2.5, the cost of the proved crates | "after an edit of the encoder, 22 to 46 seconds for it and its tests, and 3 to 11 seconds for its trial" | Still right: 31 to 41 seconds and 4 to 9 here. New: the tool's trial, `bazel run //tools/wasm:mir_to_wasm_proved.dev`, took 97 and 27 seconds, and a refused build of `mir_to_wasm_proved` after an edit of `src/` 51 to 82 |
| Section 3, the table of parts, the row `encoder/` | `specs/Instructions.antt` is "the bytes of the instructions that `Code` writes"; `lemmas/` is "how the encodings unfold, and the round trips" | `specs/Instructions.antt` has the instructions as values of a type, their bytes, which opcode has which form, and what a whole instruction is. `lemmas/` also has `Whole.antt`: whole instructions stay whole when more are written after them |
| Section 3, the table of parts, the row `proofs/Lib.antt` | The tool's `proofs/` has the default tactic and nothing else | It also has `proofs/Invariants.antt`, with the invariant of the one loop in `compare_bytes` that takes its opcodes from an array |
| Section 3, "What the prover checks", the first point | "every call meets the `requires` of what it calls, those of the compiler's crates included" | Also those of the encoder, which are new: `op`, `op_index`, `begin` and `memory` ask for an opcode of their form |
| The same, the point on the methods of `Code` | "Not proved: that the spec is WebAssembly's binary format, and that an opcode given to `op`, `op_index`, `begin` or `memory` fits that method" | The second is proved. The four methods ask for it, and each call meets it: 291 in the tool, 25 in the encoder's tests, 8 in `Code`. `Code` has an invariant: its bytes are those of whole instructions, one after the other. `bytes` hands it to other crates. Each `ensures` names its instruction as a value, `specs.instruction (specs.Plain opcode)` and the like |
| The same, the point on what is not proved of the module's spec | "A function's code is bytes in it, not instructions" | It is still bytes in `specs.body`. But those bytes are a `Code`'s, so they are whole instructions. What is not proved: that the bytes give the list back, that blocks are closed, and that a function is valid |
| Section 14, the point on the encoder | "with a contract on every function that is written in its `src/lib.rt`, and with `encode` equal to the spec's bytes of a module" | And with the invariant of `Code` |
| Section 15, R33 | "The build does not enforce this: a new method without them passes" | The build enforces a part since this step. A method that writes or lends the bytes of a `Code` has the invariant as a goal, which the default tactic does not prove, so a new method needs an answer in `proofs/Lib.antt` that names its instruction. `#[total]` and the `ensures` are still not enforced |
| Section 15, the rules | Has no rule on the opcodes | Two would fit. A method of `Code` that takes an opcode has a `requires` on its form. And a call that the prover refuses is met in the tool, with a `requires` or an invariant, never by a wider table in `specs/Instructions.antt`: a table is the spec |
| Section 18.1, the row "No theorem about a module" | "and no function of `src/` has a contract"; the list of what is proved ends with the bytes of a module | One function of `src/` has a `requires`. Add to the list: and that the code of every function is whole instructions. Still no theorem that a module keeps a program's meaning |
| Section 18.2, "Proof" | "The instructions as values are not done … which puts a goal on each of the tool's 295 calls of the three, so it is a step of the tool's proof … Which of the two comes first is not decided" | The instructions as values are done as far as this file says. The 295 goals cost a `requires` and a loop invariant. Open now: a reader for instructions, with which a `Code` would be its list in a clause; the reader for the module; that blocks are closed. Then the instruction sequences of the operators |
| Section 19, the table of steps | Has no row for this step | A row "proof A4": the instructions as values of a type in the spec; every `Code` holds whole instructions, by an invariant; the four methods that take an opcode ask for one of their form, and the tool is proved to pass one, with the first clause in `src/`; no module changes; this file |

Not out of date: R3. The four `requires` are new claims with every call proved, and nothing was weakened or left
unproved ("The four `requires`"). Section 16 neither: this step adds no test, and the counts are those of the
document, 311 tests and 397 `ok` lines.

## What comes next

- **The instruction sequences of the operators**, the next step in `BACKEND.md`. A function of the lowering can now
  say what it appends as `specs.instructions [ … ]`, a list of values, and the lemma `instructions-append` joins two
  such claims. These are contracts in the tool's `src/`, where the upgrades are also written, so the step wants a
  word with that session on which functions come first.
- **A reader for instructions.** A function of the spec that reads the bytes of whole instructions back into the
  list, with the round trip. With it a `Code` can be its list in a clause, and "the list of a `Code`" above goes
  away. It is also a check of the four tables that is not a reading of them.
- **A reader for the module**, as step A3's notes have it. With the reader for instructions it reads a whole module.
- **Nesting.** That the blocks of a function's code are closed when `Function::body` adds the final `end`. It is a
  claim about the lowering's `frames`, which already counts them.
