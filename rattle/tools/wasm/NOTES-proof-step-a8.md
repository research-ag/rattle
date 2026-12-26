# Proof, step A8: notes

What the instructions compute. A new spec says what each instruction of the descriptions does to a stack of `i32`
and `i64` values and to the locals. With it, the list that step A7 has for an operator is proved, row by row, to
leave the value that the compiler's specification of the language gives the operator. The step covers most rows of
the binary and the unary operators on integers and booleans, the constants, and `local.get`. The rows that are
not covered are listed below; the shifts, the rotations and the saturating arithmetic are among them.

It is a step of specs and lemmas. Nothing in `src/` changes, so no module changes: the 262 modules of the tests and
the canisters are the same bytes as before.

The work is on `wasm-backend` at `0c237adb9`, which has steps A4 to A7 (`NOTES-proof-step-a7.md`).

## What is claimed

**The machine.** `specs/Machine.antt` has a value, `w32 n` or `w64 n`, where `n` is the signed number of the bits;
a state, which is a stack and what each local has; and `run`, which takes a list of the encoder's `Instruction`
and a state and gives the state after them, or nothing. It has 70 instructions: 65 of one byte (`drop`, `select`,
the comparisons, the arithmetic and the bit operators of both widths, `i32.wrap_i64`, the two extensions to
`i64`, `i32.extend8_s` and `i32.extend16_s`), `local.get`, `local.set`, `local.tee`, `i32.const` and `i64.const`.
A division by 0 gives nothing, and so does the signed division of the smallest number by -1. Every other
instruction gives nothing too, and so does an instruction on a stack that does not have its operands.

**The words of a claim**, in `specs/Computes.antt`:

```antt
stands it n = typed (long it) (wrap (word (long it)) n)
Pushes Keep code value = (st : State) → Keep st.locals → run code st ≡ Some (push value st)
Leaves Keep code value =
    (st : State) → Keep st.locals
      → (locals : Locals) × Keep locals × (run code st ≡ Some (record { stack = value ∷ st.stack; locals = locals }))
Agrees Keep None result = ⊤
Agrees Keep (Some code) None = ⊤
Agrees Keep (Some code) (Some result) = (value : Val) × (stand result ≡ Some value) × Leaves Keep code value
```

`stands it n` is the WebAssembly value for the number `n` of an integer type: the value with the bits of `n`, an
`i64` for a type of 64 bits and an `i32` for a smaller one. `stand` is the same for a value of the language, and
has a boolean as the `i32` 1 or 0. `Keep` is any property of the locals. `Pushes` is for the code of an operand:
from every state whose locals are as `Keep` asks, it pushes the value and changes nothing else. `Leaves` is for
an operator: it does not trap, it leaves the value above what was on the stack, and the locals are still as
`Keep` asks. `Agrees` joins the two sides: where the lowering has code and the language gives a result, the code
leaves the value that stands for the result.

**Binary operators on integers.** For an integer type `it` of at most 64 bits, numbers `a` and `b` that fit it,
and code `x` and `y` that pushes the values that stand for them:

```antt
int-binary-agrees : (op : BinaryOp) (s : Scratch) → covered op it ≡ true
    → Agrees Keep (int_code op it s x y) (int_binary (binary_op_of op) (int_ty_of it) a b)
int-values-agree : (op : BinaryOp) (s : Scratch) → covered op it ≡ true
    → Agrees Keep (binary_code op (Class.Int it) s x y)
        (binary_value (binary_op_of op) (int (int_ty_of it) a) (int (int_ty_of it) b))
```

`int_code` and `binary_code` are step A7's descriptions. `int_binary` and `binary_value` are the language's, in
`logic/semantics/language/src/Operators.antt`, and `binary_op_of` is the compiler's own map from a MIR operator
to the language's, in `compiler/mir/specs/Meaning.antt`. `covered` is a function in `lemmas/Table.antt` that says
for which rows the theorem is proved:

