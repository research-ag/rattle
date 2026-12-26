# Proof, step A9: notes

The machine against an engine. Step A8 wrote a meaning for 70 instructions, `specs/Machine.antt`, and its notes
say that nothing compares it with WebAssembly. This step runs each of the 70 in wasmtime on chosen operands, 10,372
runs in all, writes what wasmtime gave into a lemma file, and has the prover check that the machine computes the
same. It does, on every one: the test found no mistake, and `specs/Machine.antt` is as step A8 left it.

It is a test and not a proof. The machine is still not proved to be WebAssembly's.

Nothing in `src/` changes, so no module changes: the 270 modules of the tests and the canisters are the same
bytes as before.

The work is on `wasm-backend` at `6d34fa0dc`, which has step A8 (`NOTES-proof-step-a8.md`) and step 4 of the
upgrades.

## What is checked

**A vector** is the operands of an instruction and what wasmtime gave for them: a value, or a trap. The file
`lemmas/Engine.antt` has the vectors of an instruction as a list, and one lemma for the list:

```antt
pub engine-i32_div_s :
    Two 0x6d w32 w32
      [
        (pos 0, pos 0, None), (pos 0, pos 1, Some (pos 0)), (pos 0, negsuc 0, Some (pos 0)),
        ...
        (negsuc 2147483647, negsuc 0, None), (negsuc 2147483647, pos 2, Some (negsuc 1073741823)),
        ...
      ]
engine-i32_div_s = refl
```

`Two opcode from out vectors` says: for each vector `(a, b, result)`, `run [ Plain opcode ]` from the stack with
`from a` and above it `from b`, and no local, gives the stack with `out result` alone where the result is a value,
and nothing where it is `None`. `One` is the same with one operand. The instruction is named by its opcode, the
byte that the module has, so the test is of the row that the machine has for the byte. The proof is `refl`: the
prover computes the machine on each vector and compares.

| What | Instructions | Vectors for each | Vectors |
|---|---|---|---|
| Two operands: the 10 comparisons, and `add`, `sub`, `mul`, `div_s`, `div_u`, `rem_s`, `rem_u`, `and`, `or`, `xor`, `shl`, `shr_s`, `shr_u`, `rotl`, `rotr`, of both widths | 50 | 196, every pair of 14 values | 9,800 |
| One operand of 32 bits: `i32.eqz`, `i32.clz`, `i32.ctz`, `i32.popcnt`, `i64.extend_i32_s`, `i64.extend_i32_u`, `i32.extend8_s`, `i32.extend16_s` | 8 | 32 | 256 |
| One operand of 64 bits: `i64.eqz`, `i64.clz`, `i64.ctz`, `i64.popcnt`, `i32.wrap_i64` | 5 | 38 | 190 |
| `select`, of both types | 1 | 30 | 30 |
| `drop` | 1 | 8 | 8 |
| `i32.const` and `i64.const` | 2 | 32 and 38 | 70 |
| `local.get`, `local.set` and `local.tee`, in 17 lists of instructions | 3 | | 17 |
| `unreachable`, which the machine does not have | | 1 | 1 |
| | 70 | | 10,372 |

115 of the vectors are traps: a division or a remainder by 0, which is 14 for each of the eight instructions, the
signed division of the smallest number by -1 in both widths, and `unreachable`. The signed remainder of the
smallest number by -1 is among the vectors that do not trap; wasmtime gives 0, and so does the machine.

**The 14 values** of a width are 0, 1, -1, 2, -2, 7, -7, the smallest and the largest number, the width with the
number below and the one above it (31, 32 and 33, or 63, 64 and 65), and two numbers without a pattern, one of
each sign. As pairs they have both signs on both sides for the divisions and the comparisons, and as the amount of
a shift or a rotation they have 0, the width, its neighbours, and amounts far above it. An instruction of one
operand has them and 18 or 24 more: the ends of the narrower types (127, 128, 255, 256, and so on up to 2^32 and
below -2^31), single bits, and two alternating patterns.

**The lists with locals** are the last 17 lemmas. They say what `local.set` and `local.tee` leave on the stack
and in the local, that a second `local.set` takes the first one's place, that setting a local leaves the other,
that a local which was not set has 0, in which order two instructions take their operands, and that an
instruction of one byte leaves the locals.

