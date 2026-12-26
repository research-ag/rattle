# The WebAssembly backend for Rattle

> **This file is a record and is not kept up.** It was the complete specification of the backend on `main` until 2026-12-26, and it is here as it was on that day, at `f8fcd1349`. On `main` its short form is the page [`docs/internals.md`](docs/internals.md), and the other pages of `docs/` say how the tool works and how to use it.
>
> Three places were already out of date on that day, by a run of every check on `main` at `f8fcd1349`:
>
> - Section 16.4 gives each of the eight crossed runs 1154 cases. They have 1173.
> - The release sizes of `vault` in section 11, 50,677, 54,178, 60,391 and 54,872 bytes, are 50,767, 54,268, 60,481 and 54,959.
> - Section 0 says that the steps changed no module that existed. The fixes after the reviews of pull requests 64 and 65 changed 32 files of modules and dumps; every line that `measure.sh` prints stayed the same.

Specification of the whole backend, as it stands after step 9, the lowering of `Select` and the upgrade hooks `canister_pre_upgrade` and `canister_post_upgrade`.

## 0. About this document

**What it is.** One document that says what holds now for the whole backend. It describes the tool in `rattle/tools/wasm/` of the fork `research-ag/rattle-wasm` (named `research-ag/rattle` until 2026-12-23) on the branch `wasm-backend` at `015097f6e`, the merge of pull request 56, which has steps 5 to 7 of the upgrades that keep state, steps A8 to A13 of the proof, and step 8 of the upgrades (`9163a9644` and `e0511e7e8`, the two commits of its script, and `202feff6d` with its notes), which adds a check and changes no line of the tool, of the library or of a canister. Step 7 of the upgrades is `2504549a2`, `0a8431e17` after the review of its pull request, and `a4b167cd8` with its notes. Step 6 of the upgrades is `dad1cc528`, and `8f0fd6f56` with its notes. The counts of section 16 were taken on the tree of `e0511e7e8`, in one run: the build with the proofs passes there, the counts are 355, 397 and 5238, which are those of step 7 and the eight lines of the step's check, and each of the 323 files that are modules or dumps has the bytes that it had at step 7. The step's first commit, `9163a9644`, which has the four runs across `wasm-opt` alone, had 5234 in the same checks. Step 7 of the upgrades was counted on the tree of `0a8431e17`, which has `wasm-backend` at `31caf6efd` with step A13 of the proof: 355, 397 and 5230, the build with the proofs passes there, and each of the 311 files that were modules or dumps before the step has the bytes that it had. Before the review the counts were 355, 397 and 5154, at `0c52470c9`, which is without step A13 of the proof, and again at `92152f492`, which has it. Step 6 of the upgrades was counted on the code of `dad1cc528`, which is built on `wasm-backend` at `54a5fbe7b`, and again on its merge with `wasm-backend` at `6f0934514`, which has step A12 of the proof: 353, 397 and 4428, and each of the 311 files that are modules or dumps had the bytes that it had. Step 5 of the upgrades was counted the same way, on the code of `8184377ab` and again at `4763e43ed`, which has steps A10 and A11 of the proof merged in: 343, 397 and 3860. Its base, `wasm-backend` at `7464c7f2f`, was counted the same way just before, with the scripts of the canisters, which had not been run on `wasm-backend` since steps A8 and A9 of the proof: 329, 397 and 3425, the counts of step 4 of the upgrades at `7fae2283d`. Step A10 of the proof, which `wasm-backend` got after these counts, adds no test and no case, and changes no file of `src/`: with it, on `wasm-backend` at `7464c7f2f`, the build with its proofs passes, `bazel test` has its 329, `tests/check.sh` its 397 and `tests/machine.sh` its three lines, and each of the 270 modules has the bytes that it had; the scripts of the canisters were not run there. Step A11 of the proof adds none either, and changes no file of `src/`: with it, on the tree that `wasm-backend` has at `8cc6385ad`, the build with its proofs passes, `bazel test` has its 329, `tests/check.sh` its 397 and `tests/machine.sh` its three lines, and each of the 270 modules has the bytes that it had; the scripts of the canisters were not run there either. Step A12 of the proof adds no test and no case, and changes no line of a body in `src/`: with it, on `wasm-backend` at `54a5fbe7b`, the build with its proofs passes, `bazel test` has its 343, `tests/check.sh` its 397 and `tests/machine.sh` its three lines, and each of the 290 modules that were compared has the bytes that it had; the scripts of the canisters were not run there, and the modules that they install have the bytes that they had. Step A13 of the proof adds no test and no case either, and changes no line of a body in `src/`: with it, on its merge with `wasm-backend` at `2331adfb4`, the build with its proofs passes, `bazel test` has its 353, `tests/check.sh` its 397 and `tests/machine.sh` its three lines, and each of the 308 modules that were compared has the bytes that it had; the scripts of the canisters were not run there, and the modules that they install have the bytes that they had. The script of step A9 of the proof, `tests/machine.sh`, prints three lines that are in no count of section 16; it was not run for steps 5 to 7 of the upgrades, which change neither file that the script reads (R35). The numbers of section 17 were taken at `e47b7d39b`, in step 8; step 9, the lowering of `Select`, the upgrade hooks, the Candid crate, the first three steps of the upgrades and the fourteen steps of the proof each changed no module that existed, steps 3 to 6 of the upgrades changed only kept modules, of which section 17 measures none, and step 7 of the upgrades changed no module that existed, so they hold.

**Status on 2026-12-26.** Steps 1 to 9, the lowering of the intrinsic `Select`, which the library's sorts need, the upgrade hooks `canister_pre_upgrade` and `canister_post_upgrade`, the Candid crate with its demo canister, the first three steps of the upgrades that keep state, step 1 on the encoder, step 0 on the runner and step 2, with which `canister --kept` writes the first module of the tool that keeps a canister's state across an upgrade, steps 0, A1, A2 and A3 of the proof, which made the encoder and the tool's sources proved crates, gave the encoder's two LEB128 writers and every method of its `Code` a contract and proved the encoder's `encode` equal to a spec of a module's bytes, and the proof that the Candid decoder reads any encoder's messages as specified, are merged into the permanent branch `wasm-backend`. Step 3 of the upgrades that keep state, in which a kept module finds each kept static by its name, so that a new version can add a static and drop one, and the Candid crate's lemmas for a value that is sent and for what a receiver gets are merged there as well. Steps A4 to A7 of the proof are merged there too: the instructions are values of a type in the spec, and every `Code` holds whole ones (A4); the spec reads the instructions back (A5) and a whole module (A6); and the lowering is proved to append, for an operand and for a unary and a binary operator, the instructions that a description lists (A7). They change no module. Merged there as well is the Candid crate's lemma that what the encoder takes has its type. So is step 4 of the upgrades that keep state: the canister says which of its statics a kept module keeps, with the type `persist::Kept<T>`. It changes kept modules and no other module. Step A8 of the proof is merged there too: a spec says what the instructions of the lowering's descriptions do, and for most rows of the unary and the binary operators the list that the lowering appends is proved to leave the value that the language gives the operator. It changes no module. So is step A9 of the proof: each of the 70 instructions of that spec is run in wasmtime on chosen operands, 10,372 runs in all, and the prover checks that the spec computes what wasmtime gave. It is a test and not a proof, and it changes no module. Step A10 of the proof is merged there as well: for each of the six functions of the lowering that have a contract of step A7, it is proved from the function's own clause that, where the function returns, the code that it appended leaves the value that the language gives, for the rows of step A8. It is about a clause and not about a body, and it changes no module. Step A11 of the proof is merged there too: the shifts and the rotations, which step A8 left open, are proved to compute the language's operator, for every row and with an amount of any integer type, and the clause of `binary_of` for them is proved to give that value. It changes no module. Step 5 of the upgrades that keep state is merged there as well: a kept module checks the type of each kept static at an upgrade, by a fingerprint in the record, and the tool refuses a kept static of the canister whose type holds a pointer that is not a `Box`'s or a `Vec`'s. The record's format has the number 3, so a memory of steps 3 and 4 is refused. It changes kept modules and no other module. Step A12 of the proof is merged there too: the invariant that the WebAssembly locals hold the values of the MIR locals is stated, and an assignment to a local that is not in memory is proved to keep it, from the first clause of `Lowering::statement`. It changes no module. Step 6 of the upgrades that keep state is merged there too: a word of the command, `--keep NAME`, keeps a static or a thread local of the canister whose source has no mark; a kept module no longer keeps the library's list of the thread locals that were used, which mends a fault of steps 3 to 5; and the pointer check lets through the library's boxed slice and the `BTreeMap` of `std`. The record's format keeps the number 3, so a memory of step 5 is taken. It changes the kept modules of the canisters that have the library's heap, and no other module. Step A13 of the proof is merged there too: the type `Lowering` has an invariant on its table of the locals, which `lower` is proved to build and each method to keep. The theorems of proof A12 no longer take the two facts about the table as hypotheses, and take in their place that the class of the target has a WebAssembly type. It changes no module. Step 7 of the upgrades, the last of their plan, is merged there as well: four rows of the system API for stable memory, a crate `stable` that writes a canister's state there as a save and reads it back, and a word of the command, `--restores`, with which the guard of a kept module lets the canister's own `canister_post_upgrade` run in a new memory too. It is the way from a kept module to a module with another layout. It changes no module that existed. Step 8 of the upgrades, which came after the plan, came with pull request 56, which carried this version of the document: `canisters/check.sh` plays every case across `wasm-opt`, with each upgrade from a module without `wasm-opt` to a module after it, and back, and across the two paths in the same way, from a module of the default path to one of the plain path, and back. It changes no module and no case. What exists only since a step is marked with it, "(step 6)" to "(step 9)"; what the lowering of `Select` added is marked "(Select)", what the hooks' branch added "(post-upgrade)", what came with the Candid crate "(Candid)", what the steps of the upgrades added "(upgrades 1)", "(upgrades 0)", "(upgrades 2)", "(upgrades 3)", "(upgrades 4)", "(upgrades 5)", "(upgrades 6)", "(upgrades 7)" and "(upgrades 8)", and what the steps of the proof added "(proof 0)" and "(proof A1)" to "(proof A13)".

**What is on which branch.** Since 2026-12-26 the backend goes into `main` in parts, one pull request each, and this document describes them all. So on a branch that has not every part, some of what it says is about files that are not there:

| Part | What it is | Marked | A branch has it if it has | Where |
|---|---|---|---|---|
| The tool | Everything but the rows below: `src/`, the encoder, the runtimes, the test programs, the canisters, the scripts, the runner with its Candid text | | `src/main.rt` | `wasm-tool`, for `main` |
| Candid | `canisters/candid`, the canisters `candid_demo` and `candid_vectors`, `vectors.sh`, `vectors-spec.sh`, `docs/candid.md` | (Candid) | `canisters/candid/` | `wasm-candid`, for `main` after the tool |
| The proof | `specs/`, `lemmas/` and `proofs/` of the tool and of the encoder, `docs/proofs.md`, `tests/machine.sh` and `tests/machine.py`, the target `mir_to_wasm_proved`, the notes on the proof | (proof 0) to (proof A13) | `lemmas/` | `wasm-backend`, in the draft pull request 9. It is not finished |
| The history | The step documents of the next paragraph, but for the notes on the proof | | `SPEC.md` | `wasm-history` |

Where the proof is not there, nothing of the tool or of the encoder is proved: the encoder and its tests are built with `proved = False`, and a build checks none of the contracts, which stay in the sources and name specs that are not there. Every sentence here that something of them is proved, or that the prover or a proof's build refuses something, is about `wasm-backend`.

**The step documents stay.** Since 2026-12-26 they are on the branch `wasm-history`, but for the notes on the proof, which are beside the proof. `SPEC.md` (step 1), `SPEC-step-2.md` to `SPEC-step-6.md` and the `NOTES` files are history. They say why a thing was decided and in which order, and they hold the task lists, the probes and the real dumps. The code cites them by section number, so they are neither edited nor renumbered. Section 19 maps this document to them.

**Which one is right.**

- Where this document and a step document disagree, this document is right.
- Where this document and the code disagree, one of the two has a mistake. Find out which; do not assume.
- The interpreter is the definition of MIR. PocketIC is the definition of the Internet Computer. Where this document disagrees with either, they are right.

**How it changes.** A later step is a short task brief plus a change to this document, in the same pull request.

**Name in the repository.** `rattle/tools/wasm/BACKEND.md`. `SPEC.md` is step 1's specification and the code cites it, so that name was not reused. A step's task brief is `BRIEF-step-N.md`.

**The README and `docs/`.** The repository's `README.md`, at its root, introduces the tool in a page (the `README.md` of this folder points to it), and the pages of `docs/` say how it works and how to use it. Until 2026-12-26 those pages were the sections of the README; their text was moved as it was. They are written for a reader who uses the tool. This document stays the one that says everything, and where a page and this document disagree, one of the two has a mistake.

**Words.**

| Word | Meaning |
|---|---|
| the tool | The program `mir_to_wasm` |
| program | A crate with a `main`; its module exports `main` |
| canister | A library crate with entry points for the Internet Computer |
| instance | A function together with closed generic arguments; one Wasm function |
| default path | The MIR optimizer runs before the lowering |
| plain path | The MIR is lowered as the compiler wrote it |
| release build | Default path, then `wasm-opt`; the build that counts |
| class | How a MIR type is represented in Wasm (section 4) |
| slot | The place of an aggregate in a function's frame |
| refused | The tool ends with an error and writes no file |

MIR type names such as `U64` are written as MIR writes them. `K` is the number of imports of a module. `SP` is global 0, the stack pointer.

## 1. What the backend is

```
Rattle source ── compiler (unchanged) ──► one MIR file per crate
MIR files ── mir_to_wasm ──► module.wasm
module.wasm ── wasm-opt -O3 ... ──► the release build
```

Inside the tool:

```
read the MIR files
  → check entry points and imports        (canisters only)
  → run the compiler's MIR optimizer      (default path only)
  → walk from the roots and number the instances
  → lay out the statics
  → lower each instance to a Wasm function
  → encode the module
```

The decisions that shape it:

| Decision | Reason |
|---|---|
| The backend starts from MIR | MIR has structured control flow (`Block`, `Loop`, `Exit` by depth, `Cond`, `Switch`) and typed locals, which map almost one to one onto Wasm |
| It is a separate tool, not a step of the compiler | The compiler does not change. Nothing outside `rattle/tools/wasm/` changes. A rebuild of the tool takes seconds, one of the compiler most of an hour |
| The tool is written in Rattle and links the compiler's crates | No second MIR decoder; the layouts are the compiler's own |
| The tool is in the Rust dialect, and proved only to be safe | A backend that is proved to keep a program's meaning is a research project. In the Rust dialect a mistake of the tool panics instead of corrupting memory. The prover checks the tool's sources and the encoder for undefined behaviour and for the `requires` of every call (proof 0). Every function written in the encoder's `src/lib.rt` has a contract of its own, and `encode` is equal to a spec of the module's bytes (section 3; proofs A1 to A3). The instructions are values of a type in the spec, and a reader of the format in the spec reads `encode`'s bytes back as the sections of its `Module` (proofs A4 to A6). Of the tool's `src/`, 31 functions have a contract: 29 on the instructions that the lowering appends for an operand and for a unary and a binary operator (proof A7), and since proof A12 `rvalue`, on what it appends for those three kinds of rvalue, and `statement`, on what it appends for an assignment to a local. The type `Lowering` has an invariant on its table of the locals, which `lower` is proved to build and each method to keep (proof A13). For most rows of the unary and the binary operators, the list that the lowering appends is proved to leave the value that the language gives the operator, by a meaning of the instructions that is written in the spec and not proved to be WebAssembly's (proof A8). Each of its 70 instructions agrees with wasmtime on the vectors of `lemmas/Engine.antt`, 10,372 in all, which is a test and not a proof (proof A9). No contract of a function says what its instructions compute. But from the clause of each of six functions of the lowering it is proved that, where the function returns, the code that it appended leaves the value that stands for the language's result, for those rows and under their hypotheses on the operands (proof A10). The shifts and the rotations are among the rows since proof A11, every row of them. An assignment of such a value to a local that is not in memory is proved to keep the WebAssembly locals holding the values of the MIR locals, from the clause of `statement` (proof A12) |
| `usize` and pointers are 64 bits; one 64-bit memory | MIR fixes 8-byte pointers and the layouts are those of x86-64, so MIR is used unchanged. The Internet Computer runs 64-bit memories |
| Aggregates always live in memory | One representation for locals, arguments, results, fields and statics; a copy is a `memory.copy` |
| A shadow stack with one fixed frame per function | `WithStorage` needs addressable memory; a fixed frame makes `Exit` and `Return` simple |
| One Wasm function per instance | No tables at run time; the compiler's own bootstrap backend does the same |
| What the tool does not support, it refuses | It never guesses and never writes a module that it knows to be wrong |
| The same input gives the same bytes | Builds can be compared and cached |
| A canister is a library crate; entry points and imports are `extern "C"` items | No new attribute and no change of the front end |
| The optimizer in front is the compiler's, run once | Its work on MIR, where types and generics are known, cannot be done by `wasm-opt` |
| `wasm-opt` runs after the tool, outside it | The tool stays small; the scripts run it |
| The library's allocators are used as they are | No allocator is written for this backend |
| Pages come from a small runtime inside the module (step 7) | Wasm can only grow its memory. So the module itself keeps the pages that are given back and hands them out again |

## 2. Using the tool

### 2.1 Commands

| Command | Arguments | What it does |
|---|---|---|
| `list` | `MIR...` | Prints what each file holds. Follows nothing |
| `dump` | `CRATE MIR...` | Prints every reached instance of a program, default path |
| `dump-plain` | `CRATE MIR...` | The same, plain path |
| `compile` | `CRATE OUTPUT MIR...` | Writes the module of a program, default path |
| `compile-plain` | `CRATE OUTPUT MIR...` | The same, plain path |
| `dump-canister` | `MIR...` | Prints every reached instance of a canister, default path |
| `dump-canister-plain` | `MIR...` | The same, plain path |
| `canister` | `OUTPUT MIR...` | Writes the module of a canister, default path |
| `canister-plain` | `OUTPUT MIR...` | The same, plain path |

- `CRATE` is the name of the crate whose `main` is the program's root. A canister needs no crate name: its roots are found in the files.
- `MIR...` is the MIR file of the crate and of every crate below it. Every command needs at least one.
- A program or canister that maps pages also needs the MIR file of the page runtime (section 13.2) among them. The Bazel rules add it (step 7).
- `--kept`, right after `canister`, `canister-plain`, `dump-canister` or `dump-canister-plain`, asks for a kept module, which keeps the canister's state across an upgrade (section 11.10). Without it each command writes the bytes that it wrote before. Any other command takes `--kept` for one of its words (upgrades 2).
- `--drop NAME`, after `--kept` and any number of times, names a static that the memory may have and that the module does not keep: one that it leaves out, or since upgrades 4 one that it has without the mark (section 11.10). The name is the static's as the dump prints it, with its crate's name first. The tool refuses a name that the module itself keeps, a name of the library's, and a word without `::` (upgrades 3).
- `--keep NAME`, after `--kept`, any number of times and in any order with `--drop NAME`, names a static or a thread local of the canister that the module keeps though its source has no mark (section 11.10). The name is as the dump prints it: `counter::COUNT`, or `till::STATE::SLOT` for the thread local `STATE` of `access::thread_local!`. The tool refuses a name that the module does not have, a name of the library's, a name that the command drops too, and a word without `::` (upgrades 6).
- `--restores`, after `--kept` and in any order with `--drop NAME` and `--keep NAME`, asks for a guard that does not refuse a new memory: it calls the canister's own `canister_post_upgrade` after every upgrade, which then restores the state from stable memory or traps (sections 11.10 and 11.11). The tool refuses the word of a canister that has no `canister_post_upgrade` (upgrades 7).
- Anything else prints the usage text of nine lines.

### 2.2 Output and errors

- The exit status is success or failure, nothing else.
- All errors go to standard error, one per line. An unsupported form reads `error: {instance}: unsupported MIR: {text}`.
- Errors are collected and reported together, in this order: the walk's, the statics', the signatures', the lowerings'. The one exception is `error: more than 50000 instances`, which stands alone.
- An output file is written only when nothing failed. There is no fallback from the default path to the plain path.
- A dump command prints its dump even with errors. The error lines are in the dump and on standard error, and the status is failure. A dump does not lower, so it shows no lowering errors.

Messages about files:

- `error: can't read the arguments as UTF-8`
- `error: can't read {path}: {error}`
- `error: {path} is damaged, or is the wrong kind of file`
- `error: {path} was built with other limits than the files before it`
- `error: can't write {output}: {error}`
- `error: the module is too large`

`list` prints the path and then, indented by two: `fn {name}[ generic] ({types}) -> {type}`, `type`, `impl`, `thread local` or `static` with a name, `foreign {name}`, and the crossings as `export {symbol} by {name}`, `import {symbol} by {name}` or `crossing {role} by {name}`.

A dump starts with `instances: {n} of {m} functions`. For a canister the imports and exports follow: `imports: 3`, `  import 0 ic0.trap`, `exports: 1`, `  export {export name} = fn {number} {name}`. Then each instance comes with its generic arguments, terms, locals, slots, frame size and body, and at the end the statics, thread locals and table entries. If the module holds the page runtime, one line for each of its instances follows, in number order: `page runtime: fn {number} {name}` (step 7).

### 2.3 Bazel rules

Bazel commands run from `rattle/`. The rules are in `rattle/tools/wasm/defs.bzl`.

| Rule | Attributes | Result |
|---|---|---|
| `wasm_module` | `program`, `optimized` (default `True`) | `{name}.wasm`, by `compile` or `compile-plain`. The crate name is the target's name up to the first `.` |
| `canister_module` | `canister`, `optimized` (default `True`), `kept` (default `False`), `drops` (default none), `keeps` (default none), `restores` (default `False`) | `{name}.wasm`, by `canister` or `canister-plain`, with `--kept` when `kept` is set (upgrades 2), a `--drop` for each name in `drops`, which needs `kept` (upgrades 3), a `--keep` for each name in `keeps`, which needs `kept` as well (upgrades 6), and `--restores` when `restores` is set, which needs `kept` too (upgrades 7) |
| `wasm_refusal_test` | `program`, `error`, `optimized` | A test: the tool fails, writes no file, and `error` is one whole line of standard error |
| `canister_refusal_test` | `canister`, `error`, `optimized`, `with_runtime` (default `True`), `kept` (default `False`), `drops` (default none), `keeps` (default none), `restores` (default `False`) | The same for a canister, with `--kept` when `kept` is set (upgrades 2), a `--drop` for each name in `drops` (upgrades 3), a `--keep` for each name in `keeps` (upgrades 6) and `--restores` when `restores` is set (upgrades 7) |
| `crate_mir` | `crate` | The MIR files of the crate and of those below it |

The first four rules put the MIR files of the page runtime, `//tools/wasm/runtime:wasm_runtime`, after the crate's own on the command line (step 7). A kept module's command gets those of the kept runtime, `//tools/wasm/runtime:wasm_kept`, after them (upgrades 3). Only the tests of a canister without a runtime set `with_runtime` to `False`, which leaves out both.

Names: `{name}_wasm` is a module of the default path and `{name}_plain_wasm` one of the plain path. `{name}_test` is a refusal test on the default path and `{name}_plain` one on the plain path.

### 2.4 The four builds

| Mark in the scripts | MIR optimizer | `wasm-opt` |
|---|---|---|
| none: **the release build** | yes | yes |
| `no wasm-opt` | yes | no |
| `plain` | no | no |
| `plain, wasm-opt` | no | yes |

The `wasm-opt` call is the same everywhere:

```
wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory
```

`--optimize-instructions` has to be on the same command line as `-O3`. Given as a second call it runs at a lower level and makes some modules worse.

The release build is what a user gets. Every test, count and benchmark runs on it. The plain path stays as the reference and is tested too (rule R24), because no theorem covers the optimizer and because the optimizer folds most test programs into `main`, so only the plain path exercises the tool's own generics, calls and value passing.

### 2.5 What is needed to build and test

- An x86-64 Linux machine. The compiler builds and runs nowhere else. A first build of the compiler takes four to six hours; the release `rattle-build-3237c14` of the fork holds a built one.
- The tools below. No script checks a version; these are the ones the counts were taken with. The one pin is the runner's `pocket-ic = "=15.0.0"`. The runner also names the Rust crates `candid` 0.10.37 and `candid_parser` 0.4.4, for the Candid text of its cases (Candid), and `sha2` 0.10.9, for the hash of a module; `pocket-ic` depends on `sha2` already, so it is no new package (upgrades 0).

| Tool | Version | Used by |
|---|---|---|
| `wasm-tools` | 1.264.0 | validation, `handmade.wat` |
| `wasmtime` | 51.0.2 | running programs; the machine's instructions, in `tests/machine.sh` (proof A9) |
| `wasm-opt` (Binaryen) | 133 | the release build |
| PocketIC server | 15.0.0 | running canisters; path in `POCKET_IC_BIN` |
| Cargo | 1.97.0 | the runner |
| Python 3 | 3.10 or later | `canisters/vectors.sh` and `canisters/vectors-spec.sh` (Candid) and `tests/machine.sh` (proof A9), and nothing else. `tests/machine.py` was run with 3.11, 3.12 and 3.13, and not with 3.10 |

Every module passes `wasm-tools validate` without flags.

The proved crates of section 3 cost build time (proof 0). Measured on 4 cores and 15 GiB: once, on an empty cache, 8.5 minutes for the standard library's theorems and 16 minutes for the contracts of the compiler's crates below the tool; after an edit of `src/`, a minute and a half for `mir_to_wasm_proved`; after an edit of the encoder, 22 to 46 seconds for it and its tests, and 3 to 11 seconds for its trial, `bazel run //tools/wasm/encoder:wasm_encoder.dev` (proof A3). With the readers and the clauses of proofs A4 to A7 an edit of the encoder is 43 to 52 seconds and its trial 7 to 10; an edit of `src/` is 49 to 72 seconds for `mir_to_wasm_proved`, 8 to 22 for its trial, `bazel run //tools/wasm:mir_to_wasm_proved.dev`, and 80 to 85 for `bazel build //tools/wasm/...`. A trial reads a file of `lemmas/` only if a proof imports it; a build checks every file (proof A5). With the lemmas of proof A8 and the vectors of proof A9, a build of `mir_to_wasm_proved` after an edit of a lemma is 63 to 79 seconds, and its trial 7 to 14. With the lemmas of proof A12 a build after an edit took 58 to 78 seconds and a trial 7 to 26. In proof A13 a build took 62 to 73 seconds and a trial 8 to 35. An edit of the encoder's `src/` also checks `mir_to_wasm_proved` again, the minute and a half of an edit of the tool. On a machine of that size the first build needs `--jobs=2` or `--jobs=3`: the native link of `tests:refuses_four_gib` takes 12 GB.

## 3. The tool's parts

All paths are under `rattle/tools/wasm/`.

| File | Holds |
|---|---|
| `src/main.rt` | The commands, reading files, `list` |
| `src/types.rt` | Types and their classes. Every question about a type goes through an `Environment` and the one `layout::Types` table. `holds_cell` and `holds_one_of` walk a type for a part of one kind (upgrades 3, upgrades 4). `describe` writes the lines of a type that its fingerprint is the hash of, with the types' names from `names`, and `holds_pointer` looks for a pointer that none of `OWNERS` holds, four types of the library since upgrades 6; both give an error past `MOST_TYPES`, 1,024 types, since a type can name no end of them (upgrades 5). `Class::val`, `is_wide`, `is_signed`, `Class::is` and `same_int` have contracts (proof A7) |
| `src/owned.rt` | Wrappers over `Types` that give an error for a handle the table does not own; `arguments_of`, a type's generic arguments (upgrades 5) |
| `src/frame.rt` | The frame plan of a function |
| `src/program.rt` | The walk: instances, their numbers, the one resolver of calls |
| `src/lower.rt` | MIR to Wasm. Its functions for an operand and for a unary and a binary operator have contracts on the instructions that they append (proof A7) |
| `src/statics.rt` | Layout and bytes of statics and thread locals; `is_kept`, which says whether a kept module keeps one (upgrades 4); for each kept one the lines of its type, and an error for one of the canister's whose type holds a pointer (upgrades 5); what the command names after `--keep` is kept without the mark, and the library's list of the thread locals is not kept (upgrades 6) |
| `src/kept.rt` | A kept module: the areas, the record's head, the tool's own data with the slots, the descriptors and the names to drop, the data segment, the start function and the guard (upgrades 2, upgrades 3); `MARK`, the name of the type that marks what the canister keeps (upgrades 4); `fingerprint`, the hash of a type's lines (upgrades 5); `Words`, the names after `--drop` and after `--keep`, and `words`, which checks them; `LIST` and `is_list`, for the library's list of the thread locals; `LOCAL`, the name of the library's type of a thread local (upgrades 6); `restores` in `Words` and `Extra`, for the word `--restores`: `words` refuses it of a canister without a `canister_post_upgrade`, and the guard has its test only without it (upgrades 7) |
| `src/crossings.rt` | Reading the records of `extern "C"` exports and imports |
| `src/canister.rt` | Entry points, the system API table, which has fifteen rows since upgrades 7, imports and exports |
| `src/optimize.rt` | The one call into the compiler's optimizer |
| `src/dump.rt` | The text of a dump, and the type names used in errors; for a kept module the lines of each kept static's type and its fingerprint (upgrades 5), and `, on a new memory too` in the guard's line of a module with `--restores` (upgrades 7) |
| `proofs/` | With the proof only (section 0). `Lib.antt` has the default tactic for the goals of `mir_to_wasm_proved`: the compiler's `usual` (proof 0), since proof A7 with the lemmas `append-nil`, `append_assoc` and `laid-flat`, and six written answers; the fourth is for the end of `Lowering::statement` (proof A12), the fifth for a turn of the loop of `reverse_rounds` and the sixth for a turn of the loop of `lower` that builds the table of the locals (proof A13). `Invariants.antt` has the invariants of ten loops in five functions. Until proof A13 it had two: that of a loop of `compare_bytes`, which takes its opcodes from an array (proof A4), and that of `reverse_rounds` (proof A7). Since proof A13 the loop of `lower` over the classes, which builds the table, has `Building`, and nine loops say that the lowering at the loop's head still has a table as the invariant of its type says, the two of before among them: two of `switch`, three of `widening_mul`, two of `compare_bytes`, the one of `reverse_rounds`, and the loop of `lower` that copies the parameters in memory. `Steps.antt` (proof A10): 35 theorems, each from a function's clause as the compiler names it. Nineteen are about `operand`, `operand_of`, `unary`, `unary_of`, `binary` and `binary_of` (proof A10), six about `binary_of` and `binary` on a shift or a rotation (proof A11), and ten about `Lowering::statement` on an assignment (proof A12), which are restated since proof A13. It is the first file of `proofs/` that has theorems and not answers to goals; it is there and not in `lemmas/` because the lemma files are part of the spec, which cannot name the crate's clauses |
| `specs/` | With the proof only (section 0). `Lowered.antt`: what the lowering appends for an operand and for a unary and a binary operator, as lists of the encoder's instructions, with the Wasm type of each class; since proof A12 also what `rvalue` appends for those three kinds of rvalue (`Evaluates`) and what `statement` appends for an assignment to a local that is not in memory (`Sets`, `Assigns`, `Assigned`), and since proof A13 the words of the table of the locals: `Distinct`, which was in `Computes.antt`, `Covers`, `Below`, `Tabled`, and `Building` for the loop that builds the table. `Opcodes.antt`: names for 65 instructions of one byte (proof A7). `Machine.antt`: what 70 instructions do to a stack of `i32` and `i64` values and to the locals. `Computes.antt`: which WebAssembly value stands for a value of the language, and what it is for a list to push a value and to leave one (proof A8); `Computed` and `Supplied`: a call appended a list, and the list leaves, or pushes, the value that stands for a result (proof A10); the invariant on the locals `Holds`, with `operand_value`, `Moves` and `Updated` (proof A12); `Distinct` was defined here and is given on from `Lowered.antt` since proof A13 |
| `lemmas/` | With the proof only (section 0). `Laid.antt`: a sequence that is built piece by piece is the code before it and its pieces, `laid-flat` (proof A7). Twelve files on what the lists compute (proof A8): `Runs`, `Words`, `Normal`, `Arithmetic`, `Compare`, `Bitwise`, `Choice`, `Bools`, `Division`, `Unary`, `Constants` and `Table`. `Table.antt` has the theorems over the tables of 7.6 and the functions `covered` and `covered_unary`, which are `false` at each row of the descriptions `int_code` and `int_unary` that has no proof. `Engine.antt` (proof A9): written by `tests/machine.py` and not by hand, 5,890 lines; the vectors, which are the operands of an instruction with what wasmtime gave for them, a proof by `refl` for each list of them, and `every-row`. `Steps.antt` (proof A10): from `Emits` or `Appends` between two `Lowering` values to `Computed` or `Supplied`, and what the code of a constant and of a MIR local pushes; since proof A11 also from `Shifts` to `Computed`. Four files of proof A11: `Shifts.antt`, the amount of a shift, `Shl` and `Shr`; `Places.antt`, a number written by its places, and the rotation of a number that repeats a shorter one; `Rotations.antt`, the two rotations, on 32 and 64 bits and on 8 and 16; and `Shifted.antt`, the table `shift-agrees` over `shift_code`, which covers every row. Two files of proof A12: `Assigns.antt`, the invariant on the locals and what an assignment does to it; and `Meant.antt`, what the language's own account says of an assignment. One of proof A13: `Tables.antt`, a turn of the loop of `lower` keeps `Building` |
| `encoder/` | The crate `wasm_encoder`: sections, instructions, LEB128. `encode` takes a `Module` that names every part, and calls one function for each section, in the format's order, and `first_pages` for the memory's first size (proof A3); `module_with_table`, which the tool calls for every module but a kept one, is that without a start function, with active data and without custom sections (upgrades 1); a kept module goes through `encode` (upgrades 2). Beside `src/` the crate has `specs/` (LEB128 and its readers, in `specs/Numbers.antt`; the instructions that `Code` writes, in `specs/Instructions.antt`: their bytes (proof A2), the instructions as values of a type, which opcode has which form and what a whole instruction is (proof A4), and a reader of instructions with `code` (proof A5); the bytes of a module and of each of its parts, in `specs/Module.antt` (proof A3); a reader of a module's bytes by the format's grammar, the record `Sections` and what the sections of a `Module` are, in `specs/Reader.antt` (proof A6)), `lemmas/` (how the encodings unfold, and the round trips; `Whole.antt`, whole instructions stay whole when more are written after them (proof A4); `ReadBack.antt`, the round trip of the instructions and what is read from the bytes of a `Code` (proof A5); `ReadModule.antt`, each section's writer with its reader, and the module (proof A6); other crates may import them as `Rattle.wasm_encoder.specs.Lemmas.NAME`) and `proofs/` (the invariants, the loops' steps and the answers to the goals; since proof A3 also the lemmas for the sections, in `Sections.antt`) (proof A1) |
| `runtime/pages.rt` | The crate `wasm_runtime`: the page runtime (section 13.2). It is not part of the tool; its MIR is an input of the tool (step 7) |
| `runtime/kept.rt` | The crate `wasm_kept`: the kept runtime (section 11.10). It is not part of the tool either; its MIR is an input of the tool for a kept module (upgrades 3) |
| `defs.bzl`, `BUILD.bazel` | The rules of 2.3 and the tool's target |
| `tests/` | Test programs, their lists and `check.sh`; `machine.py` and `machine.sh`, which test the machine of `specs/Machine.antt` against wasmtime (proof A9) |
| `canisters/` | Test canisters, `ic0.rt`, `persist.rt` with the mark of what a kept module keeps (upgrades 4), `stable.rt` with the save in stable memory (upgrades 7), `cases.txt`, the runner, `check.sh`, `measure.sh`; the crate `candid`, with its own `NOTES.md`, and `vectors.sh` and `vectors-spec.sh` with `vectors_spec.py` (Candid) |

