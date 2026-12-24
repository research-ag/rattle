# Proof, step A2: notes

Every method of the encoder's `Code` ends, never panics, and appends the bytes that a spec gives for its instruction.
Only `encoder/` changes, no body of a function changes, and no module changes. The work is on top of step A1
(`NOTES-proof-step-a1.md`), which is merged into `wasm-backend` at `7a9bb2524`.

## What is claimed

In `encoder/src/lib.rt`, each of the 21 methods of `Code` is `#[total]` and has an `ensures`:

| Method | `ensures` |
|---|---|
| `new()` | `result.bytes ≡ []` |
| `bytes(&self)` | `result.now ≡ self.now.bytes` |
| `op(opcode)` | `self.new.bytes ≡ self.old.bytes ++ [ opcode ]` |
| `op_index(opcode, index)` | `… ++ specs.indexed opcode index` |
| `i32_const(n)`, `i64_const(n)` | `… ++ specs.i32_const n`, `… ++ specs.i64_const n` |
| `local_get`, `local_set`, `local_tee`, `global_get`, `global_set`, `call`, `br`, `br_if` | `… ++ specs.NAME index`, the spec of the same name |
| `begin(opcode)` | `… ++ specs.begin opcode` |
| `memory(opcode)` | `… ++ specs.memory_access opcode` |
| `memory_copy`, `memory_init`, `memory_grow`, `memory_fill` | `… ++ specs.NAME`, the spec of the same name |
| `append(other)` | `self.new.bytes ≡ self.old.bytes ++ other.now.bytes` |

The specs are in `encoder/specs/Instructions.antt`, 68 lines: the opcode of each instruction, an index as `uleb`, the
number of a constant as `sleb`, and the fixed bytes of the memory operations. It gives its numbers in its own right and
does not read the constants of `src/op.rt`, so a wrong constant there is refused. With `specs/Numbers.antt` it is what
has to be read and believed.

## The files

| File | Lines | What |
|---|---|---|
| `specs/Instructions.antt` | 68, new | The bytes of the instructions that `Code` writes |
| `specs/Lib.antt` | 5 added | The module, and its names for `specs.NAME` |
| `src/lib.rt` | 84 added, 21 removed | `#[total]` and an `ensures` on each method of `Code` |

There is no new line of proof. The crate's default tactic, which step A1 set, proves every goal.

## How it went

Each method is a few pushes of bytes and a call of a LEB128 writer or of `op_index`, so its goal follows from the
contracts of `Vec::push`, of step A1's `unsigned` and `signed`, and from how lists append. All 21 passed at the second
trial. The first stopped on a point of the Rust dialect: what a shared reference points to is `x.now`, so the clauses
of `bytes` and `append` say `self.now.bytes` and `other.now.bytes`.

## The checks

On 4 cores and 15 GiB, from `rattle/`, against `wasm-backend` at `7a9bb2524`, which was built again for this:

| Check | `7a9bb2524` | With this step |
|---|---|---|
| `bazel run //tools/wasm/encoder:wasm_encoder.dev` | | passes its trial, in 5 to 13 s |
| `bazel build //tools/wasm/encoder/...` after an edit | | passes, 37 s, with the tests and their harness's verdict |
| `bazel build //tools/wasm:mir_to_wasm_proved` after it | | passes, 99 s |
| `bazel build //tools/wasm/...` | passes | passes |
| The sha256 of each module (35 of canisters, 193 of tests) | 228, the same as at `f49408755` | 228 of 228 the same |
| `bazel test //tools/wasm/...` | | 305 of 305 pass |
| `tools/wasm/tests/check.sh` | | 397 `ok`, no `FAILED`, the same lines |

An edit of the encoder's `src/` makes the build check `mir_to_wasm_proved` again, since the tool's proof reads the
encoder's contracts. That is the minute and a half of an edit of the tool.

**Not run:** `canisters/check.sh`, `canisters/measure.sh` and `canisters/vectors.sh`. This machine has no PocketIC. The
modules that they would install are the same bytes as before.

### Planted mistakes

