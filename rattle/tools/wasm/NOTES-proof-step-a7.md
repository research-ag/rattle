# Proof, step A7: notes

The first contracts on what the tool writes. The lowering's functions for an operand, a unary operator and a binary
operator are proved to append the instructions that a description in the spec lists for them, and to leave the
locals, the classes of the locals and the scratch locals as they were. The descriptions are lists of the encoder's
`Instruction`, in a new `specs/Lowered.antt`. The claim is about which instructions are written, not about what
they compute.

The bodies of functions change in five places, so that the prover can follow them. No module changes: the 240
modules of the tests and the canisters are the same bytes as before.

The work is on top of step A6 (`NOTES-proof-step-a6.md`), `wasm-backend-proof-a6` at `2e6533245`, which has no pull
request yet, like steps A4 and A5 below it.

## What is claimed

**The frame.** A function of the lowering works on a `Lowering`, which has the code of the function that is being
written. Three words say what a step did to it:

```antt
Appends old new list =
    (new.code ≡ old.code ++ list) × (new.locals ≡ old.locals) × (new.types ≡ old.types)
      × (scratch_of new ≡ scratch_of old)
Keeps old new = the same with new.code ≡ old.code
Emits old new None = true ≡ false
Emits old new (Some list) = Appends old new list
```

`code` is the list of `Instruction` of step A4. `locals` has the WebAssembly local of each MIR local, and `types`
the class of each. `scratch_of` is a record of the four locals that a sequence may use for itself: `t32` and `t64`,
one of each WebAssembly type, and `x1` and `x2`, the two of a product's high half. A function gets those two when a
sequence first asks for them, after all the locals that it has by then; `scratch_of` has them as the next two until
then, so a step that makes them leaves `scratch_of` as it was.

`Emits` is for a step that the lowering may refuse. Its description is an `Option`: `None` where the lowering
gives no result. The clause is "if there is a result, the code has the description's list more at its end", so with
`None` there is no result.

**Operands.** `Lowering::operand`:

```rattle
ensures {
    (scalar : _) → result ≡ Ok scalar
    → specs.Appends self.old self.new (specs.operand_code self.old.locals operand scalar)
}
ensures on_stack { (scalar : _) → result ≡ Ok scalar → specs.is_memory scalar ≡ false }
```

| Operand | `operand_code` |
|---|---|
| `Copy(local)` | `local.get` of the local's WebAssembly local, or nothing if it has none |
| `Constant(ty, bits)`, a `Bool` | `i32.const` of the bits |
| the same, an integer | `i64.const` of `canonical it bits` for `U64` and `I64`, else `i32.const` of it. `canonical` is the code's own calculation: the lowest bits at the type's width, and for a signed type with its top bit set every bit above them |
| the same, a pointer | `i64.const` of the bits |
| the same, `Unit` | Nothing |

`operand_of`, which also takes the class that the operand has to have, says the same without the `(scalar : _)`.
`constant`, `number`, `normalize` and `local` have their own clauses, and `Lowering::class` says `Keeps`.

**Unary operators.** `Lowering::unary_of` takes the class of the operand where `unary` takes its type:

```rattle
ensures {
    (out : _) → result ≡ Ok out
    → specs.Emits self.old self.new
        (specs.unary_code op scalar (specs.scratch_of self.old) (specs.operand_code self.old.locals a scalar))
}
ensures class { (out : _) → result ≡ Ok out → out ≡ scalar }
```

`x` is what pushes the operand, `w` is `i32` or `i64` by the class, and `t` is the scratch local of that type.