**Which instructions.** `every-row` says that the opcodes of the machine's rows are exactly the 65 that the file
has vectors for. A row that is added to the machine without a vector is refused there. `engine-unreachable` is
the one vector of an instruction that is not a row: `unreachable` traps in the engine, and the machine gives
nothing for an opcode that it does not have. Without it, nothing said what the machine does outside its rows.

**Who checks what.** There are two halves, and they are checked in different places.

| Claim | Checked by | When |
|---|---|---|
| The machine computes what `lemmas/Engine.antt` says | The prover | In every build of `//tools/wasm:mir_to_wasm_proved` |
| `lemmas/Engine.antt` says what wasmtime does | `tests/machine.sh` | When someone runs it |

`tests/machine.sh` runs `tests/machine.py`, which builds the module, runs it and prints the file, and compares
that with the file in the repository. It does so three times: with Cranelift, wasmtime's optimizing compiler;
with Winch, its baseline compiler (`-C compiler=winch`); and with Pulley, its interpreter (`--target pulley64`).
All three give the same file. It prints three lines that start with `ok` or `FAILED`, and takes 5 seconds here.
It is not part of `bazel test`, since it needs wasmtime, and not part of `tests/check.sh`, whose count of 397
stays.

## How the module is made

`tests/machine.py` writes the module byte by byte, and does not go through a text format: an instruction under
test is the one byte of its opcode. wasmtime validates the module, so each opcode is also checked to take and
give the types that the file says (`w32` or `w64` for the operands and for the result).

The operands are in the module's memory, as a data segment, and a function loads them from there. So the
engine's compiler does not know them and cannot compute a result ahead of the run. A function has no parameter
and applies one instruction to each of its lists of operands, one after the other, and returns all the results:
196 values for an instruction of two operands. That is one start of wasmtime for an instruction, not one for a
vector. The operands with which an instruction is expected to trap have a function each, since a trap ends the
function. If an instruction trapped on any other operands, the script would stop and say so.

The generator has no randomness and no date, so it writes the same file each time.

## What it is not

- **Not a proof that the machine is WebAssembly's.** It is 10,372 runs. A mistake in the machine that shows on
  none of them is not found. The planted mistakes below give an idea of what the vectors see; they do not bound
  it.
- **An engine is not the specification.** wasmtime 51.0.2 is the only engine that was asked, three ways. Winch
  is a second generator of machine code. Pulley runs code that Cranelift made, so it is a second opinion on how
  an instruction is carried out and not on how it is compiled. Nothing here ran the reference interpreter of the
  specification.
- **The second half is not in the build.** The prover checks the machine against the file. That the file is
  wasmtime's is checked only when `tests/machine.sh` is run. Someone who changes the machine and the vectors
  alike passes the build and fails the script.
- **Where the machine gives nothing and it is not a trap**, the engine cannot be asked. The machine gives nothing
  for an instruction whose operands are not on the stack or have the wrong type, and for an instruction that it
  does not have. wasmtime refuses the first kind of module before it runs, and it runs an instruction that the
  machine lacks, `nop` for one. So a vector with `None` is always a trap, and the machine's other reasons for
  `None` have no vector. `unreachable` is the one instruction outside the machine that does trap, and it has one.
- **A local without a value.** In WebAssembly a function's locals start as 0. The machine has no declaration of
  a local: a local that was never set has no value, and `local.get` of it gives nothing. In the 17 lists the
  locals are given as 0 at the start, so that both sides start alike. The lemmas `engine-locals-9` and `-10`
  therefore say that the machine reads a 0 that it was given, not that it knows about the start.
- **A constant outside its type.** The machine wraps the number of `i32.const` and `i64.const`. A module cannot
  hold such a constant, so the vectors have only numbers of the type, and the wrap is not tested.
- **The types of a local and of `select`.** The machine lets a local take a value of the other type, and has
  `select` only for two values of one type. A module that is not valid is not run, so there is no vector for
  either.