| Operator | Mode | Types | What the code leaves |
|---|---|---|---|
| `Add`, `Sub`, `Mul` | wrapping | all eight | The result wrapped at the type |
| `Add`, `Sub`, `Mul` | strict | all eight | The result, where it fits the type. The language gives no result where it does not |
| `Add`, `Sub`, `Mul` | saturating | none | **Not covered** |
| `Div` | strict | all eight | The quotient, where the divisor is not 0 and the quotient fits |
| `Div` | wrapping | all but `I32` and `I64`, which the lowering refuses | The quotient wrapped at the type, where the divisor is not 0 |
| `Rem` | strict, wrapping | all eight | The remainder, which has the sign of the dividend, where the language gives the division a result |
| `Min`, `Max` | strict | all eight | The smaller, the larger |
| `BitAnd`, `BitOr`, `BitXor` | | `U8`, `U16`, `U32`, `U64`, `I32`, `I64` | The bit operator on the bits of the type. **Not covered:** `I8` and `I16` |
| `Eq`, `Ne`, `Lt`, `Le`, `Gt`, `Ge` | | all eight | 1 or 0, by the numbers |
| `ThreeWay` | | all eight | -1, 0 or 1 |

A row where the lowering refuses is covered, since `Agrees` says nothing there: the modes that are not listed,
and `Minimum`, `Maximum`, `CopySign`, `BitNand`, `BitDeposit`, `BitExtract` and `CarrylessMul`. The shifts and
the rotations are not in `int_code`: they have their own description, `shift_code`, and no theorem here.

**Binary operators on booleans.** `bool-binary-agrees`, in `lemmas/Bools.antt`, is the same claim for
`binary_code op Class.Bool` and two booleans, for every operator and with no list of rows: `BitAnd`, `BitOr`,
`BitXor`, `Eq`, `Ne`, `Lt`, `Le`, `Gt` and `Ge` are what the lowering has.

**Unary operators.** For an integer type of at most 64 bits, a number `a` and code `x` that pushes its value:

```antt
int-unary-agrees : (op : UnaryOp) (s : Scratch) → covered_unary op it ≡ true
    → Agrees Keep (int_unary op it s x) (unary_value (unary_op_of op) (int (int_ty_of it) a))
```

| Operator | Types | What the code leaves |
|---|---|---|
| `Neg` | all eight | The negation, where it fits the type |
| `Not` | all eight | The number with every bit of the type turned |
| `LeadingZeros`, `TrailingZeros`, `CountOnes` | `U32`, `U64`, `I32`, `I64` | The count. **Not covered:** `U8`, `U16`, `I8`, `I16`, where the sequence masks, sets a guard bit or takes 24 or 16 away |
| `Abs` | | **Not covered** where the lowering has it: wrapping, on a signed type |
| `SwapBytes`, `ReverseBits` | | **Not covered** |

`bool-unary-agrees` is the claim for a boolean, where the lowering has `Not`.

**Operands.** `Supplies` is `Agrees` for the code of an operand, with `Pushes` for `Leaves`:

```antt
constant-supplies : sized it ≡ true
    → Supplies Keep (constant_code (Class.Int it) bits) (constant_value (Syntax.int (int_ty_of it)) bits)
bool-constant-supplies : Supplies Keep (constant_code Class.Bool bits) (constant_value Syntax.bool bits)
local-pushes : ((locals : Locals) → Keep locals → locals index ≡ Some value) → Pushes Keep [ local_get index ] value
```

The first says of step A7's `canonical`, which is the code's own calculation with masks, that it gives the
language's number of the constant's bits, for all eight types: `canonical-value` in `lemmas/Constants.antt`. So
the hypotheses `Pushes` of the theorems above can be met by a constant, and by a local if `Keep` says what the
local has.

**Parts that other rows can use.** `normalize-runs` and `normal-wraps` in `lemmas/Normal.antt`: what step A7's
`normalize_int` appends takes a value `v` of the value's width to `wrap W (wrap ty v)`, the canonical value of a
type. `runs-piece` and `runs-cons` in `lemmas/Runs.antt` run a description piece by piece. `set-runs`,
`tee-runs`, `put-same` and `put-other` say what `local.set` and `local.tee` do.

## What it is not

