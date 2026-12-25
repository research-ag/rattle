# Proof, step A10: notes

The two steps as one theorem. Step A7 proved that six functions of the lowering append the instructions that
`specs/Lowered.antt` lists. Step A8 proved that most of those lists compute the language's operator. The notes of
both say that no theorem states the two together. This step states them together, for each of the six functions:
from the function's own clause, where the function returns, the code that it appended leaves the value that
stands for the language's result.

The theorems are about a function's clause, not about its body. They are lemmas next to the code, and no new
clause is in `src/lower.rt`; "How the two are joined" below says what the prover checks and what is read.

Nothing in `src/` changes, so no module changes: the 270 modules of the tests and the canisters are the same
bytes as before.

The work is on `wasm-backend` at `7464c7f2f`, which has step A9 (`NOTES-proof-step-a9.md`).

## What is claimed

Two words are new in `specs/Computes.antt`. `old` and `new` are the `Lowering` before and after a call, as in the
clauses.

```
Computed Keep old new result = (list : List Instruction) × Appends old new list × Agrees Keep (Some list) result
Supplied Keep old new result = (list : List Instruction) × Appends old new list × Supplies Keep list result
```

`Appends`, of step A7: the new code is the old code and `list`, and the locals, the types and the scratch locals
are as they were. `Agrees` and `Supplies`, of step A8: where the language gives a result, the list leaves, or
pushes, the WebAssembly value that stands for it, from any state whose locals are as `Keep` asks, and the locals
afterwards are as `Keep` asks. `computed-runs` in `lemmas/Steps.antt` says the same without the words.

The main theorem, in `proofs/Steps.antt`:

```
binary_of-int-computed {𝓁} :
    (Keep : Locals → Type 0) (trivial : Trivial {𝓁}) (call : ThisCall) (self : MutValue Lowering)
    (op : BinaryOp) (it : IntTy) (a b : Operand) (result : Result Class String) (out : Class) (m n : ℤ)
    → binary_of-ensures trivial call self op (Class.Int it) a b result
    → result ≡ Ok out
    → takes_amount op ≡ false
    → sized it ≡ true
    → covered op it ≡ true
    → fits (int_ty_of it) m ≡ true
    → fits (int_ty_of it) n ≡ true
    → Pushes Keep (operand_code self.old.locals a (Class.Int it)) (stands it m)
    → Pushes Keep (operand_code self.old.locals b (Class.Int it)) (stands it n)
    → Computed Keep self.old self.new
        (binary_value (binary_op_of op) (int (int_ty_of it) m) (int (int_ty_of it) n))
```

In words: take any call of `Lowering::binary_of` on the class of an integer type of at most 64 bits, with an
operator that is no shift and no rotation and whose row `covered` lists. If the call returned, and the operands'
code pushes the values that stand for two numbers `m` and `n` of the type, then the call appended a list, and
that list leaves the value that stands for what the language's `binary_value` gives for the operator on `m` and
`n`, where it gives one.

`binary_of-ensures` is the compiler's name `lower-impl-Lowering-c-t-a-binary_of-ensures-as-written`: the three
`ensures` clauses of `binary_of`, as they are written in `src/lower.rt`, for one call. `trivial` and `call` are
what every clause takes, and `self.old` and `self.new` are the `Lowering` before and after. `covered` is the
function of `lemmas/Table.antt`; the notes of step A8 have its rows.

Nineteen theorems of this form are in `proofs/Steps.antt`, one or more for each of the six functions:

| Function | Theorems | What is asked of the operands |
|---|---|---|
| `operand` | `operand-constant-supplied`, `operand-bool-supplied`, `operand-copy-supplied` | A constant: that its type is the integer type, or `Bool`, in the language. A MIR local: that it has a WebAssembly local, and that `Keep` says which value that local has |
| `operand_of` | The same three, `operand_of-…` | The same |
| `unary_of` | `unary_of-int-computed`, `unary_of-bool-computed` | That the operand's code pushes the value that stands for the number, or the boolean |
| | `unary_of-constant-computed` | Nothing of the code: the operand is a constant whose bits are bits of the type |
| | `unary_of-copy-computed` | The operand is a MIR local, and `Keep` says that its WebAssembly local has the value that stands for the number |
| `unary` | `unary-typed-int-computed`, `unary-typed-bool-computed` | As for `unary_of`. The class is the one that the call returned |
| `binary_of` | `binary_of-int-computed`, `binary_of-bool-computed` | As above, for two operands |
| | `binary_of-constants-computed` | Nothing of the code: two constants |
| | `binary_of-copies-computed` | Two MIR locals, and `Keep` says what their WebAssembly locals have. They still have it afterwards |
| `binary` | `binary-typed-int-computed`, `binary-typed-bool-computed` | As for `binary_of`, and that the class in the clause is the one of an integer type, or the one of `Bool` |
| `binary_of` | `binary_of-example` | Nothing: see below |