The tool is `rattle_binary(mir_to_wasm, proved = False, const_eval = True, logic = "//compiler:logic")`. It links these crates of the compiler: `foreign`, `layout`, `mir_library`, `backend`, `mir_optimizer`, `apply`, `codegen`, `base`, `file_header`, `encoding`, `goal_lemmas`, `limits`, `mir`, `pool`; and `//library/std` and `wasm_encoder`.

**What the prover checks (proof 0).** This is about a branch that has the proof (section 0); without it, nothing here is checked, and there is no `mir_to_wasm_proved`. Beside the tool is `rattle_library(mir_to_wasm_proved, const_eval = True, logic = "//compiler:logic", root = "src/main.rt")`: the same sources and the same list of crates, as a proved crate. `wasm_encoder` and its tests are proved crates too.

- Building them checks that no function has undefined behaviour and that every call meets the `requires` of what it calls, those of the compiler's crates included. Since proof A4 the encoder has such `requires` too: `op`, `op_index`, `begin` and `memory` of `Code` ask for an opcode of their form.
- Contracts of their own have `unsigned` and `signed`, the encoder's two LEB128 writers (proof A1). They are `#[total]`, so they end and do not panic, and they append `specs.uleb n` and `specs.sleb n`; the spec's readers read those bytes back as the same number. That the spec is WebAssembly's LEB128 is not proved: it rests on the golden tests and on `wasm-tools`.
- So has every method of `Code`, 22 of them (proof A2). Each is `#[total]`. A clause sees a `Code` as the list of its instructions, a `List Instruction` of the spec, read back from its bytes (proof A5): each method appends one value to that list, `[ specs.Plain opcode ]` and the like; `new` gives the empty list; `append` joins two lists; `bytes` gives `specs.instructions` of the list and says that each instruction is whole. Under that model `Code` has an invariant: its bytes are those of whole instructions, one after the other (proof A4). The spec has its own numbers, so a wrong constant in `src/op.rt` is refused. The four methods that take an opcode ask for one of their form, and each call is proved to pass one: at step A4, 291 calls in the tool, 25 in the encoder's tests and 8 in `Code` (proof A4). Not proved: that the spec is WebAssembly's binary format.
- So has every other function that is written in the encoder's `src/lib.rt` (proof A3). `encode` gives `specs.module_binary` of its `Module`: the header and thirteen sections in the format's order, as `specs/Module.antt` has them. It gives `None` exactly where the spec has no bytes: a length that does not fit the 32 bits that the format gives it; where the module gives no size, a memory with a negative stack top, or one whose size cannot be calculated in 64 bits, as the sum that gives the end of the data or the sum that rounds the memory's end up to a page passes 2^64 (the number of pages itself always fits); and an active data segment whose address does not fit an `i64`. The three `module` functions, the function of each section, `first_pages` and each helper have the like. All of them end. All but six never panic; `type_section`, `function_section`, `export_section`, `encode`, `module_with` and `module_with_table` can panic only where a sum of counts reaches 2^64, and say so with `panics_only_if`. A section that is added to `encode`, left out or changed without the spec is refused by the build. Where `encode` gives bytes, the spec's reader `specs.read_module` reads them as `specs.module_sections` of the `Module`: its types, imports, functions, table, memory, global, exports, start function, elements, data count, code, data and custom sections. `module`, `module_with` and `module_with_table` have the like. `Function::body` says that its instructions are whole, and the code section's function says so of all functions (proof A6).
- Not proved of the module's spec: that it is WebAssembly's binary format. The writer's spec was written from the code, section by section, and the reader from the format's grammar, by the same author (proof A6). A mistake that is in the code and in the writer's spec is found unless the reader shares it: twelve that were tried are refused. One that is in all three is not found by the prover: `0x6f` for a table's `0x70` passes it, and is found by one golden test and by `check.sh`. So the spec still rests on the golden tests and on `wasm-tools`. It does not say that a module is valid either: the writer's spec has bytes for a `Module` whose start function does not exist, and the reader checks no index and no type. A function's code is a list of instructions in the spec, and `specs.body` writes their bytes (proof A5). Not proved: what the reader of instructions does with bytes that are not whole instructions, that the tables of the opcodes are the format's, that blocks are closed, and that a function is valid.
- Of the tool's `src/`, 29 functions have a contract, with 36 clauses (proof A7): in `src/lower.rt` `operand`, `operand_of`, `constant`, `number`, `normalize`, `local`, `class`, `unary`, `unary_of`, `binary`, `binary_of`, `saturating`, `shift_amount`, `source`, `swap32`, `swap64`, `reverse_rounds`, `scratch`, `high_locals`, `high`, `signed_high`, `canonical`, `int_bits` and `bounds`; in `src/types.rt` `Class::val`, `is_wide`, `is_signed`, `is` and `same_int`. They say: where the function gives a result, the code has the list of `specs/Lowered.antt` more at its end, and the map of the locals, their classes and the scratch locals are as before. They do not say what the list computes, that there is a result where the description has a list, that a MIR type gets the class of its row (section 4), or that the appended code type-checks, and no other rvalue has a clause. Until proof A12 no caller of `unary` or `binary` had one either. The lists were written from the code, arm by arm, by the same author, so a mistake that is in both is not found. Besides the 29, `Lowering::begin` asks for the opcode of `block`, `loop` or `if` (proof A4). Since proof A12 two more functions have a contract, `rvalue` and `statement`, and `local` has a second clause, `class`: 31 functions with 39 clauses. Since proof A13 `statement` has a second clause, `table`: 40 clauses.
- For most rows of the unary and the binary operators, the list of `specs/Lowered.antt` is proved to compute the operator (proof A8, and for the shifts and the rotations proof A11; section 7.6 has the rows). `specs/Machine.antt` says what 70 instructions do to a stack of `i32` and `i64` values and to the locals: the 65 of one byte, `local.get`, `local.set`, `local.tee`, `i32.const` and `i64.const`. A division by 0 gives no state, and so do the signed division of the smallest number by -1, every other instruction, and an instruction whose operands are not on the stack. The lemmas say: if the operands' code pushes the values that stand for two numbers that fit the type, the list does not trap, leaves the value that stands for the language's result above what was on the stack, and keeps what was asked of the locals. The language's result is the compiler's own: `int_binary`, `binary_value` and `unary_value` of its specification of the language, through its maps `binary_op_of` and `unary_op_of`. No contract is added. Not proved: that the machine is WebAssembly's. It was written from the specification's text by the author of the lemmas, so a mistake in it that agrees with a mistake in the lowering would be proved, unless it shows on a vector of proof A9 (the next point). Its `clz`, `ctz`, `popcnt` and rotations use the language's own functions, so the rows of the counts say little more than that the sequence is the one instruction on the canonical value; that those functions are the instructions' is tested by the vectors, and not proved. The machine has no types, memory, control flow, calls or floats, and does not tell a trap from a sequence that is not valid. The lemmas are about the lists, not about a function of `src/`; proof A10 states them together with the contracts of proof A7 (the point after the next). That an operand's code pushes the value of its operand is a hypothesis, which a constant and a `local.get` meet; that a WebAssembly local has the value of its MIR local is proved nowhere. Where the language gives no result, which is an overflow in `Strict` mode, a division by 0 and the `Neg` of the smallest number, nothing is said of the code.
- The machine is tested against an engine, which is a test and not a proof (proof A9). `lemmas/Engine.antt` holds 10,372 vectors. A vector is the operands of an instruction and what wasmtime gave for them: a value, or a trap, of which there are 115. Each of the 50 instructions of two operands has 196, every pair of 14 values of its width; each of the 13 of one operand has 32 or 38; `select` has 30, `drop` 8 and the two constants 70; 17 short lists have `local.get`, `local.set` and `local.tee`; and `unreachable` has one, because the machine gives nothing for an opcode that it has no row for. An instruction of one byte is named by its opcode, the byte that the module has. The prover computes the machine on every vector and compares, in every build, and `every-row` says that the machine has no row of one byte without vectors. No build checks the other half: that the file says what wasmtime does is checked by `tests/machine.sh`, when someone runs it (section 16.4, R35). Someone who changes the machine and the vectors alike passes the build and fails the script. A mistake in the machine that shows on no vector is not found. Of 130 mistakes that were put into the machine one at a time, the vectors refuse 127, and no lemma of proof A8 refuses 30 of those, most of them in the shifts, the rotations and the extensions. Of the three that the vectors pass, a lemma of proof A8 refuses two, `i32.const` with a wrong wrap; the third passes the build: a local that was never set reading as 0. Not tested, because an engine does not run a module that is not valid: what the machine gives for an instruction whose operands are missing or of the wrong type, the wrap of a constant outside its type, and a local that takes a value of the other type. In the 17 lists the locals are given as 0 at the start, since the machine has no declaration of a local. wasmtime 51.0.2 is the only engine that was asked, with its two compilers and its interpreter; the specification's reference interpreter was not run. No sequence of the lowering is run, and nothing new is proved about the tool.
- For the six functions `operand`, `operand_of`, `unary`, `unary_of`, `binary` and `binary_of`, the contract of proof A7 and the lemmas of proof A8 are stated together (proof A10). `proofs/Steps.antt` has nineteen theorems of this step, each from the function's own clause. The main one, `binary_of-int-computed`, says of any call of `binary_of`: if the clause holds of `self`, the arguments and the result, the call returned, the operator takes no amount and `covered` lists its row, and the operands' code pushes the values that stand for two numbers that fit the type, then the call appended a list, the locals, the types and the scratch locals are as they were, and the list leaves the value that stands for what the language gives the operator on the two numbers, where it gives one. The clause is taken by the name that the compiler gives it, so it is the text of `src/lower.rt` and no copy: a clause that is changed there to say less is refused (R34), where before this step the build accepted `unary_of`'s with one more hypothesis. With constants as operands nothing is asked of the code. `binary_of-example` has no hypothesis but the clause and the return: every call for the wrapping sum of the constants 200 and 100 in the class of `U8` appends a list that, from any state, ends with the `i32` 44 above what was on the stack. With a MIR local as operand the hypothesis is `Keep`, which says what value its WebAssembly local has; nothing proves a `Keep` for a function's code yet, and it is the invariant that statements need. Not proved: anything about a body. The build proves that each function meets its clause (proof A7), and these theorems that the clause gives the value. That a function which was called and returned left the value follows from the two, and is a statement of the compiler's program logic that no proof makes yet: no caller's proof applies a theorem to its callee's clause, and no clause of `src/lower.rt` concludes it. The shifts and the rotations were outside until proof A11 (the next point), since these theorems ask for an operator that takes no amount, and the open rows of 7.6 stay open, since `covered` and `covered_unary` are hypotheses. `unary` and `binary` take a MIR type, and their theorems are for the class that the call returned or that the clause names: that a type gets that class is not proved, and neither is that the language's value of a `usize` is the one that the theorems speak of. Where the language gives no result, or the function gives an error, nothing is said. Of 43 mistakes that were put in one at a time, the build's trial refuses all; 20 of them take a hypothesis out of a theorem, which shows that the proof uses the hypothesis and not that the statement is false without it.
- The shifts and the rotations compute the language's operator (proof A11). `shift-agrees` in `lemmas/Shifted.antt` is about every row of `shift_code` on the eight integer types of at most 64 bits where the lowering has a list: `Shl` and `Shr` in `Strict` and in `Wrapping` mode, `RotateLeft` and `RotateRight`. It has no function like `covered`, so no row is left open. The amount may have any integer type, and nothing is asked of its value: the code takes its remainder by the width, and so does the language, except for a strict shift. For an amount of a type of 128 bits that says nothing: the lowering gives such a type no class, which is read from `src/types.rt` and not proved. A strict shift by a negative amount or by the width or more has no result in the language, and nothing is said of the code there, which is that of a wrapping shift. A rotation of 8 or 16 bits, where the lowering repeats the value's bits across an `i32`, is proved for any amount, with no case for each. Six theorems of `proofs/Steps.antt` state the table from the clause `shifts` of `binary_of` as the compiler names it, and from the clause of `binary`, in the way of proof A10, so the clause `shifts` is used by theorems now (R34). One hypothesis is new: the class of the amount, which the clause says is an integer's and does not name. That it is the one of some integer type is proved; which one is not. `binary_of-shift-example` is the second example with a closed result: every call for the rotation to the left of the constant 129 in the class of `U8` by the constant 9, where the amount's class was found to be the one of `U32`, appends a list that ends with the `i32` 3 above what was on the stack. A rotation of 32 or 64 bits says little more of the instruction than that the list is the one instruction, since the machine's `rotl` and `rotr` use the language's own function for a rotation. The same holds of `Shl` and `Shr` at those widths: the machine's `shl` and `shr_s` are written as the language writes the operator. That these are the instructions' is tested by the vectors of proof A9, and not proved. What is proved at those widths is the amount, which gives the remainder by the width when it is cast from any integer type, also from a negative number, and that the result stands for the language's value at an unsigned type as well as at a signed one. As in proof A10 the theorems are about a clause and not about a body, and the machine is that of proof A8. Of 54 mistakes that were put in one at a time, the build's trial refuses all. 11 of them take a hypothesis out of a theorem, which shows what the 20 of proof A10 show. The two that change the clause `shifts` are refused by a goal of `binary` as well, in files that this step does not change: the trial refused both on the tree before this step as well.
- An assignment to a local keeps the invariant on the locals (proof A12). `Holds` in `specs/Computes.antt` is the invariant: each MIR local whose value has a WebAssembly value that stands for it, a boolean or a number of an integer type of at most 64 bits, has a WebAssembly local, and that local has that value. Of a value that nothing stands for, such as an aggregate in memory, it says nothing. `Lowering::statement` and `Lowering::rvalue` get their first clause, and `Lowering::local` a second one, `class`: the class that it gives is the one that the table of the types has for the local. For an assignment to a local that is not in memory, `statement` appended what `rvalue` appended and then the `local.set`; `rvalue` says for an operand and for a unary and a binary operator what `operand`, `unary` and `binary` say, and nothing of the other 25 kinds of rvalue. From the clause of `statement`, nine theorems of `proofs/Steps.antt` show `Updated`: the appended code, run from WebAssembly locals that hold the values before the statement, does not trap, leaves the stack as it was, and ends with locals that hold the values with the result as the new value of the target. They are for a copy, for an operand, a unary and a binary operator on an integer and on a boolean, for a shift or a rotation, and for an operator on two locals. The hypothesis of proof A10 on the code of an operand is gone from them: they ask for the values of the operands in the language, and a constant's type is no longer asked for, since `constant-is-int` gets it from the value. The tenth, `statement-example`, has a closed result in its place: the sum of the locals 0 and 1, which have 200 and 100, wrapping in a `U8`, leaves the `i32` 44 in the WebAssembly local of the MIR local 2. `statement-assigns-locals-both` puts this beside the language's own account for an operator on two locals: from one set of hypotheses, the language's statement ends normally with the same new values (`lemmas/Meant.antt`, over `run_statement` of the compiler's `RattleDenotation`). That link goes in one direction, and it is shown in full for that case alone. Taken and not proved: until proof A13, that the target has a WebAssembly local and that no two MIR locals have the same one, and since then, in their place, that the class of the target has a WebAssembly type; the class of a type, as in proofs A10 and A11; for a binary operator on an integer type, that the operands' numbers fit the type, and for a shift or a rotation that the value does, which a value of that type should do and which nothing here proves; and that the invariant holds when a function starts. The theorems are about one call of `statement` on one assignment: `Lowering::body` has no clause, so nothing chains two statements in the tool, and `updated-twice` in `lemmas/Assigns.antt` is the lemma for that step. No theorem says that the value set has the Wasm type that the local was declared with: the body compares the two types, and the clause could not carry it. The machine is that of proof A8, with `local.get` and `local.set`. Of 79 mistakes that were put in one at a time, the build's trial refuses all. 32 of them take a hypothesis out of a lemma or a theorem, which shows that the proof uses it and not that the claim is false without it. None was put into `lower`, of which no clause spoke.
- The table of the locals is as those theorems took it (proof A13). The type `Lowering` has an invariant, the ghost field `tabled`, which says `Tabled types locals fp` of `specs/Lowered.antt`: no two MIR locals have the same WebAssembly local (`Distinct`), each MIR local whose class has a WebAssembly type has a WebAssembly local (`Covers`), and each local of the table is below the frame pointer's (`Below`). The invariant is a goal where a `Lowering` is made, which is one place, in `lower` after the loop that builds the table, and in each of the 59 methods that take `&mut self`, after each write or lend of a field, also where a method gives an error. The loop of `lower` has the invariant `Building`: the entries so far are distinct and below the next free local, and each class so far that has a WebAssembly type has an entry. `lemmas/Tables.antt` has the lemmas for a turn, and a written answer follows the `match` of the loop's body, arm by arm. `statement` gives the invariant on in its second clause, `table`, which is about the lowering that the call started from and has no condition, and the ten theorems of proof A12 take the two facts about the table from it. One hypothesis is in their place: that the class of the target has a WebAssembly type, which `Unit` and `Never` do not have. The body of `statement` gives an error unless the class that was found and the class of the target have the same WebAssembly type, but the clause cannot say so: the comparison gives the prover a boolean and no fact about it. `statement-example` now concludes that the MIR local 2 has a WebAssembly local, where it named one in a hypothesis. Not claimed: where the scratch locals are, `t32`, `t64`, `spare`, `extra` and those of a wide product; that the local in which the address of a parameter in memory arrives is given to no MIR local as well; that `types` has the classes of the function's locals, which `lower` fills by `types::class`, a function without a contract; that a MIR local with a WebAssembly local has a class with a WebAssembly type; the type of a WebAssembly local. `lower` still has no `ensures`, and `Below` is used by no theorem. That every `Lowering` meets the invariant rests on the compiler's rule for a ghost field. Of 66 changes that were put in one at a time, 63 are refused and the one that changes nothing passes. The two others pass and were marked as limits before the run: `t32` and `t64` as one local, and a parameter in memory that does not move the free local on. No line of a body changes.
- No other function of `src/` has a contract, and neither have the encoder's derived `clone`, `fmt` and `eq`. So of a module that is written it is proved that its bytes are the spec's for the `Module` that the tool built, and that the spec's reader reads them back as that `Module`'s sections; about the `Module` itself, only the above, for the instructions of an operand and an operator. For the functions of `src/` nothing is proved about panics or about ending: an overflow, an index out of range and a failed `unwrap` abort, which is defined behaviour.
- It is no claim about the tool's executable, which is still the unproved binary. What ties the two is that both targets take `src/` and one list of crates.
- It is a library because a proved binary gets a verdict, and a verdict on the tool would also check the proofs of every compiler crate below it. The compiler's crates are proved crates; this build uses their contracts and does not check their proofs again.
- The logic is `//compiler:logic`, because `backend`, `mir_optimizer` and `apply` are made in it, and a proof cannot mix two logics. `//compiler:backend_logic`, which the tool named before, is refused in a proved build.
- With the proof there, `bazel build //tools/wasm/...` and `bazel test //tools/wasm/...` build the proved crates, so a change that the prover refuses fails them; without it they check no proof of the tool or of the encoder. On a branch with the proof, `bazel run //tools/wasm:mir_to_wasm_proved.dev` and `bazel run //tools/wasm/encoder:wasm_encoder.dev` name the open goals in under a minute, without a verdict; the build is what counts.

A MIR file is read as: file header, versions, limits, then the encoded pair of a `codegen::Unit` and a `mir_library::Foreign`. All files of one run must have been built with the same limits.

## 4. Types and classes

Every MIR type has a class. The class says how a value is held.

| MIR type | Class | Wasm type | Size, alignment |
|---|---|---|---|
| `Unit` | `Unit` | none | 0, 1 |
| A declared type without variants, such as `!` | `Never` | none | 0, 1 |
| `Bool` | `Bool` | `i32`, 0 or 1 | 1, 1 |
| `U8`, `I8` | `Int` | `i32` | 1, 1 |
| `U16`, `I16` | `Int` | `i32` | 2, 2 |
| `U32`, `I32` | `Int` | `i32` | 4, 4 |
| `U64`, `I64`, `Usize`, `Isize` | `Int` | `i64` | 8, 8 |
| `RawPointer`, `NonNull` | `Pointer` | `i64`, the address | 8, 8 |
| Struct, tuple, enum, array | `Memory` | none; it lives in memory | from the compiler's layout |
| `MaybeUninit<T>` | The class of `T`; if that is `Memory`, the layout of the `MaybeUninit` itself | | |
| `U128`, `I128`, floats, SIMD | refused | | |

`specs/Lowered.antt` has the column of the Wasm types as `val`, and `Class::val`, `is_wide` and `is_signed` are proved to follow it (proof A7). That a MIR type gets the class of its row is not proved: `types::class` has no contract.

Rules:

- **Canonical form.** A narrow integer is held in an `i32` in canonical form at all times: zero-extended if unsigned, sign-extended if signed. Every operation that can leave that form normalizes its result. This keeps comparisons, divisions and shifts of narrow types right.
- **Layouts come from the compiler.** Sizes, field offsets, field order, padding, tags and niches are those of `//compiler/backend/abi/layout`, the same as the interpreter and the x86-64 backend use. A tag has 0, 1, 2, 4 or 8 bytes.
- **Alignment.** An aggregate aligned to more than 16 bytes is refused (`MAX_ALIGN`), as a local and as a parameter. Memory from an allocator can have any alignment.
- **Zero-sized aggregates** are `Memory` of size 0. They have a slot address, and a copy of one emits no copy.
- **Wide references** such as slices are aggregates of two words.
- **Function pointers** are of class `Pointer` and hold a table index (section 10.4).
- **A type is asked for through the instance's environment**, never by looking at a function's terms directly (rule R13). The same `Term(0)` is `U8` in one instance and a struct in the next.

## 5. Memory

A module has one memory, memory 0, with 64-bit addresses and no maximum. The Internet Computer allows a canister only this one.

| Addresses | Use |
|---|---|
| 0 to 65,535 | Nothing. No object ever has an address here |
| 65,536 to 1,114,111 | The stack: 1 MiB, growing down. `SP` starts at 1,114,112 |
| from 1,114,112 | The statics, then the thread locals (section 9) |
| the pages after those | The heap: the pages that the page runtime got from the host (section 13.2). They exist only after a `memory.grow` |

Constants:

| Name | Value | Meaning |
|---|---|---|
| `STACK_LIMIT` | 65,536 | Lowest address of the stack |
| `STACK_TOP` | 1,114,112 | First value of `SP` |
| `STATICS_BASE` | 1,114,112 | Address of the first static and of the data segment |
| `MAX_FRAME` | 1,048,576 | Largest frame |
| `FRAME_ALIGN` | 16 | Frame sizes are rounded up to it |
| `MAX_ALIGN` | 16 | Largest alignment of an aggregate |
| `MAX_INSTANCES` | 50,000 | Most instances of a module |
| `PAGE` | 65,536 | A Wasm page |

- The memory's first size is the pages up to the end of the data, at least up to the stack's top: 17 pages for a module without statics.
- Only the page runtime grows the memory (section 13.2, rule R31). Nothing shrinks it; Wasm has no way to.
- There is one global, `SP`, a mutable `i64`.

**A kept module** (section 11.10; upgrades 2 to 5) has the same stack, and two areas for its statics in place of the one run:

| Addresses | Use | In an upgrade that keeps the memory |
|---|---|---|
| 1,114,112 to 2,097,151 | The module area: the tool's own data, then the statics that are not kept, in the order in which the code reaches them, then the thread locals that are not kept, in that order too (upgrades 4) | Written again by each module |
| 2,097,152 to 4,194,303 | The kept area: the record's head of 32 bytes, then a block for each kept static, with its entry, its name and its bytes (section 11.10) | Kept |
| from 4,194,304 | The heap's pages | Kept, with the memory's size |

- Its memory's first size is 64 pages in every kept module, which is up to the heap's first page, whatever its data needs. The system grows a kept memory to the new module's first size where that is larger, so a size that depended on the module would move the heap's first page.
- The stack starts empty in every instance, because `SP` is a global and globals are new.
- The tool's own data is first in the module area, so that its addresses depend on nothing but the names of the kept statics and the names to drop: a slot of 8 bytes for each kept static, slot k at 1,114,112 + 8 k; a descriptor of seven words for each, six until upgrades 5; the names to drop; then the names, the texts of the tool's traps, and one word that is 1 while the instance runs on a memory that it found new (upgrades 3).
- The statics and, since upgrades 4, the thread locals that are not kept have the module area less the tool's own data. The kept area has 2,097,120 bytes after the head, for the kept statics with their entries and their names.
- The constants are in `src/kept.rt`: `KEPT_BASE` 2,097,152, `HEAP_BASE` 4,194,304, `PAGES` 64, `HEAD` 32 and `ENTRY` 72, which was 64 until upgrades 5.

## 6. Functions

### 6.1 Locals

The Wasm locals of a function, in order:

1. The result pointer, an `i64`, only if the result is of class `Memory`. It is local 0.
2. The parameters in order: an `i32` or `i64` by class; an `i64` address for `Memory`; none for `Unit` and `Never`.
3. The MIR variables that have a value, in order. Variables of class `Memory`, `Unit` and `Never` get no Wasm local.
4. `fp` (`i64`), `t32` (`i32`), `t64` (`i64`): the frame pointer and two scratch locals. Always all three.
5. Three more, `i64`, `i64`, `i32`, only in a function with a guarded fill or copy (section 7.9). (step 6)
6. Two more, `i64`, `i64`, only in a function with a `Wide` on a 64-bit type (section 7.8): for the high half of a product, or for the first sum of a carry form. (step 9)

The locals of 5 and 6 are added where the function first needs them, so the group that is needed first comes first.

Two facts about the table that this order gives are proved since proof A13, as the invariant of the type `Lowering` (section 3): a parameter or a variable whose class has a Wasm type has a Wasm local, and no two MIR locals have the same one. The theorems of proof A12 took them as hypotheses. `lower` still has no `ensures`. Not proved of this order: that the scratch locals, and the locals in which the addresses of the parameters in memory arrive, are apart from the table's.

A variable of an unsupported type is an error only where it is used. Its layout has to exist all the same: at entry the tool checks that every term of the environment has a value and that the result, each parameter and each variable has a layout, even in a branch that never runs. The interpreter does the same.

### 6.2 The frame

A function's frame has one slot for each MIR local of class `Memory`, parameters included, in order, and then one for each `WithStorage`, in the order in which the body names them. Each slot starts at its type's alignment. No slot is shared or reused. The size is rounded up to 16. A function with any slot, even of size 0, has a frame of at least 16 bytes, so that a zero-sized slot has a real address. A frame above `MAX_FRAME` is refused.

A slot's address is `local.get fp`, followed by `i64.const offset ; i64.add` unless the offset is 0.

Prologue, for a frame of `F` bytes; nothing if `F` is 0:

```
global.get 0 ; i64.const F+65536 ; i64.lt_u ; if ; unreachable ; end
global.get 0 ; i64.const F ; i64.sub ; local.tee fp ; global.set 0
```

So a function with a frame checks the stack on entry and traps with `unreachable` when it would pass `STACK_LIMIT`. A function without a frame has no check.

After the prologue each `Memory` parameter of a size above 0 is copied into its slot: slot address, `local.get parameter`, `i64.const size`, `memory.copy`.

Epilogue, before each `return`; nothing if `F` is 0:

```
local.get fp ; i64.const F ; i64.add ; global.set 0
```

Every body ends with an `unreachable` after its last statement.

### 6.3 The calling convention

| Class | As a parameter | As a result |
|---|---|---|
| `Unit`, `Never` | Not passed | No result |
| `Bool`, integers, pointers | By value, one Wasm value | One Wasm value |
| `Memory` | The `i64` address of the caller's slot. The callee copies it into its own slot on entry, so the caller's value never changes | A hidden first parameter: the `i64` address of the caller's target slot. The callee writes it at `Return`. No Wasm result |

- A Wasm function has at most one result. Multi-value is not used.
- A call pushes the target address if there is one, then the arguments in order, then `call`, then a `local.set` if the target has a value.
- The Wasm function index of instance `j` is `K + j`. An import has its own index below `K`.
- There are no wrappers. A program's instance 0 is `main` itself, exported as `main`; `main` has no generic parameters, no parameters and the result `U8`, so the export has type `() -> i32`. A canister's entry points are exported as they are, with type `() -> ()`.

## 7. Lowering

An instance is lowered as it is: the tool merges no instances, removes no branches and inlines nothing (rule R17). Code that can never run for an instance's types is lowered like any other, and a refused form in it refuses the instance.

In the tables `[x]` is the code that pushes operand `x`, and `w` stands for `i32` or `i64` by class.

### 7.1 Statements

| Statement | Wasm |
|---|---|
| `Assign(local, rvalue)` to a value | The rvalue, then `local.set`. Nothing is set for `Unit`. This is the clause of `statement` (proof A12) |
| `Assign` to a `Memory` local | The rvalue writes into the slot (7.5) |
| `Store(place, operand)` | The place's address, then `[operand]` and a store; a `memory.copy` for an aggregate |
| `Call` | Section 6.3 |
| `WithStorage(local, _, body)` | The slot's address, `local.set local`, the body. No code at its end |
| `Cond(test, a, b)` | `[test] ; if ; a ; else ; b ; end` |
| `Switch(test, arms, otherwise)` | A chain of `if`s, one per arm. An arm's test is `[test] ; const key ; w.eq` for each key, joined by `i32.or`. `otherwise` is innermost. No `br_table` |
| `Block(body)` | `block ; body ; end` |
| `Loop(body)` | `loop ; body ; br 0 ; end` |
| `Exit(depth)` | `br n`. `depth` counts MIR blocks and loops only; `n` counts every open Wasm frame |
| `Return(value)` | The value, or a copy to the result pointer (none for size 0); the epilogue; `return` |
| `Abort(_)`, `Unreachable` | `unreachable` |
| `Bulk` | Section 7.9 |

Every `block`, `loop` and `if` has the empty block type.

### 7.2 Operands