- **The machine is not proved to be WebAssembly's.** I wrote `specs/Machine.antt` from the WebAssembly
  specification's text on the numeric instructions. Nothing in this repository has a meaning of WebAssembly to
  compare it with, and no program runs it against an engine. A mistake in it that agrees with a mistake in the
  lowering would be proved.
- **Four of its functions are the language's own.** `clz`, `ctz` and `popcnt` count with the language's
  `count_places`, with the test that the language's operator has, and the rotations use the language's
  `rotated_right`. So the three rows of counts say that the sequence is the one instruction on the canonical
  value, and little more.
- **No type and no trap.** A local may have a value of either type, and the machine does not ask that it keeps
  it. An instruction on a value of the wrong type gives nothing, and a trap gives nothing as well: the machine
  does not tell a division by 0 from a sequence that is not valid.
- **No memory, no control flow, no call, no float.** The descriptions of step A7 use none.
- **It is about the lists, not about a function of `src/`.** Step A7 proves that `unary_of` and `binary_of`
  append the list of `specs/Lowered.antt`, and this step that the list computes the operator. No theorem states
  the two together, and none is about a function's body or a program.
- **The hypotheses are not shown to hold in a program.** `Pushes` asks that the operand's code pushes the value
  that stands for the operand and changes nothing. A constant and a `local.get` do; that a MIR local's
  WebAssembly local has the value that stands for the MIR local's value is the invariant of a later step. The
  theorems on two integers also ask that both numbers fit their type.
- **The class of a type.** The theorems are for an operand of the class `Class.Int it` and the language's type
  `int (int_ty_of it)`. That a MIR type gets that class is not proved: `types::class` has no contract.
- **Where the language gives no result.** A strict operator that overflows, a division by 0 and a strict `Neg` of
  the smallest number are undefined in the language, and nothing is said of the code there. It leaves a wrapped
  value or traps.
- **Where the lowering refuses**, nothing is said, as in step A7.
- **Types of 128 bits** have no value on the stack. `sized it` keeps them out.
- **No row of this step sets a local.** The rows that use a scratch local are among the open ones, so `Stable`,
  which says that `Keep` survives a scratch local being set, is used by no proof yet.
- **`wasm-opt`** runs after the tool. Nothing here is about its result.

## Rows that are open

| Row | What it needs |
|---|---|
| `Shl`, `Shr`, `RotateLeft`, `RotateRight` | The amount, which has a class of its own, is cast and for a narrow type masked: that its value is the language's amount modulo the width. Then `Shl` is a product, the signed `Shr` a division that rounds down, the unsigned one a division of the bits. A rotation of a narrow type repeats the value across the `i32` |
| `BitAnd`, `BitOr`, `BitXor` on `I8` and `I16` | That the bit operator on two sign-extended values is the sign-extended result |
| `Abs` | The sign in every bit, `local.tee`, and the sum with the sign taken away |
| `LeadingZeros`, `TrailingZeros`, `CountOnes` on the four narrow types | That the count of the masked or guarded `i32` is the count at the type's width |
| `SwapBytes`, `ReverseBits` | The language's `bytes_swapped` and `bits_reversed` against the masks and the rounds |
| Saturating `Add`, `Sub`, `Mul` | The comparisons with the bounds, and for 64 bits the high half of a product |
| A constant pointer, `Unit` | A pointer's value in the language has a provenance |

## What changed in the code

Nothing in `src/`, `proofs/` or the encoder.

