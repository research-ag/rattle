# Proof, step A11: notes

The shifts and the rotations. Step A8 proved that most rows of the binary operators compute the language's
operator, and left `Shl`, `Shr`, `RotateLeft` and `RotateRight` open: they have a description of their own,
`shift_code`, since their second operand is an amount that may have another integer type than the value. Step
A10 joined the clauses of six functions with the lemmas of step A8 and could not reach the clause `shifts` of
`binary_of`. This step proves every row of `shift_code`, and joins it with that clause in the way of step A10.

Nothing in `src/` changes, so no module changes: the 270 modules of the tests and the canisters are the same
bytes as before.

The work is on the branch of pull request 44, which is `wasm-backend` at `7464c7f2f` with step A10. It began at
`8fc36027e`. Merged in since: the fix that the review of that pull request asked for, `451192ce3`, which the
notes of step A10 have, and the change of `BACKEND.md` that followed it, `8b247e151`.

## What is claimed

The table, in `lemmas/Shifted.antt`:

```
shift-agrees :
    (Keep : Locals → Type 0) (it found : IntTy) (x y : List Instruction) (a b : ℤ)
    → sized it ≡ true
    → fits (int_ty_of it) a ≡ true
    → Pushes Keep x (stands it a)
    → Pushes Keep y (stands found b)
    → (op : BinaryOp)
    → Agrees Keep (shift_code op (Class.Int it) x (amount_code (Class.Int it) (Class.Int found) y))
        (binary_value (binary_op_of op) (int (int_ty_of it) a) (int (int_ty_of found) b))
```

In words: take one of the eight integer types of at most 64 bits, a number `a` that fits it, and an amount `b`
of any integer type `found`. If `x` pushes the value that stands for `a`, and `y` the value that stands for `b`,
then the list that `specs/Lowered.antt` has for the operator leaves the value that stands for what the language
gives the operator on `a` and `b`, where the lowering has a list and the language gives a result.

| Operator | Mode | What the list leaves, with `w` the width of the value's type |
|---|---|---|
| `Shl` | `Wrapping` | `a` times two to the power of `b` modulo `w`, wrapped at the type |
| `Shl` | `Strict` | The same for an amount from 0 to `w - 1`. For any other amount the language gives no result, and nothing is said |
| `Shr` | `Wrapping` | `a` divided by two to the power of `b` modulo `w`, rounded down. For a signed type the sign comes in at the top |
| `Shr` | `Strict` | The same for an amount from 0 to `w - 1`, and nothing for any other |
| `RotateRight` | | The number of the type whose bits are those of `a`, rotated to the right by `b` modulo `w` |
| `RotateLeft` | | The same by the negated amount modulo `w` |

That is every row of `shift_code` on a type of at most 64 bits where the lowering has a list. It refuses `Shl`
and `Shr` in the modes `Saturating` and `AnyNan`. A type of 128 bits has no value on the stack, and `sized it`
keeps it out, as in step A8. So there is no function like `covered` here, and no other hypothesis on the row.

`a` has to fit its type. Nothing is asked of `b`: the code takes its remainder by the width, whatever it is, and
so does the language, except for a strict shift.

The rows are the language's `int_binary`, in `logic/semantics/language/src/Operators.antt`. A rotation is the
language's `rotated_right` on the bits, the same function that the machine of step A8 uses for `i32.rotr` and
`i64.rotr` at the widths 32 and 64.

### For the functions

`proofs/Steps.antt` has six more theorems, 25 in all. Each takes the clause as the compiler names it, as in
step A10.