- `Copy(local)`: `local.get`. A `Memory` local is never pushed as a value.
- `Constant(ty, bits)`: `i32.const` or `i64.const` of the canonical value. `Unit` emits nothing. A constant of a pointer type is its bits. (step 6)
- `specs/Lowered.antt` lists what the lowering appends for an operand, and `operand`, `operand_of` and `constant` are proved to append it (proof A7). A constant of an integer type of at most 64 bits or of `Bool` is proved to push the value that stands for the language's constant, so `canonical` gives the language's number of the constant's bits; a `local.get` pushes what the local has (proof A8). So a call of `operand` or `operand_of` that returns on a constant supplied the language's constant, and on a MIR local the value that its WebAssembly local has (proof A10). Where the WebAssembly locals hold the values of the MIR locals, that is the value of the MIR local (proof A12, `held-local-pushes`).

### 7.3 Places, loads and stores

A place is `[pointer]` followed by its projections:

- `Field(variant, i)` adds the field's offset, unless that is 0.
- `Element(i)` and `Further(i)` add `[i] * size`. The multiplication is left out for size 1. The arithmetic wraps and nothing checks a bound. The index is a 64-bit integer.
- `Unaligned` emits nothing.

| Class | Load | Store |
|---|---|---|
| `Bool`, `U8` | `i32.load8_u` | `i32.store8` |
| `I8` | `i32.load8_s` | `i32.store8` |
| `U16` | `i32.load16_u` | `i32.store16` |
| `I16` | `i32.load16_s` | `i32.store16` |
| `U32`, `I32` | `i32.load` | `i32.store` |
| 64-bit integers, pointers | `i64.load` | `i64.store` |
| `Unit`, `Never` | `drop` | `drop` |

The alignment hint and the offset of every load and store are 0.

### 7.4 Rvalues into a value

`rvalue` has a clause for an operand and for a unary and a binary operator, which is what `operand`, `unary` and `binary` say; for the other kinds it has none (proof A12).

| Rvalue | Wasm |
|---|---|
| `Operand` | `[a]` |
| `Unary`, `Binary`, `Cast`, `TruncatingCast` | Sections 7.6 and 7.7 |
| `Extract(local, variant, i)` | The slot's address, the offset, a load |
| `VariantOf(local)`, `VariantAt(place)` | The address, then the tag is read and turned into the variant's number (below). Result `U32` |
| `Load(place)` | The address, a load |
| `AddressOf(place)` | The address |
| `SizeOf(ty)`, `AlignOf(ty)` | `i64.const` from the layout |
| `ConstValue(term)` | `i64.const` |
| `StaticPointer(id)`, `ThreadLocalPointer(id)` | `i64.const address`. For a kept static or thread local of a kept module: `i64.const slot`, `i64.load`, which is the address that the start function wrote into the static's slot (section 11.10; upgrades 3) |
| `FunctionPointer(target)` | `i64.const` of the target's table index (section 10.4) |
| `Intrinsic` | Section 7.8 |

Reading a variant: if the type has no tagged variant, the address is dropped and the result is the constant of the untagged variant. Otherwise the tag is loaded into `t64` (`i64.load8_u`, `i64.load16_u`, `i64.load32_u` or `i64.load`). The result starts as the untagged variant, or the first tagged one if there is none, and for each tagged variant a `select` replaces it when the tag equals that variant's number.

### 7.5 Rvalues into an aggregate

- `Operand(Copy)`: a `memory.copy` from slot to slot. Nothing if source and target are the same or the size is 0.
- `Construct(ty, variant, operands)`: each field is written at its offset, in order, then the tag if the variant has one. No temporary is used.
- `Extract`, `Load`: a `memory.copy` into the slot.
- `Intrinsic Repeat`, an array `[value; count]`:
  - If the value is a constant of class `Bool` or an integer of at most 8 bytes, and all bytes of the element are the same, the whole array is one fill: `[address of the slot] ; i32.const byte ; i64.const count * size ; memory.fill`. Examples are `[0u8; 64]`, `[0u64; 5]`, `[-1i32; 3]` and `[true; 2]`. A count of 0 gives a fill of 0 bytes. (step 8)
  - Otherwise `t64` counts from the length down to 0 and each round writes one element. Examples are `[0x0102u16; 3]`, whose bytes differ, an array of aggregates, and a value that is not a constant.
  - An element of size 0 writes nothing.
- `Intrinsic Wide(op, pair)`, integer arithmetic with two results: both are computed, and then each is stored into its field of the pair. Section 7.8 has the forms. (step 9)
- A copy needs equal sizes on both sides.

### 7.6 Operators

Operands are `Bool` or integers of the class of the operator's type. The table and the sequences of this section are also in `specs/Lowered.antt`, as lists of instructions, and the lowering is proved to append them where it gives a result (proof A7): `unary` and `binary` get the class and call `unary_of` and `binary_of`, which have the lowering, and `saturating` gets the type's largest and smallest value from `bounds`. That a list computes its operator is proved for the rows of the two tables at the end of this section, and for no other (proof A8). A sequence and its description change together (R34).

| Operator | Modes and types | Wasm |
|---|---|---|
| `Not` | `Bool`; integers | `i32.eqz`; xor with -1, then normalize |
| `Neg` | integers | `0 - a`, then normalize |
| `LeadingZeros`, `TrailingZeros`, `CountOnes` | integers | `w.clz`, `w.ctz`, `w.popcnt`; for 8 and 16 bits see below. The result has the operand's type, and the count of 0 is the width (step 6: `TrailingZeros` on `U32` and `U64`; step 9: the rest) |
| `SwapBytes`, `ReverseBits` | integers | Below (step 9) |
| `Abs` | `Wrapping`; signed integers | With `s = a >> (width - 1)`, an arithmetic shift: `(a xor s) - s`, then normalize. The smallest value stays itself (step 9) |
| `Add`, `Sub`, `Mul` | `Strict`, `Wrapping`; integers | `w.add`, `w.sub`, `w.mul`, then normalize |
| `Div` | `Strict`: integers. `Wrapping`: all but `I32`, `I64` | `w.div_s` or `w.div_u`, then normalize |
| `Rem` | `Strict`, `Wrapping`; integers | `w.rem_s` or `w.rem_u` |
| `BitAnd`, `BitOr`, `BitXor` | `Bool`, integers | `w.and`, `w.or`, `w.xor` |
| `Shl`, `Shr` | `Strict`, `Wrapping`; integers | The amount is converted to the value's Wasm type and masked with 7 or 15 for 8 and 16 bits. `w.shl` then normalize; `w.shr_s` or `w.shr_u` |
| `RotateLeft`, `RotateRight` | integers | The amount is converted as for a shift. On 32 and 64 bits: `w.rotl`, `w.rotr`. Wasm takes the amount modulo the width, as the specification of `rotate_right` does, so nothing is masked (step 8). On 8 and 16 bits the value is masked to its width and multiplied by `0x01010101` or `0x00010001`, which repeats its bits across the `i32`; then `i32.rotl` or `i32.rotr`, then normalize (step 9) |
| `Eq`, `Ne`, `Lt`, `Le`, `Gt`, `Ge` | `Bool`, integers | The signed or unsigned comparison. Result `Bool` |
| `ThreeWay` | integers | `(a > b) - (a < b)`. Result `I8` |
| `Min`, `Max` | `Strict`; integers | `[b][a][b][a]`, a comparison, `select` |
| `Add` | `Saturating`; `U64` only | `-1`, `a+b` kept in `t64`, `t64 <u a`, `select` (step 6) |
| `Sub` | `Saturating`; `U64` only | `0`, `a-b`, `a <u b`, `select` (step 6) |
| `Mul` | `Saturating`; `U64` only | `-1`, `a*b`, `a >u (-1 /u (b + (b == 0)))`, `select` (step 6) |
| `Add`, `Sub`, `Mul` | `Saturating`; every other integer type | Below (step 9) |

- **`Strict` mode has no check.** An overflow that the interpreter calls a fault wraps here. The same holds for an index out of range. A correct program has no faults; the two paths, and this backend and the interpreter, agree only for code without them.
- A division by zero traps through Wasm's own trap.
- `Div` in `Wrapping` mode on `I32` and `I64` stays refused: the smallest value divided by -1 traps in Wasm. The library's `wrapping_div` does not reach it, because it compares the divisor with -1 itself. Section 6.11 of `BRIEF-step-9.md` has a sequence for it.
- Operators on pointers are refused. `usize` counts as `U64`.

**Bit counts on 8 and 16 bits (step 9).** The masks make them right for signed types, whose canonical form has the sign in the upper bits.

| Width | `TrailingZeros` | `LeadingZeros` | `CountOnes` |
|---|---|---|---|
| 8 | `a or 256`, `i32.ctz` | `a and 255`, `i32.clz`, minus 24 | `a and 255`, `i32.popcnt` |
| 16 | `a or 65536`, `i32.ctz` | `a and 65535`, `i32.clz`, minus 16 | `a and 65535`, `i32.popcnt` |

**`SwapBytes` (step 9).** On 8 bits it is the operand. On 16 bits: `(a << 8) or ((a and 65535) >> 8)`, then normalize. On 32 bits: `(rotl(a, 8) and 0x00ff00ff) or (rotr(a, 8) and 0xff00ff00)`. On 64 bits the bytes are swapped in pairs and then the pairs in fours, with the masks `0x00ff00ff00ff00ff` and `0x0000ffff0000ffff`, and the result is rotated by 32.

**`ReverseBits` (step 9).** Three rounds swap neighbouring bits, then pairs of bits, then the halves of each byte, with masks of the patterns `0x55`, `0x33` and `0x0f`. Then the bytes are swapped as above. On 8 and 16 bits the 32-bit sequence runs on the `i32`, and its result is shifted right by 24 or 16 and normalized.

**Saturating arithmetic on the other types (step 9).** `MAX` and `MIN` are the type's largest and smallest value.

| Types | `Add` | `Sub` | `Mul` |
|---|---|---|---|
| `U8`, `U16` | The exact sum in the `i32`; `MAX` if it is above `MAX` | 0 if `a <u b` | As `Add`, with the product |
| `U32` | All ones if the sum is below `a` | 0 if `a <u b` | The product in an `i64`; all ones if it is above `0xffffffff` |
| `I8`, `I16` | The exact result in the `i32`, bounded from above by `MAX` and then from below by `MIN`, each with a `select` | The same | The same |
| `I32` | The same in an `i64`, on the sign-extended operands, then `i32.wrap_i64` | The same | The same |
| `I64` | With `s = a + b`: it overflows if `((a xor s) and (b xor s)) < 0` | With `d = a - b`: it overflows if `((a xor b) and (a xor d)) < 0` | It overflows if the signed high half of the product differs from the sign of its low half (section 7.8) |

On `I64` an overflow gives the bound on the side of the exact result: `(a >> 63) xor MAX` for `Add` and `Sub`, and `((a xor b) >> 63) xor MAX` for `Mul`. The results on narrow types are canonical, so nothing is normalized after them.

The sequences, instruction by instruction, are in section 6 of `BRIEF-step-9.md`, and the code follows them. They were run in an engine against a reference in big integers before the step was built, and the step's programs give the same numbers natively, in the interpreter and in Wasm.

**What is proved to compute its operator (proof A8).** For one of the eight integer types of at most 64 bits, two numbers that fit it, and operands' code that pushes the values that stand for them, the list of a row leaves the value that stands for the language's result, where the language gives one. For `Bool` the same holds of two booleans. For a shift or a rotation the second number is the amount, which may have any integer type and of which nothing is asked (proof A11). A row where the lowering refuses is not in the tables: nothing is said there. Section 3 has what the claim rests on. The claim is about the call as well (proof A10): where `unary_of` or `binary_of` returns on such a row, the code that it appended is the old code and a list that leaves that value, and the same holds of `unary` and `binary` with the class that the call had, an integer type's or `Bool`'s. With constants as operands nothing else is asked, and with MIR locals only what their WebAssembly locals have. For a shift or a rotation the same holds of `binary_of` and of `binary`, with one more hypothesis: the class of the amount, which the clause does not name (proof A11).

| Binary operator | Mode | Types | What the list leaves |
|---|---|---|---|
| `Add`, `Sub`, `Mul` | `Wrapping` | all eight | The result wrapped at the type |
| `Add`, `Sub`, `Mul` | `Strict` | all eight | The result, where it fits the type; the language gives none where it does not |
| `Div` | `Strict` | all eight | The quotient, where the divisor is not 0 and the quotient fits |
| `Div` | `Wrapping` | all but `I32` and `I64`, which the lowering refuses | The quotient wrapped at the type, where the divisor is not 0 |
| `Rem` | `Strict`, `Wrapping` | all eight | The remainder, which has the sign of the dividend, where the language gives the division a result |
| `Min`, `Max` | `Strict` | all eight | The smaller, the larger |
| `BitAnd`, `BitOr`, `BitXor` | | `U8`, `U16`, `U32`, `U64`, `I32`, `I64`; `Bool` | The bit operator on the bits of the type |
| `Eq`, `Ne`, `Lt`, `Le`, `Gt`, `Ge` | | all eight; `Bool` | 1 or 0, by the numbers |
| `ThreeWay` | | all eight | -1, 0 or 1 |
| `Shl` | `Wrapping` | all eight; the amount of any integer type | The number times two to the power of the amount modulo the width, wrapped at the type (proof A11) |
| `Shl` | `Strict` | the same | The same for an amount from 0 to the width less 1; the language gives no result for any other |
| `Shr` | `Wrapping` | the same | The number divided by two to the power of the amount modulo the width, rounded down; for a signed type the sign comes in at the top (proof A11) |
| `Shr` | `Strict` | the same | The same for an amount from 0 to the width less 1, and no result for any other |
| `RotateRight` | | the same | The number of the type whose bits are those of the number, rotated to the right by the amount modulo the width (proof A11) |
| `RotateLeft` | | the same | The same by the negated amount modulo the width |

| Unary operator | Types | What the list leaves |
|---|---|---|
| `Neg` | all eight | The negation, where it fits the type |
| `Not` | all eight; `Bool` | The number with every bit of the type turned; for `Bool`, the other boolean |
| `LeadingZeros`, `TrailingZeros`, `CountOnes` | `U32`, `U64`, `I32`, `I64` | The count |

Open, with no theorem: `BitAnd`, `BitOr` and `BitXor` on `I8` and `I16`; `Abs`; the three counts on the four types of 8 and 16 bits; `SwapBytes` and `ReverseBits`; `Add`, `Sub` and `Mul` in `Saturating` mode. At each open row the functions `covered` and `covered_unary` of `lemmas/Table.antt` are `false`, and each theorem asks for `true`, so a theorem says nothing of an open row. The shifts and the rotations have a description of their own, `shift_code`, and since proof A11 the theorem `shift-agrees` of `lemmas/Shifted.antt` over it, with no function like `covered`: every row on a type of at most 64 bits where the lowering has a list is proved.

### 7.7 Casts

`Cast` and `TruncatingCast` are the same code, from `Bool` or an integer to an integer:

| From, to | Wasm |
|---|---|
| 32 bits to 32 bits | Normalize to the target |
| 32 bits to 64 bits | `i64.extend_i32_s` for a signed source, else `i64.extend_i32_u` |
| 64 bits to 32 bits | `i32.wrap_i64`, then normalize |
| 64 bits to 64 bits | Nothing |

Casts to `Bool` and casts to or from pointers are refused.

### 7.8 Intrinsics

| Intrinsic | Wasm |
|---|---|
| `Addr` | The pointer itself, as `U64` |
| `WithAddr` | The second operand, the address |
| `AtomicLoad`, `AtomicStore` | A plain load or store. The ordering is ignored |
| `Swap` | Load into a scratch local, store, the old value |
| `CompareExchange` | Load the old value, store the new one if the old equals the expected, the old value |
| `Fetch` | Only `Add(Wrapping)` on integers: load, add, store, the old value |
| `Transmute(from, to)` | Only from an aggregate to a value of the same size: a load from its slot |
| `Wide(op, pair)` | Only into an aggregate: two results, stored into the two fields of the pair (below) (step 9) |
| `Select(type)` | Only at a type that is one Wasm value: `[if_true] [if_false] [condition] ; select` (below) (Select) |
| `MapPages(size)` | `[size] ; call` of the page runtime's `map_pages`. In an instance of the page runtime itself: `memory.grow` (section 13.2) (step 7) |
| `UnmapPages(pointer, size)` | `[pointer] [size] ; call` of the page runtime's `unmap_pages`. In an instance of the page runtime itself: both operands are evaluated and dropped (step 7) |
| `RemapPages(pointer, size, new)` | All operands are evaluated and dropped; the result is 0, null (step 6) |
| `SystemCall` named `report` | Section 11.6 |

Atomics take `Bool`, integers and pointers. They are plain accesses because a Wasm instance and a canister have one thread.

**`Wide`: arithmetic with two results (step 9).** MIR has no checked mode. The library's `checked_` and `overflowing_` methods are a comparison and a plain operator, or this intrinsic. Its first operand gives the integer type `T`. `pair` is a type of two fields and of the target's size; the fields' classes are checked, and their offsets come from the layout. Both results are computed into scratch locals, and then each is stored.

| Form | Types | The pair | How |
|---|---|---|---|
| `OverflowingMul(a, b)` | All eight integer types | The wrapped product; whether the exact product does not fit | 8 and 16 bits: the exact product in an `i32`. 32 bits: in an `i64`. The flag compares it with the wrapped value. 64 bits: the high half, below; `U64` overflows if it is not 0, `I64` if it differs from the sign of the low half |
| `OverflowingAdd(a, b, carry)`, `OverflowingSub(a, b, borrow)` | `U64`; the third operand is a `Bool` | `a + b + carry` or `a - b - borrow`, wrapped; whether it does not fit | Two additions, and a carry out of either sets the flag: `(a + b <u a) or (sum <u a + b)`. For the difference: `(a <u b) or (a - b <u borrow)` |
| `WideningMul(a, b, c, d)` | `U8`, `U16`, `U32`, `U64` | The low half of `a * b + c + d`; the high half | 8 and 16 bits: in an `i32`. 32 bits: in an `i64`. 64 bits: the high half, below, plus the carry out of each of the two additions to the low half |

**The high half of a 64-bit product (step 9).** Wasm's instructions for it cannot be used: the Internet Computer switches the wide-arithmetic proposal off. So it is built from four products of 32-bit halves. With `a = a1 * 2^32 + a0`, and `b` likewise:

```
mid  = ((a0 * b0) >> 32) + ((a0 * b1) and 0xffffffff) + ((a1 * b0) and 0xffffffff)
high = a1 * b1 + ((a0 * b1) >> 32) + ((a1 * b0) >> 32) + (mid >> 32)
```

That is the unsigned high half. The signed one is `high - ((a >> 63) and b) - ((b >> 63) and a)`, with arithmetic shifts. The low half is `a * b`. The two cross products and the high half are kept in two more `i64` locals (section 6.1), and `mid` in `t64`. The carry forms keep `a + b` or `a - b` in the first of the two. The sequence is 54 instructions. One `checked_mul` on `u64` is 118 instructions on the plain path and 98 after `wasm-opt`, which keeps all five multiplications.

Every other `Wide` is refused: `WideningCarrylessMul`; `WideningMul` on a signed type or with two operands; `OverflowingAdd` and `OverflowingSub` on another type than `U64` or without a carry. No program of step 9 reached one of them.

**`Select`: one of two values, without a branch (Select).** `core` declares `select<T>(condition: bool, if_true: T, if_false: T) -> T`, and the library's sorts reach it: `core`'s `sort_unstable` and `std`'s stable `sort`. The MIR operands are `[condition, if_true, if_false]`, in that order. A true condition gives `if_true`; the interpreter and the x86-64 backend say the same. Wasm's `select` gives the value pushed first when the condition is not zero, so `if_true` is pushed, then `if_false`, then the condition as a `Bool`, then `select`. Both values are evaluated, and there is no branch.

- **Lowered** at every type of one Wasm value: the classes `Bool`, `Int` (every integer up to 64 bits, and `char`) and `Pointer` (`NonNull`, raw pointers, thin references). The value is an `i32` or an `i64` as the class says, and the result has the operands' class.
- **Refused** at every other class: `Memory` (a wide reference, a struct), `Unit` and `Never`. No program reaches one (rule R12). Every `Select` that the library's sorts, `select_nth_unstable` and `sort_unstable_by` reach is at `NonNull`.
- **The optimizer makes more of them.** On the default path it also turns some branches into `Select`: the release module of the program `selects` holds 39 `select` instructions, the plain one 11.

### 7.9 Bulk operations

Operands are a target, a source or a byte, and a size.

- `FillBytes`, `CopyNonoverlapping`, `CopyBytes`: if the size is a constant above 0, the three operands and then `memory.fill` or `memory.copy`. Otherwise the operands go into the three extra locals of 6.1 and the size into `t64`, and the operation is guarded:

  ```
  block ; local.get t64 ; i64.eqz ; br_if 0 ; get ; get ; get ; memory.fill or memory.copy ; end
  ```

  The guard is needed because Wasm checks the range of a bulk operation even for a size of 0, while Rattle allows any pointer there. (step 6)
- `CompareBytes` into an `I8` local: a loop over the bytes with the index in `t64` and `(a > b) - (a < b)`, unsigned, in `t32`. It stops at the first difference. Equal ranges give 0.

## 8. Refused forms

Each line is the text after `unsupported MIR: `. A form enters this backend only with a test that reaches it (rule R12), so much of this list is forms that no test program has needed yet.

**Types.** `the type U128`, `the type I128`, `the type Float(Binary64)` and other scalars; `a SIMD type`; `an alignment of {n} bytes`; `a type without a layout: {error}`.

**Statements.** `Vector`, `ReadConstant`, `WithWitness`, `Label`.

**Rvalues.** `MulAdd`, `SaturatingCast`, `BitCast`, `RoundingCast`, `ChooseBits`, `SizeFrom`, `AlignFrom`, `IsSame`, `CFunctionPointer`, `TablePointer`, `a Construct into a value`.

**Operands.** `WideConstant`; `an aggregate operand`; `a constant of an aggregate type`.

**Operators.** `Unary {op} on {class}`, `Binary {name} in {mode} mode on {class}`, `a cast from {class} to {class}`, `a shift by a {class}`. In words: every comparison and operator on pointers; `Div` in `Wrapping` mode on `I32` and `I64`, and `Div` in `Saturating` mode; `Abs` in `Strict` and `Saturating` mode, and on an unsigned type; `BitNand`, `BitDeposit`, `BitExtract` and `CarrylessMul`; every operator on 128-bit integers and floats. MIR has no checked mode: the library's `checked_` methods are comparisons, or the intrinsic `Wide` (section 7.8).

**Intrinsics.** `the intrinsic {name}` for all not in 7.8, among them every system call but `report`, `Offset` and `Distance`; `Fetch with {operator}` for all but a wrapping add; `a Transmute from {class} to {class}` for all but aggregate to value; `the intrinsic Wide(..) into an aggregate` for every `Wide` that section 7.8 does not list; `the intrinsic Select of {class}, which isn't one Wasm value` for a `Select` at a type in memory, at `Unit` or at `Never` (Select). `FunnelShl` and `FunnelShr` are among those not in 7.8.

**Calls.** `an indirect call`; `an indirect C call`; `a method call through a table`; `a generic argument that comes from a table`; `a call to a function that has no MIR`; `a call to an import that fits no row of the table`.

**Function pointers.** `a pointer to a function that has no MIR`; `a pointer to an import function`.

**Functions.** `a coroutine's entry`; `a frame above the stack's size`.

**Statics.** `a static with a function pointer`; `a static with a table pointer`; `statics of 4 GiB or more`.

**The program as a whole.** `error: more than 50000 instances`; `error: {crate}::main isn't a function that can be main`; `error: {name}: calls a function that has no MIR`.

The tool has more refusal texts for MIR that does not fit its own types, such as `a condition that isn't a Bool`. Correct MIR does not reach them. Seven texts start with `internal error:`; they mean a mistake in the tool.

Canisters add the refusals of section 11.

## 9. Statics and thread locals

**Which.** The statics that a reached function names through `StaticPointer`, in the order in which the functions are numbered and the statements stand, and then the statics that their constants point to. A static that nothing reaches is not in the module.

**Where.** In that order from `STATICS_BASE`, each at its alignment. A zero-sized static gets an address and takes no room.

**Thread locals.** There is one thread, so a thread local is one writable static of zeros. They follow the last static, in the order in which functions first name them. Only the type of a thread local is read; its bytes are zeros. (step 6)

**Data.** One buffer from `STATICS_BASE` to the last end, little-endian, written as one active data segment. Statics are in place when the module is instantiated; no instruction writes them. Nothing protects a read-only static.

**Constants** that a static can hold: scalars up to 64 bits and pointers; aggregates, with fields, tag and zero padding; repeated elements; and a pointer to another static plus an offset, written as that static's address.

Refused: a static with a function pointer or a table pointer; statics and thread locals of 4 GiB or more in all; a static without a declaration.

A canister's statics are its state between messages (section 11.7).

The page runtime's one static, its pool, is laid out like any other, in the modules that reach the runtime. It takes 1,104 bytes. (step 7)

**In a kept module** (section 11.10; upgrades 2 to 5) the statics are in two areas (section 5). The tool asks whose a static or a thread local is, and of the canister's whether its type is the mark (upgrades 4), and it tells three kinds of static apart (upgrades 3).