Each was put in alone, `bazel build //tools/wasm/encoder:wasm_encoder` was run, and the file was put back. All 24 are
refused, in 14 to 17 s each, with "`impl-Code-NAME` has goals that its tactic doesn't prove" for the method in the
first column.

| Method | Mistake |
|---|---|
| `new` | starts with one byte |
| `bytes` | gives an empty slice |
| `op` | pushes the opcode twice |
| `op_index` | writes the index with `signed` |
| `i32_const` | extends with zeros, `n as u32 as i64`; and, apart, the opcode of `i64.const` |
| `i64_const` | writes the number with `unsigned` |
| `local_get`, `local_set`, `global_get`, `global_set`, `call`, `br`, `br_if` | the opcode of another instruction, one mistake each |
| `local_tee` | `LOCAL_TEE` is `0x23` in `src/op.rt` |
| `begin` | the block type 0 for `0x40` |
| `memory` | one byte after the opcode, not two |
| `memory_copy` | the operation of `memory.fill` |
| `memory_init` | one index missing |
| `memory_grow` | memory 1 |
| `memory_fill` | a second index |
| `append` | appends its own bytes |
| `call`, in the spec | `0x11` for `0x10` |
| `memory_copy`, in the spec | one index missing |

A goal that the tactic does not prove is a refusal; by itself it does not show that the claim is false. Here each
claim is plainly false: the bytes differ for some argument, such as the index 64 with `signed`, or -1 extended with
zeros.

## What it is not

- **The specification of WebAssembly.** That `specs/Instructions.antt` is the binary format is not proved. It rests on
  reading the file, on the encoder's golden tests and on `wasm-tools`, which reads every module of the tests.
- **That an opcode fits its method.** `op`, `op_index`, `begin` and `memory` take any byte. `op(0x20)` writes a
  `local.get` without its index, and the contract says only that the byte `0x20` is appended. The tool chooses the
  opcodes; that it chooses right comes with the instructions as values.
- **The rest of the encoder.** `ValType::byte`, `count`, `length`, `section`, `value_types`, `Memory::pages`,
  `Function::body`, the three `module` functions and `encode` have no contract. `Code`'s derived `clone` and `fmt` are
  as they were.
- **The tool.** No function of `src/` has a contract. The tool's proof now sees the encoder's contracts as facts and
  still passes as it is.

## A method of `Code` without a contract

The build does not ask for one. A new method without `#[total]` and `ensures` passes: it is checked for undefined
behaviour as before step A1, and nothing is known of its bytes where it is called. So this is a rule to keep by
hand: every method of `Code` has `#[total]` and an `ensures` on the bytes that it appends, and those bytes are named in
`specs/Instructions.antt`.

The upgrades' step 2 (`wasm-backend-upgrades` at `370a5a74c`) adds `Code::memory_size`. It is not in `wasm-backend`, so
this step has nothing for it. Whichever of the two is merged second owes it these lines. In `specs/Instructions.antt`:

```antt
-- `memory.size` of memory 0.
abbrev pub memory_size : List ℕ
memory_size = [ 0x3f, 0x00 ]
```

`memory_size` added to the names that `specs/Lib.antt` takes from `Instructions`, and in `src/lib.rt`:

```rattle
    #[total]
    pub fn memory_size(&mut self)
        ensures { self.new.bytes ≡ self.old.bytes ++ specs.memory_size }
    {
```

That was tried on a merge of this step with `370a5a74c`, which was not kept. The merge has no conflict. Without the
lines the prover passes; with them it passes too, and refuses `MEMORY_SIZE` as `0x3e`. `bazel build //tools/wasm/...`
passes, 311 of 311 tests pass, and all 240 modules of that branch are the same bytes as on `370a5a74c` alone, which was
built for the comparison. `tests/check.sh` was not run on that merge.

## What the tool can do with it

Tried and not kept, since this step does not touch `src/`: two methods of the lowering got a contract on the bytes
that they write, and `bazel run //tools/wasm:mir_to_wasm_proved.dev` passed its trial. No build was run on it.

- `begin`, one call of `Code::begin` and a push on another field: `ensures { self.new.code.bytes ≡
  self.old.code.bytes ++ [ opcode, 64 ] }` under `#[total]`, with no proof.