| Function | Theorem | What is asked |
|---|---|---|
| `binary_of` | `binary_of-shift-computed` | The operator takes an amount; the class of the amount in the clause is the one of an integer type `found`; the type has at most 64 bits; `m` fits; the first operand's code pushes the value that stands for `m` and the second's the value that stands for `n` |
| | `binary_of-shift-amount-class` | Nothing but the clause and the return: the class of the amount is the one of some integer type |
| | `binary_of-shift-constants-computed` | Nothing of the code: two constants. The amount's type has at most 64 bits too |
| | `binary_of-shift-copies-computed` | Two MIR locals, and `Keep` says what their WebAssembly locals have. They still have it afterwards |
| `binary` | `binary-typed-shift-computed` | As the first, and that the class in the clause is the one of the integer type |
| `binary_of` | `binary_of-shift-example` | That the class of the amount is the one of `U32`: see below |

The conclusion of each is `Computed Keep self.old self.new (binary_value …)` of step A10: the call appended a
list, the locals, the types and the scratch locals are as they were, and the list leaves the value that stands
for the language's result, where the language gives one.

`binary_of-shift-example`: every call of `binary_of` for the rotation to the left of the constant 129 in the
class of `U8` by the constant 9, where it returns and the amount's class was found to be the one of `U32`,
appends a list that from any state ends with the `i32` 3 above what was on the stack. 129 is 1000 0001 in bits.
Nine places to the left are one place in a `U8`, and the bit that leaves at the top comes back at the bottom:
0000 0011. The amount has another type than the value, it is larger than the width, and the value is a narrow
one, which is the case with the longest list.

The clause `shifts` does not say which class the amount has. It says that the class is an integer's, and
`binary_of-shift-amount-class` turns that into "the one of some integer type". So the hypothesis on the class
can always be met by some `found`; which one it is comes from `Lowering::operand`, whose class is not in a
clause that these theorems use.

## How it is proved

Four lemma files, in the order in which they build on each other.

**`lemmas/Shifts.antt`: the amount, `Shl` and `Shr`.** `amount_code` casts the amount to the WebAssembly type of
the value, with `i64.extend_i32_u`, `i32.wrap_i64` or nothing, and masks it with 7 or 15 for a value of 8 or 16
bits. `amount-pushes` says which number that pushes, and `amount-reduced` what the machine then takes as the
amount of a shift or a rotation at the value's WebAssembly type: the remainder of `b` by the width of the
value's type. The reason is one fact: the low 32 bits of the cast are the low 32 bits of `b`, and every width
divides 2 to the 32. `Shl` is then a row of step A8's wrapping arithmetic, with the multiplication by a power of
two in place of the operator (`wrapping-value`). `Shr` on a signed type shifts the canonical value, which is the
number itself; on an unsigned type the bits of the value are the number.

**`lemmas/Places.antt`: numbers.** The language writes a rotation by its places: bit `p` of the result is bit
`(p + amount) % w` of the number. `test_bit-from_places` says what a place of such a number is.
`halved`: for a number of `c` bits written twice, the low half of its rotation as a number of `2c` bits by any
amount `j` is the rotation of the number, as one of `c` bits, by `j % c`. `narrowed16` is that at 16, and
`narrowed8` is it at 16 and then at 8.

**`lemmas/Rotations.antt`.** A value of 32 or of 64 bits: the instruction is the language's rotation
(`rotr-leaves`, `rotl-leaves`). A value of 8 or 16 bits: the lowering masks it to its width, multiplies it by
`0x01010101` or `0x00010001`, rotates the `i32`, and cuts the result to the type. `spread8` and `spread16` say
that the product has the bits of the number repeated, with no carry. With `narrowed8` and `narrowed16` the low
bits of the rotated `i32` are then the number's bits rotated at its own width, for any amount of the `i32`
(`short-value`). No case is split on the amount. For a rotation to the left the instruction takes the negated
amount modulo 32, and the language takes it modulo 8 or 16; `left8` and `left16` say that these agree.

**`lemmas/Shifted.antt`: the table.** `shift-agrees`, by the operator and the mode. A strict shift has the code
of a wrapping one; `strict-agrees` says that this is right where the language gives a result, since for an
amount from 0 to `w - 1` the remainder by `w` is the amount.