| File | Lines | What |
|---|---|---|
| `specs/Machine.antt` | 256, new | The machine |
| `specs/Computes.antt` | 79, new | `stands`, `stand`, `Pushes`, `Leaves`, `Supplies`, `Stable`, `Agrees` |
| `specs/Lib.antt`, `specs/Lemmas.antt` | 4 and 12 added | The modules |
| `lemmas/Runs.antt` | 72, new | Running a list part by part; `local.set` and `local.tee` |
| `lemmas/Words.antt` | 47, new | The bits of a narrower type in a wider one |
| `lemmas/Normal.antt` | 95, new | What `normalize_int` computes |
| `lemmas/Arithmetic.antt` | 162, new | `Add`, `Sub`, `Mul` that wrap |
| `lemmas/Compare.antt` | 208, new | The six comparisons |
| `lemmas/Bitwise.antt` | 147, new | `BitAnd`, `BitOr`, `BitXor` |
| `lemmas/Choice.antt` | 134, new | `Min`, `Max`, `ThreeWay` |
| `lemmas/Bools.antt` | 109, new | The operators on two booleans |
| `lemmas/Division.antt` | 331, new | `Div`, `Rem` |
| `lemmas/Unary.antt` | 278, new | `Neg`, `Not`, the counts |
| `lemmas/Constants.antt` | 194, new | `canonical`, a constant, a local |
| `lemmas/Table.antt` | 487, new | `covered`, `covered_unary` and the theorems over the tables |
| `BUILD.bazel`, `README.md` | | A sentence each |

2,600 lines of AnTT. `bazel build //tools/wasm:mir_to_wasm_proved` checks them: the planted mistakes below are
refused by it and by its trial.

## How it went

- **A value is the signed number of its bits.** Then the signed instructions are the language's own operators on
  the numbers, and the unsigned ones go through `to_bits`. A number `n` of a type is stood for by `wrap W n`,
  where `W` is `i32` or `i64`; for a signed type that is `n` itself, and for an unsigned one above the largest
  signed number it is negative.
- **Each row is two halves.** One says how the list runs, piece by piece, to a value that is written with the
  machine's functions. The other is arithmetic: that value is the one that stands for the language's result. A
  `subst` joins them. The first half is `refl` for one instruction and a chain of `runs-piece` for a list.
- **The canonical value.** `normal-wraps` says that what `normalize_int` computes from a value `v` of the value's
  width is `wrap W (wrap ty v)`. With it the wrapping `Add`, `Sub` and `Mul` are one lemma for the three and for
  all eight types, from the fact that each respects the remainder by a power of two.
- **Facts at a width are for `grind_qf`.** After a split of a number into its two forms, the tactic proves what a
  `wrap`, a `fits` or a `to_bits` is at 8, 16, 32 and 64 bits. All of `lemmas/Constants.antt` passed at its
  first trial that way.
- **A result that may be none needs a named function in the machine.** A lemma under the hypothesis "the division
  gives `c`" cannot rewrite inside an `elim` that the machine has inline. So the machine has `pushed` for the
  result of a binary instruction and `read` for a local, and the lemmas `lifted` and `got` are by cases on them.
- **`covered` instead of a weaker theorem.** The theorem over a table has a hypothesis `covered op it ≡ true`, and
  `covered` is a function that can be read. A row that is not proved has `false` there, so the theorem says
  nothing of it and cannot be mistaken for more.
- **What the planted mistakes found.** Two mistakes in the machine's `local.set` and `local.tee` passed, since no
  row of this step sets a local. `lemmas/Runs.antt` then got the four lemmas that say what they do, and both are
  refused. Those lemmas are my reading of the two instructions, as the machine is.
- 36 trials of the crate, 6 to 15 seconds each, and five builds of it that count, 63 to 78 seconds.

## The checks

On 4 cores and 15 GiB, from `rattle/`. The base is the head of pull request 38, `e08be006c`, which I built alone
before this step; `wasm-backend` at `0c237adb9` adds to it only files of `canisters/candid` and `BACKEND.md`.

| Check | `e08be006c` | With this step, on `0c237adb9` |
|---|---|---|
| `bazel run //tools/wasm:mir_to_wasm_proved.dev` | | passes its trial, 6 to 15 s |
| `bazel build //tools/wasm:mir_to_wasm_proved` after an edit | | passes, 63 to 78 s |
| `bazel build //tools/wasm/...` | passes, 105 s | passes; 29 s, since the tool's sources are as they were |
| The sha256 of each module | 262 | 262 of 262 the same |
| `bazel test //tools/wasm/...` | 323 of 323 pass | 323 of 323 pass, each from the cache: no input of a test changed |
| `tools/wasm/tests/check.sh` | 397 `ok`, no `FAILED` | 397 `ok`, no `FAILED`, the same lines |