The result of an operand is the language's `constant_value` of the constant's type and bits, or the value that
`Keep` gives the local. The result of an operator is the language's `unary_value` or `binary_value`, with the
compiler's own `unary_op_of` and `binary_op_of` from the MIR operator to the language's.

The example has no hypothesis but the clause and the return:

```
binary_of-example {𝓁} :
    (trivial : Trivial {𝓁}) (call : ThisCall) (self : MutValue Lowering) (ty_a ty_b : Ty)
    (result : Result Class String) (out : Class)
    → binary_of-ensures trivial call self (BinaryOp.Add Mode.Wrapping) (Class.Int IntTy.U8)
        (Operand.Constant ty_a 200) (Operand.Constant ty_b 100) result
    → result ≡ Ok out
    → (st : State)
    → (list : List Instruction) × (locals : Locals) × (self.new.code ≡ self.old.code ++ list)
      × (run list st ≡ Some (record { stack = w32 (pos 44) ∷ st.stack; locals = locals }))
```

Every call of `binary_of` for the wrapping sum of the constants 200 and 100 in the class of `U8`: where it
returns, the new code is the old code and a list, and from any state the list ends with the `i32` 44 above what
was on the stack. It is there to show that the hypotheses of the general theorems can be met, and that the
statement has a number in it that the prover computes.

`lemmas/Steps.antt` has the same theorems one level below, about any two `Lowering` values with `Emits` or
`Appends` between them, and the two lemmas that make a `Pushes` for an operand: `constant-operand-pushes` and
`copy-operand-pushes`. A combination that has no theorem of its own, such as a local and a constant, follows from
`binary_of-int-computed` and those two.

## How the two are joined

Three facts, of which the prover checks two and states the third in another form.

1. **The function meets its clause.** The build proves each function's body against its contract, which has
   the `ensures` clauses of `src/lower.rt` (step A7). That is a statement of the compiler's program logic: it is
   about the function's body and every state it runs from.
2. **The clause gives the value.** This step. For any call, whatever `self`, the arguments and the result are:
   if the clause holds of them, and the hypotheses on the operands, then `Computed`. The clause is taken by the
   name that the compiler gives it, so it is the text of `src/lower.rt` and no copy. A clause that is changed
   there changes the hypothesis of these theorems, and their proofs with it: see "Planted mistakes".
3. **So where the function returns, its code leaves the value.** This follows from 1 and 2, and it is not a
   proposition that the prover has: "the function was called and returned" exists only inside the program
   logic. In the proof of a caller the callee's clause is a fact in reach, `known.binary_of.ensures`, and a
   theorem of this step applies to it. No caller's proof does that yet.

A clause in `src/lower.rt` that concludes `Computed` would make 3 a statement of the logic. I did not add one. Its
proof would be the theorem of this step applied to the clause above it, it would change `src/lower.rt`, and no
caller needs it before statements have a meaning.

## What it is not

- **Not about a body, a program or a module.** As above: the theorems are about the clauses.
- **The hypotheses on the operands are not shown to hold in a program**, except for constants. That a MIR
  local's WebAssembly local has the value that stands for the MIR local's value is `Keep`, and nothing proves
  a `Keep` for a function's code yet. It is the invariant that statements need.
- **Shifts and rotations are outside.** The first clause of `binary_of` is for an operator with
  `takes_amount op ≡ false`; the others have the clause `shifts`, whose description `shift_code` has no theorem
  of step A8. The theorems here ask for `takes_amount op ≡ false`.
- **The rows that step A8 left open are open**: the saturating arithmetic, the bit operators on `I8` and `I16`,
  the counts on types below 32 bits, `Abs`, `SwapBytes`, `ReverseBits`. `covered` and `covered_unary` are
  hypotheses.
- **Where the language gives no result, nothing is said**: a strict sum that overflows, a division by 0.
  `Computed Keep old new None` says only that a list was appended.