- A static or a thread local is the library's if its name starts with the name of one of the library's crates or of the page runtime (section 11.10), and the canister's if not. Of the library's the tool keeps the writable statics and the thread locals, but for one thread local, the list of those that were used, `os::thread_local::REGISTERED` (upgrades 6). Of the canister's it keeps those whose type is `persist::Kept<T>`, the mark (upgrades 4), and those that the command names after `--keep` (upgrades 6), and no other. In steps 2 and 3 it kept every writable static and every thread local of both. `is_kept` in `src/statics.rt` answers it, with `is_one_of` and `holds_one_of` of `src/types.rt`.
- Which static is writable is the compiler's word, `writable` in the MIR. It is true unless the static's type is plain data, so it is also true of some statics that nothing can write: one whose type has a raw pointer in it, an `Option` of a function pointer, an array of more than 2^20 elements. It is true of every static with the mark, as the one field of `Kept` is private (upgrades 4).
- Whether a writable static's type holds a cell is the tool's second question: a part whose type hides its niche (`hides_niche` in the MIR's type definitions), reached by value through fields, the elements of an array that has any, and `MaybeUninit`, and not through a pointer. An array of no elements holds no cell, whatever its element's type. The compiler marks `UnsafeCell` so, and with it `Cell`, `RefCell` and the atomics. `holds_cell` in `src/types.rt` answers it.

| A static | Where it is | In an upgrade that keeps the memory |
|---|---|---|
| Not kept: one that is not writable, such as a number, a text or a table, and since upgrades 4 every static of the canister whose type is not the mark | The module area | The new module's first value |
| A thread local of the canister whose type is not the mark (upgrades 4) | The module area, after the statics | Zeros |
| The canister's, with the mark inside another type (upgrades 4) | The tool refuses the crate | |
| Kept, and its type holds a cell: an `AtomicU64`, an `ic0::State<T>` | The kept area, by its name | The memory's value. The module's first value counts only where the static is new |
| Kept, and its type holds no cell | The kept area, by its name | The memory's value, and the module has to start it with the same bytes, or the upgrade is refused |
| A kept thread local | The kept area, by its name | The memory's value. It starts as zeros |

- The third kind is kept, and not written again by each module, because a type with an `impl Owns` of its own is writable without a cell, and the MIR does not say that a type has one. The heap's own state is of that kind: `heap::shared::SHARED`, `heap::slots::WAITING` and `heap::alloc::kept::KEPT`. So the tool cannot tell whether the program writes such a static. It keeps the bytes, which is right if the program does, and it refuses a module that starts the static with other bytes, because the memory's value is not the new module's if the program does not.
- The statics that are not kept are in the module area after the tool's own data, in the order above. The thread locals that are not kept follow the last of them, in their order, and their zeros are bytes of the segment. The start function writes the module area at every start, which gives such a static its first value again and such a thread local its zeros (upgrades 4).
- Each kept static and each kept thread local has a slot, in the order of the names, the statics first and then the thread locals. The order of reach differs between the two paths and the order of the names does not, so a module of either path lays out a new memory the same way. Since upgrades 8 that has runs behind it: a module of either path takes the memory of a module of the other, in the cases that `canisters/check.sh` plays across the paths (16.4).
- A kept static has no address when the module is built. The start function gives it one in the kept area and writes it into the slot (section 11.10).
- The tool refuses, with the static's name, a kept static whose first value holds the address of a static, a static that is not kept whose first value holds the address of a kept one, statics and thread locals that do not fit their room, the mark inside another type, and since upgrades 5 a kept static or thread local of the canister whose type holds a pointer that is not an owner's (section 11.10).
- The data is one passive segment, which the start function copies: the bytes of the module area, and then, for each kept static, each run of its first bytes that is not zeros. The room of a new static is written with zeros first, so the zeros need no bytes; runs with fewer than 16 zeros between them are one run. `wasm-opt` may cut the segment into more than one (11.5; upgrades 6).
- The page runtime's pool is a writable static, so it is kept with the heap's pages. It is one of the library's statics, which are never dropped (section 11.10).

## 10. Instances, generic code and the walk

### 10.1 Instances

A generic function has no single Wasm function. An **instance** is a function id with its generic arguments, each a closed type, number or witness, held as a handle of the compiler's `Types` table. Each instance becomes one Wasm function. A function without generic parameters has exactly one instance.

- Nothing is cached by function alone (rule R15). A class, a layout, a signature, a frame plan, a field offset and a number each belong to an instance.
- Instances with equal code are not merged. `swap` for `U8` and for `I8` are two functions.
- `&T` as a generic argument is a plain pointer, so `keep::<&u8>` and `keep::<&u64>` are one instance.
- An instance's name in errors and dumps is the function's name, followed by ` with [{arguments}]` if it has any, for example `core::mem::swap with [U32]`. Deep type names are cut at depth 8, so two names can print alike; the numbers stay distinct.

### 10.2 The walk

The roots are `main` for a program and the entry points for a canister, in the order of their export names. Roots have no generic arguments and get the numbers 0, 1, 2 and so on.

The walk takes the instances in number order. For each it reads the body in statement order, nested bodies in place, and resolves every `Call` and every `FunctionPointer` under the instance's environment. A callee not seen before gets the next number. So the number of an instance is fixed by the program alone, and no hash map's order decides anything (rule R6).

**Page intrinsics (step 7).** A `MapPages` reaches the page runtime's `map_pages` and an `UnmapPages` its `unmap_pages`, in statement order like a call; `RemapPages` reaches nothing. The functions are found by their ids, `wasm_runtime::map_pages` and `wasm_runtime::unmap_pages`. If the runtime is not among the MIR files, each instance that holds such an intrinsic gives `error: {name}: maps pages without the page runtime among the MIR files`.

**Runtime instances (step 7).** After the walk, the instances that the runtime's two functions reach through calls and function pointers, the two included, are marked. Only in them does a page intrinsic mean the host (section 7.8). A function of `core` that the runtime uses is marked too, also where the rest of the program shares the instance; that is harmless while none of them holds a page intrinsic. A module that reaches no page intrinsic has no runtime instance and nothing of the runtime in it.
**The kept runtime (upgrades 3).** In a kept module the four functions of the kept runtime, `begin`, `find`, `sweep` and `add` of the crate `wasm_kept` (section 11.10), are roots after the canister's entry points, so they are instances like any other. If the kept runtime is not among the MIR files, the tool gives `error: a kept module without the kept runtime among the MIR files`. The instances that the four reach are marked (`Instances.kept_runtime`): they run before any kept static has an address, so the lowering refuses a kept static in one of them. With the library as it is, they reach none, and a static of the kept runtime's own crate would not be kept (upgrades 4).

Before an instance is added the count is compared with `MAX_INSTANCES`. At the limit the walk stops with the one line `error: more than 50000 instances`. The Internet Computer refuses a module with more functions, and a program with endless instances has to end in an error.

### 10.3 Resolving a call

One function, `program::resolve`, turns a call's target into a callee. The walk, the lowering and the dump all ask it, and nothing else does (rule R14). It also says whether the callee is an import (section 11.4).

| Target | Result |
|---|---|
| `Function(id, arguments)` | That function with the values of the arguments |
| `Method(source, trait, index, own)` with a known witness | The compiler's `Types::method` gives the implementing function and its arguments; the call's own arguments are added after them |
| `Method` with a witness from a table | Refused: `a method call through a table` |
| `Indirect`, `IndirectC` | Refused |

- A generic argument has to be known in the caller. One that comes from a table is refused.
- A trait method on a known type is therefore a direct call. No table exists at run time.
- A closure is a type of its own with an implementation of `Fn`, so calling one is a `Method` call like any other.
- **Dropping needs no special code.** In MIR a drop is an ordinary call: a direct call where the type is known, a `Method` call of the `Drop` trait in generic code.

### 10.4 Function pointers (step 6)

A `FunctionPointer` makes its target an instance like a callee. The module gets one function table. Its entries are the instances that some reached code takes a pointer to, each once, in the order first met. Entry 0 stays null and the entries start at 1, so that the value of a pointer is never 0 and `Option<fn>` keeps working.

A pointer can be made, stored and passed, and an `Option` of one can be tested. **It cannot be called**: an indirect call is refused, and nothing reads the table yet. A pointer to an import function is refused.

## 11. Canisters

### 11.1 What a canister is

Nothing in the language or the compiler is specific to canisters. A canister is a library crate:

- An **entry point** is a `pub extern "C"` function with an export name, for example `#[unsafe(export_name = "canister_query_greet")]`.
- A **system call of the Internet Computer** is an import declared in an `unsafe extern "C"` block with a link name, for example `#[link_name = "ic0_msg_reply"]`. A crate with such a block needs `rust_deps = []` in its `rattle_library`.

Only the tool's `canister` commands give these names a meaning. A canister cannot run natively or in the interpreter, because nothing there provides the imports. Canisters are tested in PocketIC only. Logic that should also run natively belongs in ordinary functions, with the entry points as thin wrappers.

### 11.2 Crossings

For each `extern "C"` function and each import the front end adds a static with the id `{function id}.child("extern-crossing")`. Its bytes are a `foreign::Crossing`: the function, its path, a role and the linker symbol. Before the walk the tool reads these statics. It ignores one that cannot be read or that names another function. It uses the roles `Entry` and `Import`.

### 11.3 Entry points

A crossing with the role `Entry` and a symbol that starts with `canister_` is an entry point.

| Symbol | Export name |
|---|---|
| `canister_init` | `canister_init` |
| `canister_pre_upgrade` | `canister_pre_upgrade` (post-upgrade) |
| `canister_post_upgrade` | `canister_post_upgrade` (post-upgrade) |
| `canister_update_` and a name of at least one byte | `canister_update ` and the name |
| `canister_query_` and a name of at least one byte | `canister_query ` and the name |
| any other symbol that starts with `canister_` | refused |

- Only the first underscore after `canister_update` or `canister_query` becomes the space: `canister_query_get_count` is the query `get_count`.
- An entry point has no generic parameters, no parameters and the result `Unit`.
- There is at least one entry point, and no two have the same export name.
- Entry points are sorted by export name, bytewise. That is their order as roots and as exports.
- An exported symbol that does not start with `canister_` is an ordinary function: compiled only if called, never exported.
- `canister_pre_upgrade` and `canister_post_upgrade` are entry points like `canister_init`, under the same rules. None gets a prologue, and the tool adds no start function, except in a kept module (section 11.10; upgrades 2), where the export `canister_post_upgrade` is the tool's guard and calls the canister's own. `canister_post_upgrade` runs first in a new instance of the new module. What it finds there comes from the module itself: the stack pointer and the heap's start are globals with their initial values, statics are data segments, and the page runtime's state is a static. So it starts from the same values as `canister_init` does after an install. `canister_pre_upgrade` runs on the installed instance, as one more message to it: it finds the state that the canister's methods left. Section 11.7 says which upgrades each can refuse. (post-upgrade)

### 11.4 The system API

The table is closed (rule R19). The import's module is `ic0` and its name is the symbol without `ic0_`.

| Row | Symbol | Signature |
|---|---|---|
| 0 | `ic0_trap` | `(i64, i64) -> ()` |
| 1 | `ic0_msg_arg_data_size` | `() -> i64` |
| 2 | `ic0_msg_arg_data_copy` | `(i64, i64, i64) -> ()` |
| 3 | `ic0_msg_reply_data_append` | `(i64, i64) -> ()` |
| 4 | `ic0_msg_reply` | `() -> ()` |
| 5 | `ic0_msg_reject` | `(i64, i64) -> ()` |
| 6 | `ic0_debug_print` | `(i64, i64) -> ()` |
| 7 | `ic0_performance_counter` | `(i32) -> i64` |
| 8 | `ic0_msg_caller_size` | `() -> i64` (step 8) |
| 9 | `ic0_msg_caller_copy` | `(i64, i64, i64) -> ()` (step 8) |
| 10 | `ic0_time` | `() -> i64` (step 8) |
| 11 | `ic0_stable64_size` | `() -> i64` (upgrades 7) |
| 12 | `ic0_stable64_grow` | `(i64) -> i64` (upgrades 7) |
| 13 | `ic0_stable64_write` | `(i64, i64, i64) -> ()` (upgrades 7) |
| 14 | `ic0_stable64_read` | `(i64, i64, i64) -> ()` (upgrades 7) |

- **An import function is the import.** A call of it becomes a `call` of the Wasm import with the row's signature. Its MIR body is never lowered.
- An import function fits its row if no parameter and no result is an aggregate and its Wasm signature is the row's.
- A module imports row 0 always, as import 0, and then only the rows that the walk reached, in the table's order. Every canister can reach a panic, and a fixed place for `ic0.trap` keeps the numbering simple.
- A new row goes to the end of the table. A module that calls none of the new rows then keeps its import section, byte for byte (rule R18). Rows 8 to 10 came that way, and rows 11 to 14, those of stable memory (11.11; upgrades 7).
- On the default path the optimizer inlines an import function's body, which is one call of an adapter without MIR. So every function that an import function's body calls directly gets the same row. The one resolver of 10.3 then says "import" for both.

### 11.5 A canister's module

- Imports: only functions of `ic0`, as above.
- Exports: each entry point in order, as function `K + j`, and then `memory`. No `main` and no other function.
- Everything else is as for a program.
- A kept module (section 11.10; upgrades 2) has two functions more, after the last instance: the guard and the start function, in that order. Its instances include the kept runtime's, whose four functions are roots after the entry points (10.2; upgrades 3). With them the module may have at most `MAX_INSTANCES` functions of its own. It exports `canister_post_upgrade` in its place among the entry points, also when the canister has no such entry point. It has a start section, one passive data segment with the data count section, a memory of 64 pages, and the empty custom section `icp:private enhanced-orthogonal-persistence` as its last section. `wasm-opt` keeps all of them, but it may cut the data segment into more than one, each of them passive, where the module area starts or ends with enough zeros, and puts `memory.fill` for the zeros: the six modules of `till` have two segments after it. The system still writes nothing into the memory when it installs such a module (upgrades 6).

What the Internet Computer asks of a module, as far as it matters here: entry points have type `() -> ()` and a name with exactly one space; no other export may start with `canister_`; imports come only from its list; there is at most one memory. It may refuse a module with more than 50,000 functions, 1,000 globals, 1,000 exported methods or 200 imports.

### 11.6 Panics and traps

`core::panicking::report` is the one system call this backend lowers. It gets the text of a panic.

| | In a canister | In a program |
|---|---|---|
| `SystemCall report(pointer, size)` | `[pointer] [size] call 0`, that is `ic0.trap`; then `i64.const 0` | `[pointer] drop [size] drop`; then `i64.const 0` |
| `Abort(_)` of any kind | `unreachable` | `unreachable` |

What a caller of a canister sees, always with reject code 5:

- A panic: the text, starting with `panicked: `, inside PocketIC's sentence about `ic0.trap`.
- `ic0::trap(text)`: the text, in the same sentence.
- Any other abort, such as running out of memory or stack: `Canister trapped: unreachable`.

A program's module prints no panic text; it only traps. That is a known difference from the native program.

### 11.7 State and messages

These properties of the Internet Computer are what the cases check:

- Memory, its size and the globals persist from one message to the next. So statics and the heap are the canister's state.
- A message that traps loses all its changes, memory growth included. A query's changes are dropped.
- `memory.grow` gives -1 when the canister cannot have the pages.
- A canister pays for its memory by size, also for pages it grew and does not use.
- An upgrade starts with fresh memory. **Heap and statics are lost when the code changes.** `canister_init` does not run then. A kept module is the exception: an upgrade with `keep` hands the old module's memory to it (section 11.10; upgrades 2). Of the canister's statics it keeps those with the mark `persist::Kept` (upgrades 4).
- An upgrade runs two hooks, from two modules: first `canister_pre_upgrade` of the **installed** module, on the old instance, then `canister_post_upgrade` of the **incoming** module, in the fresh memory. Each runs only if its module exports it. A trap in either refuses the upgrade, and the canister keeps the module and the state it had. (post-upgrade)
- So a trapping `canister_post_upgrade` refuses every upgrade **to** its module. It does not guard a canister that runs that module: an upgrade from it to a module without the hook succeeds, with a fresh state. A trapping `canister_pre_upgrade` refuses every upgrade **of** a canister that runs its module, to any module. A canister that must not lose its state traps in both. (post-upgrade)
- Neither is absolute. A controller can upgrade with `skip_pre_upgrade`, a flag of `install_code` that leaves out the installed module's `canister_pre_upgrade`; reinstall the canister, which runs neither hook; or uninstall it. (post-upgrade)
- A query method can also be called as an update.
- `msg_reply` can be called at most once in a message.

State is held in statics: an atomic for a scalar, an `ic0::State<T>` for a value with heap memory.

### 11.8 The library `ic0`

`canisters/ic0.rt` is test support for the canisters of this folder, not a published library. It declares the eleven imports and offers:

| Item | What it does |
|---|---|
| `argument_size() -> usize` | Size of the message's argument |
| `argument(buffer: &mut [u8]) -> usize` | Copies the whole argument and gives its size. Traps with `argument too long` if it does not fit |
| `argument_part(offset: usize, buffer: &mut [u8]) -> usize` | Copies from `offset` as much as fits and gives the count; 0 at or past the end. It calls the system only for a count above 0, since the system rejects an offset past the end even for no bytes (step 6) |
| `reply(bytes: &[u8])` | `msg_reply_data_append`, then `msg_reply`. Once per message |
| `reject(text: &[u8])` | `msg_reject`; the caller sees code 4 and the text |
| `print(text: &[u8])` | `debug_print` |
| `performance_counter(kind: u32) -> u64` | Kind 0: instructions of the message so far |
| `trap(text: &[u8]) -> !` | `ic0.trap` |
| `caller(buffer: &mut [u8; MAX_PRINCIPAL]) -> usize` | Copies the principal that sent the message to the start of the buffer and gives its size. `MAX_PRINCIPAL` is 29, the longest principal. Traps with `caller too long` on a longer one (step 8) |
| `time() -> u64` | The time, in nanoseconds since 1970 (step 8) |
| `le_bytes`, `from_le_bytes` | A `u64` to and from eight little-endian bytes |
| `State<T>` with `new` (`const`) and `with` | A value kept between messages in a static, behind a `RefCell`. A `with` inside a `with` panics instead of aliasing (step 6) |

Arguments and replies are raw bytes. `ic0` has no Candid: the crate `canisters/candid` decodes an argument and encodes a reply, and its own `NOTES.md` describes it. (Candid)

### 11.9 Refusals

- `error: no canister method is exported`
- `error: {name}: the export {symbol} is not an entry point that this tool knows`
- `error: {name}: an entry point takes no parameters and returns nothing`
- `error: two functions are exported as {export name}`
- `error: {name}: the import {symbol} is not in the table of the system API` (only if the walk reaches it)
- `error: {name}: the import {symbol} has another signature than the table's` (only if the walk reaches it)
- `error: the optimizer dropped the entry point {export name}`

The first four are found before the walk and before the optimizer, so both paths refuse with the same lines.

A kept module has refusals of its own, for its statics and for the words of its command (section 11.10).

### 11.10 Kept modules (upgrades 2 to 7)

`canister --kept` writes a kept module: a module that keeps the canister's state across an upgrade. The Internet Computer hands the old module's memory to the new one when the new module has the custom section `icp:private enhanced-orthogonal-persistence` and the upgrade says `keep` (16.2). The new module's start function then takes the memory only if it finds a record there, and it finds each kept static in the record by the static's name (upgrades 3), and takes it only with the type that the memory has for it (upgrades 5). A new module may have a static that the memory does not have, which gets room and its first value. It may leave out one that the memory has, if it drops it by its name with `--drop NAME`. Its code and its constants may be any. `NOTES-upgrades-step-2.md` has the design of the areas, the start function and the guard with its reasons, `NOTES-upgrades-step-3.md` that of the names, `NOTES-upgrades-step-4.md` that of the mark by which the canister says what is kept, and `NOTES-upgrades-step-5.md` that of the fingerprint and of the pointer check. `NOTES-upgrades-step-6.md` has that of the command's word `--keep`, of the list of the thread locals, which is not kept, and of the two further owners. `NOTES-upgrades-step-7.md` has that of the word `--restores` and of the way through stable memory (11.11). In step 2 a kept module was strict: the new module had to have the same statics at the same places with the same first values, which one stamp in the record held together. The stamp is gone, and a memory of step 2 is refused. Since upgrades 5 a memory of steps 3 and 4 is refused as well (the record, below).

**What is kept** (upgrades 4). Of the canister's statics and thread locals, those whose type is `persist::Kept<T>`, the mark, and since upgrades 6 those that the command names with `--keep NAME` (below). Of the library's and the page runtime's, every writable static and every thread local, as before: the kept heap cannot be read without the allocator's statics, and a canister's author cannot put a mark on them. One thread local of the library is not kept since upgrades 6: the list of the thread locals that were used, `os::thread_local::REGISTERED` (the list, below). Each is kept by its name (section 9). Every other static of the canister is in the module area and has the new module's first value after an upgrade, as after an install, and every other thread local is zeros. In steps 2 and 3 a kept module kept every writable static and every thread local. A kept static whose type holds a cell has the memory's value, and the module's first value counts only where the static is new. One whose type holds no cell has the memory's value too, and the module has to start it with the same bytes. A kept thread local has the memory's value and starts as zeros.

**The mark** is the type `Kept` of the crate `persist` (`canisters/persist.rt`). The tool knows it by its name, `persist::Kept` (`MARK` in `src/kept.rt`), as it knows a system function by the name of its import. A type of another crate that is called `Kept` is not the mark. `Kept<T>` gives its value by `Deref`, so the code reads and writes a kept static as it does one without the mark, and it asks for `T: Persist`. A crate whose static starts with `Kept::new(..)` needs `const_eval = True` in its Bazel rule. Without `--kept` the tool does not look for the mark, and a `Kept<T>` is a `T` and nothing more. The compiler calls every static with the mark writable, as the type's one field is private; one whose value is plain data is a static without a cell, and has to start with the same bytes in every module. The mark has to be the whole type of the static or thread local. The tool walks the type of each of the canister's others, through fields, the elements of an array that has any and `MaybeUninit`, and not through a pointer, and refuses the crate if a part is an instance of the mark: such a part would say `Kept` and keep nothing. A `Kept` behind a pointer, such as an element of a `Vec`, is not found and means nothing.

**`Persist`** is an unsafe marker trait of the same crate, for the types whose values hold nothing of the module: no reference to a constant or to a static that is not kept, no function pointer, no `dyn` value. What such a value points to, it owns, on the heap. The crate implements the trait for `()`, `bool`, `char`, the integers, the atomics, arrays, tuples of two and three, `Option`, `Result`, `Cell`, `RefCell`, `UnsafeCell`, `MaybeUninit`, `ic0::State`, `Box` and `Vec`, each where its parts are `Persist`, and not for a reference, a raw pointer or a function pointer. The compiler checks the bound. A canister says it of a type of its own with `unsafe impl Persist`. Nothing checks that word, and since upgrades 5 the tool looks at the type itself, whatever the canister says of it (the pointer check, below). The mark and the trait are not in `ic0`, because `Persist` names `Box` and `Vec`: with them in `ic0` every canister had the library's `alloc` and `global` among its MIR files, and two modules that existed came out with other bytes (R18).

**Taking the mark off a static, and putting it on,** go by the rules for a static that a module does not have. A module whose static no longer has the mark does not keep a static of that name: the upgrade is refused with the name, unless the module's command has `--drop NAME`. A module that puts the mark on a static gets room for it in the kept area and its first value there; what the static held in the module area before is not taken over. In step 4 a memory of step 3 had the same record and was taken, once each static of the canister that step 3 kept and that had no mark was dropped by its name. Since upgrades 5 a memory of steps 3 and 4 is refused (the record, below).

**The fingerprint** (upgrades 5). Every kept static and thread local has a fingerprint of its type, the library's and the page runtime's too. `types::describe` writes a line for the static's type and for each type that it names, at the first sight of each, so that line N is of the type `tN`; a type that names itself has one line. A type that names more than `types::MOST_TYPES` types, 1,024, has no description and is refused: one that holds, behind a `Box` or a `Vec`, a value of itself with a larger generic argument names no end of them, and the compiler takes such a type. The fingerprint is FNV-1a of 64 bits of the lines, each with a line feed after it, the hash that a static's first bytes have. The line of a struct or an enum has its name, its generic arguments, its size, its alignment, its tag if it has one, and each variant's fields with their types and offsets, in the order of their declaration. An array's line has its element and its count, and that of the compiler's `MaybeUninit` what it holds. A number, a `bool` and a pointer have no line and are named as the MIR names them, `U64`, `Bool`, `RawPointer`, `NonNull`; a number among the generic arguments is the number, and a witness is `impl`. What a type names is the types of its fields, an array's element, what a `MaybeUninit` holds, and its generic arguments. A pointer has no type of what it points to, in the MIR, and the generic argument of a `Box` or a `Vec` is that type, so the fingerprint has the types of what the static owns on the heap as well. `dump-canister --kept` prints the lines and the fingerprint after each kept static, so a fingerprint can be computed again from the dump, as `canisters/check.sh` does (16.4). `NOTES-upgrades-step-5.md` has the form of each line.

What changes a fingerprint: a field of another type, also at the same size and alignment of the whole; one more field or variant, also in a type that is only on the heap, behind a `Box` or as the element of a `Vec`; another name of a type; a signed number for an unsigned one; and the same fields at other offsets. What does not: another name of a field or of a variant, which the MIR does not have; two fields of one type that change places; a method, a constant, the code; and the first value, which the hash of the first bytes sees for a static without a cell. A renamed type is refused though its values are laid out as they were: the tool cannot tell it from another type with the same layout. The lines of a canister's static name types of the library, `ic0::State`, `RefCell`, `Option` and `Box` among them. So a change of one of those in the library, or of how the compiler lays one out, changes the fingerprint of every static that has such a part, and no module built after the change takes a memory from before it. Such a memory cannot be converted in two versions either (below), which needs the old type in the new module (18.2).

**The pointer check** (upgrades 5). `canister --kept` refuses a kept static or thread local of the canister whose type holds a pointer that is not an owner's: a `Box`'s or a `Vec`'s, and since upgrades 6 a boxed slice's or a `BTreeMap`'s. `types::holds_pointer` walks the type through fields, the elements of an array that has any, and `MaybeUninit`, and a `RawPointer` or a `NonNull` there is refused. It has the bound of `describe` on the types that it looks at; `describe` runs before it, so no test reaches that bound. In the MIR a reference, a borrowed slice or text and a function pointer are such pointers, or structs of the library that hold one. The check lets through the library's types `alloc::boxed::Box` and `alloc::vec::Header`, which is where a `Vec` has its pointer, and since upgrades 6 `alloc::vec::block::Slots`, where a boxed slice, `BoxSlice<T>`, has its own, and `std::collections::btree_map::block::Block`, where a node of a `BTreeMap<K, V>` has the pointer to its keys and values. It does not look at their own fields and goes on in their generic arguments, since what they point to is of those types: a `Vec<&'static str>` is refused for the reference that each element is, and a map of borrowed texts for the reference in its key or value. A map's other parts need no name in the list: a node is a `Row`, which has the `Block`, and a `Vec` of nodes. The four are the list `OWNERS` in `src/types.rt`, and `OWNED` there is how the error says them. A type is added to the list only if its pointer points to memory of the heap that holds values of its generic arguments' types, in the library's own arrangement. And `canisters/persist.rt` implements `Persist` for no type that holds a pointer but an owner of the list: it has `Box` and `Vec`, as before, and cannot have `BTreeMap`, since a crate that has `std` among its crates gives that to every crate that uses it. So a canister says `unsafe impl Persist` of its own type that has a map, as `till` does of `Tally`. Until upgrades 6 the list had the first two, and the rule was that it says the same as the `impl`s of `persist`. The names are of the types that have the pointer, and not of the types that an author writes, so a type of the library that has its memory in one of the four is let through as well: `String`, a `Vec<u8>` inside; `BTreeSet<K>`, a `BTreeMap<K, ()>`; `VecDeque<T>`, which has a `Slots<T>`. A type with a pointer of its own under another name is refused, by the rule: a boxed `dyn`, and `Rc`, whose field is a `NonNull`. `persist` has no `impl` of `Persist` for a `String`: with the mark it gets into a kept static only in a type of the canister's own that says `unsafe impl Persist`, and with the word `--keep` nothing asks `Persist`, so it passes. `till` is the first kept canister of this folder that has `std` among its crates. In the type of a thread local of `access::thread_local!`, `os::thread_local::ThreadLocal<T>` (`LOCAL` in `src/kept.rt`), the check passes over the type's own fields, four raw pointers: the node's link, its destructor, its address, and the place of a value that is lent. It goes on in `T`. The link and the lent place are not followed after an upgrade (the list, below), and the destructor is an index of a function of the module before, which is called only when the thread ends (upgrades 6). The check goes by the type and not by the trait, which the MIR does not have for a type, so a canister that says `unsafe impl Persist` of a type with a reference in it is refused all the same. The library's own kept statics are not checked: the allocator's state is raw pointers into the heap, which is kept. The error names the place of the pointer (the table of what the tool refuses, below).

**How a kept value gets another type** (upgrades 5). Nothing converts a kept value, and no word of the command takes a memory whose fingerprint differs. A canister changes the type of a kept value in two versions. The first has the static with the type that it had, and a new static of the new type under a new name; its `canister_post_upgrade` moves the value, once, and the guard calls it after the start function and only in an upgrade that kept the memory. The hook runs at every such upgrade, also at one that finds no old value, so the new static says whether it has the value that counts, and each write to it says so. The second is without the old static, in a module that drops it by its name. `shapes`, versions nine and ten, do this (16.2). That way stays in the memory. It does not help where the type that changed is the library's, as a map's node or `ic0::State`, since the old version cannot be built with the new library, and it does not help for another format number of the record. Then the state goes through stable memory, in two upgrades (11.11; upgrades 7).

**The tool's own data** is first in the module area (section 5):

1. A slot of 8 bytes for each kept static, slot k at 1,114,112 + 8 k. The start function writes the static's address into it, and the code reads the address from it: where another module has `i64.const ADDRESS`, a kept module has `i64.const SLOT`, `i64.load` (7.4).
2. A descriptor of seven words for each kept static: the address of its name, the name's length, the static's size, its alignment, its flags, the hash of the bytes that it starts with (FNV-1a, 64 bits), and since upgrades 5 the fingerprint of its type. The flags are 1 for a static of the library and 2 for one that has to start as it started.
3. The names to drop, each as the address of the name and its length.
4. The names, the texts of the start function's three traps and of the guard's, and the word that is 1 while the instance runs on a memory that it found new.

**The record** starts with a head of four words of 8 bytes, low byte first, at 2,097,152:

| Offset | Word |
|---|---|
| 0 | The bytes `ratlkept` |
| 8 | 3, the number of this format: of the record and of the areas. Step 2's was 1, and that of steps 3 and 4 was 2 (upgrades 5) |
| 16 | The address of the first entry, or 0 |
| 24 | The length of the module area that the installed module wrote |

After the head come blocks that do not overlap, one for each kept static that the memory has: an entry of nine words at a multiple of 8, eight until upgrades 5, the static's name, and then the static's bytes at the first multiple of its alignment. The entries are a list in the order of their addresses.

| Offset | Word of an entry |
|---|---|
| 0 | The address of the next entry, or 0 |
| 8 | A mark: 1 if the module that runs named the static, 0 if not |
| 16 | The static's address |
| 24 | Its size |
| 32 | Its alignment |
| 40 | The flags of the descriptor that the entry was made from |
| 48 | The hash of the bytes that it started with |
| 56 | The length of its name, which follows the entry |
| 64 | The fingerprint of its type (upgrades 5) |

A static never moves while the memory has it: the program may hold its address, in another static or on the heap.

**The kept runtime** is a crate of its own, `wasm_kept` (`runtime/kept.rt`), written in Rattle and built with `proved = False`, as the page runtime is. Its MIR goes to a kept module's command and to no other. The start function calls its four functions with addresses and counts:

- `begin(record, limit)` walks the list and traps with `kept: the memory's record is damaged` unless each entry is after the block before it and within the area, with a name that fits, an alignment that is a power of two, the static's address at the first place after the name, and its bytes within the area. The other three rely on that. It sets every mark to 0.
- `find(record, descriptor, slot)` looks for an entry with the descriptor's name. If there is one, it traps if the size or the alignment is another, then if the fingerprint is another (upgrades 5), then if the descriptor has to start as it started and the hashes differ; otherwise it marks the entry and writes the static's address to the slot. If there is none, it writes 0.
- `sweep(record, drops, count)` goes through the entries that are not marked. One of the library stays. One whose name is among the names to drop leaves the list, and its block is free room. Any other is a trap with its name.
- `add(record, limit, descriptor, slot)` takes the first room, in the order of the addresses, that holds an entry, the name and the static, writes the entry, with the descriptor's fingerprint, and zeros for the static's bytes, and writes the address to the slot. If no room holds them, it traps with the static's name.

The four are roots of the walk and of the optimizer (10.2, 12.3). `dump-canister --kept` shows them, and the tool checks their signatures. All their state is in the kept area, so a trap takes back all that they did. The runtime grows no memory (R31), and of the system it calls `ic0.trap` and nothing else (R19). It does not rely on a strict operator trapping when it overflows, as on the default path the optimizer may assume that it does not: each sum and difference in it is within bounds by a check before it.

**The start function**, which the tool writes, runs first in every instance:

1. It copies the module area from the segment. The slots are zeros in it. The traps below have their texts from then on.
2. If the word at 2,097,152 is `ratlkept`, the memory is kept. It traps unless the format's number is 3 and the length of the old module area is within the area. It writes zeros over what the old module area had beyond this module's, and this module's length into the head.
3. If not, the memory has to be new: 64 pages, and zeros in the four words of the head. Otherwise it traps. On a new memory it writes the head of a record without entries, and sets the word of a new memory to 1.
4. `begin`. Then `find` for each kept static. Then `sweep`, before any static gets room, so that the room of the dropped ones is free. Then, for each slot that is 0, `add`, and after it the copies of the static's first bytes that are not zeros, from the segment to the address in the slot.

So a new memory and a kept one go the same way from step 4 on: in a new memory every static is added.

**The guard** is the module's export `canister_post_upgrade`. It traps when the word of a new memory is 1, and otherwise calls the canister's own `canister_post_upgrade`, if there is one. An upgrade runs `canister_post_upgrade` and an install does not, so the guard refuses exactly the upgrades that did not keep the memory. The first install and a reinstall run `canister_init` on a new memory, as for any module. With `--restores` among the command's words the guard has no test (upgrades 7): it calls the canister's own `canister_post_upgrade` after every upgrade, in a kept memory and in a new one (`--restores`, below).

**The library's statics stay.** A static whose name starts with the name of one of the library's crates (`access`, `alloc`, `arena`, `bump`, `core`, `global`, `heap`, `os`, `std`) or of the page runtime (`wasm_runtime`) is never dropped, and a module that does not name it is not refused: the entry stays as it is. Whether a module reaches such a static depends on what the canister calls, and on the path. And the kept heap cannot be read without the heap's own statics, so a version that stops allocating must not lose them. The same list, `LIBRARY_CRATES` in `src/kept.rt`, says whose writable statics and thread locals are kept without a mark (upgrades 4), all but the list of the thread locals (upgrades 6), so a crate that is added to the library and has state that the heap needs has to be added to it.

**The list of the thread locals** (upgrades 6). The library's `os::thread_local` has a list of the thread locals whose destructors a thread runs when it ends. Its head is the thread local `os::thread_local::REGISTERED`, 8 bytes. A thread local that `access::thread_local!` declares is a `ThreadLocal<T>` with the name `CRATE::NAME::SLOT`. It has a node of the list in its own bytes and joins the list at its first use: it walks from the head and links itself in. A canister never ends its thread, so nothing runs the list, but every first use walks it. A kept module does not keep the head (`LIST` and `is_list` in `src/kept.rt`): it is the one writable static or thread local of the library that is in the module area, so the list is empty after every upgrade, as after an install. A thread local that is not kept is zeros after an upgrade and joins the new list at its first use. A kept one that was used says so in its own bytes and does not join again; its node is in no list and has the link that it had, an address of the module before, which nothing follows, since every walk starts at the head. In steps 3 to 5 a kept module kept the head, and a canister with such a thread local that was not kept failed after an upgrade, once the thread local was used: the head led into the module area, where the node is zeros again or where another static is. On the tool of step 5 every later call of `visits` (16.2) is rejected for the instruction limit after an upgrade to the same module, and traps with `heap out of bounds` after an upgrade to a version with 64 bytes more before the thread locals. No reply had a wrong value. A memory of step 5 has an entry of the name `os::thread_local::REGISTERED`. It stays in the record, as an entry of the library that the module does not name, and its 8 bytes are not used again. So the format's number stays 3 and a memory of step 5 is taken, and a canister that has the fault is mended by an upgrade to a module of this step; that was run by hand and is no check of the tree, which has one tool.

**`--drop NAME`** may follow `--kept`, any number of times; from Bazel it is `drops` on `canister_module` (2.3). The name is the static's as the dump prints it, with its crate's name first. The tool puts the names in the order of their bytes, each once. A name that the memory does not have is nothing to do, so the same module can be installed again. The name of a static that the module has and does not keep is taken, which is how a mark is taken off a static; that of one that the module keeps is refused (upgrades 4).

**`--keep NAME`** (upgrades 6) may follow `--kept`, any number of times and in any order with `--drop NAME`; from Bazel it is `keeps` on `canister_module` (2.3). The module keeps the canister's static or thread local of that name, whose source has no mark. The name is as the dump prints it: `counter::COUNT`, or `till::STATE::SLOT` for the thread local `STATE` of `access::thread_local!`. The tool puts the names in the order of their bytes, each once. What the word keeps gets a slot, the fingerprint of its type and the pointer check, as with the mark, and the record does not say which of the two kept it: a module with the word takes the memory of a module with the mark, and the other way. A name that has the mark too is kept, and the word changes nothing. The word is for what cannot have the mark. A thread local of `access::thread_local!` has the library's `ThreadLocal<T>` as its whole type, and a `ThreadLocal<Kept<T>>` is refused, as a mark inside another type. And a proved crate cannot name the mark's crate, which is not proved: the build refuses the dependency. With the mark the author says `Persist` of the type; with the word nothing asks `Persist`, and the tool's pointer check is the only check of the type. A version of the module whose command leaves the word out has the static in its module area, so the upgrade to it is refused with the name, as for a mark that was taken off, unless the command drops the name. Without `--kept` before it `--keep` is no word of the command, as `--drop` is none: the tool takes it for the module's file and the name for a MIR file, `error: can't read NAME`.

**`--restores`** (upgrades 7) may follow `--kept`, before the names of `--drop` and `--keep` or after them; from Bazel it is `restores = True` on `canister_module`, which needs `kept = True` (2.3). The guard of such a module is one call of the canister's own `canister_post_upgrade`, without the test for a new memory. Without the word no kept module can be the end of a way through stable memory (11.11): the guard refuses every new memory, so that way would end in a module without `--kept`, with no way back to a kept one but a reinstall, which loses the state. A new memory is one in which every static has its first value, so the canister's function tells a kept memory from a new one by its state. Where the state is there, the memory was kept. Where it is not, the function loads a save, or traps, and the system then refuses the upgrade. So the word moves the refusal of a new memory from the tool's guard to the canister's function: a canister whose function restores nothing and does not trap runs on in a new memory without its state (R38). The tool cannot check that. It checks one thing: a canister without a `canister_post_upgrade` cannot have the word. The word changes nothing else: the start function, the record and the areas are the same, and a module without the word has the bytes that it had.

| An upgrade to a kept module | What happens |
|---|---|
| With `keep`, from a kept module, and each static of the memory is one that the new module has, with its size, its alignment and, since upgrades 5, its type, or drops, or is the library's | The state is kept. A static that the memory does not have gets room and its first value |
| With `keep`, from a kept module of another canister, whose memory meets the condition of the row above | Taken by the tool, which does not know whose memory it is: each kept static of the module that the memory lacks starts with its first value, and each one that the memory has keeps its bytes. A canister that cannot go on without its state traps in its own `canister_post_upgrade` when the state is not there (below; upgrades 6) |
| With `keep`, and the memory has a static that the module neither has nor drops | Refused: `kept: the memory has a static that this module neither has nor drops: NAME` |
| With `keep`, and a static has another size or alignment in the module | Refused: `kept: a static of the memory has another size or alignment in this module: NAME` |
| With `keep`, and a static has its size and alignment and another type in the module, by the fingerprint (upgrades 5) | Refused: `kept: a static of the memory has another type in this module: NAME` |
| With `keep`, and a static without a cell starts with other bytes in the module | Refused: `kept: a static of the memory starts with another value in this module: NAME` |
| With `keep`, and no room in the kept area holds a new static | Refused: `kept: the kept area has no room for the static NAME` |
| With `keep`, and the record's entries are not a sound list | Refused: `kept: the memory's record is damaged` |
| With `keep`, and the record has another format's number, step 2's and that of steps 3 and 4 among them, or a length that cannot be | Refused: `kept: the memory's record has another format than this module's` |
| With `keep`, no record, and the memory is not 64 pages or not zeros where the head goes | Refused: `kept: the memory has no record and is not new` |
| With `keep`, no record, 64 pages and zeros where the head goes | Refused by the guard, with the next row's text. A module without `--kept` can have such a memory: the start function takes it for new, writes the module area and a new record, and gives every kept static its first bytes, and what the old module left elsewhere is not read |
| With `replace`, or without a word from a module without the section, to a module without `--restores` | Refused by the guard: `kept: an upgrade to this module has to keep the memory of a kept module` |
| Without a word, from a module with the section | Refused by the system: `Missing upgrade option` |
| To a module with `--restores`: with `replace`, or without a word from a module without the section (upgrades 7) | Not refused by the guard. The canister's own `canister_post_upgrade` runs in a new memory: it loads a save or traps |
| To a module with `--restores`: with `keep`, no record, 64 pages and zeros where the head goes (upgrades 7) | The start function takes the memory for new, as two rows above, and the canister's function then runs as in a new memory. No case has such a memory with the word |

A refused upgrade leaves the canister with the module and the memory that it had: a trap of the start function takes back all that it wrote, the drops among it. An upgrade from a kept module to a module without the section is refused by the system with `keep`; with `replace` it passes, and the memory is gone, and the state with it unless the canister carries it through stable memory (11.11; upgrades 7).

**A canister checks for its state after an upgrade** (upgrades 6; R37). The guard refuses a new memory, and the start function a memory with a kept static that the module neither has nor drops, or has with another type. Neither can tell whose memory it is. A kept module takes the memory of any kept module that passes those checks, another canister's too: `counter_kept` keeps nothing, so every kept module takes its memory with `keep`, and each of its own kept statics starts with its first value. The tool cannot refuse that: a module that keeps a static that the memory does not have is the usual way to a new kept static, and the tool does not know which static a canister cannot go on without. `canister_init` does not run at an upgrade, so a canister that needs a state would run without one until it is reinstalled. So such a canister says it in its own `canister_post_upgrade`: it traps when its state is not there. The guard calls the hook after its own check, the trap makes the system refuse the upgrade, and the canister before stays with its module and its memory. `till` has such a hook in all six versions (16.2). The hook also catches a build that forgets the word `--keep`: such a module, installed new, runs with a state that is not kept, and an upgrade to any module that has the hook, to itself too, is refused, so nothing is lost. The hook that runs is the one of the module that comes, not of the one that is installed: an upgrade to a module without such a check is taken, and the state is lost.

**What the tool refuses when it builds a kept module** (upgrades 3 to 7; the two on a static's room are step 2's with other rooms):

| The error | When |
|---|---|
| `error: {name}: unsupported MIR: a kept static that starts with a pointer to a static` | A kept static's first value holds the address of another static. That address is the module's, and the static's bytes outlive the module |
| `error: {name}: unsupported MIR: a pointer to a kept static in a static's first value` | A static that is not kept starts with the address of a kept one, which is not known before the start function has run |
| `error: {name}: unsupported MIR: a static of {size} bytes ends beyond the room that a kept module has for its kept statics and their entries, 2097120 bytes` | The kept statics do not fit a new memory, as `add` would place them. For a thread local the text starts with `a thread local of {size} bytes`. An entry is 8 bytes longer since upgrades 5, and a static's address is rounded up to its alignment after the entry and the name. So for the same name a static aligned to 8 bytes or less starts 8 bytes later, and the largest that fits is 8 bytes smaller; one aligned to 16 bytes starts where it did or 16 bytes later, by the length of its name |
| `error: {name}: unsupported MIR: a static of {size} bytes ends beyond the room that this kept module has for what it doesn't keep, {room} bytes` | The module area ends before the static does. The room is the area less the tool's own data. For a thread local that is not kept the text starts with `a thread local of {size} bytes`. Until upgrades 4 the text ended `for the statics that aren't kept` |
| ``error: {name}: unsupported MIR: `persist::Kept` inside another type keeps nothing: it has to be the static's whole type`` | The mark is a part of the type of a static or a thread local of the canister, and not the whole type (upgrades 4) |
| ``error: {name}: unsupported MIR: the type of what is kept holds a pointer that isn't a `Box`'s, a `Vec`'s, a `BoxSlice`'s or a `BTreeMap`'s, {place}: an upgrade keeps the heap, and not a constant, a function or a static that isn't kept`` | The type of a kept static or thread local of the canister holds a pointer outside the four owners (upgrades 5). Until upgrades 6 the text named `Box` and `Vec` alone, and ended `or a static without the mark`. The place is the names of the types that the pointer is in, the innermost first, each in backticks after `in`, or after `behind` where the next one is an owner and the part is of what it points to |
| ``error: {name}: unsupported MIR: the type of what is kept names more than 1024 types; one that holds itself with a larger generic argument behind a `Box` or a `Vec` names no end of them`` | The type of a kept static or thread local names more than 1,024 types, `types::MOST_TYPES` (upgrades 5). A type of more than 1,024 types that has an end is refused in the same way |
| `error: the names of the kept statics and of the statics to drop, with what the tool writes for each, take {size} bytes, beyond the 983040 bytes that a kept module has for them` | The tool's own data is longer than the module area. It grows with the names of the kept statics and of the `--drop` words, which have no limit of their own |
| `error: --drop {name}: the module keeps a static of this name` | |
| `error: --drop {name}: a static of the library stays, and can't be dropped` | |
| `error: --drop {name}: not the name of a static, which is as the dump prints it` | The word has no `::`. So a `--drop` whose name was forgotten does not take the output's name for it |
| `error: --keep {name}: the module has no static or thread local of this name` | The name after `--keep` is of nothing that the module has (upgrades 6). A word without an effect would let the state that it was to keep start anew after an upgrade |
| `error: --keep {name}: a static of the library is kept or not by the tool's rule, and not by a word` | (upgrades 6) |
| `error: --keep {name}: the command drops this name too` | (upgrades 6) |
| `error: --keep {name}: not the name of a static, which is as the dump prints it` | The word has no `::`, as for `--drop` (upgrades 6) |
| `error: --restores: the canister has no canister_post_upgrade, which is what restores its state in a new memory` | The command has `--restores`, and the canister has no `canister_post_upgrade` (upgrades 7) |
| `error: a kept module without the kept runtime among the MIR files` | |

Without `--kept` the tool builds each of the refused canisters. Three more refusals guard the tool against another kept runtime than the repository's, and no test reaches them, because the repository's does not make them: `a kept static in code that the kept runtime runs before the static has an address`, `error: the kept runtime's {name} has another signature` and `error: the optimizer dropped the kept runtime's {name}`. A static of the kept runtime's own crate is not kept since upgrades 4, so the first of them is not met for such a static.

**The dump** of a kept module has the guard among the exports (`export canister_post_upgrade = fn N, the guard of a kept module, which calls fn M NAME`, and since upgrades 7 `, on a new memory too` after it for a module with `--restores`), and at its end lines that start with `kept: `: `kept: fn N is the guard, fn M the start function`, a line for each of the kept runtime's four functions, `kept: a data segment of N bytes`, a line for each kept static in the order of the slots, and `kept: drops NAME` for each name to drop. A static's line is `kept: static NAME, N bytes, aligned to A, slot K at ADDRESS`, then `, of the library`, `, by the command's word` (upgrades 6) and `, has to start as HASH` where they hold, and then the first bytes. After it come `kept: type of NAME, fingerprint HASH` and the lines of the static's type, each as `kept:   tN = ...` (upgrades 5).

**Size.** After `wasm-opt` `hello`, a kept module without a kept static, is 1,619 bytes larger than the same canister without `--kept`: the kept runtime, the start function and the guard. `counter`, which keeps no static since upgrades 4, is 1,604 bytes larger. Each kept static adds its descriptor, its name and two calls in the start function. `hello` is 146 bytes without `--kept` and 1,765 with it, `counter` 3,167 and 4,771, and `journal_heap`, with fifteen kept statics, all of the library, 37,063 and 42,040. In step 5 the last was 42,152, with sixteen: since upgrades 6 the list of the thread locals is not kept, which is one slot, one descriptor and one name less, and each of the 21 kept modules of canisters with the library's heap is 105 to 119 bytes smaller. In step 4 the three were 1,700, 4,706 and 41,887: since upgrades 5 the kept runtime's `find` has one more comparison and the text of its trap, `add` writes one more word, and each descriptor is 8 bytes longer. In step 3 each of the last two kept one static of its own more, and they were 5,555 and 41,964 (upgrades 4). Step 2's kept modules were about 600 bytes larger than the canister without `--kept`.

**Cost.** A slot costs instructions where a kept static's fields are read in a loop, and a static that is not kept pays nothing (upgrades 4). `fill_count` of `journal_heap` pushes 100,000 bytes onto a vector in a `State`, its log, and replies the instructions of the message. In step 3 the log was kept. Since step 4 it has no mark, and the column of the kept log is also what a trial with the mark on it gave, to the instruction; the tree does not keep that trial. On PocketIC 15.0.0, first call on a new canister:

| Build | Without `--kept` | With `--kept`, step 2 | With `--kept`, the log kept | With `--kept`, the log not kept |
|---|---|---|---|---|
| The default path, no `wasm-opt` | 8,009,520 | 8,009,504 | 8,009,658 | 8,009,672 |
| The release build | 4,889,301 | 4,889,285 | 5,589,631 | 4,889,637 |

In the release build the module with the kept log takes 700,330 instructions more, 7 for each byte, which is 14 percent of this loop; without `wasm-opt` it takes 138 more for the whole call. The module that keeps nothing of the canister's takes 336 more in the release build and 152 without `wasm-opt`, on the first call, which sets up the heap, whose statics are kept; after it the counts are those of the module without `--kept`. Step 5 changed none of these counts: the fingerprint is compared in the start function, and no message's code changed (upgrades 5). Since upgrades 6 the first call of a kept module takes two instructions less, 8,009,670 and 4,889,635 where the last column has 8,009,672 and 4,889,637: the heap's thread locals join the list in that call, and the list's address is a constant of the module now, where it was loaded from a slot. The code of the two modules was not compared. Where a static's address is a constant, `wasm-opt` makes each field's address a constant too. Where the address comes from a slot, the code loads it once before the loop and adds each field's offset inside the loop. The tool could give the offset to the load itself; it does not (18.2). Not measured: what an upgrade costs. The start function calls `find` once for each kept static, and `find` walks the list, so its work grows with the square of the number of kept statics: fifteen in `journal_heap_kept`, eighteen in `keeper_one`. And the start function copies the module area at every start, which grows with the canister's statics and thread locals that are not kept (upgrades 4).

**The limits**, which the tool enforces:

- A name is the static. Another name is another static: the old one has to be dropped, and its value goes with it. A static that is declared inside a function has the number of its block in its name, so it has another name once a block comes before it. A canister's versions have to be one crate. A thread local of `access::thread_local!` has the name `CRATE::NAME::SLOT` and a plain static `CRATE::NAME`, so a state that moves from the one form to the other is another static (upgrades 6).
- A static cannot change its size, its alignment, its type (upgrades 5) or, without a cell, its first bytes under one name. Nor can a type that it names, in the canister or in the library, also behind a `Box` or a `Vec`. One upgrade cannot drop a static and add one of the same name either. It takes two upgrades, one to a module that drops it and one to a module that has the new one, and the value is not carried over. A value is carried over to another type under another name, in two versions (above; upgrades 5).
- No static moves, so the kept area can run out of room that it has: after drops the free room is in pieces, and a new static needs one piece that holds it. There is no way on but smaller statics, or a reinstall.
- The library's statics are never dropped. A canister that stops using the heap keeps the heap's statics, about 120,000 bytes of the kept area with their entries, and the heap's pages.
- Every crate that is not the library's is the canister's own for the tool, `ic0` and `persist` among them: a static of it is kept only with the mark (upgrades 4) or by the command's word (upgrades 6), and a module that no longer reaches a kept one is refused unless it drops it.
- The mark has to be the whole type of the static or thread local (upgrades 4). A thread local of `access::thread_local!` cannot have it, and is kept by the command's word (upgrades 6).
- A kept static or thread local of the canister holds no pointer but an owner's, so of the library's types that own memory it can have a `Box`, a `Vec`, a boxed slice and a `BTreeMap`, and what is made of them, and no other (upgrades 5, upgrades 6).
- A memory of step 2 has the format's number 1, and one of steps 3 and 4 the number 2. Both are refused, the second since upgrades 5: an entry has one more word there and its name follows it at once, so nothing converts a record. A canister that runs a kept module of an older format comes to a module of this format only by a reinstall, without its state: an upgrade with `replace` gives the new module a new memory, and the guard refuses it, as it refuses every upgrade that did not keep the memory. A module with `--restores` passes the guard but finds no save, since no tool builds a module that both fits such a memory and can save (11.11). A memory of format 3 has that way.
- An upgrade does not carry the memory of a module without the section into a kept one: the kept module's guard refuses the new memory that it gets. The way there is through stable memory (11.11; upgrades 7): the module without the section saves its state in its `canister_pre_upgrade`, and the kept module is built with `--restores` and loads it. A kept module becomes one without the section only with `replace`, and its state goes along only in a save.

**What the tool does not check.** A kept module's author has to see to these:

- **Who wrote the memory.** The start function knows a kept memory by its record alone. The system asks the section of the new module only (16.2), so with `keep` it hands over the memory of any module, and one whose memory holds a sound record at 2,097,152 is taken as kept, also when no kept module of the tool wrote it. The start function cannot ask the system what the old module was. Only a controller can ask for such an upgrade.
- **The record's own soundness, beyond its form.** The record has no checksum. `begin` refuses a list that is not a list of blocks in the area. A memory whose words were changed into another sound list is taken as it is: a list cut short loses the statics behind the cut, and the module starts them anew.
- **Pointers into the module area.** A pointer to a constant that the code wrote into a kept static or onto the heap is the old module's address, and the new module may have another constant there. A `&'static str` kept in the state is such a pointer, and so is the pointer to the table of a `dyn` value. A pointer in a static's first value is caught when the module is built, and since upgrades 5 so is a kept static of the canister whose type holds such a pointer (the pointer check, above). What the tool cannot see is an address in a number, a kept `u64` that holds the address of a constant or of a function, and a `Box` or a `Vec` that unsafe code made of a pointer to something that is not on the heap: the check goes by the type.
- **Function pointers.** A function pointer in memory is an entry of the old module's function table, and the new module's table may have another function at that entry. The pointer check refuses one in the type of a kept static of the canister (upgrades 5).
- **Types.** Since upgrades 5 an entry has the fingerprint of the static's type, with the types of what it owns on the heap behind a `Box` or a `Vec`. What the fingerprint does not see is read as the new type: two fields of one type that change places, a field or a variant with another name, and a value that the new code reads in another sense, seconds for milliseconds. The fingerprint is 64 bits of FNV-1a, which is no hash against an adversary; the author of a canister is the one who builds its modules.
- **What is behind the library's own pointers** (upgrades 5). The allocator's statics have fingerprints, and the blocks that their raw pointers point to, with their headers, have none: a library that lays out the heap in another way with statics of the same types is not refused. Rule R36 is for that.
- **The compiler's layouts.** Two versions of a module agree on a type's layout only if one compiler laid it out. Since upgrades 5 a layout that differs in a size, an alignment, a tag or an offset gives another fingerprint, and the memory is refused.
- **What a dropped static owned.** `--drop` takes the entry out of the record and frees its room in the kept area. It runs nothing of the static's type: a dropped `State<Vec<u8>>` leaves the vector's buffer allocated on the heap for good.
- **What a static that is not kept owned** (upgrades 4). Such a static starts anew after an upgrade, and the kept heap still has what it owned as allocated. The old module's `canister_pre_upgrade` is where a canister can give it back: `keeper`, version two, empties its draft there (16.2).
- **A kept thread local's stale words** (upgrades 6). A kept thread local of `access::thread_local!` that was used has, after an upgrade, a link to where a node was and the index of its destructor in the module before. Nothing reads them on the Internet Computer, where a thread does not end, and no test reads them either. Nor is a thread local checked that is lent when the module is replaced: that state is a number in its own bytes. A message that ends has given back what it lent, and an upgrade comes between messages. Until upgrades 6 a kept module kept the library's list of the thread locals, and a canister with such a thread local that was not kept failed after an upgrade (the list, above).
- **What a canister calls `Persist`** (upgrades 4). An `unsafe impl Persist` is the author's word. The MIR does not have the implementations of a marker trait, so the tool cannot see it. Since upgrades 5 the tool does not go by that word for pointers: it walks the type of each kept static of the canister itself (the pointer check, above). The word still stands alone for what the walk cannot see, an address in a number and a `Box` or a `Vec` that unsafe code made of something that is not on the heap.
- **With the word, nothing asks `Persist`** (upgrades 6). For what `--keep` keeps, the tool's pointer check is the only check of the type. It lets through any type of the canister's that owns its memory through the four owners. An address that is kept as a number is not seen, with the word as with the mark.
- **Whose memory it is** (upgrades 6). The tool does not check it: a kept module takes another canister's kept memory if no name of that memory is in its way. `till` traps in its own hook when the memory has no till. That is a check that its state is there, and not of whose memory it is: a memory that has a kept static of the state's name and type passes it. The canisters of the steps before have no such hook (a canister checks for its state, above; R37).
- **The order of a kept map** (upgrades 6). A `BTreeMap<K, V>` is kept as its nodes are, in the order that `K`'s `Ord` gave in the module that put the keys in. A later module whose `Ord` for `K` orders them in another way searches the map wrongly. The fingerprint is of the layout and not of the code.
- **What an owner's pointer points to** (upgrades 6). For a `Box` it is one value of the generic argument's type. For a `Vec`, a boxed slice and a map's block it is the library's arrangement of such values: the length and the room beside the pointer, a block's keys and values. The lines of the type have the types and the owner's own fields, and not that arrangement, so a library that arranges a block in another way under the same names and sizes is not seen. Rule R36 is for that too.
- **The old entry of the list** (upgrades 6). A memory of step 5 keeps its entry `os::thread_local::REGISTERED`, 8 bytes and the entry, for good: `--drop` refuses a name of the library.
- **With `--restores`, a new memory** (upgrades 7). The guard of such a module refuses no upgrade. The canister's own `canister_post_upgrade` is what restores the state in a new memory or traps, and the tool checks only that the canister has that function (R38).
- **An old save** (upgrades 7). A save that stays in stable memory after the state has moved on is taken for the state by a later upgrade that comes to a new memory. The canister makes it none (11.11; R39).

Not tested: an upgrade without a word from a module with the section to one without it; a system newer than PocketIC 15.0.0. A kept module with a `canister_pre_upgrade` is tested since upgrades 4, in `keeper`, version two. Of the pointer check no test has a `dyn` value, a coroutine or a SIMD type in a kept static, or an array of no elements of a pointer's type, which holds no pointer and is let through (upgrades 5). Since upgrades 6 the four owners are in what `till` keeps; a `String`, a `BTreeSet` and a `VecDeque` are let through by the names of what they are made of, and an `Rc` is refused by its field, by the rule and without a test of their own. Nothing compares `OWNERS` with the `impl`s of `persist`. The segments of a kept module after `wasm-opt` are checked to be passive, and not what the start function does with them; the cases run the modules of all four builds, and since upgrades 8 across `wasm-opt` on each path and across the two paths, without `wasm-opt` and after it, in both directions: every upgrade of the case file is to the module that the case names, of the kind that the canister does not run, once from each kind of install (16.4). Both crossings at once are not tested: no run has an upgrade from the default path without `wasm-opt` to the plain path after it, or from the release build to the plain path without it. Nor is an upgrade that the case file does not have (`NOTES-upgrades-step-8.md`). That a module of step 6 takes a memory of step 5 was run by hand, 48 lines of cases on four canisters. The ledger is not among this folder's kept modules: its trial was by hand, on a branch that is not on GitHub (`NOTES-upgrades-step-6.md`). By the design report the replica's main branch refuses an upgrade whose module declares a larger first size than the kept memory has, where PocketIC 15.0.0 grows the memory. Between kept modules the first size is always 64 pages, so that touches only an upgrade from a module that is not a kept module of the tool.

### 11.11 Stable memory and a save (upgrades 7)

A kept module takes a memory only as it is: nothing converts it (11.10). Stable memory is the other route, for the state that has to get to a module with another layout. It is a canister's second memory, which the system hands to the next module at every upgrade, whatever the two modules are. The module that goes writes the state there, and the module that comes reads it. `NOTES-upgrades-step-7.md` has the reasons.

**The four rows** are rows 11 to 14 of the table (11.4):

| Symbol | What it does |
|---|---|
| `ic0_stable64_size` | Gives the size of the stable memory, in pages of 65,536 bytes |
| `ic0_stable64_grow` | Takes the pages to add, and adds pages of zeros. Gives the size before, or -1 if the system gives no more |
| `ic0_stable64_write` | Takes the offset in stable memory, the address of the bytes and their count, and writes. Traps if the bytes would end after the stable memory's end |
| `ic0_stable64_read` | Takes the address to fill, the offset in stable memory and the count, and reads. Traps if the stable memory has fewer |

`canisters/ic0.rt` has a helper on each: `stable_size()`, `stable_grow(pages)`, which gives `false` for the system's -1, `stable_write(offset, bytes)` and `stable_read(offset, buffer)`, of which the last two do not call the system for no bytes; `STABLE_PAGE` is 65,536. What PocketIC 15.0.0 showed, in the cases of `vault` (16.2): a canister starts with no stable memory; a read that ends one byte after the stable memory's end traps with `stable memory out of bounds`, and the read of the last eight bytes passes; `stable_grow` for 2^40 pages gives `false`, and the size is as it was. The four are called in updates, in queries (`size` and `read`), in `canister_pre_upgrade` and in `canister_post_upgrade`. No case calls one in `canister_init`.

**A save** is what the crate `stable` (`canisters/stable.rt`, built with `proved = False`) writes and reads: a head of 24 bytes at the start of stable memory and the canister's bytes after it. A number is 8 bytes, low byte first.

| At | What |
|---|---|
| 0 | The eight bytes `ratlsave` |
| 8 | The canister's own number for the format of its bytes |
| 16 | The count of the bytes |
| 24 | The bytes |

What the bytes are is the canister's. The tool and the crate know nothing of the canister's types, so nothing is derived: the canister writes each field and reads it back in the same order. A version that writes other bytes gives them another number, and reads the numbers before it for as long as a canister may come from a module that wrote them. The head has no number of its own: a change of the head would take other first bytes.

| Call | What it does |
|---|---|
| `Writer::new(format)` | Starts a save. A save that stable memory has is none from here on |
| `writer.bytes(..)`, `writer.number(..)` | Adds bytes, or a number. Stable memory grows as it is needed; the writer traps with `stable: the system gives no more stable memory` if it cannot |
| `writer.finish()` | Writes what is buffered and then the head. Gives the count of the bytes. Without it there is no save |
| `Reader::open()` | The save, or `None` if stable memory has no pages or other first bytes. Traps with `stable: the save's count is more than the stable memory has` |
| `reader.format()`, `reader.left()` | The format's number, and how many bytes were not read yet |
| `reader.bytes(..)`, `reader.number()` | The next bytes, or the next number. Traps with `stable: the save ends before what is read from it` |
| `reader.finish()` | Traps with `stable: the save has bytes that were not read`. Then writes zeros over the save's first eight bytes |
| `saved()` | Whether stable memory starts with a save that was not read |
| `discard()` | Makes such a save none: zeros over its first eight bytes |

The writer and the reader each have a buffer of 4,096 bytes in their own bytes, and call the system once for that many. They need no allocator, so a canister without a heap can save. A trap undoes what its message did to stable memory too. So a `canister_pre_upgrade` that traps half way leaves the stable memory as it was, and so does a `canister_post_upgrade` that traps on a save: the save is still there for another module to read. The head is written last and `Writer::new` makes an old save none, for a writer that is dropped without `finish` in a message that goes on: stable memory then has no save, and not an old head before new bytes. The crate takes the stable memory from its start. A canister that has other things in stable memory cannot use it as it is. There is one save, and a canister has one `Writer` or one `Reader` at a time. Neither knows of another one: a second writer writes over the bytes of the first, and a reader that finishes makes the save none that is there then, also one that a writer finished after the reader opened its own. Nothing checks that.

**An old save** (R39). A save is the state at the time when it was written. If it stays in stable memory after the state has moved on, a later upgrade can take it for the state:

1. A kept module has a `canister_pre_upgrade` that saves. It runs before every upgrade of that module, also before one that keeps the memory.
2. After an upgrade with `keep` the canister has its state in the memory, and the save beside it. Messages change the state.
3. An upgrade with `replace` that skips `canister_pre_upgrade` comes to a new memory, finds the save and loads it. The canister runs on with the state of step 1, and nothing says so.

So a save is read once, since `reader.finish()` makes it none, and a kept canister that has its state after an upgrade calls `stable::discard()`. Version four of `vault` does, and the upgrade of step 3 is then refused, since stable memory has no save. The save need not be the version's own: version four saves before an upgrade with `keep` to version three or to version six, which write no save, and the save is then beside their state. So all four kept versions of `vault` make a save none. A version that knows nothing of saves does not do that: a module that was built before the canister had a save. An upgrade with `keep` from a version that saves to such a module leaves the save where it is, and the three steps above then go as they are written. The author sees to it that every version that is installed after the first that saves knows of the save. No version of `vault` is such a module, and no case has one. The same holds for a save that an ordinary message wrote.

**From a kept module to another layout.** A kept module refuses a memory whose record has another format number than its own, and a memory with a kept static of another type. For a type of the canister's own there is a way that stays in the memory (how a kept value gets another type, 11.10). Where the type that changed is the library's, or the record has another format number, the state goes through stable memory, in two upgrades:

1. With `keep`, to a module that fits the memory as it is and has a `canister_pre_upgrade` that saves. It is built with the library that the installed module was built with, and with a tool whose kept modules have the same layout: the areas, the record's format (R32) and the runtime's crates. That tool has to have the rows of stable memory, so for a module of before step 7 of the upgrades it is not the tool that built it. Step 7's tool builds a module of step 6 with the bytes that it had (R18), so it fits such a memory. A memory of steps 2 to 4 has no such tool: the tools that fit it have no rows of stable memory, and a tool that has the rows refuses its record's format (R32).
2. With `replace`, to the module with the new layout, whose command has `--restores` (11.10). The system runs the first module's `canister_pre_upgrade`, gives the second module a new memory, and that module's `canister_post_upgrade` loads the save.

`vault` does it from version three to four and from four to five (16.2). Before them, five is refused twice: in the memory of three, since the state has another type, and in a new memory, since three wrote no save. After them, five is a kept module like any other: an upgrade with `keep` keeps the state. No way leads back from five to four: four is refused in five's memory for the type, and in a new memory by its guard. A version that is built to be left this way has the `canister_pre_upgrade` from the start, as version four has it. A canister whose installed module has none needs the first upgrade, and for that a module of the same layout: the same sources and library, a tool with the same layout and the rows of stable memory, and one function more.

**What the author has to see to.** Nothing of this is checked by the tool.

- **The module that comes reads what the module that goes wrote.** The format's number is the canister's word for it. `vault` reads each count before it reads that many entries, and compares it with the bytes that are left, so that a wrong count is a trap with a text and not a long loop.
- **`canister_pre_upgrade` runs in the module that goes.** A fault in it cannot be mended by the module that comes. If it traps, the system refuses every upgrade that runs it. An upgrade can skip it, with `skip_pre_upgrade` among the flags of `install_code`. A kept module loses nothing by that, as version six of `vault` shows. A module without `--kept` is then left with no save to load, and its `canister_post_upgrade` refuses the upgrade: the state stays where it is, in a module that cannot be upgraded with it.
- **An old save**, as above (R39).
- **One writer or one reader at a time**, as above.
- **An upgrade has the system's limit of instructions.** A save and a load take some for each entry.
- **The pages of a save stay the canister's** after the save was read. Stable memory does not get smaller.
- **With `--restores` the canister's function is what refuses a new memory** (R38).

**Cost.** Whole messages of `vault`'s method `cost`, which saves, or loads, and replies the instruction counter, on the release build and PocketIC 15.0.0. The state has that many amounts. An amount is 16 bytes in format 1, which version one writes, and 24 in format 2, which versions two and five write.

| Amounts | Save, format 1 | Load, format 1 | Save, format 2 | Load, format 2 |
|---|---|---|---|---|
| 0 | 37,000 | 41,555 | 28,511 | 41,575 |
| 1,000 | 654,381 | 1,523,228 | 944,348 | 2,332,434 |
| 10,000 | 6,254,516 | 15,606,361 | 9,228,247 | 23,763,458 |
| 100,000 | 62,215,440 | 158,518,703 | 92,035,387 | 240,269,590 |
| 1,000,000 | 624,809,214 | 1,689,731,865 | 922,999,809 | 2,511,287,591 |

That is 625 instructions for an amount of format 1 to save and about 1,600 to load, and 923 and about 2,400 for format 2. Which part of a load is the map's `insert` was not measured. On the default path without `wasm-opt` a million amounts take 1,115,536,471 and 3,245,489,052 in format 1 and 1,644,232,170 and 4,454,464,889 in format 2. The numbers of format 2 are of version two, but for the rows of a million amounts, which are of version five, whose other counts differ from version two's by less than 0.1 percent. With no amounts a save of version one has about 8,500 instructions more than a save of version two: version one has `Writer::new` as a function, which gives the 4,120 bytes of a `Writer` back by value, and the other versions have it inline. That reading was not measured by itself. An upgrade with `keep` does none of this work: the start function's work is the same for a million amounts as for none. With a million amounts the save is 16 megabytes in 245 pages of stable memory, and 367 pages in format 2. PocketIC refused an upgrade that came right after another one of that size, as rate limited for the instructions of the install before, and took the next one two messages later: a large state cannot be upgraded twice in a row. No upgrade came near the system's limit of instructions for one upgrade, and the size that does was not looked for. Module sizes, release build: version three, which is kept and writes no save, is 50,677 bytes, 54 more than before it made a save none; four, with the writer and `canister_pre_upgrade`, 54,178; five, with the writer, the reader and the three methods for the cases, 60,391; one, without `--kept` and with all of it, 54,872.

**Not checked:** a reinstall, which takes the stable memory away by the system's documents, and for which the runner has no word; the limit of instructions of an upgrade; stable memory of more than 367 pages, and what `stable_grow` refuses but for one case of 2^40 pages; the four calls in `canister_init`; a memory of a module without `--kept` that looks new, in an upgrade to a module with the word; a real subnet. The ledger has no save and no `--restores`. No contract says what the guard does or what a row is. Of 18 faults that were put into the tool, the library or a canister one at a time, each is caught, three of them by one check alone, which the cases pass: the order of two rows, the rows' place in the table, and the words after `--restores`. The faults were put into the tree of before the review and not again after it. Of the 19 case lines that the review added, 11 fail on the modules as they were.

## 12. The optimizer in front, and `wasm-opt` behind

### 12.1 What runs

On the default path the tool makes one call into the compiler's optimizer, the one of `-O3`, through public items only:

1. All functions and declarations of all units are handed over as one crate. The page runtime's two functions are marked as never to be inlined (step 7; see 12.4).
2. `backend::rewrite_crate(ItemId::root("the entry points"), ..., Budget::large(), pool)` with a pool of one thread, so that the same input gives the same bytes (rule R26).
3. `apply::apply` gives the units back: a crate with what the optimizer wrote, then the units as given without the functions it changed.

The lowering that follows is the plain path's, on these units.

### 12.2 What does not run

None of the compiler's whole-program passes run: no pruning, no folding or emptying of statics, no hints, no profile. They assume one `main`: they keep what one `main` reaches and fold a static's loads as if `main` were the only code. A canister has many entry points that share statics across messages.

`Budget::large()` is used unchanged. In it the optimizer does not assume that it sees all calls, so every function of the crates is kept, also an entry point that the canister calls itself.

### 12.3 Order of the steps

- **A program.** `main` is found on the units as given, so its error is the plain path's. The optimizer runs with `main` as the root. `main` is found again by its id and is instance 0.
- **The page runtime (step 7).** If its two functions are among the units, they are roots as well, for a program and for a canister, and are found again by their ids after the optimizer.
- **The kept runtime (upgrades 3).** In a kept module its four functions are roots as well, and are found again by their ids after the optimizer.
- **A canister.** Entry points and imports are checked on the units as given. The adapters are added to the imports. The optimizer runs with the entry points as roots. Each entry point is found again by its id. Then the walk, the linking and the exports are the plain path's, with the same export names in the same order.

Errors of this stage: `error: there is no crate to optimize`, `error: the optimizer's result does not fit the crates: {misfit}` and `error: the optimizer dropped the page runtime's {name}`.

### 12.4 What to know about it

- The optimizer may assume that code has no faults: an unchecked index is in range and a strict operator does not overflow.
- Optimized MIR needed no form that plain MIR lacks.
- Copies of a function that only a descriptor leads to are not added. A call of one is refused with `calls a function that has no MIR`. This matters once `dyn` comes in.
- The two paths can differ in what they refuse. `refuses_dyn` is refused on the plain path; on the default path the optimizer resolves its calls and the module is valid and right.
- Replies of a canister are the same on both paths. Instance counts and module sizes are not.
- A `canister` run takes about 0.5 s, a `canister-plain` run 0.02 s.
- The optimizer does not see that a page intrinsic reaches the page runtime, so it cannot inline the runtime into the allocators. A crate that calls the runtime's functions directly is another matter: a copy of `map_pages` inside such a caller would be no runtime instance, its own `MapPages` would call the runtime, and that call would take pages from the pool that the copy is changing. So the two functions are never inlined. Only the test canister `pool` calls them directly. A function that the runtime calls may be inlined anywhere, because none holds a page intrinsic. (step 7)

### 12.5 `wasm-opt`

The scripts run `wasm-opt` with the flags of 2.4; the tool never calls it. It works on the module alone and knows nothing of types or generics. It removes an import that nothing calls, so a release build may lack the `ic0.trap` that the tool always writes as import 0.

**A kept module after `wasm-opt`** (upgrades 8). `wasm-opt` changes neither what a kept module leaves in the memory nor what it expects there (11.10). The places of the areas are numbers that the tool and the library write into the code, and `wasm-opt` rewrites code without changing which addresses it reads and writes. A kept static is found by its name, through the record, and its type by the fingerprint that the tool computed; neither is a number that `wasm-opt` counts anew, as it does the numbers of the functions. The data stays passive, in one segment or in several. So a module after `wasm-opt` takes the memory of a module without it, and the other way round, and a save in stable memory that the one wrote is read by the other (11.11). `canisters/check.sh` plays every case across `wasm-opt` on both paths (16.4). That is checked for the flags of 2.4 and version 133 of Binaryen, and for nothing else (18.1). A tool that takes custom sections away takes away the one that the system asks of a module that is to get a kept memory.

## 13. Allocators and pages (steps 6 and 7)

### 13.1 Allocators

`Box` and `Vec` reach four functions of the crate `global`: `allocate`, `allocate_zeroed`, `deallocate` and `reallocate`. A crate defines them with one line. **Each program and canister that allocates names one of the library's allocators** (rule R29). Without the line the functions have no MIR and the tool refuses the crate.

| Allocator | Line | Behaviour |
|---|---|---|
| `bump::PerThread` | `#[global_allocator] static HEAP: PerThread = PerThread;` | Cuts blocks from 64 KiB chunks. Never frees: a canister with it grows with every message that allocates and commits |
| `heap::Heap` | `#[global_allocator] static HEAP: Heap = Heap;` | Reuses freed blocks. The allocator to use for a canister that lives long |

Both come with Rattle and are used as they are (rule R28). No allocator is written for this backend and none is copied into the tool's folder.

`heap` is modelled on mimalloc. It takes memory from the host in segments of 2 MiB, each at a multiple of 2 MiB. A segment is cut into pages of 64 KiB, 512 KiB or the whole segment, and a page serves blocks of one size. A block above about 252 KiB gets a mapping of its own, in multiples of 512 KiB; freed, such a block is kept for reuse in one of a fixed number of slots.

### 13.2 Pages: the page runtime (step 7)

The page operations are MIR intrinsics. On a native host they are calls of the operating system, which takes pages back. Wasm has only the instruction `memory.grow`, and the Internet Computer has no call that takes a page back. So a small runtime inside the module stands between the intrinsics and `memory.grow`: it keeps the ranges that are given back and hands them out again.

**Where.** `runtime/pages.rt`, the crate `wasm_runtime`, target `//tools/wasm/runtime:wasm_runtime`, unproved, written in Rattle. It has two public functions without generic parameters:

```rust
pub fn map_pages(size: usize) -> *mut u8                 // Wasm: (i64) -> i64
pub unsafe fn unmap_pages(start: *mut u8, size: usize)   // Wasm: (i64, i64) -> ()
```

**What they promise.** What the interpreter defines for the two intrinsics, and one thing more:

- `map_pages(size)` gives the start of `size` bytes that are zero, at a multiple of 4,096. It gives null if the host refuses or if `size` is above 2^47. The range it reserves is `size` rounded up to 4,096, and at least 4,096.
- `unmap_pages(start, size)` gives back a run of pages. Any run of a mapping can be given back, not only a whole mapping. The size is rounded up to 4,096.
- If the rounded size is a multiple of 2 MiB, the start is a multiple of 2 MiB.

**Lowering.**

| Intrinsic | Outside the runtime | In a runtime instance (section 10.2) |
|---|---|---|
| `MapPages(size)` | `[size] ; call K + n`, with `n` the number of `map_pages` | `pages = size > 0xFFFFFFFF0000 ? 0x1000000000000 : (size + 65535) >> 16`; `memory.grow`; the result is the old size in bytes, or 0 (null) if the grow gave -1 |
| `UnmapPages(pointer, size)` | `[pointer] [size] ; call K + n`, with `n` the number of `unmap_pages` | Nothing. The operands are evaluated and dropped |
| `RemapPages(pointer, size, new)` | Nothing; the result is null, which the caller answers by copying | The same |

The lowering checks the Wasm signatures of the runtime's functions; with another one the instance is refused with `the page runtime's {name} has another signature`. Without the runtime a page intrinsic is refused with `MapPages without the page runtime` or `UnmapPages without the page runtime`; the walk's error of 10.2 comes before it.

**State.** One static, the pool:

- `top`, the end of the last range the host gave, or 0 before the first;
- a table of at most 64 free ranges, each with a start, a size and a flag `clean`.

The ranges are in address order, do not overlap, and no two touch. Every byte of a clean range is still the host's zero. Because the state is a static, a trap or a query rolls it back together with the memory.

**Algorithm.** Constants: `PAGE = 4096`, `UNIT = 65536`, `BIG = 2097152`, `SLOTS = 64`, `MOST = 1 << 47`. `host(n)` is the intrinsic `MapPages(n)` inside the runtime, a plain `memory.grow`, called with a multiple of `UNIT`.

```
map_pages(size):
    if size > MOST: return null
    need  = max(PAGE, round_up(size, PAGE))
    align = BIG if need % BIG == 0 else PAGE
    if top == 0:                         # first call: learn where the memory ends
        p = host(UNIT);  if p is null: return null
        insert(p, UNIT, clean);  top = p + UNIT
    a = take(need, align);  if found: return a
    last = the free range that ends at top, if there is one
    base = the start of last, or top
    a    = round_up(base, align)         # a + need > top, or take would have found the block
    ask  = round_up(a + need - top, UNIT)
    p = host(ask);  if p is null: return null
    old = top;  top = p + ask
    if p != old:                         # never on Wasm, whose new pages follow the old ones
        insert(p, ask, clean);  return take(need, align), or null
    if there is last: remove it from the table;  low = its start;  flag = its flag
    else:             low = p;  flag = clean
    if not flag and a < old: fill [a, old) with zeros
    insert(low, a - low, flag)           # what is left below the block
    insert(a + need, top - a - need, clean)   # what is left above it; all of it is fresh
    return a

take(need, align):
    for each free range (start, size, clean), lowest address first:
        a = round_up(start, align)
        if a + need <= start + size:
            remove the range
            insert(start, a - start, clean)
            insert(a + need, start + size - a - need, clean)
            if not clean: fill [a, a + need) with zeros
            return a
    not found

unmap_pages(start, size):
    if size == 0 or size > MOST or start > MOST or start is not a multiple of PAGE: return
    length = round_up(size, PAGE)
    if [start, start + length) overlaps a free range: return
    insert(start, length, not clean)

insert(start, size, clean):
    if size == 0: return
    merge it with the free range that ends at start and with the one that starts at
        start + size, if there are such; a merged range is clean only if all its parts are
    if the table is full: drop the smallest range, which may be the new one
```

- The runtime asks the host in multiples of 64 KiB and hands out multiples of 4,096. What is left of a unit stays in the pool for the next request.
- When the memory grows, the block is cut out of the new pages before anything is inserted into the table, and the last free range is removed first. So a request never depends on a free slot of the table: a full table can lose what is left over, not the block. The first version inserted the new pages and then searched, and a full table could drop them; the review of step 7 found it (`NOTES-step-7.md` part 6).
- A range that was given back is cleared when it is handed out again, with one `memory.fill`: about one instruction per byte (section 17). Fresh pages from the host are not cleared.
- A call of `unmap_pages` that cannot be right is ignored: a size of 0, a start that is no multiple of 4,096, a range that overlaps a free one. A range that is still in use and is given back by mistake is not detected.
- The runtime allocates nothing and calls no allocator.

**Why the 2 MiB rule.** `heap` needs each segment at a multiple of 2 MiB, and asks for 2 MiB or 16 bytes less (`heap/src/vacant.rt`). `memory.grow` gives pages at the memory's end, which is aligned by chance only. If the address is not aligned, `heap` unmaps the range and maps again, longer by the excess. That works on a host that puts a new mapping right below the last one, and fails on one that appends: `heap` tries again behind a filler and in the end maps 4 MiB for one segment. Before step 7 every one of those unmapped ranges was lost, and `journal_heap` stood at 27.3 MB after its first fill. A pool without the rule would still waste 2 MiB for each segment and clear every reused range. With the rule the first try is aligned and `heap` unmaps nothing at a new segment. The pages that are skipped for the alignment go into the pool and serve smaller requests.

### 13.3 Running out of memory

When the host refuses, `MapPages` gives null and the allocator gives an error. The `try_` functions of `Vec` pass it on, so a method can answer. Everything else aborts, which is `unreachable`: the caller gets reject code 5 without a readable text, and the message's changes are rolled back.

### 13.4 Limits of the page runtime (step 7)

- **Memory never shrinks.** Pages that are given back are reused, not returned to the Internet Computer. A canister's memory size is its high-water mark.
- **A full table loses a range.** When the table holds 64 free ranges and another comes that touches none of them, the smallest of the 65 is dropped; on a tie that is the new one. Its pages are never handed out again. Neighbours merge, so this needs 64 free ranges of which no two touch. `heap` gives whole segments back on its own as its list of spare segments shrinks, so a heap of a few hundred MB that shrinks unevenly can get there, and then loses 2 MiB with each further range. The limit was weighed against the designs of 13.5 and kept for now. The canister `pool` forces the case with 100 ranges that do not touch and checks only that mapping still works.
- **Reuse costs a clear.** About one instruction per byte: 2.1 million for a segment of 2 MiB.
- **`RemapPages` gives null.** A large block that grows is copied.
- **The marking is by reach.** A function that the runtime calls and that the rest of the program calls too is a runtime instance (section 10.2). If such a function ever held a page intrinsic, its outside callers would get the plain `memory.grow`. Today none does.

Where `heap` gives pages back, which now go into the pool:

| Place | When |
|---|---|
| `vacant::map_aligned`, `vacant::map` | When a segment's first mapping is not at a multiple of 2 MiB. With the runtime this no longer happens |
| `kept::keep` | When the slots for a freed large block's size are full; the oldest kept block goes |
| `heap::trim()` | When a program calls it |
| `Alloc::map` | When the host refuses memory: kept blocks are unmapped and the heap trimmed before one more try |

`bump` never unmaps. It gains from the runtime only that a request below 64 KiB no longer takes a whole Wasm page.

What the checks hold (section 16): the memory of `journal_heap` is the same after the third round as after the first, for filling and clearing, for `churn` and for `spread`, which keeps 20 large blocks alive at once and so makes `heap` unmap. Its memory after the first fill has an upper bound.

### 13.5 The pool's limit, and what could replace it (step 7; not built)

**The issue.** The pool is a table of 64 free ranges in a static. A 65th range that touches none of them pushes the smallest one out, and those pages are lost for good (13.4). How often a real canister gets there is not known:

- `heap` gives back whole segments of 2 MiB as its list of spare segments shrinks, and large blocks in multiples of 512 KiB when its slots for kept blocks are full.
- Free neighbours merge, so the count is that of the gaps between ranges in use, not that of the ranges given back.
- A heap that grew to a few hundred MB and then shrank unevenly can have more than 64 such gaps.
- Nothing reports a drop today. A counter of dropped bytes in the pool's static, which a test canister could read, would show whether a canister gets there. It is not built.

**What a replacement has to respect.** A search costs more than its instructions. On the Internet Computer a message pays for each Wasm page of 64 KiB that it touches first, at its first read or write: 80,000 instructions on PocketIC 16.1.0, and about twice that in an update (section 17; `NOTES-step-6.md` part 13). Today's table sits in the statics, so a search touches one Wasm page, or two, however many ranges are free.

**The designs.** None is built and none is decided.

| Design | How | For it | Against it |
|---|---|---|---|
| A larger table | More slots in the static; a slot takes 17 bytes | The least code | Still a limit. The tool writes statics into the data segment, zeros included: 1,024 slots are about 17 KB in every module that maps pages, unless `wasm-opt` drops them, which was not measured |
| A list inside the free ranges | Each free range holds its size, its flag and the address of the next range in its first bytes. The static holds only the head | No limit, and a static of a few words | A search or an insert walks the list and reads the start of every range it passes. Ranges mostly lie in different Wasm pages, so the walk pays up to one page charge for each range it passes: 80,000 instructions or more, where the table takes a few. That is slow, and it is paid again in every message that maps or unmaps. It also writes into free pages: a clean range is no longer all zeros, and its header has to be cleared when the range is handed out |
| Both: the table first, the list as overflow | A range goes into the table. Only when the table is full does it go into a list inside the ranges. `map_pages` searches the table and walks the list only if the table has nothing that fits. A range moves from the list into the table when a slot is free | As cheap as today while there are at most 64 ranges, and nothing is lost after that | Two structures that have to agree. A range in the table and a neighbour in the list merge only if the insert walks the list, which brings the page charges back; without that, neighbours can stay apart and a large request can fail to find room that is there |
| A second table, opened when the first is full | When the table is full, the runtime takes a page for a further table and links it from the static; more follow in the same way. A table in a 4 KiB page holds about 240 ranges, and tables that share a Wasm page share its charge | No limit. A search reads the tables only, so it touches a page for each table, not for each range. Nothing is written into free ranges | The runtime has to take the page for a table out of the pool while it is changing the pool, which needs care. A table's page is given back only if that is designed too. The ranges are either kept in order across tables, which makes an insert move entries from table to table, or left unordered, which makes merging a search of all tables |

**Assessment.** If the limit is lifted, the second table fits the page charge best: its cost in touched pages grows with the number of tables, and that of both list designs with the number of ranges. The mixed design is the smallest change to today's code. The counter of dropped bytes should come first, to learn whether any of this is needed.

## 14. The module

The encoder writes these sections, in this order, and no others:

| Id | Section | Contents |
|---|---|---|
| 1 | type | One type per import, then one per function. Equal types are not merged |
| 2 | import | Only with imports. All are functions |
| 3 | function | Function `j` has type `K + j` |
| 4 | table | Only with entries. One `funcref` table, minimum entries + 1, no maximum |
| 5 | memory | One 64-bit memory without maximum; minimum as in section 5, or the `pages` that the `Module` gives (upgrades 2) |
| 6 | global | One mutable `i64`, first value 1,114,112 |
| 7 | export | The exports, then `memory` |
| 8 | start | Only when the `Module` names a start function: its index, imports included (upgrades 1) |
| 9 | element | Only with a table. One active segment at index 1 |
| 12 | data count | Only with passive data: the number 1 (upgrades 1) |
| 10 | code | Each local is declared on its own |
| 11 | data | With active data, only with data: one active segment at 1,114,112. With passive data, always: one passive segment, also when the data is empty, so that `memory.init` is valid (upgrades 1) |
| 0 | custom | One for each that the `Module` lists, after everything else and in the list's order: a name and bytes (upgrades 1) |

- The tool builds every module but a kept one through `module_with_table`: without a start function, with active data, without custom sections and with the memory's first size left to the encoder. So such a module has no start section, no data-count section and no custom section: no names, no canister metadata. (upgrades 1)
- A kept module (section 11.10) is built through `encode`: with a start function, one passive segment, the one custom section `icp:private enhanced-orthogonal-persistence` and `pages` of 64. `Module.pages` is a first size of the memory that is written as given; `None` is the size that the data and the stack need. `tests/encoded.wasm`, which a test program writes with the encoder alone, has the first three as well (16.4). (upgrades 2) The contract of `encode` covers a kept module like any other: the start section, the data count section, the passive segment, the custom section and the given size are in the spec (proof A3).
- Beyond Wasm 1.0 the modules use memory64, bulk memory (`memory.copy`, `memory.fill`) and sign extension. They use no multi-value, no SIMD, no threads and no `call_indirect`. `memory.init` is bulk memory as well (upgrades 1). Only a kept module has it, in its start function, which also reads `memory.size`, an instruction that the encoder has since that step (upgrades 2).
- The encoder gives up, and the tool reports `the module is too large`, when a section, a body, a name or the data is longer than 4 GiB.
- The encoder is a crate of its own, `wasm_encoder`, with unit tests that hold golden modules byte for byte. The crate and its tests are proved (proof 0), with a contract on every function that is written in its `src/lib.rt`, with `encode` equal to the spec's bytes of a module (section 3; proofs A1 to A3), with the invariant of `Code`, that its bytes are those of whole instructions (proof A4), with a model of `Code`, the list of its instructions (proof A5), and with a reader of the module in the spec, which reads `encode`'s bytes back as the sections of the `Module` (proof A6).

## 15. Rules

The numbers are those of the step documents, because the code cites them. "Product" rules bind the backend. "Task" rules say how a step is worked.

| Rule | Kind | Text as it stands |
|---|---|---|
| R1, R23 | task | Nothing outside `rattle/tools/wasm/` changes: not a source file of the compiler, not one of its build files. If a step cannot be done that way, stop and report |
| R2 | task | Work on the step's branch. Commit in small steps. Push only when told to. Open or merge a pull request only when asked |
| R3 | product | `wasm_encoder`, its tests and `mir_to_wasm_proved` are proved crates, and stay so: no `proved = False`, no `unproved` and no axiom to get a change past the prover (proof 0), and no contract weakened and no `#[total]` removed to that end (proof A1). The binary `mir_to_wasm`, `runtime/`, the test programs and the test canisters are built with `proved = False`. The crate `canisters/candid` is proved, and its own notes say how (Candid). On a branch without the proof (section 0), the encoder and its tests are built with `proved = False` too, and only because the proof is not there |
| R4 | product | Write defensively: `.get(i)` and handle `None`; checked arithmetic for every offset, size and address; refuse on overflow |
| R5 | product | Refuse what is not supported. No output file is written when anything is refused |
| R6, R26 | product | The same input gives the same bytes, on both paths. No hash map's order decides anything; the optimizer's pool has one thread |
| R7 | task | Do not run the whole test suite; run `//tools/wasm/...` |
| R8 | task | Upstream is not maintained. No issues or pull requests against `anthropics/rattle` |
| R9 | task | A command that takes more than two minutes runs in the background with a log |
| R10 | product | Respect `requires`: pass the layout crate only handles that its table owns. Use the wrappers of `owned.rt`. The build of `mir_to_wasm_proved` checks every `requires`; a goal that is open after an edit of `src/` is most likely one of these (proof 0) |
| R11 | task | Dump before you lower. Where a real dump and a document differ, the dump is right |
| R12 | product | No lowering without a test. A form comes in only with a program or a case that reaches it; otherwise it stays refused |
| R13 | product | Never look at a function's terms directly; ask the environment |
| R14 | product | One function resolves a call, for the walk, the lowering and the dump. It also says whether the callee is an import. One function says which function of the page runtime a page intrinsic reaches |
| R15 | product | Nothing is cached by function alone; everything belongs to an instance |
| R16 | product | Count instances in the walk and refuse more than 50,000 |
| R17 | product | The tool does not optimise: no merging of instances, no removal of branches, no inlining |
| R18 | task | A step does not change a module that exists. Keep every module and dump before the first task and compare the bytes at the end. A step's document may name an exception; step 3 of the upgrades names one, the kept modules of step 2, as a kept module's bytes change with the format's number (upgrades 3). Step 4 of the upgrades names the kept modules again: 27 of the 34 files of step 3's kept modules have other bytes, since what a module keeps changed, and no other file changed (upgrades 4). Step 5 of the upgrades names the kept modules, all of them: the 42 files of step 4's 21 kept modules have other bytes, with the record's new number, the longer entries and descriptors and the kept runtime's new check, and no other file changed (upgrades 5). The fix after its review changed the four modules of `shapes`, versions nine and ten, which are new with the step, and no other. Step 6 of the upgrades names the kept modules of the canisters that have the library's heap: the 42 files of 21 kept modules, `journal_heap_kept`, ten of `keeper` and the ten of `shapes`, have other bytes, since the list of the thread locals is no longer kept, and no other file changed (upgrades 6). Step 7 of the upgrades needs no exception: each of the 311 files of before has its bytes, and the 12 new ones are the six versions of `vault` on two paths (upgrades 7). A dump may differ where the module does not: it prints a type by its index in the table of all crates, and that index moves when a crate among the MIR files gains a type. Then the module decides |
| R19 | product | The table of the system API is closed. A function enters it only with a canister that calls it and a case that passes. The four rows of stable memory came so, with `vault` (upgrades 7) |
| R20 | product | PocketIC decides. Validation, `wasmtime` or reading a module do not show that a canister works |
| R21 | task | A form that `SPEC-step-3.md` designed in its sections 8.6 to 8.9 and left refused may come in when a program or canister of the step reaches it. Use that design |
| R22 | product | Nothing of a download is committed: not the PocketIC server, not the runner's build output |
| R24 | product | All four builds, always. Where two builds give different results, do not change an expectation: find out which is wrong. A test that pins what the tool itself instantiates stays on the plain path and says so |
| R25 | product | The count of record is the release build's. Every instruction count and memory size says which build and which PocketIC it is from |
| R27 | task | Done with step 5: code was copied from the spike, not merged |
| R28 | product | The library is used as it is. No allocator is copied or written. The page runtime is not an allocator: it stands below the allocators, where the host's pages are |
| R29 | product | Each program and canister that allocates names one of the library's allocators |
| R30 | product | A test program's status does not depend on its host: natively, in the interpreter and in `wasmtime` it is the same. No test of an exact address, of a page size beyond 4,096 or of whether `remap_pages` succeeds |
| R31 | product | Only the page runtime grows the memory. Outside its instances the tool emits no `memory.grow` |
| R32 | product | Every kept module declares the same first size of the memory, 64 pages, and has the same areas. A change of the areas or of the record takes a new number of the format, so that a memory of the old format is refused and not misread (upgrades 2). Step 3 of the upgrades changed the record and what the module area holds, and the number is 2 (upgrades 3). Step 4 changed neither the areas nor the record, so the number stays 2 and a memory of step 3 is taken; what a module puts into its own module area, which every module writes again, is not part of the format (upgrades 4). Step 5 added the fingerprint of the static's type to an entry and to a descriptor, and the number is 3: a module of step 5 refuses a memory of steps 3 and 4, and a module of those a memory of step 5. A change of how the tool describes a type, in `types::describe`, takes a new number too: it gives every static another fingerprint, so every memory from before it is refused, and with the format's text and not with the name of a static (upgrades 5). Step 6 changed neither the areas nor the record: the number stays 3 and a memory of step 5 is taken, with its entry of the list of the thread locals, which stays as an entry of the library that the module does not name (upgrades 6). Step 7 changed neither: the number stays 3. A memory gets to a module with another number, or with another layout of the library's, through stable memory, in two upgrades (11.11; upgrades 7) |
| R33 | product | Every method of `Code` is `#[total]` and has an `ensures` on the instruction that it appends, a value of the type in `encoder/specs/Instructions.antt` (proof A2; a value since proof A5). A method that takes an opcode has a `requires` on its form. A call that the prover then refuses is met in the tool, with a `requires` or an invariant, and never by a wider table in `specs/Instructions.antt`: a table is the spec (proof A4). The build enforces a part of this: a method that writes or lends the bytes of a `Code` has the invariant of `Code` as a goal, which the default tactic does not prove, so a new method needs an answer in the encoder's `proofs/Lib.antt` that names its instruction (proof A4). `#[total]` and the `ensures` are not enforced: a new method without them passes, as `memory_size` did until it got its contract, and a caller then knows nothing of the new list |
| R34 | product | A sequence of the lowering that `specs/Lowered.antt` describes changes together with its description. The build refuses the one without the other (proof A7). A row of the two tables at the end of 7.6 still has to compute its operator, or the build refuses (proof A8). A clause of `operand`, `operand_of`, `unary`, `unary_of`, `binary` and `binary_of` that is changed has to keep giving the theorems of `proofs/Steps.antt` their hypothesis, or the build refuses: the unnamed clause of each can no longer be made to say less. The clauses `class` and `on_stack` are used by no theorem (proof A10). The clause `shifts` of `binary_of` is used since proof A11: with the operands the other way, or with one more hypothesis, the theorems of `proofs/Steps.antt` are refused, and so is a goal of `binary`, which was so before (proof A11). The assignment in `statement` and the first three arms of `rvalue` are such sequences since proof A12: with `local.tee` for the `local.set`, with no set, or with the operands of `binary` the other way, the build's trial refuses (proof A12). A method of `Lowering` that writes `types`, `locals` or `fp`, and a change of the loop of `lower` that builds the table, has to keep the invariant of `Lowering`, or the build refuses; no method writes them today. A new loop in a method of `Lowering` may need the line `tabled now.self.old` for itself in `proofs/Invariants.antt`: the trial names the method and an open goal `invariant_of-self` (proof A13) |
| R35 | task | A change of `specs/Machine.antt` or of `tests/machine.py` is followed by a run of `tests/machine.sh`. The build checks only that the machine computes what `lemmas/Engine.antt` says; that the file is wasmtime's is the script's to check, and nothing else runs it. `lemmas/Engine.antt` is written by `tests/machine.py` and is not edited by hand (proof A9) |
| R36 | task | A change of how the library's allocators lay out the heap takes a new number of the record's format (R32). The fingerprints have the types of the allocator's statics and not what is behind their raw pointers, the blocks and their headers, so a kept module would take a heap that another layout wrote. The library is in `rattle/library`, outside this folder (upgrades 5). The same holds of how the library arranges what a `Vec`, a boxed slice and a block of a `BTreeMap` point to, the length and the room beside the pointer and a block's keys and values: no fingerprint has it (upgrades 6) |
| R37 | product | A kept canister that cannot go on without its state traps in its own `canister_post_upgrade` when the state is not there. A kept module takes the memory of any kept module that passes the start function's checks, another canister's too, and the tool cannot refuse that (11.10). `till` does so in all six versions; the kept canisters of the steps before have no state that they cannot go on without, and no such hook (upgrades 6) |
| R38 | product | A canister whose kept module has `--restores` restores its state in its own `canister_post_upgrade` when the memory has none, or traps. With the word the guard refuses no new memory, and a function that does neither lets the canister run on without its state. The tool checks only that the canister has the function (11.10). `vault`, version five, loads a save or traps (upgrades 7) |
| R39 | product | A save is read once, and a kept canister that has its state after an upgrade makes a save none. A save that stays in stable memory after the state has moved on is taken for the state by a later upgrade that comes to a new memory (11.11). `reader.finish()` makes the save none, and `vault`, versions three to six, call `stable::discard()`: three and six write no save, and make version four's none (upgrades 7) |

Standing decisions without a number:

- The default path is the tool's default, and `wasm-opt` is the last stage of every build that counts.
- A new feature has to work on the release build and is tested and measured there. Whether it also has to work on the plain path is decided in that step's brief.
- Measurements are taken on PocketIC 15.0.0 (section 17).
- A new check has to fail before the change that it tests. A step runs each new check on the tool as it was and records what it gave.

## 16. Tests and checks

### 16.1 Programs

The test programs are in `tests/programs/`, their lists in `tests/BUILD.bazel`.

| List | Count | Meaning |
|---|---|---|
| `PROGRAMS` | 93 | Name and expected status. Each runs natively and in the interpreter |
| `WASM` | 93 | The names compiled to Wasm, on both paths |
| `TRAPS` | 2 | `overflow`, `heap_abort`: must trap with `unreachable` |
| `HEAP` | 9 | Programs that also depend on `//library/alloc` and `//library/bump` |
| `HEAP_LIBRARY` | 1 | `heap_program`, which depends on `//library/alloc` and `//library/heap` (step 7) |
| `CONST_EVAL` | 12 | Programs whose statics a `const fn` builds |
| `INSTANCES` | 4 | Programs whose number of instances on the plain path is pinned |
| `REFUSED` | 4 | `refuses_float`, `refuses_four_gib`, `refuses_dyn`, `refuses_endless` |

A program's result is the `U8` that `main` returns. It is the process status natively and the number `wasmtime` prints. A program passes when all hosts and all four builds give the expected number.

Two programs test the page runtime on all three hosts (step 7). `page_reuse` maps, unmaps and maps again through the intrinsics, also a part of a mapping, and checks that a reused range is zeros and that its neighbours keep their bytes. `heap_program` has `heap::Heap` as its allocator: it makes and drops vectors of many sizes, more large ones at a time than `heap` keeps, and calls `heap::trim()`. On a host that never reuses pages both still pass: they show that reuse is right, and the canister `pool` and the memory bounds show that it happens.

Two programs came with step 8. `rotates` rotates 32- and 64-bit integers, signed and unsigned, and a `usize`, by amounts below, at and above the width. `repeat_fill` makes eight arrays and reads all of them only after all are made, so that a fill of the wrong length shows as a changed neighbour. Seven of its `Repeat`s become a `memory.fill`, one of them of 0 bytes; two stay loops, a constant whose bytes differ and an array of arrays.

Seven programs came with step 9. Each calls library methods with operands at the edges of each type and compares every result with a constant that was computed in big integers.

| Program | Methods |
|---|---|
| `checked_mul` | `overflowing_mul` and `checked_mul` on every integer type; `checked_add` and `checked_sub` on `u64` and `i64` |
| `carrying` | `carrying_add` and `borrowing_sub` on `u64`; `carrying_mul` and `carrying_mul_add` on the unsigned types; a sum and a product of numbers of three `u64` limbs |
| `saturating_all` | `saturating_add`, `saturating_sub`, `saturating_mul` on every integer type |
| `bit_counts` | `leading_zeros`, `trailing_zeros`, `count_ones` on every integer type |
| `byte_order` | `swap_bytes` and `reverse_bits` on every integer type; `to_be`, `from_be`, `to_be_bytes`, `from_be_bytes`, `to_le_bytes` |
| `rotates_narrow` | `rotate_left` and `rotate_right` on `u8`, `i8`, `u16`, `i16`, by amounts up to 255 |
| `signed_edges` | `wrapping_abs`, `unsigned_abs` and `abs` on the signed types; `wrapping_div` and `wrapping_rem` on `i32` and `i64` |

Each case is a function of its operands, and `main` passes them as constants. On the default path the optimizer inlines every case into `main` and keeps every form. In the release build `wasm-opt` then computes much of each program at compile time: four of the seven become a `main` of 52 bytes that returns the number. It evaluates the tool's sequences to get there, so a wrong sequence fails that build too; this was tried with a sequence broken on purpose. The other three builds run the sequences.

One program came with `Select`. `selects` picks through `core::operations::select` at 17 types: the ten integer types, `bool` (both ways round), `char`, `&u64`, `&mut u64` (with a write through the reference picked), `*const u64`, `*mut u64` and `NonNull<u64>`. Each case takes two different operands and checks both conditions, so a lowering that swapped the operands would fail every case. It gives 89.

**What no program has** (proof A7). No test program and no canister lowers a `ThreeWay`: a wrong sequence for it, put into the code and its description alike, changes no module and fails no test. The build refuses it since proof A8, in `lemmas/Table.antt`, and a wrong `Neg` that is put into both as well. Only `signed_edges` lowers a `Neg`, in its plain build: a wrong one fails `tests/check.sh` there, as built and after `wasm-opt`, and no test of `bazel test`. Which other rows of 7.6 no module has was not looked into.

### 16.2 Canisters

| Canister | Shows |
|---|---|
| `handmade` (`handmade.wat`, not made by the tool) | What PocketIC accepts; the runner itself |
| `hello` | The smallest canister, with its own `extern` block |
| `echo` | Arguments and replies; `argument_part`; reject |
| `counter` | State in an atomic; init; rollback after a panic and after a trap |
| `library` | Generic library code: `sum`, `sort`, `max`; `cost` for measuring |
| `chain` | Entry points that call each other |
| `buffer`, `buffer_heap` | A heap that lives for one message: `Vec`, `Box`, sorting |
| `journal`, `journal_heap` | A `Vec<u8>` kept between messages: persistence, rollback, out of memory, reuse. `journal_heap` `spread` keeps 20 vectors of 300,000 bytes alive at once, so that `heap` unmaps (step 7) |
| `pool` | The page runtime, without an allocator (step 7). Its direct methods call the runtime's functions: 2 MiB alignment, the same address after unmapping, zeros after reuse, unmapping a part, merging, wrong calls, a size too large, a full table, a full table whose ranges fit no request for 2 MiB, and `cost`. Its `i_` methods do the same through the intrinsics, and show that the tool sends them to the runtime |
| `sorts` | The library's sorts, which reach `Select` (Select). `unstable`, `unstable_by` (the reverse order) and `nth` run `core`'s `sort_unstable`, `sort_unstable_by` and `select_nth_unstable` on the argument's bytes in an array on the stack; `stable` runs `std`'s `sort` on them in a `Vec`. Inputs: empty, one byte, 64 ascending, 64 descending, 64 equal, duplicates, 64 and 200 random; `nth` picks the first, the middle and the last. Both sorts hand 20 items or fewer to insertion sort, and quicksort hands parts of 16 or fewer to a sorting network, so the cases of 64 and 200 items run quicksort, the network and the stable sort's merge, where `Select` picks |
| `context` | The caller and the time, without an allocator (step 8). `caller` replies with the sender's principal: the anonymous one, the empty one of the management canister, and an ordinary one as a query and as an update. `recent`, `stamp` and `minute` show that the time is a real clock and that it moves by what `advance` says, to the second |
| `upgrade_trap`, `upgrade_guard`, `upgrade_mark` | The upgrade hooks (post-upgrade). `upgrade_trap`'s `canister_post_upgrade` traps: an upgrade to it is refused with the trap's message, the value set before is still there, and a later update works; an upgrade from it to `upgrade_mark` succeeds, which is the limit of that hook. `upgrade_guard`'s `canister_pre_upgrade` traps: an upgrade to `upgrade_mark`, whose own hooks would succeed, is refused, and the value is kept; the same upgrade with `skip_pre_upgrade` succeeds. `upgrade_mark`'s `canister_pre_upgrade` returns and its `canister_post_upgrade` sets the value to 42: after an upgrade to itself 42 is read and not the value set before, so both hooks ran, the second in a fresh memory |
| `candid_demo` | The Candid crate in a canister, with `heap` (Candid). Its methods take and give text, numbers, a vector, a blob, a record with an optional field, a variant and an optional principal. `mirror` decodes a record with the other widths of numbers, `null`, a record inside, a variant, an option of an option and `reserved`, and encodes it again; `endless` reads a type that is an option of itself; `bump` and `count` keep a number between messages. A message that is not Candid of a method's types is rejected with the decoder's error. Its cases are written as Candid text (16.3) |
| `kept`, `kept_b` (`kept.wat`, `kept_b.wat`, not made by the tool) | The runner's words `keep`, `replace` and `status`, and what PocketIC does with an upgrade that keeps the memory (upgrades 0). Both have the custom section `icp:private enhanced-orthogonal-persistence`, a counter of 8 bytes where `handmade` has its own, and one count each of the runs of `canister_pre_upgrade`, of `canister_post_upgrade` and of the start function, which only `kept_b` has. Their texts are one passive segment that `memory.init` copies, so nothing is placed in the memory when a module is instantiated. `kept_b`'s start function traps when the counter that it finds is 13, and either `canister_post_upgrade` traps when the upgrade has an argument |
| `hello_kept`, `counter_kept`, `journal_heap_kept` | `hello`, `counter` and `journal_heap` built with `--kept` (upgrades 2; `hello_kept` upgrades 3). Their sources are shared with the modules without `--kept` and have no static with the mark, so since upgrades 4 none of them keeps a static of the canister's: after an upgrade with `keep` the count of `counter_kept` is 0 and the log of `journal_heap_kept` is empty. The heap's own statics and thread locals and the page runtime's pool are kept, fifteen in all since upgrades 6 and sixteen before, so the heap goes on: the log's old bytes stay allocated, and the cases fill the log anew. `counter_kept` takes the memory of `journal_heap_kept`, which has only statics of the library, and `journal_heap_kept` takes it back; both are refused on `keeper`'s memory, with `keeper::COUNT`. `hello_kept` and `counter_kept` are kept modules without a kept static, and their record has no entry: `locals_one` after them adds the first, and then `hello_kept` is refused with `locals::PAIR`. In steps 2 and 3 `counter_kept` kept its count and `journal_heap_kept` its log |
| `keeper_one` to `keeper_eight`, `keeper_idle`, `keeper_drops`, `keeper_eight_drops` (`keeper/one` to `keeper/eight`, `keeper/idle`) | Versions of one canister, built with `--kept` only (upgrades 2; from three on as here, upgrades 3). They are one crate in nine folders, because a static's name starts with its crate's name. One has a counter, a count of the runs of its own `canister_post_upgrade`, and a log on the heap. Since upgrades 4 these three are `persist::Kept`, as `EXTRA` and `MARK` are in the versions that have them, and one and two have two statics without the mark, `CALLS` and `DRAFT`: after an upgrade `CALLS` is the new module's first value, 500 in one and 700 in two, and the draft is empty, while the three kept ones have their values. What the draft owned stays allocated after one, so the next draft of 4,096 bytes is 4,096 bytes further on; two empties the draft in a `canister_pre_upgrade`, and the next draft is where the one before was. Two has the same statics, other code, longer constants and a new method, and its `canister_init` writes the statics in another order: the state survives from one to two and back to one, whose module area is shorter. Three adds the static `EXTRA`, which gets room and its first value while the rest stays, also from one without two between them. Two on the memory of three is refused with `keeper::EXTRA`; `keeper_drops`, which is two built with `--drop keeper::EXTRA`, is taken, has nothing to drop when it is installed again, and three after it starts `EXTRA` anew. Four is two where the count of upgrades, a static with a cell, starts at 100: it is taken, and the memory's count goes on. Five is three whose `EXTRA` has 4 bytes and not 8: it is refused, and taken after `keeper_drops`. Six is two with `MARK`, a struct of a number and of an array of no elements with a cell as its element's type, and so no cell; until upgrades 5 the struct held a raw pointer, which the pointer check refuses, and `mark` now replies the number; and seven starts `MARK` with another number: seven is refused on six's memory with the static's name, and six on seven's. The idle version is one without the methods that allocate, so it reaches nothing of the heap: it is taken, the library's statics stay, and two after it finds the log and allocates more. An upgrade with `replace`, and one without a word from `counter`, are refused by the guard. The canister's own `canister_post_upgrade` runs once in each upgrade that passes and in none that is refused. Eight is one whose `COUNT` has no mark (upgrades 4): it is refused on one's memory with `keeper::COUNT`; `keeper_eight_drops`, which is eight built with `--drop keeper::COUNT`, is taken, also twice, and eight after it; back in one, `COUNT` is new in the kept area and starts at 0, and is kept from then on |
| `rooms_one`, `rooms_two`, `rooms_three`, `rooms_half`, `rooms_strict` (`rooms/one` to `rooms/three`) | One crate in three folders, built with `--kept` only: the room of the kept area (upgrades 3). Its statics have the mark since upgrades 4. One has two statics of 900,004 bytes with a small one between them. Two drops the large ones and adds one of 1,500,004 bytes, which fits a new memory and neither room that the drops leave, of 900,088 and 1,196,880 bytes, which were 900,080 and 1,196,896 before the longer entries of upgrades 5: it is refused, and the trap takes the drops back. Three drops them and adds `A_B`, of 1,024 bytes, whose name is how `A_BIG`'s starts: it gets the room of `A_BIG`, the first that fits, and its bytes are zeros where `A_BIG` had others. `rooms_half` is three built to drop one of the two, and `rooms_strict` to drop none: each is refused with the first static that it neither has nor drops, and taken once the memory has nothing of version one's left |
| `locals_one`, `locals_two` (`locals/one`, `locals/two`) | One crate in two folders, built with `--kept` only (upgrades 4). It has a thread local with the mark and one without, a static of a type of the crate's own that is called `Kept`, and `PAIR`, a `persist::Kept<[AtomicU64; 2]>`. Both versions have each of them at the same address. After an upgrade from one to two the kept thread local has its count, the other is 0, and the static of the crate's own `Kept` has its first value: the mark goes by its whole name. `PAIR` starts with other numbers in two; its cells are the elements of an array, so it is a static with a cell, the upgrade is taken, and the pair is what the memory had |
| `shapes_one` to `shapes_ten` (`shapes/one` to `shapes/ten`) | One crate in ten folders, built with `--kept` only: the types of what is kept (upgrades 5). It has six kept statics, each of a type of its own: `PAIR`, a struct; `HEAD`, a list on the heap whose items each own the next one in a `Box`; `ROWS`, a `Vec` of structs; `MODE`, an enum; `SCALE`, a struct without a cell; and `GRID`, with a number among its generic arguments, a `MaybeUninit`, an array and a tuple. Each of two to eight differs from one in one type and leaves every static's size and alignment as they are, so that the fingerprint alone tells them apart: in two a field of `PAIR`'s struct has another type, three has one more field in the list's item, four another field in the rows' element, five one more variant of the enum, six another name of `PAIR`'s type, seven a signed number in `SCALE`, and eight the fields of `PAIR`'s struct at other offsets. Each is refused on one's memory, after two calls of `add`, with the name of its static: `PAIR`, `HEAD`, `ROWS`, `MODE`, `PAIR`, `SCALE` and `PAIR`. After the seven refusals the canister runs one with what it had. One on a memory that two made is refused with `PAIR`. Nine has `PAIR` with one's type and a new static, `WIDE`, to which its `canister_post_upgrade` moves the pair's numbers: it is taken, and installed again it leaves `WIDE` as it is. `WIDE` says whether it has the numbers that count, which the move and each `add` say, so the move is not done over what a call wrote: nine installed new and nine after it, twice, ten installed new and nine after it, and ten with an `add` and nine after it each have what `add` wrote. Ten drops `PAIR` and keeps `WIDE` and the others. One on ten's memory is refused with `shapes::WIDE`; nine is taken there, and `PAIR` is new. Ten on one's memory is taken too, and the pair's numbers are lost |
| `counter_keep` | The crate `counter`, whose source has no mark, in a module whose command has `--keep counter::COUNT` (upgrades 6). The count is kept over an upgrade. `counter_kept`, the same crate without the word, is then refused on that memory, with `counter::COUNT`: it neither has the kept static nor drops it |
| `visits_one`, `visits_two` (`visits/one`, `visits/two`) | One crate in two folders, built with `--kept` only (upgrades 6). It has a kept count of the calls, a static with the mark, and two thread locals of `access::thread_local!` that are not kept: how many calls this module answered, and the argument of the call before. Version two has one more static, so the two are at other addresses. After an upgrade to the same module, to version two and back to one, the count goes on and the two thread locals start anew. On the tool of step 5 the calls after the first upgrade are rejected and those after the second trap: the fault of the list (11.10) |
| `till_one` to `till_six` (`till/one` to `till/six`) | One crate in six folders, built with `--kept` only, with `std` among its crates (upgrades 6): a state as the ledger has it. One has `thread_local! { static STATE: Option<Box<Till>> = None; }`, taken out of the thread local for a call and put back, in a module with `--keep till::STATE::SLOT`. `Till` has a text in a `Vec`, a map from four bytes to a number, a map from a boxed slice to a pair of numbers, and a number. `TALLY`, a static with the mark, has a map too, and `CALLS` is a thread local that no word keeps. After 1,001 amounts and three notes an upgrade to the same module has the owner, both maps, in more than one node, and the tally as they were, and `CALLS` is 0; the kept maps are then searched and grown. Two keeps one more thread local, `UPGRADES`, by the word, and has 64 bytes more in the module area: it is taken, its `canister_post_upgrade` is the first to use `UPGRADES`, and two to one is refused with `till::UPGRADES::SLOT`. Three has amounts of `u32` and is refused for the type of `till::STATE::SLOT`: the difference is behind the map's pointer. Four drops `UPGRADES`, a thread local that was used, and keeps a new one, `MOVES`; four to two is refused with `till::MOVES::SLOT`. Five is one without the word: an upgrade to it is refused with `till::STATE::SLOT`. Six has the state in a plain static with a cell, `static STATE: State<Option<Box<Till>>>`, in a module with `--keep till::STATE`, which is the form for a state in a file that is not proved: its cases are those of one, and six to one and one to six are refused, since a static of another name is another static. Every version has a `canister_post_upgrade` that traps when the memory has no till (R37): an upgrade of `counter_kept` to one and to six is refused by it, with `post_upgrade: the memory has no till; install the till instead`, and the counter counts on; five, installed new, whose state is not kept, is refused by it on an upgrade to itself and to one |
| `vault_one` to `vault_six` (`vault/one` to `vault/six`) | One crate in six folders, with `std` among its crates (upgrades 7): a state that goes through stable memory (11.11). One and two are modules without `--kept`. One has an amount for each key, saves in `canister_pre_upgrade` with the format's number 1 and loads in `canister_post_upgrade`; two has an amount and a stamp for each key, saves format 2 and loads 1 or 2. Three to six are kept modules, which keep the state by the word `--keep vault::STATE`: a plain static of the type `ic0::State<Option<Vault>>`. Three has the state of one and writes no save; after an upgrade it asks for the state in the memory (R37) and makes a save that it finds none (R39). Four saves format 1 before an upgrade, and after one asks for the state and makes the save none. Five has the state of two in a module with `--restores`: it loads format 1 or 2 if the memory has no state, and makes a save none if it has. Six has a `canister_pre_upgrade` that traps, and does after an upgrade as three does. The cases, by their canister in the case file: `va`, version one to itself, with the save's head and first bytes read by `peek`, the system's trap for a read after the end, `stable_grow` given and not given, and an upgrade that skips `canister_pre_upgrade`, which is refused; then to version two, which reads format 1, back to one, which is refused for the format, and to five with `keep`, which the start function refuses. `vb`, six saves that are wrong, each with its trap and the state as it was, and a writer that is not finished, which leaves no save. `vc`, an owner of 70 bytes and 5,000 amounts, a save of two pages and many buffers. `vm`, the two upgrades from three to five, three to four with `keep` and four to five with `replace`, what is refused before them, and that no way leads back. `vs` and `vt`, an old save, which four and five make none (R39). `vo` and `vp`, version four's save beside the state of three and of six, which make it none: the upgrade to five with `replace` is then refused with `vault: stable memory has no save`, through six with `skip_pre_upgrade`, and the amount that was put last is still there; from three the two upgrades then take it to five. `vx`, version six: refused, and with `skip_pre_upgrade` and `keep` the state is kept. `vh`, the memory of `hello_kept`, which has no vault: three's function refuses it, and five's finds no state and no save |
| `kept_peek` (`kept_peek.wat`, not made by the tool) | Takes over the memory of a kept module of the tool (upgrades 2): it has the section and 64 pages, replies the record's first 16 bytes, tells whether anything is left behind the module area, changes one bit at an address, and grows the memory by a page. `peek` replies the word at an address and `poke` writes one (upgrades 3). With it the cases change the head, one bit of the mark, of the format's number or of the length, the number 1 of step 2's format, and a first entry at an address that is no multiple of 8, and see the upgrade refused with that word's text, and passed with the word back. Since upgrades 5 the number 2, of steps 3 and 4, is refused there as 1 is, and in the memory of `rooms_one` they change one bit of the fingerprint in the entry of `rooms::A_BIG`: `rooms_one` is refused for the type of `A_BIG`, for its size when the entry's size is changed too, and taken with both back. In the memory of `rooms_one` they damage the entries: a first entry before the head's end or across the area's end, an entry that is its own next, a name or a size that does not fit, an alignment that is no power of two, another address. Each is refused as damage, and the nearest sound entries beside them as a static that the module does not have or has with another size. They see a memory without a record refused, that of `kept_peek` itself and that of `kept`; and they find zeros behind version one's module area after version two |
| `refuses_kept_room`, `refuses_kept_thread_local`, `refuses_kept_constants` | Refused with `--kept` (upgrades 2): a kept static, a kept thread local and a static that is not kept, each larger than its room. The first two have the mark since upgrades 4. The tool builds all three without `--kept` |
| `refuses_kept_pointer`, `refuses_kept_points` | Refused with `--kept` (upgrades 3): a kept static that starts with the address of a text, and a static that is not kept and starts with the address of a kept one. Four more tests are of commands that are refused for their words: `refuses_kept_drop_own`, a `--drop` of a name that the module keeps; `refuses_kept_drop_library`, one of a name of the library's; `refuses_kept_no_runtime`, a kept module without the kept runtime among the MIR files; and `refuses_kept_names`, `--drop` words whose names take more than the module area. Three more crates are refused since upgrades 4: `refuses_kept_thread_plain`, a thread local that is not kept and does not fit the module area, and `refuses_kept_inside` and `refuses_kept_thread_inside`, the mark inside the type of a static and of a thread local. Seven more are refused since upgrades 5. Five have a pointer in the type of what is kept, and each says `unsafe impl Persist` of that type: `refuses_kept_borrowed`, an `Option<&'static str>` in a `State`; `refuses_kept_raw`, two raw pointers in an array, without a cell; `refuses_kept_function`, an `Option` of a function pointer; `refuses_kept_thread_pointer`, a thread local with a raw pointer in an `UnsafeCell`; and `refuses_kept_behind`, a `Vec<&'static str>`. The sixth, `refuses_kept_edge`, is a static of 2,097,026 bytes with a name of 23 bytes, one byte more than the kept area holds with its entry. The seventh, `refuses_kept_nested`, has a kept `Nest<u8>`, where a `Nest<T>` holds a `Nest<Vec<T>>` in a `Box`: the type names no end of types, the compiler takes it, and the tool refuses it at 1,024 types, in `describe`; no test reaches the same bound in `holds_pointer`. Five more tests are new with upgrades 6, each on both commands. Three are of the command's words, on `counter`: `refuses_keep_missing`, a `--keep` of a name that the module does not have; `refuses_keep_library`, one of a name of the library's; and `refuses_keep_dropped`, one of a name that the command drops too. `refuses_keep_pointer` is a crate with `thread_local! { static LAST: Option<&'static [u8]> = None; }` and a `--keep` of it: the pointer check goes on in the type of a thread local's value. `refuses_kept_map` is a kept static with a `BTreeMap<u64, BoxSlice<&'static str>>`: the check goes on behind the two new owners, and its line names both after `behind`. One more test is new with upgrades 7, on both commands: `refuses_restores_no_hook`, the crate `counter`, which has no `canister_post_upgrade`, with `--kept --restores` |
| `generic` | Only for `measure.sh` |