- `skip_if_empty`, four calls: `… ++ [ 2, 64, 32 ] ++ uleb self.old.t64 ++ [ 80, 13, 0 ]`. The tool's tactic, the
  compiler's `usual`, leaves that goal. One answer closes it, a single `grind` with the `ensures` of the four calls,
  `known.end-self` and `append_assoc`.
- A clause of the tool names the encoder's spec after `ghost { from Rattle.wasm_encoder.specs.Numbers use uleb };`.
  An answer in the tool's `proofs/Lib.antt` needs that file to start with the lines `from RattleGenerated.Prelude use
  ThisTarget` and `mod proofs ⦃this_target : ThisTarget⦄ where`.

So a sequence of instructions in the tool costs a clause and, past one call, one short answer. Whether a default
tactic with `append_assoc` saves the answers was not tried.

## For `BACKEND.md`

What the document says at `7a9bb2524` that this step makes out of date. The mark for the step would be "(proof A2)".

| Where | What it says | What is true with this step |
|---|---|---|
| Section 0, the status | "Step A1 of the proof comes with the branch `wasm-backend-proof-a1`" | Step A1 is merged. Step A2 gives every method of `Code` a contract and changes no module. A mark for it is missing |
| Section 1, the row "The tool is in the Rust dialect, and proved only to be safe" | "Contracts of their own have only the encoder's two LEB128 writers so far" | And the 21 methods of `Code` |
| Section 2.5, the cost of the proved crates | "after an edit of the encoder, about 30 seconds for it and its tests", "3 to 9 seconds for its trial" | 37 seconds, and 5 to 13 for the trial. An edit of the encoder's `src/` also checks `mir_to_wasm_proved` again, the minute and a half of an edit of the tool |
| Section 3, the table of parts, the row `encoder/` | `specs/` is "LEB128 and its readers, in `specs/Numbers.antt`" | Also the bytes of the instructions that `Code` writes, in `specs/Instructions.antt` |
| Section 3, "What the prover checks", the point on contracts | "Contracts of their own have only `unsigned` and `signed`" | Also every method of `Code`: `#[total]`, and it appends what `specs/Instructions.antt` gives for its instruction; `new` gives no bytes and `bytes` gives the bytes. That the spec is the binary format is not proved, and neither that an opcode given to `op`, `op_index`, `begin` or `memory` fits the method |
| The same, the next point | "No other function has a contract" | True of what is left: `ValType::byte`, `count`, `length`, `section`, `value_types`, `Memory::pages`, `Function::body`, the `module` functions, `encode`, and all of `src/` |
| Section 14, the point on the encoder | "with contracts on the two LEB128 writers so far" | And on every method of `Code` |
| Section 15, the rules | R3 names the prover's settings and, since A1, contracts and `#[total]` | A rule is missing that the build does not enforce: every method of `Code` has `#[total]` and an `ensures` on the bytes that it appends, with the bytes named in `specs/Instructions.antt`. A new method without them passes the build |
| Section 18.1, the row "No theorem about a module" | "the encoder's LEB128 writers are total and write what their spec gives" | Add: and every method of `Code` |
| Section 18.2, "Proof" | "Next comes each method of `Code` with an `ensures` on its bytes", and "`NOTES-proof-step-a1.md` says what comes next" | That is done. Next are the instructions and the module as values, with `encode` equal to the spec's binary form. This file says what comes next |
| Section 19, the table of steps | Ends with the row "proof A1" | A row "proof A2": every method of `Code` total, with an `ensures` on the bytes that it appends; the spec of those bytes; no line of proof; no module changes; this file |

Not out of date: section 16. No test was added and the counts are the same, 305 tests and 397 `ok` lines.

## What comes next

Step A3, in the order of `BACKEND.md`: the instructions and the module as values in the spec, a function of the spec
that gives a module's bytes, and `encode` equal to it. On the way are the encoder's helpers, `count`, `length`,
`section`, `value_types` and `Function::body`. Unlike this step it has loops and `Option` results, so it will need
invariants and answers; nothing of it was tried.