| Operator | On | `unary_code` |
|---|---|---|
| `Not` | `Bool` | `x`, `i32.eqz` |
| `Not` | an integer | `x`, `w.const -1`, `w.xor`, normalize |
| `Neg` | an integer | `w.const 0`, `x`, `w.sub`, normalize |
| `Abs(Wrapping)` | a signed integer | `x`, `x`, `w.const 63` or `31`, `w.shr_s`, `local.tee t`, `w.xor`, `local.get t`, `w.sub`, normalize |
| `LeadingZeros` | an integer | `x`; for 8 and 16 bits `i32.const 255` or `65535`, `i32.and`; `w.clz`; for 8 and 16 bits `i32.const 24` or `16`, `i32.sub` |
| `TrailingZeros` | an integer | `x`; for 8 and 16 bits `i32.const 256` or `65536`, `i32.or`; `w.ctz` |
| `CountOnes` | an integer | `x`; for 8 and 16 bits the mask as for `LeadingZeros`; `w.popcnt` |
| `SwapBytes` | 8 bits | `x` |
| | 16 bits | `x`, `i32.const 8`, `i32.shl`, `x`, `i32.const 65535`, `i32.and`, `i32.const 8`, `i32.shr_u`, `i32.or`, normalize |
| | 32 bits | `swap32_code x`: `x`, `i32.const 8`, `i32.rotl`, `i32.const 0x00ff00ff`, `i32.and`, `x`, `i32.const 8`, `i32.rotr`, `i32.const 0xff00ff00`, `i32.and`, `i32.or` |
| | 64 bits | `swap64_code t64 x`: 23 instructions and `x` twice |
| `ReverseBits` | an integer | Three rounds, each of 10 instructions and its source twice, which ends with `local.set t`. The first takes `x` and the others `local.get t`. Then `swap32_code` or `swap64_code` of `local.get t`, and for 8 and 16 bits `i32.const 24` or `16`, `i32.shr_u`, normalize |

Normalize is `i32.const 255`, `i32.and` for `U8`, the same with 65535 for `U16`, `i32.extend8_s` for `I8`,
`i32.extend16_s` for `I16`, and nothing for the others. Every other operator and class is `None`: `IsNan`,
`Canonical`, `Sqrt`, `ToWhole`, `Abs` in another mode or on an unsigned type, and all of them on `Unit`, `Never`, a
pointer and an aggregate.

**Binary operators.** `Lowering::binary_of`, in the same way, has three clauses:

```rattle
ensures {
    (out : _) → result ≡ Ok out → specs.takes_amount op ≡ false
    → specs.Emits self.old self.new
        (specs.binary_code op scalar (specs.scratch_of self.old)
          (specs.operand_code self.old.locals a scalar) (specs.operand_code self.old.locals b scalar))
}
ensures shifts {
    (out : _) → result ≡ Ok out → specs.takes_amount op ≡ true → specs.Shifts self.old self.new op scalar a b
}
ensures class { (out : _) → result ≡ Ok out → out ≡ specs.binary_class op scalar }
```

`binary_code` is the table of section 7.6 of `BACKEND.md`, as lists: `x`, `y`, one instruction and where the table
says so normalize, for `Add`, `Sub`, `Mul`, `Div`, `Rem`, `BitAnd`, `BitOr`, `BitXor` and the six comparisons;
`y`, `x`, `y`, `x`, a comparison and `select` for `Min` and `Max`; `x`, `y`, greater, `x`, `y`, less, `i32.sub` for
`ThreeWay`; and the saturating sequences below. `binary_class` is `Bool` for the six comparisons, `I8` for
`ThreeWay`, and the operands' class for the others.

**Shifts and rotations** take an amount whose class may differ from the first operand's, and `operand` finds it. So
the clause says that there is such a class:

```antt
Shifts old new op scalar a b =
    (found : Class) × (is_int found ≡ true)
      × Emits old new
          (shift_code op scalar (operand_code old.locals a scalar)
            (amount_code scalar found (operand_code old.locals b found)))
```

`amount_code` is what pushes the amount, then `i64.extend_i32_u` or `i32.wrap_i64` if its WebAssembly type is not
the value's, then `i32.const 7` or `15` and `i32.and` for a value of 8 or 16 bits. `shift_code` is the value, the
amount and `w.shl` with normalize, or `w.shr_s` or `w.shr_u`, or `w.rotl` or `w.rotr`; for a rotation of 8 or 16
bits the value is followed by its mask, `i32.and`, `i32.const 0x01010101` or `0x00010001` and `i32.mul`, and
normalize comes last.

**Saturating arithmetic.** `Lowering::saturating` says `Emits` of `saturating_of`, and `binary_of` has the three
operators on `U64` itself. Each row of the table in section 7.6 is a definition: `small_unsigned`, `unsigned_sub`,
`word_unsigned_add`, `word_unsigned_mul`, `small_signed`, `word_signed`, `long_signed_add`, `long_signed_sub`,
`long_signed_mul` and `long_unsigned`. The bounds are `upper` and `lower`, written out for each type; a new function
`bounds` in the code is proved to calculate them.