`buffer` and `journal` use `bump`; the `_heap` copies, `sorts` and `candid_demo` use `heap`. The test programs of 16.1 that allocate use `bump`, except `heap_program`. Eight more crates are refused by the tool and test its refusals, among them `refuses_no_allocator`. The two tests `refuses_no_runtime` compile `buffer_heap` without the page runtime's MIR files, one on each path.

One more canister, `candid_vectors`, is built and is in no check script: `canisters/vectors.sh` runs Candid's conformance vectors through it (16.4). (Candid)

**What the cases of `kept` pin about PocketIC 15.0.0** (upgrades 0). "The section" is the custom section above. `NOTES-upgrades-step-0.md` has the same table with PocketIC's messages.

| Installed module | New module | Word | What PocketIC does |
|---|---|---|---|
| with the section | with the section | none | Refuses, also with `skip_pre_upgrade`. By its message the refusal comes from the installed module alone; no case has a new module without the section here |
| with the section | with the section | `keep` | Upgrades. The new module finds the memory as the old one left it |
| either | without the section | `keep` | Refuses |
| with the section | either | `replace` | Upgrades, with a new memory. `canister_init` does not run |
| without the section | with the section | `keep` | Upgrades, and hands on the memory of the module without the section |
| without the section | with the section | none | Upgrades, with a new memory |