- **Where the function gives an error, nothing is said**, as in step A7.
- **The class of a type.** `unary` and `binary` take a MIR type. Their theorems are for the class that the call
  returned or that the clause names, and that a type gets that class is not proved: `types::class` goes through
  the compiler's table of types and has no contract. The theorems on a constant of `operand` ask that the
  constant's type is the integer type in the language, which is the same gap from the other side. `Usize` and
  `Isize` get the class of `U64` and `I64`. Whether the language's value of a `usize` is the value
  `int (int_ty_of it) m` that the theorems speak of, I did not look at.
- **The machine** is that of step A8, tested in step A9 and not proved to be WebAssembly's.
- **Types of 128 bits**, **memory**, **floats**, **casts**, **calls** and **control flow**: none, as before.
- **`wasm-opt`** runs after the tool. Nothing here is about its result.

## What changed in the code

No file of `src/`, of the encoder, of `specs/Machine.antt` or of `specs/Lowered.antt`.

| File | What |
|---|---|
| `specs/Computes.antt` | `Computed` and `Supplied`, 14 lines, and two imports |
| `lemmas/Steps.antt` | New, 329 lines: `emitted-computed`, `computed-runs`, the two lemmas on what an operand's code pushes, thirteen theorems about a step that `Emits` or `Appends` describes, and `example-wrapping-sum` |
| `proofs/Steps.antt` | New, 337 lines: the nineteen theorems about the six functions, each from the function's clause |
| `specs/Lemmas.antt`, `proofs/Lib.antt` | A line each: `pub mod Steps` |
| `README.md`, `BUILD.bazel` | A sentence each |

`proofs/` had answers to the compiler's goals only. `proofs/Steps.antt` is the first file there with theorems of
its own. It is in `proofs/` and not in `lemmas/` because the lemma files are part of the spec, and the spec
cannot name the crate's clauses.

## How it went

- **The clause by its own name.** My first design took `Emits old new (…)` as the hypothesis, written out
  again in the lemma. Then a clause that changes in `src/lower.rt` would leave the lemma as it was. The compiler
  gives each clause a name, `…-ensures-as-written`, which a file of `proofs/` can import, and with it the
  hypothesis is the clause. For a function with named clauses it is a record, and the unnamed clause is its
  field `value`.
- **No word of its own for "the list yields".** A first `Yields` said for a list what `Agrees` says for a
  list that may be missing. `Agrees Keep (Some list) result` is the same and needs no lemma between the two.
- **`Keep` is any predicate.** No covered row of step A8 sets a local, so the theorems hold for every `Keep`,
  and `Computed` gives `Keep` of the locals afterwards. That is why two MIR locals still have their values
  after the operator, with no hypothesis on the scratch locals.
- **Proofs are one line each.** Every theorem of `proofs/Steps.antt` is a theorem of `lemmas/Steps.antt`
  applied to the clause, and those are a theorem of step A8 applied through `emitted-computed`. The one case
  with content is a description that is `None`: `Emits old new None` is `true ≡ false`, so a call that returned
  has a list.

## The checks

On 4 cores and 15 GiB, from `rattle/`. The base is `wasm-backend` at `7464c7f2f`. Its tree is that of the head
of pull request 43, which I built before it was merged. The 270 modules are compared with those of
`wasm-backend` at `456e5d7ce`, which every step since has left as they were.

| Check | `7464c7f2f` | With this step |
|---|---|---|
| `bazel run //tools/wasm:mir_to_wasm_proved.dev` | | passes its trial, 7 to 17 s |
| `bazel build //tools/wasm:mir_to_wasm_proved` after an edit | | passes, 52 to 64 s |
| `bazel build //tools/wasm/...` | passes | passes, 19 to 56 s |
| The sha256 of each module | 270 of 270 the same | 270 of 270 the same |
| `bazel test //tools/wasm/...` | 329 of 329 pass | 329 of 329 pass, each from the cache: no input of a test changed |
| `tools/wasm/tests/check.sh` | 397 `ok`, no `FAILED` | 397 `ok`, no `FAILED`, the same lines |
| `tools/wasm/tests/machine.sh` | 3 `ok` | 3 `ok`, no `FAILED`: 10,372 vectors each |

**Not run:** `canisters/check.sh`, `canisters/measure.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`.
This machine has no PocketIC. The modules that they would install are the same bytes as before.

### Planted mistakes

43 changes, one at a time, each by `bazel run //tools/wasm:mir_to_wasm_proved.dev` and restored afterwards. The
trial refuses all 43. A control, the example with `U16` and 300 in both files, passes the trial and the build.