**The high half of a product.** `Lowering::high` appends `high_code`, 46 instructions and each operand four times,
which leave the high half of the unsigned 128-bit product in `x1`, and gives the pair of `x1` and `x2`.
`signed_high` appends `signed_high_code`, which turns `x1` into the signed high half. `long_signed_mul` has both in
front. `high_locals` says `Keeps`, and that it gives `x1` and `x2` of `scratch_of`.

**From the type.** `unary` and `binary` take the type of the operands, and get its class from `types::class`, which
has no contract. Their clauses say that the step is the one of some class:

```rattle
// unary
ensures {
    (out : _) → result ≡ Ok out
    → specs.Emits self.old self.new
        (specs.unary_code op out (specs.scratch_of self.old) (specs.operand_code self.old.locals a out))
}
// binary
ensures { (out : _) → result ≡ Ok out → specs.Binary self.old self.new op a b out }
```

`Binary` is: there is a class `scalar` with `out ≡ binary_class op scalar` and the two clauses of `binary_of`.

**The classes.** `Class::val`, `is_wide` and `is_signed` give `specs.val`, `specs.is_wide` and `specs.is_signed`,
which are tables. `Class::is`, new, says that two classes that it calls the same are the same, unless they are
aggregates. `int_bits` gives the table `specs.int_bits`, and `Lowering::scratch` the scratch local of a class's
type.

In all, 36 clauses on 29 functions: 31 on 24 in `src/lower.rt`, 5 on 5 in `src/types.rt`.

**How a sequence is written.** A description is `flat` of a list of pieces. A piece is `Lit` of instructions that
are written out there, or `Sub` of a list that has its own description:

```antt
swap32_code source =
    flat
      [ Sub source, Lit [ I32Const (pos 8), i32_rotl, I32Const (pos 16711935), i32_and ], Sub source,
        Lit [ I32Const (pos 8), i32_rotr, I32Const (negsuc 16711935), i32_and, i32_or ] ]
```

`flat pieces` is the instructions of the pieces one after another, and that is what a clause says. The two kinds of
piece are the same to it. They differ only in how a proof goes ("How it went"). The instructions have names from
`specs/Opcodes.antt`, 65 of them, such as `i32_rotl = Plain 0x77`.

## What it is not

- **What the instructions compute.** A description is a list of instructions. Nothing says that `i32.const 255`,
  `i32.and` cuts a value to 8 bits, that the 54 instructions of `high_code` leave a product's high half, or that a
  sequence leaves one value on the stack. Two planted changes that compute the same are refused, because the lists
  differ: a last `i64.rotr` by 32 for `i64.rotl` in `swap64`, and the saturating `U64` sum compared with `b` in
  place of `a`. A meaning of the instructions is a later step ("What comes next").
- **A check against a design.** The descriptions have the same author as the code and were written from it, arm
  by arm. A mistake that is in both is not found: two were tried ("Mistakes in the code and its description alike").
  What the descriptions are good for now is that they are short, have no control flow, and can be read against
  section 7.6 of `BACKEND.md` and section 6 of `BRIEF-step-9.md`; and that a later claim can start from them.
- **When the lowering refuses.** A clause says what the code has if there is a result. It follows that there is
  no result where the description is `None`. It does not follow that there is one where the description has a
  list: an operand may be refused, and so may the operator. A description may have a list where the lowering
  always refuses, and five such changes pass ("Changes that pass"). So the tables above are an upper bound of
  what is lowered, and exact in what is appended when it is.
- **The class of a type.** `types::class` has no contract, so nothing ties `scalar` to the MIR type. Lowering `U8`
  as `U16` passes the prover.
- **The other rvalues.** Casts, checked arithmetic, the high half as an intrinsic, comparisons of bytes, loads,
  stores, aggregates, calls and control flow have no clause. A cast that sign-extends where it should zero-extend
  passes.
- **Who calls them.** No caller of `unary` or `binary` has a clause. What an assignment does with the value that
  the sequence leaves is not said.