- With `keep`, the old module's `canister_pre_upgrade` runs, then the new module's start function, then its `canister_post_upgrade`. The last two see the kept memory, with what `canister_pre_upgrade` wrote.
- A trap in the start function or in `canister_post_upgrade` refuses the upgrade. The canister then has the module and the memory that it had.
- The system asks the section of the new module only, and not where the memory comes from: the fifth row. So a module of the tool that keeps its memory can be handed the memory of any other module. Its start function has to find its own record there, and refuse the upgrade when it does not.
- The system grows a kept memory to the new module's first size: after an upgrade with `keep` from `kept`, whose memory is 18 pages, to a kept module of the tool, the start function finds 64 pages (upgrades 2).

### 16.3 The case file and the runner

`canisters/cases.txt` is read by `canisters/runner`, a Rust program on the `pocket-ic` crate. Fields are split at single spaces; empty lines and lines that start with `#` are skipped.

```
install ID MODULE ARGUMENT
upgrade ID MODULE ARGUMENT [keep | replace] [skip_pre_upgrade] [refused TEXT]
status ID module MODULE
query|update ID METHOD ARGUMENT reply BYTES
query|update ID METHOD ARGUMENT reject CODE TEXT
memory ID max BYTES
advance SECONDS
```

- `ARGUMENT` and `BYTES` are lower-case hex, or `-` for none. `reply *` takes any reply and prints it.
- Either may also be Candid's text for a list of values, such as `("Ada", 36 : nat8)`, which may hold spaces. The runner encodes the argument with the Rust crate `candid`, and a reply passes when it decodes to the same values as the expected text. In such text, and in no other word of a case, `$START` is PocketIC's time when the runner started and `$NOW` its time just after the last `advance`, each a `nat64` of nanoseconds since 1970. In an expected reply `$ANY`, alone and outside quotes, stands for any one value of any type. (Candid)
- `CODE` is the reject code. `TEXT` is the rest of the line; the reject message has to contain it. `*` takes any message.
- `memory` passes if the canister's memory size is at most the bound, and prints the size. (step 6)
- `query` or `update` may be followed by `@PRINCIPAL`, as in `update@aaaaa-aa`: the textual principal that sends the call. Without it the sender is the anonymous principal. (step 8)
- `advance` moves PocketIC's time on by that many seconds and then lets it tick. (step 8)
- `upgrade` installs `MODULE` in the canister `ID` as an upgrade. It passes when PocketIC accepts the upgrade. With `refused TEXT` it passes when PocketIC refuses the upgrade with a message that contains `TEXT`, the rest of the line as it is written; `refused *` takes any message (upgrades 0). With `skip_pre_upgrade`, the upgrade sets that flag of `install_code`. (post-upgrade)
- `keep` and `replace` set `wasm_memory_persistence`, another flag of `install_code`. `keep` asks the system to hand the canister's memory, as it is, to the new module; `replace` asks for a new memory. With neither word the flag is not sent. The `pocket-ic` crate's `upgrade_canister` offers neither flag, so with any of the three words the runner calls the management canister itself. (upgrades 0)
- The words in brackets may be left out; those that are there come in that order. A line of `upgrade` with a word out of its place is no case: the runner says so and upgrades nothing. (upgrades 0)
- `status ID module MODULE` passes when the canister runs `MODULE`: the hash of the installed module in the canister's status is the SHA-256 of `MODULE.wasm`. After a refused upgrade it shows that the canister still has the module that it had. (upgrades 0)
- **All cases of the file share one PocketIC, and so one clock.** A section that advances the clock changes what every later section sees. `context` moves it on by more than a day, so its section is the last one, and a new section goes before it.
- The runner prints `ok {line number}: {line}` or `FAILED {line number}: {line} got {what came}`. Its status is 0, 1 for a failed case, 2 for bad arguments.