- **No sequence of the lowering is run.** The vectors are of single instructions, and of 17 short lists for the
  locals. That the lists of `specs/Lowered.antt` compute their operator is step A8's, by proof.
- **Nothing new is proved about the tool.** No contract, no theorem about `src/`, a function's body or a module.

## What changed in the code

No file of `src/`, of the encoder or of `specs/Machine.antt`.

| File | What |
|---|---|
| `lemmas/Engine.antt` | New, 5,890 lines and 504 kB, written by `tests/machine.py`: what a vector says (`One`, `Two`, `stack_after`), 63 lemmas of an instruction of one byte, 30 of `select`, 8 of `drop`, 70 of a constant, 17 of lists with locals, `engine-unreachable` and `every-row` |
| `specs/Lemmas.antt` | The line `pub mod Engine` |
| `tests/machine.py` | New: builds the module, runs it in wasmtime with the options that it is given, prints `lemmas/Engine.antt` |
| `tests/machine.sh` | New: checks that the file in the repository is what the script prints, with Cranelift, Winch and Pulley |
| `README.md`, `BUILD.bazel` | A sentence each, and the script among the commands |

`lemmas/Engine.antt` is four times the size of the other thirteen lemma files together. It is generated, and
nothing in it is written by hand: to change a vector, change `tests/machine.py` and run it. It could be marked as
generated for GitHub's diff with a `.gitattributes`; I did not add one.

## How it went

- **wasmtime's command line.** `wasmtime run --invoke NAME` takes arguments, but not negative ones, so the
  functions take none. It prints several results one to a line, as signed numbers, which is the machine's form.
  A trap is a status that is not 0 and a message that names it.
- **The first statement was refused, for its form.** I first wrote the claim of a list as a product of one path
  for each vector, proved by a tuple of `refl`. The prover wants such a tuple nested as the product is, one pair
  inside the other for each vector. An equation of two lists, the machine's results and the engine's, needs one
  `refl`, and is what the file has.
- **The cost.** The trial of the crate takes 7 to 14 seconds with the 190 lemmas of the file and the build after
  an edit of a lemma 63 to 79, where step A8 had 6 to 15 and 63 to 78.
- **No mistake found.** I expected the shifts, the rotations and the counts to be where a difference would
  show, since no lemma of step A8 uses the first two and the counts are built from the language's functions.
  There was none: the first file that the prover took was the file from wasmtime.
- **The planted mistakes found a gap in the vectors,** not in the machine. A machine in which an opcode outside
  its rows does nothing passed the build. The vector of `unreachable` was added for it.

## The checks

On 4 cores and 15 GiB, from `rattle/`. The base is `wasm-backend` at `6d34fa0dc`. Its tree is that of the head of
pull request 41, which I built before it was merged; `wasm-backend` at `456e5d7ce`, before step A8, I built alone
first, and its 270 modules are the list that the others are compared with.

| Check | `456e5d7ce` | `6d34fa0dc` | With this step |
|---|---|---|---|
| `bazel run //tools/wasm:mir_to_wasm_proved.dev` | | | passes its trial, 13 s |
| `bazel build //tools/wasm:mir_to_wasm_proved` after an edit | | | passes, 73 s |
| `bazel build //tools/wasm/...` | passes, 253 s | passes | passes; 22 s, since the tool's sources are as they were |
| The sha256 of each module | 270 | 270 of 270 the same | 270 of 270 the same |
| `bazel test //tools/wasm/...` | | 329 of 329 pass | 329 of 329 pass, each from the cache: no input of a test changed |
| `tools/wasm/tests/check.sh` | | 397 `ok`, no `FAILED` | 397 `ok`, no `FAILED`, the same lines |
| `tools/wasm/tests/machine.sh` | | | 3 `ok`, no `FAILED`: Cranelift, Winch and Pulley, 10,372 vectors each, 5 s |

**Not run:** `canisters/check.sh`, `canisters/measure.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`.
This machine has no PocketIC. The modules that they would install are the same bytes as before.

`tests/machine.py` writes the same file with Python 3.11, 3.12 and 3.13, with warnings as errors. The document
asks for 3.10 or later for the Candid scripts; this machine has no 3.10, so the script was not run with it.

### Planted mistakes