- **The locals' types.** `Appends` says that the map from MIR locals, the classes and the scratch locals stay. It
  does not say that `t32` is an `i32`, that `x1` is declared, or that a sequence may use the scratch locals at that
  point. The list of declared locals, `extra`, grows when `high_locals` makes its two, and no clause speaks of it.
- **Validation.** Nothing says that the appended code type-checks.
- **Anything about the module that the tool builds, or the module after `wasm-opt`.** As in the notes of the steps
  before.

## What changed in the code

A proof step must not change what the tool emits. This one changes bodies, in five places, and the 240 modules
are the same bytes ("The checks"):

| Where | Before | Now | Why |
|---|---|---|---|
| `Class::is_wide`, `src/types.rt` | `self.val() == Some(ValType::I64)` | `matches!(self.val(), Some(ValType::I64))` | In this dialect a derived `==` gives the prover a `Bool` and nothing about it |
| `Lowering::operand_of` | `if found != scalar` | `if !found.is(scalar)`, with a new `Class::is` and a new `same_int` in `src/types.rt` | The same. `Class::is` is `==` written out: the pairs of the same variant, the ten pairs of the same integer type, and for two aggregates their own `==` |
| `Lowering::binary` | The whole lowering | `let scalar = self.class(ty)?; self.binary_of(op, scalar, a, b)`; the rest is `binary_of`, unchanged | A clause needs the class as an argument to speak of it |
| `Lowering::unary` | The whole lowering | The same with `unary_of` | The same |
| `Lowering::saturating` | Calculates the type's largest and smallest value | `let (max, min) = bounds(it);`, with the calculation, unchanged, in a new `bounds` | The prover had the two as terms with shifts and a `floor_div`, where the description has numbers. `bounds` has a clause that it gives `upper` and `lower`, and the prover evaluates each of the ten types |

Besides these: the 36 clauses, a ghost import of `get_elem?` in `src/lower.rt`, and nothing else in `src/`.

## The files

| File | Lines | What |
|---|---|---|
| `specs/Lowered.antt` | 1028, new | 90 definitions: the classes, the pieces, the frame, operands, binary operators, saturating arithmetic and the high half, shifts and rotations, unary operators. Much of it is tables with a line for each operator or type |
| `specs/Opcodes.antt` | 203, new | 65 names for instructions of one byte. A script compared them with `encoder/src/op.rt`: no difference |
| `specs/Lib.antt` | 14, new | The crate had no `specs/` before. Both files, for `specs.NAME` in clauses |
| `specs/Lemmas.antt`, `lemmas/Laid.antt` | 4 and 22, new | Two lemmas: `laid-flat`, below, and `each-appends` for it |
| `src/lower.rt` | 158 added, 30 removed | 31 clauses, the two splits, `bounds` |
| `src/types.rt` | 45 added, 4 removed | 5 clauses, `Class::is`, `same_int`, `is_wide` |
| `proofs/Lib.antt` | 39 added, 3 removed | The default tactic with three lemmas more, and three written answers |
| `proofs/Invariants.antt` | 12 added, 1 removed | The invariant of the loop in `reverse_rounds` |
| `BUILD.bazel`, `README.md` | | A sentence each |

## How it went

- **A long chain of appends is too much for the default tactic** when instructions that are written out stand
  between parts that have their own description. It proved short chains and not `high` or `signed_high`.
  Experiments showed that it was not the locals, the call of `high_locals` or the frame, but the equation of the
  code.
- **Pieces.** So a description is `flat` of pieces, and `flat` is shut. `laid code pieces` builds the same list
  as the lowering does: after `code`, each instruction of a `Lit` appended by itself and each `Sub` as a whole. The
  lemma `laid-flat : code ++ flat pieces ≡ laid code pieces` is in the default tactic. It turns a goal into one
  whose two sides are built in the same order, and that closes by the calls' own clauses. With it the default
  tactic proves `high`, about 55 steps, and everything else but three goals.
- **Each `return` is a goal of its own**, and a `match` whose arms fall through to one end is one goal with a sum
  of the ways through it. `binary_of` returns from most arms, and `unary_of` does not; both pass by the default
  tactic, but for one arm of `binary_of`.