`lemmas/Steps.antt` then has the join, as in step A10: `shift-int-computed` from `Emits` of `shift_code`,
`shifts-computed` from `Shifts`, which is what the clause `shifts` says, `binary-typed-shift` from `Binary`,
the two on constants and on MIR locals, and `example-rotation`.

## What it is not

- **Not about a body, a program or a module**, as in step A10: the theorems are about the clauses. Point 3 of
  "How the two are joined" in the notes of step A10 holds here word for word.
- **A strict shift by a negative amount or by the width or more.** The language gives no result there. The code
  is that of a wrapping shift and leaves a value; the theorem says nothing of it. Whether a program can reach a
  strict shift with such an amount is not part of this claim.
- **The class of the amount** is a hypothesis, as said above. For a constant amount its type has to have at most
  64 bits. The general theorem does not ask that of the amount's type. For a type of 128 bits its hypothesis on
  the amount's code speaks of one `i32`, which says nothing useful: `stands` is meant for types of at most 64
  bits. `types::scalar` gives an error for an integer type of more than 64 bits, so no such class should come
  up; that is read from `src/types.rt` and not proved, since the function has no contract.
- **The class of a type**, and whether the language's value of a `usize` is the one that the theorems speak of,
  are as open as in step A10.
- **The machine** is that of step A8, tested in step A9 and not proved to be WebAssembly's. This step uses its
  `shl`, `shr_s`, `shr_u`, `rotl` and `rotr` at both widths, `i32.wrap_i64`, `i64.extend_i32_u`, `i32.and`,
  `i32.mul` and `i32.const`.
- **The other open rows stay open:** `BitAnd`, `BitOr` and `BitXor` on `I8` and `I16`; `Abs`; the three counts
  on the four types of 8 and 16 bits; `SwapBytes` and `ReverseBits`; `Add`, `Sub` and `Mul` in `Saturating`
  mode.
- **Where the function gives an error, nothing is said.**

## What changed

| File | What |
|---|---|
| `lemmas/Shifts.antt` | New, 285 lines: the amount (`cast`, `masked`, `amount_number`, `amount-pushes`, `amount-reduced`), `shl-leaves`, `shr-leaves` |
| `lemmas/Places.antt` | New, 97 lines: `test_bit-from_places`, `halved`, `narrowed16`, `narrowed8` |
| `lemmas/Rotations.antt` | New, 451 lines: `rotr-leaves` and `rotl-leaves` for 32 and 64 bits; `short`, `spreading`, `spread`, `spread_code`, `short-value`, `short-rotr-leaves` and `short-rotl-leaves` for 8 and 16 bits |
| `lemmas/Shifted.antt` | New, 186 lines: `shift-agrees` |
| `lemmas/Steps.antt` | 469 lines, 329 before: `amount-class`, five theorems from `Emits`, `Shifts` and `Binary`, and `example-rotation` |
| `proofs/Steps.antt` | 458 lines, 337 before: the six theorems above |
| `lemmas/Table.antt` | One comment: where the shifts are |
| `specs/Lemmas.antt` | Four lines: `pub mod Shifts`, `Places`, `Rotations`, `Shifted` |
| `README.md`, `BUILD.bazel` | A sentence each; the README's sentence on step A8 no longer lists the shifts and the rotations as open |

No file of `specs/` but the list of lemma modules changes: `shift_code`, `amount_code` and `Shifts` are those of
step A7, and the machine is that of step A8.

## How it went

- **Every row went through.** I expected the narrow rotations to stay open. They did not need a case for each
  amount: `halved` is one lemma for any width `c`, with a hypothesis on remainders that `omega` proves once `c`
  is written out as 8 or 16.