That the modules are the same is as it has to be: no file that the tool is built from changes.

**Not run:** `canisters/check.sh`, `canisters/measure.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`.
This machine has no PocketIC. The modules that they would install are the same bytes as before.

### Planted mistakes

Each of 51 changes was put in alone, `bazel run //tools/wasm:mir_to_wasm_proved.dev` was run, and the file was put
back. All 51 are refused, two of them only after the lemmas on `local.set` and `local.tee` were added; those two
were built as well while they passed, and the build passed too. The trials took 7 to 15 s.

| Where | Refused | Mistake |
|---|---|---|
| The machine | 23 of 23 | `i32.add` subtracting; `i64.mul` adding; an addition that does not wrap; a signed division that does not trap out of range; an unsigned division of the signed numbers; a remainder that traps as the division does; `lt_u` on the signed numbers; `i32.lt_s` as `le`; `i64.gt_s` the other way; 2 for true; `select` giving the other value; `i32.extend8_s` from 16 bits; `i32.and` as `or`; `i64.xor` as `and`; `i32.eqz` the other way; `i32.clz` counting trailing zeros; `i64.popcnt` over 32 places; `i32.const` without the wrap; `i64.const` pushing an `i32`; `local.get` pushing nothing; a list whose rest runs in the first state; `local.tee` taking the value off the stack; `local.set` setting the next local |
| The words of a claim | 4 of 4 | A boolean stood for by an `i64`; a number stood for unwrapped; an integer of 32 bits with an `i64`; a type of 128 bits with a value on the stack |
| The descriptions of step A7 | 10 of 10 | An `I8` extended from 16 bits; a `U16` masked by 255; a constant not sign-extended; `Min` with `a` before `b`; `ThreeWay` adding; a wrapping division on every type; `Not` with 1; `Neg` with the operand before the 0; `Lt` unsigned for a signed type; `Rem` made canonical |
| The lemmas | 14 of 14 | The saturating `Add` covered; `BitAnd` on `I8` covered; the counts on `U8` covered; `SwapBytes` covered; `Abs` covered; `Rem` leaving the quotient; `Div` leaving the quotient unwrapped; `Lt` leaving `le`; `Min` leaving the larger; `ThreeWay` the other way; the wrapping `Add` unwrapped; `Not` turning one bit more; a constant boolean true at 0; a constant of any bits below 2^64 |

Seven of the ten mistakes in a description were in step A7's run too, and its proofs refused them there, since the
code does not append them; here the trial names a lemma of this step first, since the list does not compute the
operator. An eighth, a wrapping division on every type, passed in step A7, because it says a list where the
lowering refuses. It is refused now: on `I32` and `I64` that list traps for the smallest number by -1, where the
language wraps. Two of the 51 first failed for a reason that says nothing, a name that the file does not import,
and were run again without it.

### Mistakes in the code and its description alike

Step A7's notes have two mistakes that were put into the code and into `specs/Lowered.antt` at once. Its proofs
accepted both, since the code did append what the description said. With this step:

| | `ThreeWay` adds its two comparisons, where it subtracts | `Neg` is `a - 0`, where it is `0 - a` |
|---|---|---|
| `bazel build //tools/wasm:mir_to_wasm_proved`, step A7 | passes | passes |
| The same, with this step | refused, in `lemmas/Table.antt` | refused, in `lemmas/Table.antt` |

No module has a `ThreeWay`, so no test finds the first; the build now does.

## For `BACKEND.md`

What the document says at `0c237adb9` that this step makes out of date. The mark for the step would be
"(proof A8)".