- **Three answers are written**, in `proofs/Lib.antt`. `saturating` is one goal with eight ways, and the tactic
  ran out of its limit of instances; the answer takes the ways apart and gives each `grind laid-flat`, which is
  less than the default and enough. `shift_amount` gives the class that it found as the witness. The arm of
  `binary_of` for a rotation of a narrow value passes that witness on.
- **A derived `==` is nothing to the prover** here, which cost the first trials, on `is_wide` and `operand_of`. An
  aggregate's `==` is still that, so `Class::is` promises nothing for two aggregates, and `operand` and `constant`
  say that the class of a value on the stack is none.
- **The loop of `reverse_rounds`** has an invariant in `proofs/Invariants.antt`: after `round` turns the code has
  `rounds_code round`, which is written out for 0, 1 and 2 turns and is `reverse_rounds_code` from 3.
- **Constants.** The code has `0xff00ff00u32 as i32`, `(1i32 << width) - 1` and `mask as i32`; the description has
  the numbers, such as `negsuc 16711935`. The prover evaluates the code's side for each type, except in
  `saturating`, hence `bounds`.
- About 30 trials of the crate before the checks, 8 to 22 seconds each. A trial of this crate does read the new
  files of `specs/` and `lemmas/`, because the clauses name them.

## The checks

On 4 cores and 15 GiB, from `rattle/`. The base that was built alone is `wasm-backend-proof-a3` at `d5ce378ab`, as
for steps A4 to A6, whose 240 modules were the same.

| Check | `d5ce378ab` | With this step |
|---|---|---|
| `bazel run //tools/wasm:mir_to_wasm_proved.dev` | | passes its trial, 8 to 22 s |
| `bazel build //tools/wasm:mir_to_wasm_proved` after an edit | | passes, 49 to 72 s |
| `bazel build //tools/wasm/...` | passes, 138 s | passes, 80 and 85 s; it checks `mir_to_wasm_proved` and builds every module |
| The sha256 of each module (47 of canisters, 193 of tests) | 240 | 240 of 240 the same |
| `bazel test //tools/wasm/...` | 311 of 311 pass | 311 of 311 pass |
| `tools/wasm/tests/check.sh` | 397 `ok`, no `FAILED` | 397 `ok`, no `FAILED`, the same lines |

**Not run:** `canisters/check.sh`, `canisters/measure.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`.
This machine has no PocketIC. The modules that they would install are the same bytes as before.

### Together with `wasm-backend`

`wasm-backend` is at `4c6b8b97d`, with the upgrades' step 3 merged, which changes eight files of `src/`,
`src/lower.rt` and `src/types.rt` among them. Git merges it with this step without a conflict. The merge was made
here in a scratch state that is kept nowhere, and the base was built alone first:

| Check | `4c6b8b97d` alone | Merged with this step |
|---|---|---|
| `bazel build //tools/wasm/...`, with `mir_to_wasm_proved` and the encoder | passes, 103 s | passes, 103 s, with no edit |
| The sha256 of each module | 262 | 262 of 262 the same |
| `bazel test //tools/wasm/...` | not run | 323 of 323 pass |
| `tools/wasm/tests/check.sh` | not run | 397 `ok`, no `FAILED` |

The planted mistakes were not run on the merged state. This branch does not have the merge: it is on step A6, as
steps A4 to A6 are on one another.

### Planted mistakes

Each of 122 changes was put in alone, `bazel run //tools/wasm:mir_to_wasm_proved.dev` was run, and the file was put
back. A change that the trial accepted was then built, and so was every tenth of the others: 20 builds, and each
agrees with its trial. The trials took 6 to 26 s, the builds 43 to 59 s. A trial gives no verdict, but what it
refuses the build refuses, since the build runs the same goals.

118 were meant as mistakes. 112 are refused:

| Where | Refused | Mistake |
|---|---|---|
| The descriptions: operands and the frame | 8 of 8 | A number at `i32` without the wrap; an `I8` extended from 16 bits; a local pushed by `local.tee`; a pointer constant without the wrap; a `U32` as an `i64`; the high half's first local as its second; the two scratch locals swapped; `i32.add` with the opcode `0x6b` |
| The descriptions: unary operators | 15 of 16 | `Not` on a `Bool` as `i64.eqz`; `Neg` with the operand before the 0; `Not` on an integer with 1; `Abs` shifting an `i64` by 64; `LeadingZeros` of a `U8` minus 23; `TrailingZeros` of an `I16` with 65535; `CountOnes` of an `I8` without the mask; `swap32` with another mask; `swap64` ending with `rotr`, which computes the same; a round that shifts left first; the third round with another mask; two rounds; a reversed `U16` shifted down by 15; the bytes of an `I16` both shifted right; `ReverseBits` swapping the bytes of the operand. Passes: `Abs` on unsigned types too |
| The descriptions: binary operators, shifts | 12 of 14 | `Lt` unsigned for a signed type; `Min` with `a` before `b`; `Rem` made canonical; `ThreeWay` adding; `ThreeWay` giving an `I32`; `Eq` giving the operands' class; the amount of an `I16` masked by 16; a narrow amount sign-extended; a `U8` repeated as a `U16` is; `Shl` without normalize; `RotateRight` rotating left; an amount that is a `Bool`. Pass: a wrapping division on every type; `BitAnd` on a pointer |
| The descriptions: saturating arithmetic, the high half | 10 of 12 | The high half setting `x2` first; the signed high half adding; a small unsigned sum compared as signed; the largest `I16` as 32768; the smallest `I8` as -127; a saturating `I16` bounded by 32766; a saturating `U16` difference as a sum is; the signed product compared with `eq`; a saturating `U64` product dividing signed; the signed `I64` sum testing `b` first. Pass: a saturating `U8` of another operator as a product; `AnyNan` as the plain operator |
| The lemma and the invariant | 3 of 3 | `laid-flat` with the pieces before the code; the invariant with a round more than is done; the invariant with the code only, without the locals |
| The code: operands and classes | 10 of 10 | `number` with the two types swapped; `normalize` extending an `I8` from 16 bits; a `U16` masked by 255; a local pushed by `local.tee`; a `Bool` constant as an `i64`; `canonical` setting the low bits of a negative value; `operand_of` taking only an operand of another class; `I128` and `U128` the same in `same_int`; a pointer and a `Bool` the same in `Class::is`; `is_wide` asking for `I32` |
| The code: unary operators | 21 of 21 | `Not` on a `Bool` as `i64.eqz`; `Not` on an integer without normalize; `Neg` with the other type's instruction; `TrailingZeros` setting no bit above the width; `LeadingZeros` adding; `CountOnes` of an `i64` by `i32.popcnt`; the bytes of 16 bits shifted right as signed; `ReverseBits` swapping the bytes of the operand; a reversed narrow value not shifted down; `Abs` with `local.set`; `Abs` on an unsigned type; the class `Bool` as the result; `swap32` rotating right twice; `swap32` with another mask; `swap64` with other pairs; `swap64` without its last rotation; two rounds; every round taking the operand; the second round shifting by 3; a round ending with `local.tee`; `source` taking the other scratch local |
| The code: binary operators, shifts | 16 of 16 | `BitAnd` made canonical; `Sub` not made canonical; `Eq` giving the operands' class; `Ge` unsigned; a wrapping division of an `I32`; `Min` with `a` before `b`; the `U64` sum compared with `b`, which computes the same; the `U64` product dividing signed; `Shl` not made canonical; `Shr` unsigned; a narrow value repeated with a gap; a rotation taking its amount as an operand of the value's class; `ThreeWay` adding; the amount sign-extended; the amount of 16 bits masked by 16; an amount that is no integer |
| The code: saturating arithmetic, the high half | 12 of 12 | The bounds of a signed type as max and -max; the largest unsigned value as a power of two; a small unsigned sum compared as signed; a `U32` difference comparing `b` with `a`; a small signed result bounded twice from the same side; the `I32` result not wrapped; the `I64` difference tested as a sum is; the signed product without the signed high half; the signed product reading `x2`; the high half masking with 31 bits; the high half setting `x2` first; the high half's two locals as one |
| The clauses | 5 of 6 | `normalize` said to append nothing; a shift described as the other operators are; `saturating` described as an addition whatever the operator; `high` giving the pair the other way round; `Class::is` without its exception for aggregates. Passes: `unary_of` with the locals and the scratch locals of the state after the step |