### 16.4 The scripts

All three run from `rattle/`, outside Bazel's sandbox, and go on after a failure. Each fails when a module that it should test is missing. A script sees only whether the file is there: a module that an earlier build left in `bazel-bin` passes for one of this build.

| Script | What it checks |
|---|---|
| `tests/check.sh` | Each program and trap in all four builds: validation, the run in `wasmtime`, the number or the trap. The pinned instance counts. That two runs give the same bytes. That the crate name comes from the target's name. `encoded.wasm`, which the program `encoded` writes with the encoder alone: valid, 47 from `main`, and with a start function, `memory.init`, a passive segment and no active one, and its two custom sections, as written and after `wasm-opt`; and the bytes that `wasm-tools parse` gives for `encoded.wat` (upgrades 1) |
| `canisters/check.sh` | Each module valid in all four builds; the four written by hand are in each, after `wasm-opt` in the two builds that have it (upgrades 0; the fourth, `kept_peek`, since upgrades 2). Every case in all four builds. The same bytes from two runs. Four dumps, one of them `journal_heap`'s with the two `page runtime:` lines. That the release build and the plain build give the same replies; counts of `cost` and memory sizes are left out, because both depend on the code. That the runner fails a case that is wrong: its output for `wrong-cases.txt`, 17 cases that are wrong and 4 that are right, is that of `wrong-expected.txt` (upgrades 0). For the kept modules (upgrades 2 to 7), forty-four of them: that two runs of `canister --kept` and two of `canister-plain --kept`, with the module's names to drop and to keep, give the built bytes; in each build the kept parts, a memory of 64 pages, a start function, one data segment, which is passive, a data count of 1 and the empty custom section as the last section, where since upgrades 6 the two builds after `wasm-opt` may have more than one data segment if all are passive, and none of them in `keeper_one` built without `--kept`; that the dump has the kept statics in the order of their names and the thread locals after them in the order of theirs, each with the next slot from slot 0 at 1,114,112; the lines of the versions of `keeper` against each other, with `EXTRA` of 8 bytes in three and of 4 in five, another hash of `MARK`'s first bytes in six and in seven, and nothing of the library in the idle version; what is kept and what is not (upgrades 4): `journal_heap_kept` keeps statics of the library only and has its log in the module area, `keeper_one`, `keeper_two` and `keeper_eight` have their statics without the mark there with their first bytes, and `locals_one` has its thread local without the mark after the last static of the module area, at the address where `locals_two` has it; the types of what is kept (upgrades 5): for each of the 42 kept modules that keep a static, that each kept static and thread local has its type after it and that each fingerprint is the hash of the lines after it, which the script computes itself, in the shell; that each of the versions two to eight of `shapes` has another fingerprint than one for the static whose type it changes and the same for the five others, that nine has `PAIR` with one's fingerprint and ten drops it, and that the library's statics have the same lines in two to ten as in one; and that `dump-canister-plain --kept` has the six types of `shapes_one` with the lines and the fingerprints of `dump-canister --kept`, as a module of either path takes the memory of a module of the other; the lines of the versions of `rooms`, with the names to drop in the order of their bytes, each once; the guard's line in the dump with and without a `canister_post_upgrade` of the canister's own; and four lines on the command's words: `--drop` without `--kept` is taken for a file's name, and `--drop` without a name is refused, writes no file and leaves the MIR files as they were, and the same two of `--keep` (upgrades 6). Three more checks of the dumps are new with upgrades 6: that no kept module has the list of the thread locals among what it keeps, and that each version of `visits` and of `till` has it in the module area, as eight zeros; what the command's word keeps, with `, by the command's word` in the lines of `counter_keep` and of `till` that the word keeps and in no line of `TALLY`; and the lines of the type of `till`'s state, 34 in version one, with one fingerprint in versions one, two and four, another in three, whose block of amounts names `U32`, and one of its own for the static of six, and with the lines of the default path on the plain path. Three checks are new with upgrades 7. The imports of stable memory, on both paths: `vault_one` has the four after its other imports, in the table's order, with `time` before them; `vault_three`, which looks whether there is a save and makes one none, has `stable64_size`, `stable64_write` and `stable64_read`, without the row between them; and no other canister's module has one. The guard's line in the dumps: that of `vault_five` has `, on a new memory too`, and that of `vault_three` has not. And a fifth line on the command's words: `--kept --restores --keep vault::STATE` gives the bytes of the built module, on both paths, and the command without the word gives other bytes. One check is new with upgrades 8, the crossed cases, for four pairs of kinds: without `wasm-opt` and after it, on the default path and on the plain path, and the default path and the plain path, without `wasm-opt` and after it. A folder has every module twice, once of each kind of the pair, and the cases of `cases.txt` are played on it: an install is of one kind, each upgrade is to the kind that the canister does not run, and a `status` case asks for the hash of the kind that is installed. That is done twice, with the installs of the one kind and with those of the other, so that the two runs have each upgrade of the case file in both directions. A run counts the upgrades with `keep` that are taken and cross, which are those where both modules, the one that goes and the one that comes, have other bytes in the other kind, and it fails without one. Across `wasm-opt` the check fails too for each module that has the same bytes in both kinds, as `wasm-opt` changes every module. Across the paths a module may be the same in both: the four written by hand are the same files there, and `hello` after `wasm-opt` has the same bytes on both paths. Each of the eight runs has 1154 cases and prints one line. The four across `wasm-opt` count 84 upgrades, and the four across the paths 68, as 16 of the 84 are to or from a module written by hand |
| `canisters/measure.sh` | Prints the tables of section 17 and `ok measure`. Fails unless the release sort takes at most a fifth of the plain build after `wasm-opt`; unless the memory of `journal_heap` is the same after the third round as after the first, for fill and clear, for `churn` and for `spread`; and unless its memory after the first fill is at most `MEMORY_HEAP_FILLED`, 8,600,932 bytes, in every build |

`canisters/vectors.sh` stands apart (Candid). It needs a clone of Candid's repository in `CANDID_REPOSITORY`, the server in `POCKET_IC_BIN` and Python 3.10 or later. It has the canister `candid_vectors` read each message of that repository's conformance vectors, and fails on a message read as another value, on one read that has to be refused, and on counts other than those of `vectors-expected.txt`. No other script runs it, and no count of 16.5 has it. `canisters/vectors-spec.sh` stands apart as well (Candid). It checks the specification of a Candid message, `canisters/candid/specs/Message.antt`, and not the decoder, against the same vectors: `vectors_spec.py` writes each of 8,433 vectors as an equation, 2,104 with a value and 6,329 refused, into a package that is there only while the script runs, and the proof checker computes them. It fails on an equation that does not hold and on other counts than its own. It needs Python 3.10 or later and the clone in `CANDID_REPOSITORY`, at the commit that `vectors.sh` names, and no PocketIC server, and takes about 6 seconds once the compiler is built. No other script calls it, and neither `bazel test` nor a `check.sh` does, as the vectors are not in this repository. It is to be run after a change of `specs/Message.antt` or `specs/Basics.antt`.

`tests/machine.sh` stands apart too (proof A9). It runs from `rattle/` and needs `python3` and `wasmtime` on the `PATH`, no build and no PocketIC server. It has `tests/machine.py` write a module byte by byte, with each instruction of `specs/Machine.antt` as its opcode and the operands in the module's memory, so that the engine's compiler does not know them, run it in wasmtime and print `lemmas/Engine.antt`, and it fails unless that is the file in the repository. It does so three times: with Cranelift, wasmtime's optimizing compiler, with Winch, its baseline compiler (`-C compiler=winch`), and with Pulley, its interpreter (`--target pulley64`). It prints three lines that start with `ok` or `FAILED`, and takes 5 seconds. It fails when one result in the file is changed. No other script calls it, and neither `bazel test` nor a `check.sh` does, since it needs wasmtime, so no count of 16.5 has it. It is to be run after a change of `specs/Machine.antt` or of `tests/machine.py` (R35).

### 16.5 Counts

With everything there, `canisters/check.sh` has 5,314 `ok` lines since the reviews of pull requests 64 and 65, which added 19 cases in the four builds to the 5,238 of the table: two for the budget of the Candid decoder, one for a method that is not there, two for an index without an item in `sorts`, fourteen for a sum that does not fit in 64 bits in `vault` and `till`. Without Candid it has 4,905: `candid_demo` is a module and 101 cases in the four builds and one determinism line. The other two counts are the table's, with the proof or without it. The table is of `e0511e7e8`.

| Check | Count | Made of |
|---|---|---|
| `bazel test //tools/wasm/...` | 355 tests | |
| `tests/check.sh` | 397 `ok` lines | 95 names in 4 builds, 4 instance counts, 6 determinism, 2 crate name, 5 of `encoded` |
| `canisters/check.sh` | 5238 `ok` lines | 66 modules and 1154 case lines in 4 builds, 63 determinism, 177 kept parts, 101 dumps, 5 words, 2 imports, 1 same replies, 1 wrong cases, 8 crossed, 4 of them across `wasm-opt` and 4 across the paths |
| `canisters/measure.sh` | `ok measure` | |