- **A lemma was copied, not imported.** `doubled_bit` in `lemmas/Places.antt`, twelve lines, is the lemma of
  that name in the library's `library/core/proofs/Numbers/Integers/Moving.antt` and in the compiler's
  `compiler/backend/codegen/quick/rules/lemmas/Rotations.antt`. It is private in both, so no file can import
  it. The file says where it is from.
- **The trial did the arithmetic.** `repeat8`, that a number below 256 times `0x01010101` has its bits below 2
  to the 32, is `grind_qf` with no hint; `left8` is `omega` with four facts.
- **`Keep` is any predicate**, as in step A10: no row here sets a local.
- **The review of pull request 44 came in during this step.** Its fix is a commit of step A10 and is in the
  notes of that step.

## The checks

On 4 cores and 15 GiB, from `rattle/`. The base is the branch of pull request 44 with its fix, `451192ce3`. The
270 modules are compared with those of `wasm-backend` at `456e5d7ce`, which every step since has left as they
were.

| Check | `451192ce3` | With this step |
|---|---|---|
| `bazel run //tools/wasm:mir_to_wasm_proved.dev` | passes, 9 s | passes, 10 s |
| `bazel build //tools/wasm:mir_to_wasm_proved` after an edit | passes, 65 s | passes, 65 s |
| `bazel build //tools/wasm/...` | passes | passes, exit 0, no error |
| The sha256 of each module | 270 of 270 the same | 270 of 270 the same |
| `bazel test //tools/wasm/...` | 329 of 329 pass | 329 of 329 pass, each from the cache |
| `tools/wasm/tests/check.sh` | 397 `ok`, no `FAILED` | 397 `ok`, no `FAILED`, the same lines |
| `tools/wasm/tests/machine.sh` | 3 `ok` | 3 `ok`: Cranelift, Winch and Pulley, 10,372 vectors each |

All seven were run once more after the last edit of a lemma file, a comment, and these are the numbers of that
run. `8b247e151`, which changes `BACKEND.md` alone, was merged in after it; the seven were run again then, and
gave the same, the build of the proved tool from Bazel's cache.

**Not run:** `canisters/check.sh`, `canisters/measure.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`.
This machine has no PocketIC. The modules that they would install are the same bytes as before.

### Planted mistakes

54 changes, one at a time, each by `bazel run //tools/wasm:mir_to_wasm_proved.dev` and restored afterwards. The
trial refuses all 54. A control, the example with the amount 17 in place of 9 in both files, which is the same
rotation of a `U8`, passes the trial and the build.