Of the 112, 83 leave a goal open under the default tactic, 27 make a written answer of `proofs/Lib.antt` fail,
alone or with an open goal besides, one makes a written answer not fit its goal, and the one in the lemma fails in
the lemma's own proof. A goal that is not proved does
not by itself show that the claim is false; here each claim is false.

Two of the 112 were first refused for a reason that says nothing: my planted text for the invariant used `+` and
`++`, which that file does not import. They were run again with the import, and are refused in the loop's goals. The
import alone passes.

### Changes that pass

Six of the 118 pass the trial and the build:

- **Five say a list where the lowering refuses.** `Abs` on unsigned types, a wrapping division on `I32` and `I64`,
  `BitAnd` on a pointer, a saturating `U8` of an operator that neither adds, subtracts nor multiplies, and an
  operator in the mode `AnyNan`. A clause is "a result, then this list", and there is no result. This is the limit
  "When the lowering refuses" above.
- **One is no mistake.** `unary_of`'s clause with `self.new.locals` and `scratch_of self.new` for the old ones is
  the same claim, since the step leaves both.

Four more were tried because they were expected to pass, and do:

- `unary_of` refuses `Not` on a `Bool`. The same limit, from the code's side.
- `types.rt` gives `U8` the class of `U16`. The class of a type has no contract.
- A cast of a signed value to 64 bits extends it unsigned. `cast` has no clause.
- Another text in a unary operator's error. No clause speaks of an error's text.

### Mistakes in the code and its description alike

Two were put into the code and into `specs/Lowered.antt` at once:

| | `ThreeWay` adds its two comparisons, where it subtracts | `Neg` is `a - 0`, where it is `0 - a` |
|---|---|---|
| `bazel build //tools/wasm:mir_to_wasm_proved` | passes | passes |
| The 240 modules | 240 the same | 239 the same; `tests/signed_edges_plain_wasm.wasm` differs |
| `bazel test //tools/wasm/...` | 311 of 311 pass | 311 of 311 pass |
| `tools/wasm/tests/check.sh` | 397 `ok`, no `FAILED` | 395 `ok` and 2 `FAILED`: `signed_edges (plain)` and the same after `wasm-opt` |

So the prover finds neither, as "What it is not" says. Of the second, the tests of `bazel test` find nothing and
`check.sh` finds it in one program's plain build. Of the first nothing finds anything, because no module of the 240
has the sequence: with the change in the code alone all 240 are the same bytes too. No test program and no
canister lowers a `ThreeWay`, and only one lowers a `Neg`, in its plain build. Which other rows of section 7.6 no
module has was not looked into.

## For `BACKEND.md`

What the document says at `4c6b8b97d` that this step makes out of date, beyond what the notes of steps A4 to A6
list, which the document has not taken in yet. The mark for the step would be "(proof A7)".