Each of 130 changes to `specs/Machine.antt` was put in alone, `bazel run //tools/wasm:mir_to_wasm_proved.dev` was
run, and the file was put back. Step A8's lemmas refuse many of them too, so the question for each was whether
`lemmas/Engine.antt` is among the files that the trial names. The trials took 7 to 12 seconds.

| Which | Planted | Refused by the vectors | By the vectors alone |
|---|---|---|---|
| The 23 mistakes in the machine of step A8's notes | 23 | 22 | 0 |
| Each of the 65 rows, given the function of another row of its kind | 65 | 65 | 15 |
| A definition that is nearly right | 39 | 39 | 14 |
| What the engine cannot be asked | 3 | 1 | 1 |
| | 130 | 127 | 30 |

- **By the vectors alone** means that the trial names no other file: no lemma of step A8 refuses the mistake.
  I did not build each of them without the vectors to see it pass; the two of that kind in step A8's notes did.
  The 30 are the ten rows of the shifts and the rotations, the two extensions to `i64`, `drop`,
  `i64.eqz` and `i32.wrap_i64` with another row's function or type; a shift's amount taken modulo twice the
  width, or modulo 64 in both widths; `shl` without the wrap; `shr_s` rounding toward zero; `shr_u` keeping the
  sign; `rotl` rotating to the right; `rotr` by one more, or in 64 bits; `i32.wrap_i64` without the wrap; each
  extension as the other; `drop` taking two values; `select` giving the first value only for the condition 1; an
  instruction that traps leaving the stack; and an opcode outside the rows doing nothing.
- **A definition that is nearly right**, the other 25: `sub`, each instruction of two operands and a comparison
  of `i32` the other way; `mul` without the wrap; a signed remainder with the other sign; a signed division that
  wraps where it traps; an unsigned division or remainder that leaves the bits unsigned; an unsigned remainder
  by 0 that is 0; `clz` and `ctz` off by one place; `popcnt` of the zeros; `le_u` and `lt_u` as each other; a
  comparison of `i64` that gives an `i64`; `select` of `i64` the other way; a result pushed twice; an
  instruction or a push that forgets the locals; `local.set` leaving the value; `local.tee` not setting;
  `local.set` setting every local; `local.get` reading the next local; `i64.const` wrapped to 32 bits.
- **Not refused by the vectors, 3.** `i32.const` without its wrap, and `i32.const` wrapping to 64 bits: a module
  cannot hold the constant that would show either, and a lemma of step A8 refuses both. And a local without a
  value that reads as 0: it passes the trial and the build. Nothing says what the machine does there, and the
  lemmas of step A8 are about a local that has a value.
- **An opcode outside the rows doing nothing** passed the trial and the build in the first run. It is refused
  since `engine-unreachable` was added.

One of the 130 was ill-typed as first written and was run again in a form that is not. The 130 were run against
the file as it was before its long lines were broken and `engine-unreachable` was added. Thirteen were run again
against the final file, the four that the vectors had not refused and the ill-typed one among them, with the
results above.

`planted` here means a change to the machine. A mistake planted in the file itself, one result changed, is
refused by the trial too: the prover names the lemma and the two numbers.

### The script fails when it should

| What | `tests/machine.sh` |
|---|---|
| The file as generated | 3 `ok`, status 0 |
| One result changed in `lemmas/Engine.antt` | 3 `FAILED`, each with the line that differs, status 1 |
| `wasmtime` not on the `PATH` | `FAILED: wasmtime is not on the PATH`, status 1 |

## For `BACKEND.md`

What the document says at `6d34fa0dc` that this step makes out of date. The mark for the step would be
"(proof A9)".