| What was changed | Refused | By |
|---|---|---|
| The example: the result is 2, as if the top bit were lost; 192, as if it went to the right; 6, as if the amount were not cut to the 8 bits; the value is an `i64`; the rotation to the right also gives 3; 129 by 8 also gives 3; for the function, the amount is 8; the new code is the list alone | 8 of 8 | `lemmas/Steps.antt` 6, `proofs/Steps.antt` 2. The message names the value that is right: `3`, `192` for the rotation to the right, `129` for the amount 8 |
| A description of `specs/Lowered.antt`: the amount of a `U8` is masked with 15; the amount of an `I16` is not masked; an `i32` amount is not extended for an `i64` value; the amount is masked before it is cast | 4 of 4 | `lemmas/Shifts.antt` |
| The same: `Shl` is not cut to the type; `Shr` shifts zeros in for a signed type too; `RotateLeft` has the instruction that rotates to the right | 3 of 3 | `lemmas/Shifted.antt` |
| The same: a `U8` is repeated by `0x00010001`, twice and not four times; an `I8` is not masked before it is repeated; a narrow rotation is not cut to the type afterwards | 3 of 3 | `lemmas/Rotations.antt` and `lemmas/Shifted.antt` |
| The machine of `specs/Machine.antt`: a shift takes its amount modulo 32 at both widths; `rotl` rotates as `rotr` does; `shr_u` shifts as `shr_s` does; `shl` does not wrap | 4 of 4 | `lemmas/Engine.antt`, the vectors of step A9, each time; and `lemmas/Shifts.antt`, `lemmas/Rotations.antt` or both |
| The statement of a lemma: `Shl` leaves the product unwrapped; `Shr` takes the amount modulo 64 whatever the type; `Shr` rounds toward zero; the amount is cut modulo 32 for every type; a narrow `RotateLeft` rotates by the amount and not by the negated one; `RotateRight` of 32 or 64 bits rotates by the negated amount; the negated amount modulo 32 is the negated amount modulo 8 | 7 of 7 | `lemmas/Shifts.antt` 4, `lemmas/Rotations.antt` 3 |
| The same, on numbers: a number of 8 bits is across the 32 bits when it is written twice; the low half of a rotated doubled number is the number, not rotated; a place of a number that is written by its places is set above the count too | 3 of 3 | `lemmas/Places.antt` |
| The table: the number and the amount the other way in the language's operator; a strict shift has a result for an amount at the width too | 2 of 2 | `lemmas/Shifted.antt` |
| The join: the number and the amount the other way in the result of `binary_of`; the amount's code is the first operand's; the amount stands at the type of the number; the theorem is for an operator that takes no amount; for `binary`, the class of the amount is said to be the class of the number; the lemma on `Shifts` does not ask for the class of the amount; a pointer's class is an integer type's too | 7 of 7 | `proofs/Steps.antt` 5, `lemmas/Steps.antt` 2 |
| The clause `shifts` of `binary_of` in `src/lower.rt`: with the operands the other way; with one more hypothesis, `out ≡ scalar` | 2 of 2 | `proofs/Steps.antt`, `proofs/Lib.antt` and `src/lower.rt` |
| A hypothesis taken out of a theorem, 11 of them over 4 theorems | 11 of 11 | `proofs/Steps.antt` |

Three rows need a word.

The machine. A changed meaning of an instruction is refused twice: by the vectors of step A9, which say what
wasmtime gave for the instruction, and by a lemma of this step, which says that the lowering's list computes
the language's operator with it. The two are independent of each other.

The clause. Both changes are refused in the theorems of this step, at four and five places. They are refused
elsewhere too. `binary` calls `binary_of`, and its own clause needs `Shifts` as it is, so its goal in
`src/lower.rt` stays open; the written answer for the clause in `proofs/Lib.antt` no longer proves it; and with
the operands the other way `binary_of` does not meet the clause. Those two files are not changed by this step,
and the trial refused both changes before it: "After the pull request was opened" below has the run. That
differs from the clause of `unary_of` in step A10, which nothing had held. With this step the clause `shifts` is
used by theorems; the notes of step A10 say that it is used by none.

The last row shows less than its number, as in step A10. Each of the 11 is refused because the proof names the
hypothesis that was taken out. That shows that the proof uses it, and not that the statement is false without
it.

### After the pull request was opened

The planning session opened pull request 47 for this step and put one commit on the branch, `1067ae1cb`, which
changes `BACKEND.md` alone. Two runs since, both on this machine:

- **The seven checks on `1067ae1cb`** give what the table above has. The build of the proved tool came from
  Bazel's cache, since none of its inputs changed.
- **The two changes of the clause `shifts` on the tree before this step, `8b247e151`.** The trial passes on that
  tree as it is. With the operands the other way it gives three errors: the written answer in `proofs/Lib.antt`,
  and a goal each of `binary` and of `binary_of` in `src/lower.rt`. With one more hypothesis it gives two: the
  written answer, and the goal of `binary`. So both were refused before this step, which the text above had
  only inferred. `src/lower.rt` was restored after each.

## For `BACKEND.md`

What the document says at `8b247e151` that this step makes out of date. The mark for the step would be
"(proof A11)".