At `9b6589e33`, the end of step 6, the counts were 267, 344 and 594. At `304655e8a`, the end of step 7, they were 275, 352 and 716. At `e47b7d39b`, the end of step 8, they were 281, 360 and 793. At `3d82f5dc8`, the end of step 9, they were 302, 388 and 793. Each program of step 9, and `selects`, adds three tests to the first count: natively, in the interpreter, and from the compiler's baseline generator. `sorts` adds its module, 34 case lines and one determinism line to the third. At `50f21480c`, with `Select`, the counts were 305, 392 and 934. The upgrade hooks add three modules, 18 case lines and three determinism lines to the third, and nothing to the first two. At `cd3fe6f14`, with the hooks, the counts were 305, 392 and 1021. `candid_demo` adds its module, 99 case lines and one determinism line to the third: 1422 at `9d345ec2e`. Step 1 of the upgrades adds the five lines of `encoded` to the second. Step 0 adds two modules written by hand, 59 case lines and the line of the wrong cases to the third. At `6c31220c9`, with those two steps, the counts were 305, 397 and 1667. Step 2 of the upgrades adds six refusal tests to the first, the three refused canisters on both commands with `--kept`, and to the third seven modules, 111 case lines, six determinism lines, 25 lines of the kept parts and nine of the dumps. At `61bccfbab`, with that step, the counts were 311, 397 and 2179. Step 3 of the upgrades adds ten refusal tests to the first, and to the third eleven modules, 187 case lines, eleven determinism lines, 44 lines of the kept parts, twelve of the dumps and two of the command's words. At `ea1d71bb8`, with that step, the counts were 321, 397 and 3040. Its review adds `refuses_kept_names` on both commands to the first, and no case. At `390b1695e`, with the review, the counts were 323, 397 and 3040. Step 4 of the upgrades adds six refusal tests to the first, three crates on both commands, and to the third four modules, 86 case lines, four determinism lines, 16 lines of the kept parts and five of the dumps. At `7fae2283d`, with that step, the counts were 329, 397 and 3425. Step 5 of the upgrades adds fourteen refusal tests to the first, seven crates on both commands, and to the third ten modules, 76 case lines, ten determinism lines, 40 lines of the kept parts and 41 of the dumps, ten of them for the kept statics by name. Two of the tests and 21 of the case lines came with the fixes after its review: before them the counts were 341, 397 and 3776. At `8184377ab`, with that step, the counts were 343, 397 and 3860. Step 6 of the upgrades adds ten refusal tests to the first, five crates or commands on both commands, and to the third nine modules, 116 case lines, nine determinism lines, 36 lines of the kept parts, 21 of the dumps, nine of them for the kept statics by name, and two of the command's words. At `dad1cc528`, with that step, the counts were 353, 397 and 4428. Step 7 of the upgrades adds two refusal tests to the first, one crate on both commands, and to the third six modules, 186 case lines, six determinism lines, 16 lines of the kept parts, nine of the dumps, one of the command's words and the two of the imports. Of the case lines, 19 came with the review of the step's pull request; before them the third count was 5154. At `0a8431e17`, with that step, the counts were 355, 397 and 5230. Step 8 of the upgrades adds the eight lines of the crossed cases to the third, four across `wasm-opt` and four across the two paths, and no test, no case and no module. At `9163a9644`, with the first four alone, the third count was 5234.

## 17. Measuring

**Rules.**

- A count is taken on the release build. Every count says which build it is from.
- A count is taken on **PocketIC 15.0.0**. A count from another version says so.
- The count of record is the release build's sort of 64 descending bytes in the canister `generic`, the kernel alone: **186,778** instructions.

**Why 15.0.0.** PocketIC 16.1.0 charges 80,000 instructions for each Wasm page that a message touches first. That is 5,000 for each 4 KiB page of the host. Version 15.0.0 charges 16. The charge is real on the Internet Computer, but it dominates small methods and is hard to predict, so it hides what the code itself costs. A count from a charging server can be compared after subtracting 80,000 for each new page, or by comparing warm runs.

**Numbers** at the end of step 6 (`9b6589e33`), PocketIC 15.0.0, whole message up to the reply unless "kernel":

| Measurement | plain | plain, `wasm-opt` | no `wasm-opt` | release |
|---|---|---|---|---|
| `generic` `sort`, 64 descending bytes, kernel | 2,925,377 | 1,943,026 | 273,918 | **186,778** |
| `library` `cost`, the same sort | 2,928,918 | 1,939,469 | 277,253 | 189,300 |
| `buffer` `sorted`, the same bytes | 2,992,667 | 1,974,241 | 290,828 | 187,083 |
| `buffer` `boxes`, 1,001 boxes | 1,728,339 | 1,095,038 | 270,485 | 111,965 |
| `buffer` `squares`, 100,000 numbers | 64,478,664 | 49,672,792 | 7,162,883 | 6,160,861 |
| `journal` `fill`, 100,000 bytes (`bump`) | 14,357,917 | 7,152,044 | 7,943,389 | 4,841,326 |
| `journal_heap` `fill`, first round (`heap`) | 14,446,858 | 7,204,055 | 8,010,438 | 4,890,372 |
| `journal_heap` `fill`, later rounds | 14,204,173 | 7,003,293 | 7,802,019 | 4,701,751 |

Step 7 changed the rows of the canisters that map pages, and no other. Release build, at `db6e32fc5`, before the fix that followed the review:

| Measurement | Step 6 | Step 7 |
|---|---|---|
| `generic` `sort`, kernel: the count of record | 186,778 | 186,778 |
| `buffer` `sorted`, 64 descending bytes | 187,083 | 188,011 |
| `buffer` `boxes`, 1,001 boxes | 111,965 | 112,903 |
| `buffer` `squares`, 100,000 numbers | 6,160,861 | 6,164,359 |
| `journal` `fill`, 100,000 bytes (`bump`) | 4,841,326 | 4,843,250 |
| `journal_heap` `fill`, first round (`heap`) | 4,890,372 | 4,889,619 |
| `journal_heap` `fill`, later rounds | 4,701,751 | 4,701,751 |
| `buffer_heap` `boxes`, 1 box | 32,606 | 31,782 |
| `buffer_heap` `boxes`, 1,001 boxes | 210,160 | 209,336 |
| `pool` `cost`: `map_pages` of 1,048,576 bytes that were used before | | 1,049,033 |

A message that maps pages with `bump` costs about 940 instructions more than before: the runtime searches its table where there was one `memory.grow`. With `heap` the first allocation got about 800 cheaper, because the first try for a segment is now aligned. Clearing a reused range costs one instruction per byte.

The fix after the review (`304655e8a`) made growing a little cheaper, because it inserts and takes once less: `buffer` `boxes` with 1 box 3,871 → 3,670, `journal` `fill` 4,843,250 → 4,842,647, `journal_heap` `fill`, first round 4,889,619 → 4,889,180. The count of record stayed 186,778.

Step 8 at `e47b7d39b`, release build. Its column holds two changes: the fix of `map_pages` above, and step 8's fills.

| Measurement | Step 7 (`db6e32fc5`) | Step 8 |
|---|---|---|
| `generic` `sort`, kernel: the count of record | 186,778 | 186,778 |
| `library` `cost`, the same sort | 189,300 | 188,433 |
| `buffer` `sorted`, 64 descending bytes | 188,011 | 186,945 |
| `buffer` `boxes`, 1 box | 3,871 | 3,538 |
| `buffer` `boxes`, 1,001 boxes | 112,903 | 112,570 |
| `buffer` `squares`, 100,000 numbers | 6,164,359 | 6,163,021 |
| `journal` `fill`, 100,000 bytes (`bump`) | 4,843,250 | 4,842,766 |
| `journal_heap` `fill`, first round (`heap`) | 4,889,619 | 4,889,301 |
| `journal_heap` `fill`, later rounds | 4,701,751 | 4,701,870 |

What the fills did alone was measured before the fix came in: `library` `cost` fell by 867, `buffer` `sorted` by 865, and each `boxes` and `squares` row by 132. A fill costs 1 to 2 instructions a byte where the loop costs about 18 an element, so an array of bytes gains most and an array of `u64` little. `fill` of `journal` and `journal_heap` rose by about 120 instructions in 4.8 million; why is not found. The count of record did not move, because the sort makes no array between the counter's reads. Rotates have no row here, because no canister of `measure.sh` rotates.

Release modules at `e47b7d39b`, in bytes: `context` 613, `pool` 4,653, `journal_heap` 37,063, `buffer_heap` 38,746.

Memory in bytes, release build, at `e47b7d39b`:

| Canister | After install | After the first fill of 100,000 | After `churn` 10 | After `spread` 20 |
|---|---|---|---|---|
| `journal` (`bump`) | 1,200,885 | 1,594,101 | 2,249,461 | |
| `journal_heap` (`heap`) | 1,295,013 | 6,341,285 | 8,438,437 | 18,399,909 |
| `journal_heap` at `db6e32fc5`, step 7 before its fix | 1,295,044 | 6,341,316 | 8,438,468 | 18,399,940 |
| `journal_heap` at the end of step 6 | 1,292,117 | 27,309,909 | 29,407,061 | 39,894,238, then 2 MiB more each round |

Each number of steps 7 and 8 is the same after three rounds. A memory size takes in the module's code, so it differs a little from build to build. Calculated from these sizes, `journal_heap` has 19 Wasm pages after install, 96 after the first fill and 128 after `churn`.

Read from these: the MIR optimizer is worth a factor of about ten on generic code, `wasm-opt` another third; `heap` costs 1 % more instructions than `bump` on the first fill and less afterwards; `heap` starts with more memory than `bump`, because it takes it in segments of 2 MiB.

`NOTES-step-6.md` has all rows of step 6, the counts on 16.1.0 and what a single page touch costs. `NOTES-step-7.md` has the rows that step 7 changed, in all four builds where it measured them, and what the new checks gave on the tool of step 6. `NOTES-step-8.md` has the rows that step 8 changed, the fill counts of every module that changed, and in part 8 the release rows at its tip. `NOTES-rotate-fill.md` has what rotates and fills gave on the benchmark's SHA-256.

Step 9 at `3d82f5dc8` changed no module that existed: `measure.sh` prints the same lines as before it, so every number above holds. Its seven programs are new modules, in bytes:

| Program | Release | No `wasm-opt` | Plain | Plain, `wasm-opt` |
|---|---|---|---|---|
| `checked_mul` | 7,525 | 22,927 | 26,713 | 10,357 |
| `carrying` | 2,555 | 7,087 | 8,619 | 4,318 |
| `saturating_all` | 52 | 11,476 | 12,787 | 489 |
| `bit_counts` | 52 | 5,065 | 7,343 | 361 |
| `byte_order` | 1,817 | 11,987 | 12,159 | 4,245 |
| `rotates_narrow` | 52 | 2,437 | 3,836 | 691 |
| `signed_edges` | 52 | 3,498 | 13,467 | 6,272 |

`NOTES-step-9.md` has, for each program and path, what step 8's tool printed and how many of each new form the dump holds.

The lowering of `Select` at `50f21480c` changed no module that existed either. `Select` was refused before, so no module that built could hold one: the 328 modules that the build made before the change, on both paths, are the same bytes after it. The new modules are those of `selects` and of `sorts`.

The upgrade hooks at `cd3fe6f14` changed no module that existed either: every module that `bazel build //tools/wasm/...` makes at `0a95c5607`, 241 of them, is the same bytes on the branch. The new modules are those of `upgrade_trap`, `upgrade_guard` and `upgrade_mark`.

## 18. Limits, and what later steps add

### 18.1 Limits

| Limit | Detail |
|---|---|
| No calls through pointers, no `dyn` | A function pointer can be made but not called; a method call through a table is refused |
| Memory never shrinks; `RemapPages` gives null | Section 13.4 |
| Upgrades keep the memory only in a kept module, by the statics' names | A module built without `--kept` loses its memory in an upgrade. Its state gets to the next module only through stable memory, by a save that the canister writes and reads itself (11.11; upgrades 7). A canister without one can only refuse upgrades, with hooks that trap (11.7), and a controller can get around those. A kept module keeps its memory (11.10; upgrades 2 to 7). Of the canister's statics it keeps those that the canister marks with `persist::Kept` (upgrades 4) and those that the command names with `--keep` (upgrades 6), and every other one starts anew. Each kept static is found by its name, a new one gets room, and one that the memory has and the module leaves out has to be dropped by its name. Under one name a static cannot change its size, its alignment, its type or, without a cell, its first bytes: a module with another type is refused by the type's fingerprint (upgrades 5). No static moves, so the kept area can run out of room that it has. A memory of an older format, of steps 2 to 4, is refused. A kept static of the canister cannot hold a pointer but an owner's, a `Box`'s, a `Vec`'s, a boxed slice's or a `BTreeMap`'s. A type of the library that has its memory in one of the four passes, as `String`, `BTreeSet` and `VecDeque` do, and one that has a pointer of its own does not, as `Rc` (upgrades 5, upgrades 6). A kept module takes another canister's kept memory if no name of that memory is in its way; a canister that cannot go on without its state traps in its own hook when the state is not there (R37). The tool does not see an address in a number, two fields of one type that change places, or what is behind the library's own pointers. The state of a kept module gets to a module with another layout through stable memory as well, in two upgrades (11.11; upgrades 7) |
| `wasm-opt` across an upgrade is checked as the scripts run it | A kept module after `wasm-opt` takes the memory of one without it, and the other way round (12.5; upgrades 8). That is checked with the flags of 2.4 and version 133 of Binaryen, on the upgrades of the case file. Other flags, another version of Binaryen and another tool that rewrites a module are not checked |
| No calls to other canisters | No `ic0.call_*` rows; this includes the management canister |
| System API of fifteen rows | No cycles and no certified data. Stable memory has its four rows since upgrades 7 |
| Entry points | `canister_init`, `canister_pre_upgrade`, `canister_post_upgrade`, updates and queries only |
| Candid is a crate beside the tool | The tool and `ic0` pass raw bytes; `canisters/candid` decodes and encodes them (Candid) |
| No 128-bit integers, no floats, no SIMD | Refused |
| No wide arithmetic from the host | The Internet Computer switches Wasm's wide-arithmetic proposal off, so the high half of a 64-bit product takes 54 instructions (section 7.8) |
| Alignment at most 16 | In frames and as parameters |
| No checks of faults | Strict overflow wraps; an index out of range reads or writes memory |
| Stack | 1 MiB; a frame of at most 1 MiB; only functions with a frame check it |
| One thread | Atomics are plain accesses; a thread local is one static |
| No slot reuse | Each aggregate local has its own slot for the whole function |
| 50,000 instances, less than 4 GiB of statics | |
| A program's module prints no panic text | Only a canister shows it |
| No theorem about a module | Neither path is proved to keep a program's meaning. What is proved is that the tool's sources and the encoder have no undefined behaviour (section 3; proof 0), that the encoder's LEB128 writers (proof A1) and the methods of its `Code` (proof A2) are total and write what their spec gives, that the bytes of a module are the spec's for the `Module` value that `encode` is given (proof A3), that the code of every function is whole instructions (proof A4), whose bytes give the list of them back (proof A5), that a module's bytes, read by a reader of the format in the spec, give the sections of that `Module` (proof A6), and that the lowering appends, for an operand and for a unary and a binary operator, the instructions that a description lists (proof A7). For most rows of the unary and the binary operators the description is proved to compute the language's operator (proof A8; section 7.6), by a machine in the spec that is not proved to be WebAssembly's, and that is tested against wasmtime (proof A9). For six functions of the lowering, the clause is proved to give the value of the language's operator where the function returns (proof A10). The shifts and the rotations are among the rows since proof A11. An assignment to a local that is not in memory is proved to keep the invariant that the WebAssembly locals hold the values of the MIR locals, from the clause of `statement`, with the class of a type and the start of a function taken and not proved (proof A12). The table of the locals was taken too, and is proved since proof A13 as an invariant of the type `Lowering`; taken in its place is that the class of the target has a WebAssembly type. There is no theorem about two statements, a function's body, a program or a module, and beyond `statement`, `rvalue` and the functions of proof A7 no function of `src/` has a contract on what it writes |

### 18.2 What later steps are expected to add

The order is not decided.

**Pages.** `RemapPages` through the runtime, which could grow a block in place when the range behind it is free. A check that ignores an `unmap_pages` outside the ranges that the host gave. A pool without the limit of 64 free ranges (section 13.5).

**Calls through pointers, and `dyn`.** `call_indirect` through the table that already exists; `TablePointer`, `Method` through a table, `SizeFrom`, `AlignFrom`, `IsSame`, tables and function pointers in statics. The default path has to keep the copies that a descriptor leads to (12.4). Calls to other canisters need this, because a reply arrives at a function named by its table index.

**The Internet Computer.** Upgrades that keep state, by a canister that keeps its main memory: `NOTES-upgrades-step-1.md` lists the steps. Step 4 gave the author a way to say what is kept, and step 5 checks the types of the kept values and the pointers in them. Step 6 has the tool's part of the ledger as a kept module: the command's word `--keep` for a state whose source cannot have the mark, the two owners that such a state needs beyond `Box` and `Vec`, and the mend of what a thread local of `access::thread_local!` did to a kept module (11.10), with the canister `till`, which has its state as the ledger has its own. The ledger itself is on a branch of its own, `wasm-backend-icrc1-proved`, and is a kept module there since 2026-12-25: its build file has the word for its state, it has no `canister_pre_upgrade`, and its `canister_post_upgrade` traps without a state (R37), as `NOTES-upgrades-step-6.md` said that it needs. Step 7 is the other route, in which the old module writes its state out and the new one reads it (11.11; upgrades 7): it is what a memory needs whose types changed in the library or in the compiler's layouts, which no fingerprint lets through. It has the four rows of stable memory, the crate `stable`, the word `--restores` and the canister `vault`, and it is the last step of the plan of `NOTES-upgrades-step-1.md`. The ledger has no save and no `--restores`. In no step's plan yet: the offset of a field given to the load, which would take back what the slots cost in a loop (11.10), a way to move statics, without which the kept area can run out of room that it has, a word of the runner for a reinstall, and a save for a canister that has other things in stable memory. Calls to other canisters; more rows of the system API; other entry points; a canister library in `rattle/library` in place of `ic0.rt`.

**The language.** 128-bit integers, floats, frames aligned above 16. Of the integer forms up to 64 bits, those that no program has reached: `Div` in `Wrapping` mode on `I32` and `I64`, `Abs` in `Strict` mode, `WideningMul` with two operands, and a `Transmute` from a value to an aggregate, for which `BRIEF-step-9.md` has sequences in its sections 6.11, 6.9, 6.5 and 6.13; and the forms that section 8 names, which have none.

**Proof.** Contracts in the encoder first, since no other claim can state its result without it. The two LEB128 writers are done (proof A1), and so are each method of `Code`, with an `ensures` on what it appends (proof A2), the module as a value, with `encode` equal to the spec's bytes of it (proof A3), the instructions as values of a type, with every `Code` proved to hold whole ones and the tool proved to pass an opcode of the right form at each call (proof A4), a reader for the instructions, with which a `Code` is the list of its instructions in a clause (proof A5), and a reader for the module with its round trip, the first check of `specs/Module.antt` that is not a reading of the file (proof A6). The first contracts on what the tool writes are done too: the instruction sequences of an operand and of the unary and the binary operators, as lists (proof A7). What the lists compute is done for most rows of the unary and the binary operators, with a meaning of the instructions in the spec; the two mistakes that had been put into the code and its description alike are refused with it (proof A8). That meaning is tested against an engine: each of its instructions is run in wasmtime, and the prover checks that it computes the same (proof A9). The contracts of proof A7 and the lemmas of proof A8 are one theorem for each of six functions, from the function's own clause (proof A10). The shifts and the rotations are done as well, every row of them, with the clause of `binary_of` for them (proof A11). The invariant that a WebAssembly local has the value of its MIR local is stated, and proved to be kept by an assignment to a local (proof A12). The table of the locals is proved to be as those theorems took it, by an invariant of the type `Lowering` (proof A13). Open: the rows of 7.6 that still have no theorem; a proof that the machine is WebAssembly's, which needs a formal meaning of WebAssembly to compare with; the specification's reference interpreter or a second engine as a further opinion on the machine; a caller whose proof applies a theorem of proof A10 to its callee's clause, which makes it a statement of the program logic; for that invariant, a fact about the comparison of the two classes' types in `statement`, the scratch locals and the locals of the parameters in memory apart from the table's, that `types` has the classes of the function's locals, that it holds at the start of a function, a clause on `body` that chains statements, the other statements, and the converse of the link to the language's account; a result wherever the description has a list; casts and the other rvalues; the class of a type; the callers; that blocks are closed; the readers' other direction; the module that the tool builds, in the format's terms. None of it changes a module. `NOTES-proof-step-a13.md` says what comes next. Not decided: the encoder and `canisters/candid` each hold a spec of LEB128 with its lemmas, and whether the two become one. `wasm-opt` runs behind any such theorem: it would be about the module before `wasm-opt`.

**Cost.** Reuse of frame slots, small aggregates in Wasm locals, merging equal instances, a 32-bit memory variant.

### 18.3 Not covered here

Side branches of the fork hold work that is not part of this document: proofs of the test programs, a small canister built with proofs, an ICRC-1 ledger, and the benchmarks against Motoko.

The Candid crate is in `canisters/candid` since 2026-12-24 (Candid). This document has its demo canister, its part of the runner and its place in the checks. The crate itself, its contracts and its proofs are in its own `NOTES.md`. The crate also has a specification of what any message means, whatever its table and however its numbers are padded, and the whole decoder is proved against it for every input: the readers of numbers and primitive values, the header in `Decoder::new`, `skip`, `decode` and `arguments`. Where the specification has values for the receiver, `arguments` gives nodes that hold them or an error of a limit; where `arguments` gives another error, the specification has none. Where a `vec nat8` is expected, the node is a blob. A caller has to show that its own type table is `Sound`; the crate has the lemmas for that, and a test that computes for a table that is written out. For a caller that builds a value, the crate has lemmas that go from each builder's contract to the tree that the new node holds, and one for `record_named` whose conditions compute where the names are written out. By two more, a message that gives values with one fuel gives the same values with any more fuel, and so with every fuel that is enough. And for a caller's proof that its reply arrives: a value that has its type, with every `nat` and `int` in it within 64 bits, under a table whose records and variants have rising ids, is one that `enc` has bytes for, and the specification reads those bytes back as the same value. That lemma is about one argument's bytes; the header and the decoder's limits are not in it. Its converse holds as well: a value that `enc` has bytes for, under a table and at a type that hold no `reserved`, has its type, one level deeper than the encoder's, with every `nat` and `int` in it within 64 bits. So a canister whose reply was encoded knows that the texts in it are UTF-8, without being told. The other way, for a canister that keeps what it was sent and sends it back later: what `taken` gives from the arguments' bytes has the type expected in its place, one level deeper than the fuel, when every byte is below 256. The same holds of a whole message: what `received` gives from a message's bytes, its header among them, has the type expected in its place, and nothing is asked of the header. Neither lemma says anything of a `nat` or `int` within 64 bits. The contracts do not say when an error is one of a limit. No canister's proof in `wasm-backend` uses them yet. No code of the crate changed for them, and no module.

The ledger is on the branch `wasm-backend-icrc1-proved`. That branch is not merged into `wasm-backend`; new work of `wasm-backend` is merged into it. Step 8 took from the ledger's line what is general: the three system API rows, `caller` and `time`, and the runner's sender and `advance`. The Candid crate followed, and with it the runner's Candid text for arguments and replies and its `$START`, `$NOW` and `$ANY` (Candid). The branch with the rotates and fills is part of step 8.

## 19. The step documents

| Step | What it added | Documents |
|---|---|---|
| 1 | The tool, the encoder, scalars, calls, control flow | `SPEC.md`, `NOTES.md` |
| 2 | Memory: aggregates, the stack, statics, enums, atomics | `SPEC-step-2.md`, `NOTES-step-2.md` |
| 3 | Generic code: instances, the walk, trait methods | `SPEC-step-3.md`, `NOTES-step-3.md` |
| 4 | Canisters: entry points, the system API, PocketIC, `wasm-opt` | `SPEC-step-4.md`, `NOTES-step-4.md` |
| 5 | The MIR optimizer in front; the release build as the default | `SPEC-step-5.md`, `NOTES-step-5.md` |
| 6 | The heap: allocators, pages, thread locals, function pointer values | `SPEC-step-6.md`, `NOTES-step-6.md` |
| 7 | The page runtime behind `MapPages` and `UnmapPages` | `BRIEF-step-7.md`, `NOTES-step-7.md` |
| 8 | Rotates of 32 and 64 bits; a constant array as one `memory.fill`; the caller and the time | `BRIEF-step-8.md`, `NOTES-step-8.md`, `NOTES-rotate-fill.md` |
| 9 | Arithmetic with two results (`Wide`); saturating arithmetic, bit counts, byte swaps, bit reversal and rotates on every integer type up to 64 bits; `Abs` | `BRIEF-step-9.md`, `NOTES-step-9.md` |
| Select | The intrinsic `Select` at a type of one Wasm value, so that the library's sorts compile. Not a numbered step: one commit on its own branch | `NOTES-select.md` |
| post-upgrade | The upgrade hooks `canister_pre_upgrade` and `canister_post_upgrade`, exported as `canister_init` is; the runner's `upgrade` case. Not a numbered step: its own branch | `NOTES-post-upgrade.md` |
| Candid | The crate `candid`, a proved decoder and encoder; `candid_demo`; Candid text in the runner's cases; `vectors.sh`. Later: the specification of any message, the whole decoder proved against it, `vectors-spec.sh`, lemmas for a caller that builds a value, that a value which has its type is sent and read back, that what the encoder takes has its type, and that what a receiver gets has its type, from the arguments' bytes and from a whole message. Not a numbered step: it came from the ledger's line | `canisters/candid/NOTES.md` |
| upgrades 1 and 0 | The first two steps of the upgrades that keep state. Step 1: the encoder's start function, passive data with the data count section, `memory.init` and custom sections. Step 0: the runner's `keep`, `replace` and `status`. No module of the tool changes | `NOTES-upgrades-step-1.md`, `NOTES-upgrades-step-0.md` |
| proof 0 | The encoder and the tool's sources as proved crates, at the level of safety. One call in `types.rt` goes through `owned.rt`, as rule R10 asks. No module changes | `NOTES-proof-step-0.md` |
| proof A1 | The encoder's two LEB128 writers are total and equal to a spec; the spec's readers and the round trips. No module changes | `NOTES-proof-step-a1.md` |
| upgrades 2 | `canister --kept`: the first module of the tool that keeps a canister's state across an upgrade, strictly. The two areas, the record and the stamp, the start function and the guard; the encoder's `memory.size` and `Module.pages`; the canisters `keeper`, `counter_kept`, `journal_heap_kept` and `kept_peek`. No module that existed changes | `NOTES-upgrades-step-2.md` |
| upgrades 3 | A kept module finds each kept static by its name, so that a version can add a static and, with `--drop`, drop one. The record of format 2 with an entry for each static, the slots, the kept runtime `wasm_kept`, and the three kinds of static; the canisters `rooms` and `hello_kept`, four more versions of `keeper` and `keeper_drops`. The kept modules of step 2 change, and no other module | `NOTES-upgrades-step-3.md` |
| upgrades 4 | The canister says what a kept module keeps: a static or a thread local of the canister is kept only if its type is `persist::Kept<T>`, and the library's are kept as before. The crate `persist` with the mark and the trait `Persist`; the thread locals that are not kept in the module area; `--drop` for a static that lost its mark; the canisters `locals`, `keeper_eight` and `keeper_eight_drops`. The record's format stays 2, and a memory of step 3 is taken. Kept modules change, and no other module | `NOTES-upgrades-step-4.md` |
| upgrades 5 | A kept module checks the types of what is kept. The record has a fingerprint of each kept static's type, with the types of what it owns behind a `Box` or a `Vec`, and an upgrade to a module that has another type under the name is refused. The tool refuses a kept static of the canister whose type holds a pointer that is not a `Box`'s or a `Vec`'s. The record's format is 3, and a memory of steps 3 and 4 is refused. The canister `shapes` in ten versions, and seven refused crates. Kept modules change, and no other module | `NOTES-upgrades-step-5.md` |
| upgrades 6 | A state as the ledger has it. `--keep NAME`, a word of the command that keeps a static or a thread local of the canister without the mark. The library's list of the thread locals is kept by no module, which mends a fault of steps 3 to 5. The boxed slice and the `BTreeMap` of `std` are owners for the pointer check, which goes on in the value of a thread local of `access::thread_local!`. A canister's own check for its state after an upgrade (R37). The canisters `visits` in two versions and `till` in six, the module `counter_keep`, and five refusals. The record's format stays 3, and a memory of step 5 is taken. The kept modules of the canisters with the library's heap change, and no other module | `NOTES-upgrades-step-6.md` |
| upgrades 7 | Stable memory, the other route, and the last step of the plan. Four rows of the system API, `ic0_stable64_size`, `_grow`, `_write` and `_read`, with helpers in `ic0.rt`. The crate `stable`: a save, which is a head of 24 bytes and the canister's bytes, with a writer and a reader. `--restores`, a word of the command with which the guard of a kept module lets the canister's own `canister_post_upgrade` run in a new memory too. The way from a kept module to another layout, in two upgrades (R38, R39). The canister `vault` in six versions, and one refusal. The record's format stays 3. No module that existed changes | `NOTES-upgrades-step-7.md` |
| upgrades 8 | After the plan, from a question: does an upgrade with `keep` still work when the module went through `wasm-opt`? It does, and `wasm-opt` does not change the layout of the memory. The same holds between the two paths. The step adds the check that says both: `canisters/check.sh` plays every case across `wasm-opt` on both paths, each upgrade from a module without it to a module after it, and back, and across the two paths, without `wasm-opt` and after it. No line of the tool, of the library or of a canister changes, and no case and no module | `NOTES-upgrades-step-8.md` |
| proof A2 | Every method of the encoder's `Code` is total, with an `ensures` on the bytes that it appends, `memory_size` of the upgrades among them; the spec of those bytes. No line of proof was needed. No module changes | `NOTES-proof-step-a2.md` |
| proof A3 | The encoder's `encode` is equal to a spec of a module's bytes, and gives `None` exactly where the spec has none; every function written in the encoder's `src/lib.rt` has a contract. `encode` is one function for each section, the first change of a function's body in a step of the proof. No module changes | `NOTES-proof-step-a3.md` |
| proof A4 | The instructions as values of a type in the spec; every `Code` holds whole instructions, by an invariant; the four methods that take an opcode ask for one of their form, and the tool is proved to pass one, with the first clause in `src/`. No module changes | `NOTES-proof-step-a4.md` |
| proof A5 | A reader for the instructions in the spec, with its round trip; two lists of whole instructions with the same bytes are the same; `Code` has a model, the list of its instructions, and the spec of a module takes a function's code as that list. No module changes | `NOTES-proof-step-a5.md` |
| proof A6 | A reader for the module in the spec, by the format's grammar; `encode` and the three functions that call it are proved to give bytes that it reads back as the sections of the `Module`; two modules with the same bytes have the same sections. No module changes | `NOTES-proof-step-a6.md` |
| proof A7 | The first contracts on what the tool writes: the lowering appends, for an operand and for a unary and a binary operator, the lists of instructions in `specs/Lowered.antt`. Five bodies of `src/` change for the prover. No module changes | `NOTES-proof-step-a7.md` |
| proof A8 | A meaning for 70 instructions in the spec, and most rows of the unary and the binary operators proved to compute the language's operator, with the constants and `local.get`. No file of `src/` and no module changes | `NOTES-proof-step-a8.md` |
| proof A9 | The machine's 70 instructions run in wasmtime on 10,372 vectors, and the prover checks that the machine computes the same: a test, not a proof. No file of `src/` and no module changes | `NOTES-proof-step-a9.md` |
| proof A10 | The contracts of proof A7 and the lemmas of proof A8 as one theorem for each of six functions of the lowering, from the function's own clause. No file of `src/` and no module changes | `NOTES-proof-step-a10.md` |
| proof A11 | The shifts and the rotations compute the language's operator, for every row of `shift_code` and with an amount of another type, and the clause `shifts` of `binary_of` gives the value. No file of `src/` and no module changes | `NOTES-proof-step-a11.md` |
| proof A12 | The invariant on the locals, and an assignment to a local keeps it; `statement`, `rvalue` and `local` get a clause each. No line of a body and no module changes | `NOTES-proof-step-a12.md` |
| proof A13 | The table of the locals. The type `Lowering` has an invariant on it, `statement` a second clause, `table`, and the ten theorems of proof A12 take no fact about the table. No line of a body and no module changes | `NOTES-proof-step-a13.md` |

Each step's spec holds the reasons, the alternatives that were not taken, the task list and the stop conditions. From step 7 on a step has a short brief in place of a spec, and this document is changed with it. Each step's notes hold what was built differently, the real dumps and every measured number. `SPEC-step-3.md` sections 8.6 to 8.10 hold designs that are not built yet; rule R21 points there. So do sections 6.5, 6.9, 6.11 and 6.13 of `BRIEF-step-9.md`, for the forms that no program reached.

`FEASIBILITY.md` is the study that came before step 1, of 19 and 20 December 2026: the verdict, the choice of MIR and of wasm64, the Internet Computer as host, and the first work plan. It is history too. Where it and this document disagree, this document is right.

What the code's citations mean:

| Cited in the code | Meaning | Here |
|---|---|---|
| R12 | No lowering without a test | 8, 15 |
| R14 | One function resolves a call | 10.3 |
| R18 | A step does not change a module that exists | 15 |
| R21 | Forms that step 3 designed | 15 |
| R29 | The allocator line | 13.1 |
| R31 | Only the page runtime grows the memory | 13.2, 15 |
| `BRIEF-step-7.md` sections 3, 4.1, 4.2, 4.4 and 4.5 | The page runtime, the walk's part, the lowering, the dump line, the rules' attribute | 13.2, 10.2, 7.8, 2.2, 2.3 |
| `NOTES-step-7.md` | Why the runtime is never inlined | 12.4 |
| `BRIEF-step-9.md` sections 3 and 6.1 to 6.10 | The forms of step 9 and their sequences | 7.6, 7.8 |
| `NOTES-select.md` | What `Select` means, and why the first value operand is the one for a true condition | 7.8 |
| decision 3 of `SPEC-step-4.md` | An import function is the import | 11.4 |
| task T10 of `SPEC-step-6.md` | The allocator `heap`, and with it function pointer values and saturating multiplication | 13.1, 10.4, 7.6 |