| Where | What it says | What is true with this step |
|---|---|---|
| Section 0, the status | The steps of the proof and their marks | Step A7 adds the first contracts on what the tool writes: an operand and a unary and a binary operator append the instructions that `specs/Lowered.antt` lists. Five bodies of `src/` change, and no module. A mark for it is missing |
| Section 2.5, the cost of the proved crates | "after an edit of `src/`, a minute and a half for `mir_to_wasm_proved`" | Here it was 49 to 72 seconds, with the new clauses, and the trial 8 to 22. `bazel build //tools/wasm/...` after an edit of `src/` was 80 and 85 seconds |
| Section 3, the table of parts | The rows of `src/types.rt`, `src/lower.rt` and `proofs/Lib.antt`; no row for `specs/` or `lemmas/` of the tool | `specs/Lowered.antt`: what the lowering appends for an operand and an operator, as lists of instructions. `specs/Opcodes.antt`: names for 65 instructions. `lemmas/Laid.antt`: a sequence built piece by piece is the code before it and its pieces. `proofs/Lib.antt`: the default tactic is `usual` with `append-nil`, `append_assoc` and `laid-flat`, and the file has three written answers. `proofs/Invariants.antt` has a second invariant, for the loop of `reverse_rounds`. `src/types.rt` also has `Class::is` and `same_int` |
| Section 3, "What the prover checks", "No function of `src/` has a contract" | | 29 have, 36 clauses: in `src/lower.rt` `operand`, `operand_of`, `constant`, `number`, `normalize`, `local`, `class`, `unary`, `unary_of`, `binary`, `binary_of`, `saturating`, `shift_amount`, `source`, `swap32`, `swap64`, `reverse_rounds`, `scratch`, `high_locals`, `high`, `signed_high`, `canonical`, `int_bits` and `bounds`; in `src/types.rt` `Class::val`, `is_wide`, `is_signed`, `is` and `same_int`. Besides them `Lowering::begin` has the `requires` of step A4. What they say: where the function gives a result, the code has the list of `specs/Lowered.antt` more at its end, and the map of the locals, their classes and the scratch locals are as before. Not what the list computes, not when there is a result, not the class of a type, and nothing of the other rvalues. The lists were written from the code |
| The same, "nothing about that `Module`" | | Still nothing about the `Module`. About the code of a function: the above, for the instructions of an operand and an operator |
| Section 4, the table of classes | The Wasm type of each class | `specs/Lowered.antt` has that column as `val`, and `Class::val`, `is_wide` and `is_signed` are proved to follow it (proof A7). That a MIR type gets the class of its row is not proved |
| Section 7.2, operands, and section 7.6, operators | The table of operators and the sequences | They are now also in `specs/Lowered.antt`, and the functions are proved to append them (proof A7). `unary` and `binary` get the class and call `unary_of` and `binary_of`, which have the lowering. `saturating` gets the type's bounds from `bounds`. Seen while the tables were written out, and no change: `Lowering::saturating` takes each operator that neither adds nor subtracts as a product, and `binary_of` calls it for the three only; `Abs` calls `normalize` only below 32 bits, which is the same list |
| Section 15, R3 | "no contract weakened and no `#[total]` removed to that end" | Stays. No rule says yet that a change of a described sequence changes `specs/Lowered.antt` with it. The prover enforces it: the build refuses the one without the other |
| Section 16, tests | The counts | No test is added: 311 and 397 on this branch, 323 and 397 merged with `4c6b8b97d`. Seen here: no module of the 240 lowers a `ThreeWay`, and a wrong `Neg` is found only by `tests/check.sh`, in the plain build of `signed_edges` |
| Section 18.1, the row "No theorem about a module" | "no function of `src/` has a contract" | 29 have. Add: and that the lowering appends, for an operand and a unary and a binary operator, the instructions that a description lists (proof A7); the description is not proved to compute the operator |
| Section 18.2, "Proof" | "After them the instruction sequences of the operators, and a core fragment of the lowering" | The sequences are done as lists (proof A7). Open: what the lists compute, which needs a meaning of the instructions; when the lowering gives a result; casts and the other rvalues; the class of a type; the callers |
| Section 19, the table of steps | Has no row for this step | A row "proof A7": contracts on what the lowering appends for an operand and a unary and a binary operator, with the lists in `specs/Lowered.antt`; five bodies of `src/` change for the prover; no module changes; this file |

Not out of date: sections 5, 6 and 14. The frame and the module are not touched.

## What comes next

- **What the lists compute.** A meaning for the instructions that the descriptions use, on a stack of `i32` and
  `i64` with locals: about 70 instructions, none with memory or control flow. With it `normalize_code` can be
  proved to make a value canonical, `high_code` to compute a high half, and each row of the operators' table to
  compute its MIR operator. The MIR's side is the compiler's spec of the language, to which
  `compiler/mir/specs/Meaning.antt` takes the MIR's types; whether its operators are in a form that such a claim
  can use was not looked into. That is where a mistake in the code and its description alike would be found. It
  is a step of specs and lemmas, with no change in `src/`.
- **When the lowering gives a result.** A clause for the other direction: the description has a list and the
  operands are lowered, then there is a result. It closes the five changes that pass.
- **Casts and the other rvalues with a value.** `cast` is an operand and at most two instructions, and is the
  nearest. Checked arithmetic and the intrinsics are next to `high`.
- **The class of a type.** A contract on `types::class`, at least for the scalar types, would let the clauses of
  `unary` and `binary` name the class.
- **Nesting**, and **the module that the tool builds, in the format's terms**, as the notes of step A6 have them.