| Where | What it says | What is true with this step |
|---|---|---|
| The head and section 0, the status | Steps A4 to A7, and the marks up to "(proof A7)" | Step A8 adds a meaning for the instructions of the descriptions and proves that most rows of the operators' table compute the language's operator. No file of `src/` changes, and no module. A mark for it is missing |
| Section 1, the row "The tool is in the Rust dialect, and proved only to be safe" | What the prover checks | Add: for most rows of the unary and the binary operators, the list that the lowering appends is proved to leave the value that the language gives the operator, by a meaning of the instructions that is not proved to be WebAssembly's (proof A8) |
| Section 2.5, the cost of the proved crates | "after an edit of `src/`, a minute and a half for `mir_to_wasm_proved`" | With this step's lemmas a build of it after an edit of a lemma was 63 to 78 seconds here, and its trial 6 to 15 |
| Section 3, the table of parts, `specs/` | `Lowered.antt` and `Opcodes.antt` | Also `Machine.antt`: what 70 instructions do to a stack of `i32` and `i64` values and the locals. `Computes.antt`: which WebAssembly value stands for a value of the language, and what it is for a list to push and to leave a value (proof A8) |
| The same, `lemmas/` | `Laid.antt` | Also twelve files (proof A8): `Runs`, `Words`, `Normal`, `Arithmetic`, `Compare`, `Bitwise`, `Choice`, `Bools`, `Division`, `Unary`, `Constants` and `Table`. `Table.antt` has the theorems over the tables and the functions `covered` and `covered_unary`, which say for which rows they are proved |
| Section 3, "What the prover checks" | The 29 functions with a contract | No contract is added. Add what the lemmas say, with "What it is not" of these notes: about the lists, not about a function; the machine is mine; the operands' values are a hypothesis |
| Section 7.2, operands | `operand`, `operand_of` and `constant` are proved to append what `specs/Lowered.antt` lists | Add: a constant of an integer type or a boolean is proved to push the value that stands for the language's constant, so `canonical` is the language's number of the bits (proof A8) |
| Section 7.6, operators | The lowering is proved to append the sequences where it gives a result | Add the two tables of "What is claimed" and the table "Rows that are open" |
| Section 15, R34 | A described sequence changes together with its description | Add: and a row that `covered` lists still has to compute the operator, or the build refuses (proof A8) |
| Section 16.1, "What no program has" | A wrong `ThreeWay` in the code and its description alike fails no check | The build refuses it now, and the wrong `Neg` as well (proof A8). Still true: no test finds the first |
| Section 18.1, the row "No theorem about a module" | "The description is not proved to compute the operator" | For the rows of the tables above it is (proof A8), with a machine that is not proved to be WebAssembly's. Still no theorem about a function's body, a program or a module |
| Section 18.2, "Proof" | "Open: what the lists compute, which needs a meaning of the instructions and is where a mistake in the code and its description alike would be found" | Done for most rows (proof A8). Open: the rows of "Rows that are open"; one theorem that joins step A7's contracts with these lemmas; the invariant that a local has the value of its MIR local; and what was open before |
| Section 19, the table of steps | Has no row for this step | A row "proof A8": a meaning for 70 instructions, and most rows of the unary and the binary operators proved to compute the language's operator. No file of `src/` and no module changes; this file |

## What comes next

- **The open rows.** The shifts and the rotations are the largest group and the one that programs use most. They
  need the amount's cast and mask first. `Abs` is the nearest row that sets a local, and would be the first use
  of `Stable`.
- **The two steps as one theorem.** `Emits old new (Some list)` of step A7 and `Agrees Keep (Some list) result`
  of this step give: where `binary_of` returns, the code that it appended leaves the operator's value. It is a
  short lemma, and the first statement about a function of `src/` that speaks of values.
- **Statements.** An assignment is an rvalue and a `local.set`. Its claim needs the invariant that this step
  leaves as `Keep`: each MIR local that has a WebAssembly local has there the value that stands for its own. With
  it `Pushes` holds for `Copy`, and the theorems here apply to a statement of a program.
- **Casts.** An operand and at most two instructions, and the machine has all of them.
- **The class of a type**, **when the lowering gives a result**, **nesting** and **the module in the format's
  terms**, as the notes of step A7 have them.
- **The machine against an engine.** A test that runs each of the 70 instructions in `wasmtime` on chosen values
  and compares with the machine would be evidence that the machine is WebAssembly's, where a proof has nothing to
  stand on. The machine is a function, so it can be evaluated.