| Where | What it says | What is true now |
|---|---|---|
| Section 3, the table of parts, `lemmas/` | Twelve files on what the lists compute (proof A8), `Engine.antt`, `Steps.antt` | Also four files of proof A11: `Shifts.antt` (the amount of a shift, `Shl` and `Shr`), `Places.antt` (a number written by its places, and the rotation of a number that repeats a shorter one), `Rotations.antt` (the two rotations, on 32 and 64 bits and on 8 and 16) and `Shifted.antt` (the table `shift-agrees` over `shift_code`, which covers every row). `Steps.antt` also goes from `Shifts` to `Computed` |
| The same, `proofs/` | `Steps.antt` (proof A10) with its count of theorems | 25 theorems: the nineteen of proof A10 with its fix, and six of proof A11 about `binary_of` and `binary` on a shift or a rotation |
| Section 3, "What the prover checks", the bullet of proof A8 | "For most rows of the unary and the binary operators" | The shifts and the rotations are among the rows now (proof A11): every row of `shift_code`, with an amount of any integer type |
| The same, the bullet of proof A10 | "The shifts and the rotations are outside, since the theorems ask for an operator that takes no amount" | Out of date. Six theorems are for an operator that takes an amount, from the clause `shifts` (proof A11). The hypothesis that is new there: the class of the amount, which the clause has and does not name. `binary_of-shift-example` is the second example with a closed result: the rotation to the left of 129 in a `U8` by 9 ends with the `i32` 3 |
| Section 7.6, the rows `Shl`, `Shr` and `RotateLeft`, `RotateRight` | What the lowering emits | Still right. Both can take the mark (proof A11) |
| Section 7.6, "What is proved to compute its operator", the table of binary operators | Has no row for the four operators | Four rows, as in "What is claimed" above: `Shl` and `Shr` in `Wrapping` and in `Strict` mode on all eight types, `RotateLeft` and `RotateRight` on all eight. The amount may have another integer type, and nothing is asked of it |
| Section 7.6, "Open, with no theorem" | "`Shl`, `Shr`, `RotateLeft` and `RotateRight`", and "The shifts and the rotations have a description of their own, `shift_code`, which no theorem is about" | Take the four out of the list. `shift_code` has `shift-agrees` of `lemmas/Shifted.antt`, with no function like `covered`: every row on a type of at most 64 bits where the lowering has a list is proved (proof A11) |
| Section 15, R34 | A clause of the six functions that is changed has to keep giving the theorems their hypothesis (proof A10) | Add: the clause `shifts` of `binary_of` is among the clauses that the theorems use (proof A11). With the operands the other way, or with one more hypothesis, the theorems of `proofs/Steps.antt` are refused; so is a goal of `binary`, which was so before |
| Section 18.2, "Proof", the list after "Open:" | "the rows of 7.6 that have no theorem, the shifts and the rotations first" | The shifts and the rotations are done (proof A11). The other rows are still open. `NOTES-proof-step-a11.md` says what comes next |
| Section 19, the table of steps | Has no row for this step | A row "proof A11": the shifts and the rotations compute the language's operator, for every row of `shift_code` and with an amount of another type, and the clause `shifts` of `binary_of` gives the value. No file of `src/` and no module changes; this file |

Section 2.5, the cost of the proved crates, needs no change: a build of `mir_to_wasm_proved` after an edit of a
lemma took 63 to 85 seconds and a trial 7 to 20, about what it says.

## What comes next

- **The other open rows.** `SwapBytes` and `ReverseBits` are written by places in the language, as the rotations
  are, so `test_bit-from_places` of this step is the first lemma that they need. The three counts on narrow
  types, `Abs`, the bit operators on `I8` and `I16` and the saturating arithmetic each need facts of their own.
- **The invariant on the locals**, **a clause in values on a caller**, **the class of a type**, **casts** and
  **a second meaning of WebAssembly**, as the notes of step A10 have them. A cast is close to what `amount_code`
  does to an amount: `cast-runs` and `cast-bits` of `lemmas/Shifts.antt` are about the same two instructions.