| What was changed | Refused | By |
|---|---|---|
| The examples: the sum is 45; it is 300, as if a `U8` did not wrap; the strict sum gives 44, where the language has no result; the value is an `i64`; the constants are 200 and 101; the operator is the wrapping difference; the new code is the list alone | 7 of 7 | `lemmas/Steps.antt` 4, `proofs/Steps.antt` 3 |
| A conclusion: the operands the other way in the result; the call's operands the other way; one local said to hold both values; a unary operator's result is the number itself; the operator on the other boolean; the constant of one more | 6 of 6 | `proofs/Steps.antt` |
| The words: `Computed` with the new code as the list alone; with the list twice; `Supplied` with the empty list appended | 3 of 3 | `lemmas/Steps.antt` |
| A description of `specs/Lowered.antt`: an operator on integers takes its operands the other way; a local is read from the next WebAssembly local; a constant operand has no code | 3 of 3 | `lemmas/Table.antt` of step A8 the first, `lemmas/Steps.antt` the others |
| A clause of `src/lower.rt`, changed to say less or something else: `unary_of`'s only where the class comes back; `binary_of`'s says only that the code grew; `binary_of`'s with the operands' descriptions the other way; `operand_of`'s says only that the code grew | 4 of 4 | `proofs/Steps.antt` each time; for the first one nothing else |
| A hypothesis taken out of a theorem, 20 of them over 11 theorems | 20 of 20 | `proofs/Steps.antt` |

Two rows need a word.

The first changed clause, `unary_of`'s with one more hypothesis, is a clause that the function still meets. The
trial reports four errors for it, all in `proofs/Steps.antt`. With the same clause and without that file, the
trial and the build both pass: before this step nothing refused it. That is what taking the clause by its name
buys. A clause of one of the six functions can no longer be made to say less without a refusal, as far as the
theorems use it: the clauses `class` and `on_stack` and the clause `shifts` are used by none.

The last row shows less than its number. Each of the 20 is refused because the proof names the hypothesis that
was taken out. That shows that the proof uses it, and not that the statement is false without it.

## After the review

The review of the pull request found one thing, and it was right. These notes and `BACKEND.md` said that the
result holds for `unary` and `binary` "with the class that the call had". `unary`, `unary_of` and `binary_of`
each had a theorem for an integer type and one for `Bool`; `binary` had `binary-typed-int-computed` alone.

The missing theorem is added, with nothing else changed: `binary-typed-bool-computed` in `proofs/Steps.antt`,
from the clause of `binary` as the compiler names it, and the lemma `binary-typed-bool` that it applies in
`lemmas/Steps.antt`. It asks what `binary-typed-int-computed` asks, for `Bool`: that the class in the clause
is the one of `Bool`, that the operator is no shift and no rotation, and that the operands' code pushes the two
booleans. That makes nineteen theorems, and the counts above are the new ones.

The checks of "The checks" were run again on the tree with the theorem, with the same results: the trial (9 s)
and the build of `mir_to_wasm_proved` (65 s) pass, `bazel build //tools/wasm/...` passes, 270 of 270 modules
are the same bytes, 329 of 329 tests pass (each from the cache), `tests/check.sh` has 397 `ok` and the same
lines, and `tests/machine.sh` has 3 `ok`. The four scripts under "Not run" were not run this time either.

Five more mistakes were planted on the new theorem, by the trial, each restored afterwards, and all five are
refused: the two booleans the other way in the result; the class in the clause said to be the one of `U8`; the
theorem stated for a shift or a rotation; one operand's code said to push both booleans (each refused in
`proofs/Steps.antt`); and the lemma without the hypothesis on the class (refused in `lemmas/Steps.antt`). The
43 above were not run again.

## For `BACKEND.md`

What the document says at `7464c7f2f` that this step makes out of date. The mark for the step would be
"(proof A10)".