| Where | What it says | What is true with this step |
|---|---|---|
| The head and section 0, the status | Steps up to A8, and the marks up to "(proof A8)" | Step A9 adds a test of the machine against wasmtime, checked by the prover. No file of `src/` changes, and no module. A mark for it is missing |
| Section 1, the row "The tool is in the Rust dialect, and proved only to be safe" | "by a meaning of the instructions that is not proved to be WebAssembly's" | Still not proved. Add: each of its 70 instructions agrees with wasmtime on the vectors of `lemmas/Engine.antt`, 10,372 in all (proof A9) |
| Section 2, the table of tools | `wasmtime`: "running programs". Python 3: "`canisters/vectors.sh` and `canisters/vectors-spec.sh` only (Candid)" | `wasmtime` also runs the machine's instructions, in `tests/machine.sh`. Python 3 is also needed by `tests/machine.sh`, for `tests/machine.py`; it was run with 3.13 |
| Section 2.5, the cost of the proved crates | A build of `mir_to_wasm_proved` after an edit of a lemma 63 to 78 seconds, its trial 6 to 15 | With the vectors, 79 seconds and 9 to 14 |
| Section 3, the table of parts, `lemmas/` | `Laid.antt` and twelve files of proof A8 | Also `Engine.antt` (proof A9): generated by `tests/machine.py`, the vectors from wasmtime and a `refl` for each instruction |
| Section 3, "What the prover checks", the bullet of proof A8 | "Not proved: that the machine is WebAssembly's. It was written from the specification's text by the author of the lemmas, and nothing runs it against an engine, so a mistake in it that agrees with a mistake in the lowering would be proved." | Still not proved, and still written by the author of the lemmas. But each instruction is run in wasmtime, and the prover checks that the machine gives the same on every vector (proof A9). A mistake in the machine that agrees with one in the lowering would now also have to show on no vector |
| The same bullet | "Its `clz`, `ctz`, `popcnt` and rotations use the language's own functions, so the rows of the counts say little more than that the sequence is the one instruction on the canonical value." | Those five functions of each width are among the instructions with vectors, so that the language's functions are the instructions' is tested (proof A9). What step A8 proves of those rows is as it was |
| The same bullet | "does not tell a trap from a sequence that is not valid" | True as before. The vectors with `None` are all traps; the machine's other reasons for giving nothing have no vector |
| Section 16, the table of scripts | `tests/check.sh` and the scripts of `canisters/` | A row `tests/machine.sh`: that `lemmas/Engine.antt` is what `tests/machine.py` writes from wasmtime's results, with Cranelift, Winch and Pulley. Three lines. Needs `python3` and `wasmtime`, no build and no PocketIC |
| Section 18.1, the row "No theorem about a module" | For the rows of proof A8, "with a machine that is not proved to be WebAssembly's" | Add: and that is tested against wasmtime (proof A9) |
| Section 18.2, "Proof" | Open: "evidence that the machine is WebAssembly's, such as a test against an engine" | The test is there (proof A9). Open: a proof, which needs a formal meaning of WebAssembly to compare with; the reference interpreter or a second engine as a further opinion; and what was open before |
| Section 19, the table of steps | Has no row for this step | A row "proof A9": the machine's 70 instructions run in wasmtime on 10,372 vectors, and the prover checks that the machine computes the same. No file of `src/` and no module changes; this file |

A rule could be added to section 15, if the planning session wants one: a change to `specs/Machine.antt` or to
`tests/machine.py` is followed by `tests/machine.sh`, since the build checks only one of the two halves.

The planning session asked whether this reading of step A8 is right: `covered` is true for `Shl`, `Shr`,
`RotateLeft` and `RotateRight` only because `int_code` has no list for them, and `shift_code`, which describes
them, has no theorem. It is right. `int_code` gives `None` for the four, `Agrees Keep None result` is `⊤`, and so
the theorem says nothing there, whatever `covered` is.

## What comes next

- **The shifts and the rotations**, the largest group of open rows. The machine's `shl`, `shr_s`, `shr_u`,
  `rotl` and `rotr` are tested now, with amounts at and above the width, which is where the lowering's mask
  matters.
- **The two steps as one theorem**, **statements**, **casts**, **the class of a type**, **when the lowering
  gives a result**, **nesting** and **the module in the format's terms**, as the notes of step A8 have them.
- **More of the engine.** A sequence of `specs/Lowered.antt` for chosen operands could be run in wasmtime the
  same way, as a test of step A8's hypotheses rather than of the machine. The reference interpreter would be a
  second engine; it is a download, which needs the user's word.
- **`tests/machine.sh` in a continuous check**, if the fork gets one. Today nothing runs it but a person.