| Where | What it says | What is true with this step |
|---|---|---|
| The head and section 0, the status | Steps up to A9, and the marks up to "(proof A9)" | Step A10 states the contracts of proof A7 and the lemmas of proof A8 together, for the six functions. No file of `src/` changes, and no module. A mark for it is missing |
| Section 1, the row "The tool is in the Rust dialect, and proved only to be safe" | "No contract of a function says what its instructions compute" | Still no contract. But from the clause of each of the six functions it is proved that, where the function returns, the code that it appended leaves the value that stands for the language's result, for the rows of proof A8 and under its hypotheses on the operands (proof A10) |
| Section 3, the table of parts, `specs/` | `Computes.antt`: which WebAssembly value stands for a value of the language, and the words of proof A8 | Also `Computed` and `Supplied` (proof A10): a call appended a list, and the list leaves, or pushes, the value that stands for a result |
| The same, `lemmas/` | `Laid.antt`, twelve files of proof A8 and `Engine.antt` | Also `Steps.antt` (proof A10): from `Emits` or `Appends` between two `Lowering` values to `Computed` or `Supplied`, and what the code of a constant and of a MIR local pushes |
| The same, `proofs/` | `Lib.antt` and `Invariants.antt` | Also `Steps.antt` (proof A10): nineteen theorems about `operand`, `operand_of`, `unary`, `unary_of`, `binary` and `binary_of`, each from the function's clause as the compiler names it. It is the first file of `proofs/` that has theorems and not answers to goals |
| Section 3, "What the prover checks", the bullet of proof A8 | "The lemmas are about the lists, not about a function of `src/`: no theorem states them together with the contracts of proof A7." | Out of date. `proofs/Steps.antt` states them together (proof A10). Still true: the theorems are about a function's clause and not its body, and "the function returns with its clause" is a statement of the program logic that the prover does not put next to them |
| Section 7.2, operands | `operand`, `operand_of` and `constant` are proved to append what the description lists (proof A7), and a constant and a `local.get` to push their value (proof A8) | Add: so a call of `operand` or `operand_of` that returns on a constant supplied the language's constant, and on a MIR local the value that its WebAssembly local has (proof A10) |
| Section 7.6, "What is proved to compute its operator (proof A8)" | The claim is about the list of a row | Add: and about the call. Where `unary_of` or `binary_of` returns on such a row, the code that it appended is the old code and a list that leaves that value; the same for `unary` and `binary` with the class that the call had, an integer type's or `Bool`'s. With two constants as operands nothing else is asked, and with two MIR locals only what their WebAssembly locals have (proof A10) |
| Section 15, R34 | A row of the two tables still has to compute its operator, or the build refuses (proof A8) | Add: and a clause of one of the six functions that is changed has to keep giving the theorems of `proofs/Steps.antt` their hypothesis, or the build refuses (proof A10). The unnamed clause of each can no longer be made to say less without a refusal; before, the build accepted `unary_of`'s with one more hypothesis |
| Section 18.1, the row "No theorem about a module" | "There is no theorem about a function's body, a program or a module" | Still true. Add before it: for the six functions, the clause is proved to give the value of the language's operator where the function returns (proof A10) |
| Section 18.2, "Proof", the list after "Open:" | "one theorem that joins the contracts of proof A7 with these lemmas" | Done (proof A10). Take it out of the list. What it leaves open is in the list already: the invariant on the locals, the class of a type, the shifts and the rotations, the callers. `NOTES-proof-step-a10.md` says what comes next |
| Section 19, the table of steps | Has no row for this step | A row "proof A10": the contracts of proof A7 and the lemmas of proof A8 as one theorem for each of six functions, from the function's own clause. No file of `src/` and no module changes; this file |

Section 2.5, the cost of the proved crates, needs no change: a build after an edit of a lemma took 52 to 64
seconds and a trial 7 to 17, about what it says.

## What comes next

- **The shifts and the rotations.** They are the largest group of open rows, and the one clause of `binary_of`
  that this step does not reach.
- **The invariant on the locals.** A `Keep` that says "each MIR local's WebAssembly local has the value that
  stands for the MIR local's value" is the hypothesis of every theorem here on a MIR local. With an assignment
  to a local proved to keep it, a statement `local = a op b` would have a theorem with no hypothesis on the
  operands. That needs a meaning for `local.set` after an operator, which the machine has, and a clause on the
  function that lowers an assignment.
- **A clause in values on a caller.** The first caller whose proof applies a theorem of this step to
  `known.binary_of.ensures` makes point 3 of "How the two are joined" a statement of the logic.
- **The class of a type**, **casts**, **when the lowering gives a result**, **nesting** and **the module in the
  format's terms**, as the notes of step A8 have them.
- **A second meaning of WebAssembly.** The planning session reports that another public fork of Rattle has a
  model of a profile of WebAssembly in AnTT, an interpreter in Rattle whose contracts relate it to that model,
  and a runner for the specification's test suite. By its report the model has fewer of the 70 instructions than
  `specs/Machine.antt`: no signed division or remainder, no `shr_s`, no rotation and no `popcnt`. It has memory,
  control flow and a trap apart from code that is not valid, which the machine here does not. For the
  instructions that both have, a lemma that the two agree would be a second opinion on the machine, by other
  authors. I have not read that repository: fetching it is a download, which needs the user's word. The planning
  session has its name.
